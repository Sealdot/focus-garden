#if ACCEPTANCE && os(macOS)
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Real Studio and rendering paths, isolated user defaults, no visible window.
@MainActor enum BrewAcceptance {
    typealias Failure = Companion30Acceptance.Failure

    static func run() throws {
        try preferences()
        try progress()
        try artwork()
        try dayCycle()
    }

    private static func preferences() throws {
        let expect = Companion30Acceptance.require
        let suite = "studio.brew.qa." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite), let other = UserDefaults(suiteName: suite + ".second")
        else { throw Failure(reason: "Isolated brew suites") }
        defer {
            defaults.removePersistentDomain(forName: suite)
            other.removePersistentDomain(forName: suite + ".second")
        }
        let style = BrewStyle(defaults: defaults)
        try expect(style.name(fallback: "Miso") == "Miso" && style.cup == .clay && style.coat == nil &&
                   style.charm == .none, "Style defaults")
        try expect(style.showDayCycle, "Enabled initially")
        style.showDayCycle = false
        try expect(!BrewStyle(defaults: defaults).showDayCycle && BrewStyle(defaults: other).showDayCycle,
                   "Day cycle should persist per profile")
        style.nickname = "  Toast  "
        style.cup = .midnight
        style.coat = .calico
        style.charm = .star
        let restored = BrewStyle(defaults: defaults)
        try expect(restored.name(fallback: "Miso") == "Toast" && restored.coat == .calico &&
                   restored.cup == .midnight && restored.charm == .star, "Style survives relaunch")
        let isolated = BrewStyle(defaults: other)
        try expect(isolated.nickname.isEmpty && isolated.charm == .none && isolated.cup == .clay &&
                   isolated.coat == nil, "No cross-profile style leak")
        for (charm, limit) in [(BrewCharm.scarf, 1), (.flower, 1_500), (.star, 7_200)] {
            style.charm = charm
            try expect(style.equipped(invested: limit - 1) == .none &&
                       style.equipped(invested: limit) == charm &&
                       style.equipped(invested: limit + 1) == charm, "Unlock edge for " + charm.rawValue)
        }
        style.coat = nil
        style.nickname = "  "
        try expect(BrewStyle(defaults: defaults).coat == nil && style.name(fallback: "Miso") == "Miso",
                   "Clearing appearance restores original name and coat")
        print("PASS brew preferences: isolated restore, clear, unlock limits 1 / 1500 / 7200 seconds")
    }

    private static func progress() throws {
        let expect = Companion30Acceptance.require
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("brew-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var clock = ClockSample(wall: 1_803_000_000, uptime: 60, boot: "brew-qa")
        let studio = Studio(directory: root, clock: { clock })
        studio.networkUp = false
        func advance(_ by: Double) { clock.wall += by; clock.uptime += by }
        func read(_ rest: Int = 0) -> BrewProgress { BrewProgress.read(studio, breakLeft: rest, at: Date()) }
        try expect(read().level == 0 && studio.quickStart(seconds: 30), "Idle to trial")
        guard let id = studio.active?.id else { throw Failure(reason: "Missing trial session") }
        advance(7.25)
        try expect(read().level == 0, "Before first quarter")
        advance(0.25)
        try expect(read().level == 1 && read(60).level == 1, "Exact fractional quarter, focus wins")
        try expect(studio.pause(id), "Pause")
        let paused = read()
        advance(120)
        try expect(read() == paused && paused.caption == (uiEnglish ? "Paused 00:23" : "暂停 00:23"), "Pause freezes level and time")
        try expect(studio.resume(id), "Resume")
        advance(7.5)
        try expect(read().level == 2, "Halfway")
        advance(7.5)
        try expect(read().level == 3, "Three quarters")
        advance(7.5)
        try expect(read().level == 3 && read().caption == (uiEnglish ? "Saving…" : "等待保存"), "Zero has no completion before commit")
        try expect(studio.settleDueSessions() == 1 && read().level == 4, "Full cup on commit")
        guard let response = studio.response, let done = studio.records.first else {
            throw Failure(reason: "Missing committed response")
        }
        let expired = response.date.addingTimeInterval(6)
        try expect(BrewProgress.read(studio, breakLeft: 0, at: expired).level == 0 &&
                   BrewProgress.read(studio, breakLeft: 60, at: expired).level == 4,
                   "Six-second feedback expires, active break remains full")
        try expect(studio.quickStart(seconds: 30) && read().level == 0, "New round clears previous cup")
        guard let next = studio.active?.id else { throw Failure(reason: "Missing second session") }
        advance(20)
        try expect(studio.finish(next) && read().level == 0, "Early finish never fills the cup")
        let before = try Data(contentsOf: studio.file)
        DesktopCompanion.shared.peek()
        try expect(DesktopCompanion.shared.peeking && before == (try Data(contentsOf: studio.file)),
                   "Read-only peek")
        studio.data.snapshot.sessions.append(done)
        try expect(studio.growth.investedSeconds == 50 && studio.growth.completedSessions == 1,
                   "Replayed completion excluded, early seconds included")
        print("PASS brew progress: 30s trial, fractional quarters, pause, commit, expiry, break, early, peek, replay")
    }

    private static func artwork() throws {
        let expect = Companion30Acceptance.require
        let empty = PetMetrics.silhouette(art: BrewFrame())
        let hot = PetMetrics.silhouette(art: BrewFrame(level: 4))
        for scale in [0.5, 1.6, 2.3, 3] {
            let size = CGSize(width: 125 * scale, height: 72 * scale + 10)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: (x + 0.5) * scale, y: (y + 0.5) * scale + 5)
            }
            func hit(_ x: CGFloat, _ y: CGFloat, _ mask: [UInt8]) -> Bool {
                PetMetrics.hitTopDown(point(x, y), in: size, mask: mask)
            }
            try expect(hit(40, 51, empty) && PetMetrics.isCup(point(40, 51), in: size),
                       "Cup triggers a time peek")
            try expect(hit(75, 49, empty) && !PetMetrics.isCup(point(75, 49), in: size), "Cat triggers petting")
            try expect(!hit(52, 51, hot) && !hit(60, 5, hot), "Hollow handle and clock label pass through")
            try expect(!hit(35, 37, empty) && hit(35, 37, hot), "Mask tracks actual rendered frame")
        }
        try expect(PetMetrics.silhouette(art: BrewFrame(charm: .star)) != empty,
                   "Star accessory updates the hit silhouette")
        let levels = try (0...4).map { try render(BrewFrame(level: $0)) }
        let charms = try BrewCharm.allCases.map { try render(BrewFrame(charm: $0)) }
        let cups = try BrewCup.allCases.map { try render(BrewFrame(cup: $0)) }
        try expect(Set(levels).count == 5 && Set(charms).count == 4 && Set(cups).count == 3,
                   "Every liquid level, accessory and cup has distinct pixels")
        if let folder = ProcessInfo.processInfo.environment["GARDEN_ART_DIR"] {
            let output = URL(fileURLWithPath: folder, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let samples: [(String, BrewFrame)] = [
                ("idle", BrewFrame(pose: .accompany)),
                ("quarter", BrewFrame(pose: .working, level: 1)),
                ("half", BrewFrame(pose: .working, level: 2)),
                ("paused", BrewFrame(pose: .paused, level: 2)),
                ("last", BrewFrame(pose: .focus, level: 3)),
                ("done", BrewFrame(pose: .growth, growth: 1, level: 4)),
                ("break", BrewFrame(pose: .accompany, growth: 1, level: 4)),
                ("scarf", BrewFrame(growth: 1, charm: .scarf, level: 4)),
                ("smoke", BrewFrame(coat: .smoke, growth: 2, cup: .mint, charm: .flower, level: 4)),
                ("calico", BrewFrame(coat: .calico, growth: 6, cup: .midnight, charm: .star, level: 4))
            ]
            for (name, art) in samples {
                try render(art).write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
            }
        }
        print("PASS brew art: 4 scales, pass-through gaps, dynamic mask, 5 levels, 4 charms, 3 cups")
    }

    private static func dayCycle() throws {
        let expect = Companion30Acceptance.require
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 14))!
        let edges: [(Int, DeskSky.Period)] = [(0, .night), (6, .dawn), (9, .day), (17, .sunset), (19, .night)]
        for (i, edge) in edges.enumerated() {
            let instant = midnight.addingTimeInterval(Double(edge.0 * 3600))
            try expect(DeskSky.Period.at(instant, in: cal) == edge.1, "Wrong local sky at \(edge.0)")
            guard i > 0 else { continue }
            let before = instant.addingTimeInterval(-1)
            try expect(DeskSky.Period.at(before, in: cal) == edges[i - 1].1 &&
                       DeskSky.Period.nextChange(after: before, in: cal) == instant, "Sky boundary \(edge.0)")
        }
        try expect(DeskSky.Period.nextChange(after: midnight.addingTimeInterval(82800), in: cal) ==
                   midnight.addingTimeInterval(108000), "Next dawn crosses midnight")
        var utc = cal
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let eight = midnight.addingTimeInterval(8 * 3600)
        try expect(DeskSky.Period.at(eight, in: utc) == .night && DeskSky.Period.at(eight, in: cal) == .dawn,
                   "Same moment should respect local time zone")
        var west = cal
        west.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let dst = west.date(from: DateComponents(year: 2026, month: 3, day: 8))!
        try expect(DeskSky.Period.nextChange(after: dst, in: west) == dst.addingTimeInterval(5 * 3600),
                   "Use local sunrise boundary across DST")
        func scene(_ t: Double, _ moving: Bool, _ focus: Bool) -> DeskSky? {
            DeskSky.scene(at: eight.addingTimeInterval(t), enabled: true, moving: moving, focusing: focus, calendar: cal)
        }
        try expect(scene(0.1, false, false) == scene(6, false, false) &&
                   scene(0.1, true, true) == scene(1, true, true) &&
                   scene(0.1, true, false) != scene(1, true, false), "Still sky or focus speed")
        let art = BrewFrame(coat: .calico, growth: 6, cup: .midnight, charm: .star, level: 4, dailyStage: 5)
        let old = try render(art)
        let off = DeskSky.scene(at: eight, enabled: false, moving: true, focusing: false)
        let hidden = try render(art, sky: off)
        try expect(off == nil && old == hidden, "Disabled sky must restore existing pixels")
        for twilight in [false, true] {
            var themed = art
            if twilight { themed.decor = [.dusk, .rug, .shelf] }
            let mask = PetMetrics.silhouette(art: themed)
            var starts = Set<Data>()
            for period in DeskSky.Period.allCases {
                let first = try render(themed, sky: .init(period: period, step: 0))
                let later = try render(themed, sky: .init(period: period, step: 7))
                try expect(first != later, "Still frames during \(period)")
                starts.insert(first)
                try expect(PetMetrics.silhouette(art: themed) == mask, "Effect changed hit areas")
            }
            try expect(starts.count == 4, "Local periods must be visually distinct")
        }
        print("PASS day cycle: four boundaries, midnight, timezone, DST, reduced motion, focus speed, original pixels and Twilight")
    }

    private static func render(_ art: BrewFrame, sky: DeskSky? = nil) throws -> Data {
        let width = 750, height = 432
        guard let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                 bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure(reason: "Offscreen bitmap") }
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: 1, y: -1)
        StudioPicture.PetPicture.draw(cg, size: CGSize(width: width, height: height), art: art, sky: sky)
        let bytes = NSMutableData()
        guard let image = cg.makeImage(),
              let writer = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure(reason: "PNG writer") }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { throw Failure(reason: "PNG encoding") }
        return bytes as Data
    }
}
#endif
