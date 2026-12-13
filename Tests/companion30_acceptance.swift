#if ACCEPTANCE && os(macOS)
import SwiftUI
import AppKit

/// Companion-3.0 acceptance: quick start without pairing/projects, due-time settling at
/// the true instant, idempotent recovery, pause-exclusion, unique-session growth, honest
/// write failures, legacy library read-back and the non-activating pet window. Runs
/// offscreen; never orders a window on screen.
@MainActor enum Companion30Acceptance {
    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }
    static func require(_ condition: Bool, _ label: String) throws {
        if !condition { throw Failure(reason: label) }
    }

    static func run() throws {
        let fm = FileManager.default
        let root = AcceptanceBridge.arg("--profile").map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? fm.temporaryDirectory.appendingPathComponent("companion30-" + UUID().uuidString, isDirectory: true)
        try require(!fm.fileExists(atPath: root.path), "验收必须使用全新的目录")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        // Quick start without login, pairing, project or task text.
        var clock = ClockSample(wall: 1_802_000_000, uptime: 100, boot: "companion30-test")
        let store = Studio(directory: root, clock: { clock })
        store.networkUp = false
        try require(store.projects.isEmpty && store.data.identity == nil, "新库无项目未配对")
        try require(store.quickStart(seconds: 1500), "菜单栏 25 分钟快速开工")
        guard let session = store.active else { throw Failure(reason: "开工场次缺失") }
        try require(session.duration == 1500 && store.selected?.name == (uiEnglish ? "Everyday" : "日常"), "自动日常项目与默认时长")
        try require(!store.quickStart(seconds: 300), "已有场次时拒绝再开工")

        // Pauses are excluded from invested time.
        clock.uptime += 10; clock.wall += 10
        try require(store.pause(session.id), "暂停")
        clock.uptime += 20; clock.wall += 20
        try require(store.resume(session.id), "继续")

        // Settle ends the record at the true due instant — restarted or woken late is exact.
        clock.uptime += 1600; clock.wall += 1600
        try require(store.settleDueSessions() == 1, "到时主动保存回收")
        guard let done = store.records.first else { throw Failure(reason: "回收后无记录") }
        try require(done.phase == .completed && done.ended == session.started + 1500 + 20,
                    "结束于真实到时点并排除暂停")
        try require(done.invested == 1500, "投入精确排除暂停")
        try require(store.settleDueSessions() == 0 && store.records.count == 1 &&
                    store.data.snapshot.rewards.count == 1, "重复回收幂等，不重复奖励")

        // Growth derives from unique committed session IDs and real invested time; the
        // first keepsake is already visible (stage >= 1) and stays.
        var dup = store.data.snapshot
        dup.apply(Change(session: done))
        try require(dup.sessions.count == 1 && dup.rewards.count == 1, "同步重放去重")
        var g = store.growth
        try require(g.finishedSessions == 1 && g.investedSeconds == 1500 &&
                    g.completedSessions == 1 && g.stage == 1, "首场有效投入即有常驻纪念")

        // Early finish keeps real invested time without a reward.
        try require(store.quickStart(seconds: 300), "再次开工")
        guard let second = store.active else { throw Failure(reason: "第二场缺失") }
        clock.uptime += 30; clock.wall += 30
        try require(store.pause(second.id), "第二场暂停")
        clock.uptime += 40; clock.wall += 40
        try require(store.resume(second.id), "第二场继续")
        clock.uptime += 30; clock.wall += 30
        try require(store.annotate(second.id, task: second.task, tags: second.tags,
                                   note: "写到一半的手记"), "先留手记")
        // The no-text quick-finish entry keeps the journal the user already wrote.
        try require(store.finish(second.id), "快捷提前收工")
        guard let early = store.records.first(where: { $0.id == second.id }) else { throw Failure(reason: "提前收工记录") }
        try require(early.phase == .early && early.note == "写到一半的手记",
                    "快捷提前收工保留正文")
        try require(early.invested == 60 &&
                    !store.data.snapshot.rewards.contains { $0.id == second.id },
                    "提前收工精确排除暂停且无奖励")
        g = store.growth
        try require(g.finishedSessions == 2 && g.investedSeconds == 1560 && g.completedSessions == 1,
                    "成长累计实际投入，完成与提前分开计数")
        try require(Studio.growthStage(invested: 0) == 0 && Studio.growthStage(invested: 3599) == 1 &&
                    Studio.growthStage(invested: 3600) == 2 && Studio.growthStage(invested: 4*3600 - 1) == 2 &&
                    Studio.growthStage(invested: 4*3600) == 3 && Studio.growthStage(invested: 12*3600) == 4 &&
                    Studio.growthStage(invested: 30*3600) == 5 && Studio.growthStage(invested: 60*3600) == 6,
                    "相邻阈值生长映射 1/4/12/30/60 小时")

        // Reopen + sleep/wake reclaim: a deadline crossed while the app was away settles
        // at the true due instant, once.
        try require(store.quickStart(seconds: 60), "短场开工")
        let missed = store.active!.id
        clock.uptime += 90; clock.wall += 90
        let reopened = Studio(directory: root, clock: { clock })
        reopened.networkUp = false
        try require(reopened.active?.id == missed, "重开保留进行中场次")
        try require(reopened.settleDueSessions() == 1, "重开后回收过赌场次")
        let reclaimed = reopened.records.first { $0.id == missed }
        try require(reclaimed?.phase == .completed && reclaimed?.ended == (reclaimed?.started ?? 0) + 60,
                    "重启回收结束于真实到时点")
        try require(reopened.settleDueSessions() == 0 && reopened.data.snapshot.rewards.count == 2,
                    "重启回收幂等")

        // Write failure is honest: no success is reported, the error is kept.
        let blocked = root.appendingPathComponent("blocked", isDirectory: true)
        try Data("x".utf8).write(to: blocked)
        let broken = Studio(directory: blocked.appendingPathComponent("inner"), clock: { clock })
        try require(!broken.storageReady, "坏目录读写必须失败")
        try require(!broken.quickStart(seconds: 60) && broken.storageError != nil,
                    "写盘失败不提示成功")

        // A legacy 2.x library byte-for-byte stays readable; its sessions feed growth.
        let legacy = root.appendingPathComponent("legacy-lib", isDirectory: true)
        try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
        let oldSession: [String: Any] = [
            "id": "old-session-1", "projectID": "old-project", "task": "旧场", "tags": [],
            "duration": 120, "started": 1_700_000_000.0, "pauses": [[String: Any]](),
            "phase": "completed", "ended": 1_700_000_120.0, "note": "", "version": 1,
        ]
        let oldState: [String: Any] = [
            "snapshot": ["projects": [[String: Any]](), "sessions": [oldSession],
                         "rewards": [["sessionID": "old-session-1", "projectID": "old-project"]]],
            "pending": [[String: Any]](), "endpoint": "http://127.0.0.1:8743",
        ]
        try JSONSerialization.data(withJSONObject: oldState).write(to: legacy.appendingPathComponent("studio.json"))
        let oldStore = Studio(directory: legacy, clock: { clock })
        oldStore.networkUp = false
        try require(oldStore.records.first?.id == "old-session-1" &&
                    oldStore.growth.investedSeconds == 120 && oldStore.growth.stage == 1,
                    "旧库原字节回读，成长继续累计")
        try require(fm.contentsOfDirectory(atPath: legacy.path).contains { $0.hasPrefix("legacy-") },
                    "旧版文件归档保全")

        // First 3.0 launch against a real 2.x library (schemaVersion=2): the one-time
        // rollback snapshot lands before any write or due-session settlement, is reused
        // on reopen and never overwritten. New libraries mark themselves instead.
        let upgrade = root.appendingPathComponent("upgrade-lib", isDirectory: true)
        let spaceID = UUID().uuidString
        try fm.createDirectory(at: upgrade.appendingPathComponent("files/" + spaceID), withIntermediateDirectories: true)
        let photoHash = String(repeating: "ab", count: 32)
        try Data("original-photo".utf8).write(to: upgrade.appendingPathComponent("files/" + spaceID + "/" + photoHash))
        try fm.createDirectory(at: upgrade.appendingPathComponent("workspaces"), withIntermediateDirectories: true)
        try Data(#"{"spaceID":"archived-ws"}"#.utf8).write(to: upgrade.appendingPathComponent("workspaces/ws1.json"))
        let dueSession: [String: Any] = [
            "id": "due-session", "projectID": "old-project", "task": "过赌场次", "tags": [],
            "duration": 60, "started": 1_700_000_000.0, "pauses": [[String: Any]](),
            "phase": "running", "note": "既有手记", "version": 1,
        ]
        let upState: [String: Any] = [
            "snapshot": ["projects": [[String: Any]](), "sessions": [dueSession], "rewards": [[String: Any]]()],
            "pending": [[String: Any]](), "endpoint": "http://127.0.0.1:8743",
            "schemaVersion": 2, "spaceID": spaceID,
        ]
        let upBytes = try JSONSerialization.data(withJSONObject: upState)
        try upBytes.write(to: upgrade.appendingPathComponent("studio.json"))
        let upStore = Studio(directory: upgrade, clock: { clock })
        upStore.networkUp = false
        let preupgrade = upgrade.appendingPathComponent("preupgrade")
        try require(try Data(contentsOf: preupgrade.appendingPathComponent("studio.json")) == upBytes,
                    "升级前快照保全原字节")
        try require(try Data(contentsOf: preupgrade.appendingPathComponent("files/" + spaceID + "/" + photoHash))
                    == Data("original-photo".utf8), "不可变原图保全")
        try require(fm.fileExists(atPath: preupgrade.appendingPathComponent("workspaces/ws1.json").path) &&
                    fm.fileExists(atPath: preupgrade.appendingPathComponent("manifest.json").path),
                    "工作区与清单保全")
        let manifestBefore = try Data(contentsOf: preupgrade.appendingPathComponent("manifest.json"))
        try require(upStore.settleDueSessions() == 1 &&
                    upStore.records.first { $0.id == "due-session" }?.phase == .completed &&
                    upStore.records.first { $0.id == "due-session" }?.note == "既有手记",
                    "3.0 首启到期回收完成场次且保留手记")
        let upReopened = Studio(directory: upgrade, clock: { clock })
        try require(upReopened.records.first { $0.id == "due-session" }?.note == "既有手记",
                    "到期重开后手记仍在")
        try require(try Data(contentsOf: preupgrade.appendingPathComponent("studio.json")) == upBytes,
                    "回收后原始记录仍保在快照中")
        _ = Studio(directory: upgrade, clock: { clock })
        try require(try Data(contentsOf: preupgrade.appendingPathComponent("manifest.json")) == manifestBefore,
                    "二次启动不覆盖备份")
        try require(fm.fileExists(atPath: root.appendingPathComponent("fresh-30.marker").path) &&
                    !fm.fileExists(atPath: root.appendingPathComponent("preupgrade").path),
                    "新库轻量标记不误当升级")

        // Named-profile directory shape stays inside one plain subdirectory.
        let base = fm.temporaryDirectory
        try require(LibraryProfile.directory(in: base).lastPathComponent == "Shijing" ||
                    LibraryProfile.directory(in: base).path.contains("Shijing-Libraries/"),
                    "具名档案落在同容器子目录")

        // Pet panel: non-activating, artwork hit regions exact at any scale.
        NSApplication.shared.setActivationPolicy(.prohibited)
        NSApplication.shared.finishLaunching()
        let panel = CompanionWindow(contentRect: NSRect(origin: .zero, size: DesktopCompanion.baseSize),
                                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        try require(!panel.canBecomeKey && !panel.canBecomeMain, "桌宠窗不抢键盘焦点")
        let host = PetHost(rootView: DesktopPetView().environmentObject(store))
        host.frame = NSRect(origin: .zero, size: DesktopCompanion.baseSize)
        panel.contentView = host
        func gridPoint(_ x: CGFloat, _ y: CGFloat, in size: CGSize) -> CGPoint {
            let box = PetMetrics.fit(in: size)
            return CGPoint(x: box.minX + x / PetMetrics.grid.width * box.width,
                           y: box.minY + y / PetMetrics.grid.height * box.height)
        }
        let unit = DesktopCompanion.baseSize
        let mask = PetMetrics.silhouette(stage: 6)
        try require(PetMetrics.hitTopDown(gridPoint(80, 50, in: unit), in: unit, mask: mask), "猫形区命中")
        try require(PetMetrics.hitTopDown(gridPoint(10, 65, in: unit), in: unit, mask: mask), "植物区命中")
        try require(!PetMetrics.hitTopDown(gridPoint(3, 3, in: unit), in: unit, mask: mask) &&
                    !PetMetrics.hitTopDown(gridPoint(122, 68, in: unit), in: unit, mask: mask) &&
                    !PetMetrics.hitTopDown(gridPoint(20, 10, in: unit), in: unit, mask: mask),
                    "空白及图形缝隙穿透")
        let doubled = CGSize(width: unit.width * 2.3, height: unit.height * 2.3)
        try require(PetMetrics.hitTopDown(gridPoint(80, 50, in: doubled), in: doubled, mask: mask) &&
                    !PetMetrics.hitTopDown(gridPoint(3, 3, in: doubled), in: doubled, mask: mask),
                    "缩放后可点击轮廓不丢失")
        // First launch always lands on a real screen corner.
        if let screen = NSScreen.main {
            let corner = DesktopCompanion.homeCorner(for: unit)
            try require(screen.visibleFrame.contains(
                CGPoint(x: corner.x + unit.width / 2, y: corner.y + unit.height / 2)),
                "默认落在真实屏幕边角")
        }

        // Pose states: every acceptance state is distinguishable.
        let idle = Studio(directory: root.appendingPathComponent("idlelib", isDirectory: true), clock: { clock })
        idle.networkUp = false
        try require(DesktopPetView.pose(studio: idle, petAt: .distantPast, inputIdle: 5, at: Date()) == .accompany,
                    "非计时办公伴工姿态")
        try require(DesktopPetView.pose(studio: idle, petAt: .distantPast, inputIdle: 600, at: Date()) == .waiting,
                    "离开桌面后等待姿态")
        try require(DesktopPetView.pose(studio: idle, petAt: Date(), inputIdle: 600, at: Date()) == .pet,
                    "抚摸即时姿态")
        let earlyDone = Studio(directory: root.appendingPathComponent("earlylib", isDirectory: true), clock: { clock })
        earlyDone.networkUp = false
        try require(earlyDone.quickStart(seconds: 300) && earlyDone.finish(earlyDone.active!.id, note: ""), "提前收工前置")
        try require(DesktopPetView.pose(studio: earlyDone, petAt: .distantPast, inputIdle: 5, at: Date()) == .finished,
                    "提前收工即时姿态")
        try require(DesktopPetView.pose(studio: reopened, petAt: .distantPast, inputIdle: 5, at: Date()) == .growth,
                    "完成回收成长姿态")
        let running = Studio(directory: root.appendingPathComponent("runlib", isDirectory: true), clock: { clock })
        running.networkUp = false
        try require(running.quickStart(seconds: 300), "姿态验收开工")
        try require(DesktopPetView.pose(studio: running, petAt: .distantPast, inputIdle: 5, at: Date()) == .working,
                    "计时工作姿态")
        try require(running.pause(running.active!.id) &&
                    DesktopPetView.pose(studio: running, petAt: .distantPast, inputIdle: 5, at: Date()) == .paused,
                    "暂停姿态")
        try require(running.resume(running.active!.id), "继续后到时")
        clock.uptime += 400; clock.wall += 400
        try require(DesktopPetView.pose(studio: running, petAt: .distantPast, inputIdle: 5, at: Date()) == .due,
                    "到时姿态")

        print("PASS companion30: quickStart 25min + default project; pause excluded; settle at true due;")
        print("  idempotent replay; unique-session growth with stage-1 keepsake; early keeps real invested;")
        print("  honest write failure; legacy 2.x read-back + archive; named-profile subdir;")
        print("  non-activating pet window; hit regions at 2.3x; accompany/waiting/pet/finished/growth/working/paused/due poses")
    }
}
#endif
