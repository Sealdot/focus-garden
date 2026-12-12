#if ACCEPTANCE && os(macOS)
import Foundation

@MainActor enum BreakAcceptance {
    static func run() throws {
        let expect = Companion30Acceptance.require
        let suite = "studio.break.qa." + UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        guard let prefs = UserDefaults(suiteName: suite), let other = UserDefaults(suiteName: suite + ".other") else {
            throw Companion30Acceptance.Failure(reason: "Missing isolated break preferences")
        }
        defer {
            prefs.removePersistentDomain(forName: suite)
            other.removePersistentDomain(forName: suite + ".other")
            try? FileManager.default.removeItem(at: root)
        }
        var sample = ClockSample(wall: 1_800_000_000, uptime: 10, boot: "break-test")
        var date = Date(timeIntervalSince1970: sample.wall)
        let studio = Studio(directory: root, clock: { sample })
        studio.networkUp = false
        try expect(studio.quickStart(seconds: 30), "Start control session")
        sample.wall += 30
        sample.uptime += 30
        try expect(studio.settleDueSessions() == 1, "Save one photo before break")
        let before = try Data(contentsOf: studio.file)
        let growth = studio.growth
        let rewards = studio.data.snapshot.rewards
        let key = CoffeeBreak.storageKey
        func restore() -> CoffeeBreak {
            let controller = CoffeeBreak(defaults: prefs, now: { date })
            controller.attach(studio)
            return controller
        }
        var rest = restore()
        for invalid in [Int.min, -1, 0, 2, 10, 30, Int.max] {
            rest.start(minutes: invalid, studio: studio)
            try expect(!rest.hasTicker && !rest.isRunning && prefs.object(forKey: key) == nil,
                       "Reject invalid break length")
        }
        for minutes in [1, 5, 15] {
            rest.start(minutes: minutes, studio: studio)
            let duration = minutes * 60
            try expect(rest.remaining == duration && rest.hasTicker, "Start exact selected rest")
            let deadline = date.addingTimeInterval(Double(duration))
            date.addTimeInterval(5.25)
            rest.start(minutes: 5, studio: studio)
            try expect(rest.remaining == duration - 5, "Overlapping start cannot replace deadline")
            try expect(!CoffeeBreak(defaults: other, now: { date }).isRunning, "Isolated local rest")
            rest = restore()
            try expect(rest.remaining == duration - 5, "Rest survives restart")
            date = deadline.addingTimeInterval(-0.125)
            rest.refresh()
            try expect(rest.remaining == 1, "Last fractional second")
            date = deadline
            rest.refresh()
            try expect(!rest.isRunning && !rest.hasTicker && prefs.object(forKey: key) == nil,
                       "Expire exactly at deadline and stop ticking")
        }
        rest.start(minutes: 15, studio: studio)
        rest.skip()
        rest.skip()
        try expect(!rest.hasTicker && !restore().isRunning, "Skip persists without restarting work")
        rest.start(minutes: 1, studio: studio)
        date.addTimeInterval(1000)
        rest = restore()
        try expect(!rest.isRunning && !rest.hasTicker, "Discard stale deadline after missed ticks")
        rest.start(minutes: 5, studio: studio)
        date.addTimeInterval(60)
        rest.refresh()
        date.addTimeInterval(-10)
        rest.refresh()
        try expect(!rest.isRunning && !rest.hasTicker, "Do not add time after backward adjustment")
        rest.start(minutes: 1, studio: studio)
        date.addTimeInterval(-1)
        rest = restore()
        try expect(!rest.isRunning && !rest.hasTicker, "Reject a future start on restore")
        for corrupt in [Data([0xff]), Data(#"{"started":0,"minutes":9223372036854775807}"#.utf8)] {
            prefs.set(corrupt, forKey: key)
            rest = restore()
            try expect(!rest.hasTicker && !rest.isRunning && prefs.object(forKey: key) == nil,
                       "Discard a damaged preference")
        }
        let after = try Data(contentsOf: studio.file)
        try expect(studio.active == nil && studio.growth == growth &&
                   studio.data.snapshot.rewards == rewards && before == after,
                   "No work, growth, reward or pending write from resting")

        rest.start(minutes: 5, studio: studio)
        let saved = prefs.data(forKey: key)
        try expect(studio.quickStart(seconds: 60) && !rest.isRunning && !rest.hasTicker,
                   "New focus cancels rest synchronously")
        rest.start(minutes: 5, studio: studio)
        try expect(!rest.isRunning, "No break during active work")
        guard let active = studio.active else { throw Companion30Acceptance.Failure(reason: "Missing active work") }
        try expect(studio.pause(active.id), "Pause control session")
        prefs.set(saved, forKey: key)
        rest = restore()
        rest.start(minutes: 1, studio: studio)
        try expect(!rest.isRunning && !rest.hasTicker, "Paused work wins on attach and start")
        try expect(studio.finish(active.id), "End control session")
        rest.start(minutes: 1, studio: studio)
        try expect(rest.isRunning, "A fresh rest may follow early finish")
        var incoming = studio.data
        incoming.snapshot.sessions.append(FocusSession(projectID: active.projectID, task: "Remote",
                                                       tags: [], duration: 90, started: studio.now))
        studio.data = incoming
        try expect(!rest.isRunning && !rest.hasTicker && prefs.object(forKey: key) == nil,
                   "Incoming active snapshot supersedes local rest")
        print("PASS break: 1/5/15, overlap, skip, expiry, restore, invalid clock and data, activity precedence, history")
    }
}
#endif
