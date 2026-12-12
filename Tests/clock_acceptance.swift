#if ACCEPTANCE && os(macOS)
import Foundation

/// Drive the real store and its persisted clock anchors without touching the machine's clock.
@MainActor enum ClockAcceptance {
    static func run(directory: URL) throws {
        let expect = FeatureAcceptance.require
        let initialWall = 1_801_300_000.0
        var sample = ClockSample(wall: initialWall, uptime: 200, boot: "qa-boot-a")
        func reopen() -> Studio {
            let store = Studio(directory: directory, clock: { sample })
            store.networkUp = false
            return store
        }
        var store = reopen()
        try expect(store.create(name: "时钟验收", cat: "栗子", coat: .calico), "建立时钟样本")
        guard let project = store.selected else { throw FeatureAcceptance.Failure(reason: "时钟样本项目缺失") }
        try expect(store.start(projectID: project.id, task: "同一运行段", tags: [], duration: 60), "启动受控时钟")
        guard let first = store.active else { throw FeatureAcceptance.Failure(reason: "时钟样本场次缺失") }
        func remaining() -> Int? { store.active?.remaining(at: store.now) }

        sample.uptime += 10
        sample.wall -= 8
        try expect(remaining() == 50 && store.now == initialWall + 10, "墙钟回拨按单调基准计时")
        sample.uptime += 2
        sample.wall += 3_600
        try expect(remaining() == 48 && store.now == initialWall + 12, "墙钟前跳不吞掉剩余工时")
        store.calibrate(serverTime: initialWall + 1_000)
        try expect(remaining() == 48, "同次启动的活动段收到远端时间不跳变")
        try expect(store.pause(first.id), "暂停场次")
        sample.uptime += 90_000
        sample.wall -= 7_200
        for _ in 0..<2 {
            store = reopen()
            try expect(store.active?.phase == .paused && remaining() == 48, "跨天暂停与重复重开保持秒数")
        }
        try expect(store.resume(first.id), "继续原场")
        sample.uptime += 5_000
        sample.wall += 5_000
        try expect(remaining() == 0 && store.active?.phase == .running && store.data.snapshot.rewards.isEmpty,
                   "无 tick 休眠跨零，保持待收工")
        try expect(store.finish(first.id, note: "稍后回到 App 收工"), "跨零完成")
        guard let completed = store.records.first else { throw FeatureAcceptance.Failure(reason: "缺少跨零终态") }
        try expect(completed.ended == initialWall + 60 + 90_000 && completed.invested == 60 &&
                   completed.pauses.count == 1 && completed.phase == .completed, "已暂停时间剔除，睡眠超额封顶")
        try expect(!store.finish(first.id, note: "") && store.data.snapshot.rewards.count == 1,
                   "重开与重复收工只给一份奖励")
        print("PASS clock same-boot rollback -8s and forward +3600s; running remote time ignored; 90000s pause across two reopenings; no-tick sleep past zero; terminal 60s capped")

        let idleEpoch = initialWall + 180_000
        store.calibrate(serverTime: idleEpoch)
        try expect(store.now == idleEpoch && store.records.first == completed, "空闲校准只改变之后的时间基准")
        try expect(store.start(projectID: project.id, task: "重启校准", tags: [], duration: 90), "开启重启样本")
        guard let second = store.active else { throw FeatureAcceptance.Failure(reason: "第二场缺失") }
        sample.uptime += 7
        sample.wall += 7
        try expect(store.pause(second.id) && store.resume(second.id), "持久化最近可靠的活动基准")
        sample = ClockSample(wall: idleEpoch + 86_400, uptime: 22, boot: "qa-boot-b")
        store = reopen()
        try expect(store.requiresCalibration && store.clockWarning != nil && remaining() == 83,
                   "不同启动标识不能跨设备使用单调计数或未校准墙钟")
        sample.uptime += 3
        sample.wall -= 300
        try expect(remaining() == 80 && store.save(store.data), "等待校准时只计入本次运行段并记录异常")
        store = reopen()
        try expect(store.requiresCalibration && !(store.data.clockEvents ?? []).isEmpty && remaining() == 80,
                   "重开保留待校准标志与证据")
        store.calibrate(serverTime: idleEpoch + 15)
        try expect(!store.requiresCalibration && store.clockWarning == nil && remaining() == 75,
                   "可信远端时间校准跨启动间隔")
        try expect(store.save(store.data), "持久化已校准的活动基准")
        sample = ClockSample(wall: idleEpoch - 600, uptime: 4, boot: "qa-boot-c")
        store = reopen()
        try expect(store.requiresCalibration && !store.calibrate(serverTime: .nan) && store.requiresCalibration,
                   "无效远端时间保留待校准状态")
        try expect(store.calibrate(serverTime: idleEpoch - 60) && remaining() == 75 && store.clockWarning != nil,
                   "早于最近可靠锚点的远端时间不能增加活动工时或剩余秒数")
        sample.uptime += 1
        try expect(remaining() == 74 && store.finish(second.id, note: "提早收工"), "校准后恢复单调运行")
        store = reopen()
        try expect(!store.requiresCalibration && store.records.first(where: { $0.id == second.id })?.invested == 16 &&
                   store.records.first(where: { $0.id == first.id }) == completed && store.data.snapshot.rewards.count == 1,
                   "重开后保留校准后终态，既有历史与奖励完整")
        print("PASS clock new boot ignores +24h wall change; 83→80 while uncalibrated; trusted calibration to 75; invalid time rejected and earlier server time clamped; early 16s; prior history preserved")
    }
}
#endif
