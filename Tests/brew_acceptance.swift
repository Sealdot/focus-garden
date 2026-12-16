#if ACCEPTANCE && os(macOS)
import AppKit
import CoreLocation
import ImageIO
import UniformTypeIdentifiers

/// Real Studio and rendering paths, isolated user defaults, no visible window.
@MainActor enum BrewAcceptance {
    typealias Failure = Companion30Acceptance.Failure

    static func run() throws {
        try preferences()
        try environment()
        try coffeeClock()
        try progress()
        try artwork()
        try dayCycle()
        try localSky()
        try weatherAccess()
    }

    private static func environment() throws {
        let expect = Companion30Acceptance.require
        let suite = "studio.ambient.qa." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var options = PetAwareness.load(defaults)
        try expect(options.music && options.meetings && !options.browserAudio && !options.anyInput,
                   "Default player and meeting rules")
        func output(_ id: String) -> AudioActivity { .init(bundle: id, input: false, output: true) }
        func mic(_ id: String) -> AudioActivity { .init(bundle: id, input: true, output: false) }
        var sensor = PetEnvironment()
        func check(_ t: Double, _ apps: [AudioActivity], _ mode: PetEnvironment.Mode) throws {
            let result = sensor.update(apps, options: options, now: t)
            try expect(result == mode, "At \(t) expected \(mode), got \(result)")
        }
        let song = output("com.spotify.client.helper")
        let meeting = mic("com.microsoft.teams2.helper")
        try check(0, [song], .normal)
        try check(2, [], .normal)
        try check(4, [song], .normal)
        try check(6, [song], .listening)
        try check(8, [], .listening)
        try check(10, [song, meeting], .meeting)
        try check(12, [song, output("com.microsoft.teams2")], .meeting)
        try check(18, [song], .meeting)
        try check(20, [song], .listening)
        try check(24, [], .normal)
        try check(26, [output("com.tencent.meeting")], .normal)
        try check(30, [output("com.tencent.meeting")], .meeting)
        try check(32, [mic("us.zoom.xos")], .meeting)
        try check(38, [], .meeting)
        try check(40, [], .normal)
        let web = output("com.google.Chrome.helper")
        try check(42, [web, output("com.apple.MusicExtra")], .normal)
        try check(44, [web, output("com.apple.MusicExtra")], .normal)
        try check(46, [mic("com.google.Chrome.helper")], .meeting)
        try check(54, [web], .normal)
        options.browserAudio = true
        try check(56, [web], .normal)
        try check(58, [web], .listening)
        options.music = false
        try check(60, [web], .normal)
        try check(62, [mic("org.example.Recorder")], .normal)
        options.anyInput = true
        try check(64, [mic("org.example.Recorder")], .meeting)
        options.meetings = false
        try check(65, [meeting], .normal)
        options = PetAwareness(extraPlayers: ["org.Example.Mix": "Mix"],
                               extraCallers: ["org.example.Calls": "Calls"])
        options.save(defaults)
        try expect(PetAwareness.load(defaults) == options, "Custom rules survive restart")
        try check(66, [output("org.example.mix")], .normal)
        try check(68, [output("org.example.mix.helper")], .listening)
        try check(70, [mic("org.example.calls")], .meeting)
        try check(78, [], .normal)
        for id in ["com.apple.Music", "com.netease.163music", "com.tencent.QQMusicMac"] {
            sensor = PetEnvironment()
            try check(0, [output(id)], .normal)
            try check(2, [output(id)], .listening)
        }
        print("PASS awareness rules: debounce, concurrent playback, muted and overlapping calls, browser, custom rules, opt-outs")

        for pose in [CatPose.accompany, .working, .paused, .pet] {
            let art = BrewFrame(pose: pose, charm: .scarf, level: 2, listening: true)
            let withNotes = try render(art, notes: 0)
            let later = try render(art, notes: 2)
            let mask = PetMetrics.silhouette(art: art)
            let plain = PetMetrics.silhouette(art: BrewFrame(pose: pose, charm: .scarf, level: 2))
            try expect(withNotes != later && mask != plain, "Notes move independently of headphones")
            try expect(mask[31 * 125 + 113] == 0 && mask[51 * 125 + 40] != 0,
                       "Notes pass through, cup remains clickable")
        }
        print("PASS listening artwork: four poses, moving notes, headphones and pointer mask")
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
        let weather = LocalWeather(defaults: defaults)
        weather.start()
        try expect(!weather.enabled && weather.site == nil && weather.status == .idle,
                   "No location or network on first launch")
        weather.setEnabled(false)
        try expect(!LocalWeather(defaults: defaults).enabled, "Weather opt-out retained")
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

    private static func coffeeClock() throws {
        let expect = Companion30Acceptance.require
        let suite = "studio.coffee.qa." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
        var date = start
        func reopen() -> DeskCoffee { DeskCoffee(defaults: prefs, calendar: cal, now: { date }) }
        let drink = reopen()
        try expect(!drink.hasCoffee && drink.minutes == 60, "Empty launch and one-hour default")
        try expect(drink.brew() && !drink.brew(), "Explicit single pour, no early refills")
        let action = drink.picture
        try expect(action.pour == 0 && action.reaction == .morning, "First morning stretch")
        try expect(action.displayed(moving: false, weather: .rain, hovering: true) == CoffeePicture(depth: 12),
                   "Still full cup when motion is off")
        let rain = action.displayed(moving: true, weather: .rain, hovering: false)
        try expect(rain.cozy && !action.cozy, "Lean in only with rain")
        try expect(try render(BrewFrame(coffee: rain)) != render(BrewFrame(coffee: action)), "Rain changes pose")
        date = start.addingTimeInterval(1.1)
        drink.refresh()
        try expect(drink.picture.pour == 11 && reopen().picture.pour == nil, "Do not replay after relaunch")
        drink.choose(minutes: 30)
        drink.choose(minutes: 45)
        try expect(reopen().minutes == 30, "Only supported choices persist")
        for (index, depth) in [12, 9, 6, 3, 0].enumerated() {
            date = start.addingTimeInterval(Double(max(5, index * 900)))
            drink.refresh()
            try expect(drink.picture.depth == depth && drink.picture.steam == [2, 1, 1, 0, 0][index],
                       "Coffee and steam follow original deadline")
            try expect(reopen().picture == drink.picture && drink.picture.reaction == nil, "Late wake and reopen")
        }
        try expect(drink.picture.grounds && !drink.hasCoffee, "Brief grounds on empty")
        date.addTimeInterval(15)
        drink.refresh()
        try expect(drink.picture == CoffeePicture() && drink.title == tr("再来一杯", "Brew again"), "Empty and refill")
        try expect(drink.brew() && drink.picture.reaction == .refill, "First greeting happens once")
        date.addTimeInterval(1800)
        drink.refresh()
        try expect(!drink.hasCoffee, "Next cup lasts 30 minutes")
        date = start.addingTimeInterval(5 * 3600)
        drink.choose(minutes: 90)
        try expect(drink.brew() && drink.picture.reaction == .afternoon, "Afternoon head lift")
        date.addTimeInterval(5399)
        try expect(reopen().picture.depth == 1, "90 minute cup keeps its last drop")
        date.addTimeInterval(1)
        try expect(!reopen().hasCoffee, "90 minute deadline")
        date = start.addingTimeInterval(12 * 3600)
        try expect(drink.brew() && drink.picture.reaction == .night, "Sleepy night")
        date = start.addingTimeInterval(24 * 3600)
        let tomorrow = reopen()
        try expect(!tomorrow.hasCoffee && tomorrow.title == tr("来杯咖啡", "Brew coffee") &&
                   tomorrow.brew() && tomorrow.picture.reaction == .morning, "Next morning is manual")
        date = start
        tomorrow.refresh()
        try expect(!reopen().hasCoffee, "Backward clock cannot extend the cup")
        print("PASS coffee: first morning, rain, refill, afternoon, night, still mode, 30/60/90, wake and restart")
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
        try expect(studio.settleDueSessions() == 1 && read().level == 4, "Four saucer lights on commit")
        guard let response = studio.response, let done = studio.records.first else {
            throw Failure(reason: "Missing committed response")
        }
        let expired = response.date.addingTimeInterval(6)
        try expect(BrewProgress.read(studio, breakLeft: 0, at: expired).level == 0 &&
                   BrewProgress.read(studio, breakLeft: 60, at: expired).level == 0,
                   "Six-second feedback expires, break does not light saucer")
        try expect(studio.quickStart(seconds: 30) && read().level == 0, "New round clears saucer")
        guard let next = studio.active?.id else { throw Failure(reason: "Missing second session") }
        advance(20)
        try expect(studio.finish(next) && read().level == 0, "Early finish never lights the full saucer")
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
        let hot = PetMetrics.silhouette(art: BrewFrame(coffee: CoffeePicture(depth: 12)))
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
        let drinks = try (0...12).map { try render(BrewFrame(coffee: CoffeePicture(depth: $0))) }
        let pours = try (0..<20).map { try render(BrewFrame(coffee: CoffeePicture(depth: 12, pour: $0))) }
        try expect(Set(drinks).count == 13 && Set(pours).count >= 16, "12 rows and moving kettle")
        let levels = try (0...4).map { try render(BrewFrame(level: $0)) }
        let charms = try BrewCharm.allCases.map { try render(BrewFrame(charm: $0)) }
        let cups = try BrewCup.allCases.map { try render(BrewFrame(cup: $0)) }
        try expect(Set(levels).count == 5 && Set(charms).count == 4 && Set(cups).count == 3,
                   "Every saucer count, accessory and cup has distinct pixels")
        if let folder = ProcessInfo.processInfo.environment["GARDEN_ART_DIR"] {
            let output = URL(fileURLWithPath: folder, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let samples: [(String, BrewFrame)] = [
                ("idle", BrewFrame(pose: .accompany)),
                ("quarter", BrewFrame(pose: .working, level: 1, coffee: CoffeePicture(depth: 11))),
                ("half", BrewFrame(pose: .working, level: 2, coffee: CoffeePicture(depth: 9))),
                ("paused", BrewFrame(pose: .paused, level: 2, coffee: CoffeePicture(depth: 8))),
                ("last", BrewFrame(pose: .focus, level: 3)),
                ("done", BrewFrame(pose: .growth, growth: 1, level: 4, coffee: CoffeePicture(depth: 7))),
                ("break", BrewFrame(pose: .accompany, growth: 1, coffee: CoffeePicture(depth: 9))),
                ("scarf", BrewFrame(growth: 1, charm: .scarf, level: 4)),
                ("smoke", BrewFrame(coat: .smoke, growth: 2, cup: .mint, charm: .flower, level: 4)),
                ("calico", BrewFrame(coat: .calico, growth: 6, cup: .midnight, charm: .star, level: 4))
            ]
            for (name, art) in samples {
                try render(art).write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
            }
        }
        print("PASS brew art: 4 scales, pass-through gaps, dynamic mask, 13 coffee depths, animated pour, 5 saucer states, 4 charms, 3 cups")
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
            themed.liveSky = true
            let mask = PetMetrics.silhouette(art: themed)
            var starts = Set<Data>()
            for period in DeskSky.Period.allCases {
                let sample = midnight.addingTimeInterval(Double(period.rawValue * 3600))
                let position = SkyPosition(at: sample, site: nil, timeZone: cal.timeZone)
                let first = try render(themed, sky: .init(period: period, step: 0, position: position, weather: nil))
                let later = try render(themed, sky: .init(period: period, step: 7, position: position, weather: nil))
                try expect(first != later, "Still frames during \(period)")
                starts.insert(first)
                try expect(PetMetrics.silhouette(art: themed) == mask, "Effect changed hit areas")
            }
            try expect(starts.count == 4, "Local periods must be visually distinct")
        }
        print("PASS day cycle: four boundaries, midnight, timezone, DST, reduced motion, focus speed, original pixels and Twilight")
    }

    /// No system location prompt, user coordinates or network in this test.
    private final class TestLocation: CLLocationManager {
        var permission: CLAuthorizationStatus = .notDetermined
        var requests = 0
        override var authorizationStatus: CLAuthorizationStatus { permission }
        override func requestLocation() { requests += 1 }
        override func stopUpdatingLocation() {}
    }

    private static func weatherAccess() throws {
        let expect = Companion30Acceptance.require
        let suite = "studio.weather.qa." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let source = TestLocation()
        var sent = [SkySite]()
        var offline = false
        let weather = LocalWeather(defaults: defaults, makeManager: { source }, fetch: { site in
            sent.append(site)
            if offline { throw URLError(.notConnectedToInternet) }
            let json = #"{"current":{"time":\#(Int(Date().timeIntervalSince1970)),"weather_code":71}}"#
            return try JSONDecoder().decode(WeatherReading.self, from: Data(json.utf8))
        })
        defer { weather.stop() }
        func waitForUpdate() {
            let deadline = Date().addingTimeInterval(1)
            while weather.status == .loading, Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
        }
        let fix = CLLocation(latitude: -33.8688, longitude: 151.2093)
        let cell = SkySite(latitude: -33.9, longitude: 151.2)!
        weather.start()
        try expect(source.requests == 0, "No request without consent")
        weather.setEnabled(true)
        try expect(source.requests == 1 && weather.status == .locating, "Explicit opt-in")
        source.permission = .denied
        weather.locationManagerDidChangeAuthorization(source)
        weather.locationManager(source, didUpdateLocations: [fix])
        try expect(weather.status == .denied && weather.site == nil && sent.isEmpty, "Denied and late fix")
        source.permission = .authorizedAlways
        weather.locationManagerDidChangeAuthorization(source)
        weather.locationManager(source, didUpdateLocations: [fix])
        waitForUpdate()
        try expect(weather.status == .ready && sent == [cell] && weather.site == cell &&
                   weather.reading?.condition(at: Date()) == .snow, "Rounded fix to weather")
        source.permission = .denied
        weather.locationManagerDidChangeAuthorization(source)
        try expect(weather.site == nil && weather.reading == nil, "Revocation clears the location and sky")
        offline = true
        source.permission = .authorizedAlways
        weather.locationManagerDidChangeAuthorization(source)
        weather.locationManager(source, didUpdateLocations: [fix])
        waitForUpdate()
        try expect(weather.status == .offline && weather.reading == nil && weather.site == cell,
                   "A weather outage preserves local astronomy")
        weather.stop()
        let requests = source.requests
        source.permission = .notDetermined
        weather.start()
        try expect(!weather.enabled && source.requests == requests, "Permission reset must not re-prompt on restore")
        source.permission = .authorizedAlways
        weather.setEnabled(true)
        weather.locationManager(source, didUpdateLocations: [fix])
        weather.setEnabled(false)
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        try expect(weather.site == nil && weather.reading == nil && sent.count == 2 &&
                   !LocalWeather(defaults: defaults).enabled, "Opt-out cancels queued requests and survives relaunch")
        print("PASS weather consent: simulated grant, denial, late fix, revocation, offline, reset, cancellation and relaunch")
    }

    private static func localSky() throws {
        let expect = Companion30Acceptance.require
        let shanghai = SkySite(latitude: 31.2304, longitude: 121.4737)!
        try expect(shanghai.latitude == 31.2 && shanghai.longitude == 121.5 &&
                   SkySite(latitude: .nan, longitude: 0) == nil && SkySite(latitude: 0, longitude: 181) == nil,
                   "Invalid fixes rejected, coordinates rounded")
        let endpoint = WeatherReading.url(for: shanghai)
        try expect(endpoint.absoluteString == "https://api.open-meteo.com/v1/forecast?latitude=31.2&longitude=121.5&current=weather_code&timeformat=unixtime",
                   "Only rounded coordinates and weather fields may leave this Mac")
        let fixture = Data(#"{"current":{"time":1797322500,"weather_code":61}}"#.utf8)
        let rain = try JSONDecoder().decode(WeatherReading.self, from: fixture)
        let now = Date(timeIntervalSince1970: 1797322500)
        try expect(rain.condition(at: now) == .rain &&
                   rain.condition(at: now.addingTimeInterval(3601)) == nil &&
                   rain.condition(at: now.addingTimeInterval(-301)) == nil, "Expired or invalid weather")
        try expect(SkyWeather(code: 0) == .clear && SkyWeather(code: 2) == .partlyCloudy &&
                   SkyWeather(code: 3) == .overcast && SkyWeather(code: 48) == .fog &&
                   SkyWeather(code: 82) == .rain && SkyWeather(code: 85) == .snow &&
                   SkyWeather(code: 99) == .storm && SkyWeather(code: 100) == nil, "WMO weather mapping")

        func scene(_ utc: String, site: SkySite = shanghai, weather: SkyWeather? = nil) -> DeskSky {
            let date = ISO8601DateFormatter().date(from: "2026-" + utc + ":00Z")!
            return DeskSky.scene(at: date, enabled: true, moving: false, focusing: false,
                                 site: site, weather: weather)!
        }
        // US Naval Observatory, Dates of Primary Phases of the Moon, December 2026 (UTC).
        let new = scene("12-09T00:52").position
        let first = scene("12-17T05:42").position
        let full = scene("12-24T01:28").position
        let last = scene("12-30T18:59").position
        try expect(new.illumination < 0.005 && full.illumination > 0.995 &&
                   abs(first.illumination - 0.5) < 0.01 && abs(last.illumination - 0.5) < 0.01 &&
                   first.waxing && !last.waxing && cos(first.lightAngle) > 0 && cos(last.lightAngle) < 0,
                   "New, first, full, last and bright side")
        try expect(new.moon.diameter < full.moon.diameter &&
                   scene("01-04T04:00").position.sun.diameter > scene("07-04T04:00").position.sun.diameter,
                   "Apparent diameter tracks distance")
        let morning = scene("12-15T00:00").position
        let noon = scene("12-15T04:00").position
        let afternoon = scene("12-15T08:00").position
        try expect(morning.sun.x < noon.sun.x && noon.sun.x < afternoon.sun.x &&
                   noon.sun.y < morning.sun.y && noon.sun.y < afternoon.sun.y &&
                   !morning.moon.visible && noon.moon.visible && noon.sun.visible &&
                   scene("12-15T09:00").period == .sunset &&
                   !scene("12-15T10:00").position.sun.visible, "Daytime moon and solar arc")
        // Both bodies are physically above the horizon at noon. The pet
        // must still show just the Sun.
        let samples: [(String, DeskSky.Light)] = [
            ("12-14T22:30", .moon), ("12-14T23:00", .sun), ("12-15T04:00", .sun),
            ("12-15T08:40", .sun), ("12-15T09:00", .moon), ("12-15T17:00", .moon),
            ("12-08T16:00", .moon), ("12-24T16:00", .moon)
        ]
        for (utc, expected) in samples {
            let sky = scene(utc, weather: .clear)
            try expect(sky.light == expected, "Day/night selection at " + utc)
            _ = try render(BrewFrame(liveSky: true), sky: sky, expectedLight: expected)
        }
        try expect(!scene("12-15T17:00").position.moon.visible, "Phase marker below the horizon")
        try expect(scene("12-15T04:00").light == .sun && scene("12-15T04:00").position.moon.visible,
                   "Hide the Moon at noon even when it has risen")
        print("PASS mutually exclusive sun and moon pixels at dawn, noon, sunset, moonset, new and full moon")
        let high = scene("12-24T16:00").position.moon
        let east = scene("12-24T12:00").position.moon
        try expect(east.visible && east.x < high.x && east.y > high.y && !full.moon.visible,
                   "Moonrise, transit and below-horizon moon")
        let sydney = SkySite(latitude: -33.9, longitude: 151.2)!
        let southAM = scene("12-14T21:00", site: sydney).position.sun
        let southPM = scene("12-15T05:00", site: sydney).position.sun
        try expect(southAM.visible && southPM.visible && southAM.x > southPM.x,
                   "Facing north in the southern hemisphere reverses the horizontal projection")
        let north = SkySite(latitude: 78, longitude: 15)!
        try expect(scene("06-21T00:00", site: north).position.sun.visible &&
                   !scene("12-21T12:00", site: north).position.sun.visible &&
                   !scene("12-15T04:00", site: SkySite(latitude: 31.2, longitude: -58.5)!).position.sun.visible,
                   "Polar day, polar night and opposite longitudes")
        let art = BrewFrame(growth: 4, decor: [.dusk], liveSky: true)
        let mask = PetMetrics.silhouette(art: art)
        let renders = try SkyWeather.allCases.map { try render(art, sky: scene("12-15T07:00", weather: $0)) }
        try expect(Set(renders).count == SkyWeather.allCases.count && mask == PetMetrics.silhouette(art: art),
                   "Every weather has distinct pixels without changing pointer hits")
        print("PASS local sky: rounded HTTPS request, stale readings, seven weather scenes, solar and lunar arcs, polar day/night, USNO phases, tilt, apparent sizes")
    }

    private static func render(_ art: BrewFrame, sky: DeskSky? = nil, notes: Int? = nil,
                               expectedLight: DeskSky.Light? = nil) throws -> Data {
        let width = 750, height = 432
        guard let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                 bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure(reason: "Offscreen bitmap") }
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: 1, y: -1)
        StudioPicture.PetPicture.draw(cg, size: CGSize(width: width, height: height), art: art, sky: sky, notes: notes)
        if let expectedLight, let pixels = cg.data?.assumingMemoryBound(to: UInt8.self) {
            var sun = false, moon = false
            // The sky strip is above the ears. Look for the actual disk palettes,
            // including the dark earthshine of a new Moon, in the RGBA buffer.
            for offset in stride(from: 0, to: width * 4 * 198, by: 4) where pixels[offset + 3] != 0 {
                let rgb = Int(pixels[offset]) << 16 | Int(pixels[offset + 1]) << 8 | Int(pixels[offset + 2])
                switch rgb {
                case 0xCE813E, 0xB65E46: sun = true
                case 0xC6955A, 0xF6C978, 0xFFF0B2, 0x475370: moon = true
                default: break
                }
            }
            try Companion30Acceptance.require(sun == (expectedLight == .sun) && moon == (expectedLight == .moon),
                                               "Unexpected disk pixels for " + String(describing: expectedLight))
        }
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
