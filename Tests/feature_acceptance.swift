#if ACCEPTANCE && os(macOS)
import Foundation
import ImageIO

/// Runs without a window or a simulated service, using the production local store and artwork.
@MainActor enum FeatureAcceptance {
    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }
    static func require(_ condition: Bool, _ label: String) throws {
        if !condition { throw Failure(reason: label) }
    }

    static func run(directory: URL) throws {
        try require(PreferenceDraft.durationSeconds("40") == "2400" &&
                    PreferenceDraft.durationSeconds("1:30") == "90" &&
                    PreferenceDraft.durationSeconds("0：01") == "1" &&
                    PreferenceDraft.durationSeconds("1440") == "86400" &&
                    PreferenceDraft.durationSeconds("1440:01") == nil &&
                    PreferenceDraft.durationSeconds("1:60") == nil &&
                    PreferenceDraft.durationSeconds("0") == nil, "分钟与分秒输入边界")
        try require((1...86400).allSatisfy { value in
            PreferenceDraft.durationSeconds(PreferenceDraft.durationText(for: value)) == String(value)
        }, "所有已保存时长都能以分钟或分秒重新打开")
        print("PASS duration input uses minutes and round-trips all 86400 valid values")
        let fm = FileManager.default
        try require(!fm.fileExists(atPath: directory.path), "验收必须使用全新的目录")
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var clock = ClockSample(wall: 1_801_200_000, uptime: 50, boot: "feature-test-boot")
        let store = Studio(directory: directory, clock: { clock })
        store.networkUp = false
        try require(store.create(name: "开发见想", cat: "栗子", coat: .calico), "创建项目")
        guard let project = store.selected else { throw Failure(reason: "最近项目") }
        try require(store.savePreferences(projectID: nil, name: "", cat: "雪团", coat: .smoke,
                preset: StudioPreset(theme: .night, seconds: 900, motion: false, sound: false)), "保存个人设置")
        try require(store.effectivePreset(for: project).seconds == 900 && store.effectivePreset(for: project).theme == .night,
                    "个人默认按范围生效")
        try require(store.savePreferences(projectID: project.id, name: project.name, cat: project.cat, coat: project.coat,
                preset: StudioPreset(theme: .dusk, seconds: 1200)), "保存项目设置")
        try require(store.start(projectID: project.id, task: "导入截图", tags: ["开发"], duration: 3), "本次覆盖时长")
        guard let active = store.active, let scene = active.scene else { throw Failure(reason: "开工场景") }
        try require(active.duration == 3 && scene.theme == .dusk && scene.personalRevision == 1 &&
                    scene.projectRevision == 2 && store.effectivePreset(for: store.selected!).seconds == 1200, "逐级覆盖及版本追溯")
        clock.uptime += 4
        clock.wall += 4
        try require(store.finish(active.id, note: ""), "收工即时保存，不要求备注")
        guard let finished = store.records.first, let hash = finished.scenePhoto,
              let url = store.fileURL(for: hash) else { throw Failure(reason: "生成场景相片文件") }
        let original = try Data(contentsOf: url)
        guard let src = CGImageSourceCreateWithData(original as CFData, nil),
              let picture = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw Failure(reason: "PNG 重开失败") }
        try require(picture.width == 480 && picture.height == 292 && digest(original) == hash, "相片实际尺寸与哈希")
        try require(!store.finish(active.id, note: "重复") && store.photos(for: project).count == 1, "重复收工不重复奖励")
        var fields = RecordFields(finished)
        fields.note = "第一张截图进库了"
        fields.nextStep = "给截图加索引"
        fields.tags = "开发，开发，入库"
        var screenshotScene = scene
        screenshotScene.theme = .night
        let screenshot = try StudioPicture.png(screenshotScene)
        let input = directory.appendingPathComponent("fixture.png")
        try screenshot.write(to: input)
        fields.attachment = try store.storeFile(PhotoFile.readOriginal(input))
        try require(fields.attachment != hash, "成果图与场景图独立")
        try require(store.saveRecordFields(fields, for: finished.id), "补写手记和下一步")
        try require(store.savePreferences(projectID: project.id, name: "开发见想二", cat: "麦麦", coat: .honey,
                preset: StudioPreset()), "恢复项目默认与修改伙伴")
        try require(store.effectivePreset(for: store.selected!).seconds == 900 && store.effectivePreset(for: store.selected!).theme == .night,
                    "恢复并继承个人默认")
        let archived = store.records.first!
        try require(archived.scene == scene && archived.scenePhoto == hash && archived.tags == ["开发", "入库"] &&
                    archived.ended == finished.ended, "修改默认、补写、传图均不改历史")
        let originalAgain = try Data(contentsOf: url)
        try require(originalAgain == original, "原相片保全")
        try require(store.pinPhoto(archived), "置顶场次")
        try require(store.continuation(for: store.selected!)?.nextStep == "给截图加索引", "按最近手记继续")
        try require(store.start(projectID: project.id, task: "给截图加索引", tags: [], duration: 6), "接续开工")
        guard let second = store.active else { throw Failure(reason: "继续场次") }
        try require(!store.start(projectID: project.id, task: "", tags: [], duration: 6), "活动场次拒绝重复开始")
        clock.uptime += 2
        clock.wall += 2
        try require(store.finish(second.id, note: "早收工"), "提前收工")
        fields.nextStep = "旧场次的新提示"
        try require(store.saveRecordFields(fields, for: archived.id), "后补旧场")
        try require(store.appendProgress(archived.id, text: "复核") && store.appendProgress(archived.id, text: "复核"), "允许分别追加同文进展")
        let appended = store.records.first { $0.id == archived.id }?.entries ?? []
        let repeated = appended.filter { $0.text == "复核" }
        try require(repeated.count == 2 && Set(repeated.map(\.id)).count == 2 &&
                    appended.contains { $0.text == fields.note }, "独立条目 ID 与原进展保全")
        try require(store.continuation(for: store.selected!)?.id == second.id && store.photos(for: project).count == 1, "补写旧场不抢接续且提前收工无奖")
        try require(store.setContinuation(archived, pinned: true), "显式选择来源")
        try require(store.create(name: "读书", cat: "小橘", coat: .honey), "创建另一项目")
        guard let book = store.selected else { throw Failure(reason: "新项目默认") }
        try require(store.effectivePreset(for: book).theme == .night && store.photos(for: book).isEmpty, "跨项目隔离")
        store.select(project.id)
        let restored = Studio(directory: directory, clock: { clock })
        guard let reopened = restored.selected else { throw Failure(reason: "重开最近项目") }
        try require(reopened.id == project.id && reopened.pinnedSessionID == archived.id &&
                    restored.continuation(for: reopened)?.nextStep == fields.nextStep &&
                    restored.photos(for: reopened).first?.id == archived.id &&
                    restored.continuation(for: reopened)?.entries == appended, "重开相册、置顶、接续与全部进展")
        let base = RecordFields(archived)
        var a = base
        a.task = "新任务"
        var b = base
        b.note = "远端进度"
        try require(a.merged(with: b, since: base)?.note == "远端进度", "已开启编辑器的独立字段合并")
        b.task = "另一任务"
        try require(a.merged(with: b, since: base) == nil, "已开启编辑器的同字段冲突保留")
        let draftKey = "feature-draft-" + UUID().uuidString
        defer { DraftStorage.remove(draftKey) }
        DraftStorage.write(StartDraft(task: "中文草稿", tags: "一，二", seconds: 15), key: draftKey)
        try require(DraftStorage.read(StartDraft.self, key: draftKey)?.task == "中文草稿", "草稿落盘回读")
        print("PASS: system/personal/project/session precedence; preset revision; 2 projects; next step; finish; early; album/pin; independent original; reopen; editing merge; draft; independent progress IDs")
        print("Scene PNG 480×292, \(original.count) bytes; completed=1 early=1 rewards=1; persisted files reopened")
        try checkDurationSettings(directory: directory.appendingPathComponent("duration-settings", isDirectory: true))
        try ClockAcceptance.run(directory: directory.appendingPathComponent("clock", isDirectory: true))
    }

    private static func checkDurationSettings(directory: URL) throws {
        var clock = ClockSample(wall: 1_801_230_000, uptime: 80, boot: "duration-settings-test")
        let store = Studio(directory: directory, clock: { clock })
        store.networkUp = false
        try require(store.create(name: "时长验收", cat: "栗子", coat: .honey), "时长验收项目")
        guard let project = store.selected else { throw Failure(reason: "时长验收缺少项目") }
        try require(store.savePreferences(projectID: project.id, name: project.name, cat: project.cat, coat: project.coat,
                                          preset: StudioPreset(seconds: 90)), "建立旧版非整分钟预设")
        var draft = PreferenceDraft.restore(in: store, projectID: project.id)
        try require(draft.durationText == "1:30" && draft.seconds == "90", "旧秒数须原样可编辑")
        draft.preset.seconds = 180
        draft.seconds = "180"
        draft.durationText = "1:30"
        try require(draft.save(in: store, projectID: project.id) == .saved && store.selected?.preset?.seconds == 90,
                    "复制预设后仍能将时长改回原值")
        try require(store.start(projectID: project.id, task: "旧场", tags: [], duration: 90), "启动旧场")
        guard let first = store.active else { throw Failure(reason: "旧场启动失败") }
        clock.uptime += 91
        clock.wall += 91
        try require(store.finish(first.id, note: "旧场完整保留"), "旧场收工")
        guard let old = store.records.first else { throw Failure(reason: "旧场收工丢失") }
        try require(store.start(projectID: project.id, task: "修改设置时的场次", tags: [], duration: 90), "启动第二场")
        guard let inFlight = store.active else { throw Failure(reason: "第二场启动失败") }
        let count = store.data.pending.count
        for invalid in ["0", "24:60", "1440:01", "99999999999999999999999", "一分钟", "1:"] {
            draft.durationText = invalid
            try require(!draft.durationIsValid && draft.save(in: store, projectID: project.id) == .failed &&
                        store.data.pending.count == count, "无效分钟输入必须留在草稿")
        }
        draft = PreferenceDraft.restore(in: store, projectID: project.id)
        try require(draft.durationText == "1:" && !draft.durationIsValid, "不完整的分秒草稿可恢复")
        for (entry, raw) in [("0:01", "1"), ("0：30", "30"), ("1:30", "90"), ("1440", "86400")] {
            draft.durationText = entry
            try require(draft.durationIsValid && draft.seconds == raw, "秒级及上限准确转换")
        }
        draft.durationText = "17"
        try require(draft.save(in: store, projectID: project.id) == .saved, "通过设置表单保存 17 分钟")
        let reopened = Studio(directory: directory, clock: { clock })
        reopened.networkUp = false
        let form = PreferenceDraft.restore(in: reopened, projectID: project.id)
        guard let p = reopened.selected, let duration = reopened.effectivePreset(for: p).seconds else {
            throw Failure(reason: "重开缺少项目时长预设")
        }
        try require(form.durationText == "17" && duration == 1020 && reopened.active == inFlight && reopened.records.first == old,
                    "保存重开保留新预设、进行中与已结束场次")
        try require(reopened.finish(inFlight.id, note: "") &&
                    reopened.start(projectID: p.id, task: "应用新默认", tags: [], duration: duration),
                    "重开后以项目的 17 分钟预设开新场")
        guard let next = reopened.active else { throw Failure(reason: "新场缺失") }
        try require(next.duration == 1020 && next.scene?.projectRevision == p.version &&
                    reopened.records.contains(old), "新场按新预设开工，旧场时长与全部历史字段保全")
        var inherited = form
        inherited.durationText = ""
        try require(inherited.save(in: reopened, projectID: p.id) == .saved && reopened.selected?.preset?.seconds == nil &&
                    reopened.active == next, "清空恢复继承，当前场次仍用开工预设")
        print("PASS LR1-01 duration project=\(p.id) historical=\(old.id)/\(old.duration)s unchanged; active=\(inFlight.id)/90s unchanged across save and reopen; new=\(next.id)/\(next.duration)s from 17 minutes; 1s/30s/90s/86400s, invalid draft recovery and inheritance verified")
    }
}
#endif
