import SwiftUI
@testable import FocusGarden

/// Exercise the two real SwiftUI roots in AppKit without showing a panel, taking
/// application focus or loading a normal library. No external AX permission needed.
@main @MainActor enum WorkspaceReview {
    struct Failure: LocalizedError {
        let reason: String
        init(_ reason: String) { self.reason = reason }
        var errorDescription: String? { reason }
    }

    final class Host: NSPanel {
        var didDismiss = false
        override func orderOut(_ sender: Any?) {
            didDismiss = true
            super.orderOut(sender)
        }
        override func close() {
            didDismiss = true
            super.close()
        }
    }

    static func tick(_ view: NSView) {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.20))
        view.layoutSubtreeIfNeeded()
    }

    static func mounted<V: View>(_ view: V, studio: Studio, width: Int = 640, height: Int = 540) -> Host {
        let root = NSHostingView(rootView: view.environmentObject(studio).environment(\.accessibilityEnabled, true)
            .environment(\.colorScheme, .light).background(Color.paper))
        let panel = Host(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .aqua)
        panel.contentView = root
        tick(root)
        if width == 348 {
            let size = root.fittingSize
            panel.setContentSize(NSSize(width: width, height: Int(ceil(size.height))))
            tick(root)
        }
        return panel
    }

    static func button(_ id: String, in panel: Host) throws -> AnyObject {
        guard !panel.isVisible, let view = panel.contentView else { throw Failure("Expected hidden host") }
        var visited = Set<ObjectIdentifier>()
        func find(_ node: AnyObject) -> AnyObject? {
            guard visited.insert(ObjectIdentifier(node)).inserted else { return nil }
            if node.accessibilityIdentifier?() == id { return node }
            for child in node.accessibilityChildren?() ?? [] {
                if let hit = find(child as AnyObject) { return hit }
            }
            return nil
        }
        if let hit = find(view) { return hit }
        // Some SwiftUI controls are only exposed through AX hit testing.
        for y in stride(from: view.bounds.maxY-5, to: view.bounds.minY, by: -10) {
            for x in stride(from: 8.0, to: view.bounds.width, by: 14) {
                let p = panel.convertPoint(toScreen: view.convert(CGPoint(x: x, y: y), to: nil))
                if let hit = view.accessibilityHitTest(p), let control = find(hit as AnyObject) { return control }
            }
        }
        throw Failure("Missing AX control \(id)")
    }

    static func press(_ id: String, in panel: Host) throws {
        let control = try button(id, in: panel)
        guard control.accessibilityPerformPress?() == true else { throw Failure("Can't press \(id)") }
        if let root = panel.contentView { tick(root) }
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, args[1] == "--profile", args[3] == "--library",
              let name = LibraryProfile.name, name.hasPrefix("qa-"),
              !FileManager.default.fileExists(atPath: args[2]) else {
            throw Failure("Use a fresh --profile DIR and --library qa-UNIQUE")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let dir = URL(fileURLWithPath: args[2], isDirectory: true)
        var clock = ClockSample(wall: Date().timeIntervalSince1970 - 1800, uptime: 60, boot: "studio-test")
        let studio = Studio(directory: dir.appendingPathComponent("store"), clock: { clock })
        studio.data.endpoint = ""
        studio.networkUp = false
        let lang = AppLanguage.shared
        let rest = CoffeeBreak.shared
        rest.attach(studio)
        defer {
            rest.skip()
            LibraryProfile.defaults.removePersistentDomain(forName: "studio.profile." + name)
        }
        func shot(_ panel: Host, _ name: String) throws {
            guard let view = panel.contentView else { throw Failure("Detached host") }
            tick(view)
            guard !panel.isVisible, !panel.isKeyWindow, let b = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { throw Failure("Unexpected window state") }
            view.cacheDisplay(in: view.bounds, to: b)
            guard let data = b.representation(using: .png, properties: [:]), data.count > 4096 else {
                throw Failure("Missing pixels in \(name)")
            }
            try data.write(to: dir.appendingPathComponent(name + ".png"))
        }
        func menu() -> Host {
            mounted(MenuContent().frame(width: 348).fixedSize(horizontal: false, vertical: true), studio: studio, width: 348)
        }
        func check(_ passed: Bool, _ label: String) throws {
            guard passed else { throw Failure(label) }
        }
        lang.choice = .zhHans
        try check(!uiEnglish && AppLanguage().choice == .zhHans, "Chinese preference did not persist")
        let popup = menu()
        try shot(popup, "menu-zh")
        try check(MenuPresentation.shared.window === popup && DesktopCompanion.shared.studio == nil,
                  "Menu did not bind to its own host or a companion was unexpectedly attached")
        try press("menu.openStudio", in: popup)
        try check(popup.didDismiss, "Opening studio didn't dismiss the menu")
        let second = menu()
        let coordinator = MenuPresentation()
        coordinator.window = second
        var sawDismissed = false
        coordinator.openStudio { sawDismissed = second.didDismiss }
        try check(second.didDismiss && !sawDismissed, "Studio must wait for the popover to dismiss")
        tick(second.contentView!)
        try check(sawDismissed, "Studio callback didn't run after dismissal")
        popup.close()
        second.close()
        print("PASS real menu AX button dismisses its own host, next-turn studio callback runs after dismissal")

        let nav = WorkspaceNavigation()
        let panel = mounted(WorkspaceView(navigation: nav), studio: studio)
        defer { panel.close() }
        try shot(panel, "first-zh")
        lang.choice = .english
        try shot(panel, "first-en")
        let enIdle = menu()
        try shot(enIdle, "idle-en")
        enIdle.close()
        lang.choice = .zhHans
        tick(panel.contentView!)
        try press("focus.history", in: panel)
        try check(nav.showingHistory && studio.projects.isEmpty, "History should be reachable without a project")
        try shot(panel, "empty-zh")
        try press("focus.home", in: panel)
        try press("focus.start", in: panel)
        guard let session = studio.active, session.duration == 1500, studio.selected?.name == "日常" else {
            throw Failure("First launch needs a direct 25-minute start")
        }
        clock.uptime += 720
        clock.wall += 720
        try press("focus.pause", in: panel)
        try check(studio.active?.phase == .paused, "Pause failed")
        let saved = try Data(contentsOf: studio.file)
        lang.choice = .english
        try shot(panel, "paused-en")
        let enMenu = menu()
        try shot(enMenu, "menu-en")
        try press("menu.openStudio", in: enMenu)
        try check(enMenu.didDismiss && !panel.didDismiss, "Reopening the menu dismissed the wrong panel")
        enMenu.close()
        try check(uiEnglish && AppLanguage().choice == .english && AppLanguage().locale.language.languageCode?.identifier == "en",
                  "English preference did not persist")
        try check(try Data(contentsOf: studio.file) == saved, "Switching language changed the active session")
        clock.uptime += 90
        clock.wall += 90
        try press("focus.pause", in: panel)
        try check(studio.active?.phase == .running && studio.active?.remaining(at: studio.now) == 780,
                  "Pause time was lost on locale switch")
        try shot(panel, "running-en")
        try press("focus.finish", in: panel)
        try check(studio.active == nil && studio.records.count == 1 && studio.records.first?.invested == 720 &&
                  nav.panel == nil, "Early finish should record real time without forcing an editor")
        print("PASS new library → 25 min start → pause → live language switch → resume → finish, exactly 720 seconds saved")
        try check(studio.annotate(session.id, task: "读完第三章", tags: [], note: "整理了三条读书笔记"), "Note failed")
        lang.choice = .zhHans
        try shot(panel, "return-zh")
        try press("focus.history", in: panel)
        try shot(panel, "history-zh")
        let data = try Data(contentsOf: studio.file)
        lang.choice = .english
        try shot(panel, "history-en")
        try check(nav.showingHistory && studio.records.first?.note == "整理了三条读书笔记" &&
                  studio.selected?.name == "日常", "Language switch dropped selection or user text")
        try check(try Data(contentsOf: studio.file) == data, "Viewing history changed saved data")
        let detail = mounted(RecordForm(id: session.id), studio: studio, width: 460, height: 570)
        try shot(detail, "detail-en")
        detail.close()
        let settings = mounted(ProjectSettings(project: studio.selected!), studio: studio, width: 470, height: 600)
        try shot(settings, "project-en")
        settings.close()
        let sync = mounted(SyncSettings(address: ""), studio: studio, width: 475, height: 600)
        try shot(sync, "sync-en")
        sync.close()
        let dress = mounted(MenuContent(dressing: true).frame(width: 348).fixedSize(horizontal: false, vertical: true),
                            studio: studio, width: 348)
        try shot(dress, "dress-en")
        dress.close()
        try press("focus.home", in: panel)
        panel.setContentSize(NSSize(width: 540, height: 470))
        try shot(panel, "compact-en")
        rest.start(minutes: 5, studio: studio)
        try shot(panel, "break-en")
        try press("focus.break.skip", in: panel)
        try check(!rest.isRunning && studio.records.count == 1, "Skipping a break changed focus history")
        let defaults = UserDefaults(suiteName: "studio.profile." + name + ".other")!
        defer { defaults.removePersistentDomain(forName: "studio.profile." + name + ".other") }
        try check(AppLanguage(defaults: defaults).choice == .system, "Language leaked between profiles")
        let other = Studio(directory: dir.appendingPathComponent("other"), clock: { clock })
        other.networkUp = false
        try check(other.quickStart() && other.selected?.name == "Everyday" && other.selected?.cat == "Chestnut",
                  "English defaults on a fresh install")
        lang.choice = .system
        try check(AppLanguage().choice == .system, "System preference did not persist")
        print("PASS history, annotation, locale persistence and isolation, compact break controls, no user text rewritten")

        // Use a fixed Monday to ensure the week total differs from the sum
        // across midnight. Paused seconds belong to neither side.
        let zone = TimeZone(secondsFromGMT: 0)!
        let midnight = ISO8601DateFormatter().date(from: "2026-12-14T00:00:00Z")!
        let t = midnight.timeIntervalSince1970
        func record(_ start: Double, _ amount: Int, _ task: String) -> FocusSession {
            var s = FocusSession(projectID: "reading", task: task, tags: [], duration: amount, started: start)
            precondition(s.finish(at: start + Double(amount), note: nil))
            return s
        }
        var split = FocusSession(projectID: "reading", task: "Split", tags: [], duration: 3600, started: t - 600)
        try check(split.pause(at: t - 120) && split.resume(at: t + 60) && split.finish(at: t + 480, note: nil),
                  "Failed to build split fixture")
        let intro = record(t + 600, 1200, "Read")
        let pending = FocusSession(projectID: "reading", task: "", tags: [], duration: 300, started: t + 2000)
        let b = PawBook([split, split, intro, pending], at: midnight, zone: zone)
        try check(b.current.seconds == 1620 && b.current.prints == 1 && b.current.remaining == 1380 &&
                  b.current.compact == "27m" && b.yesterday.seconds == 480 &&
                  b.weekTotals(of: midnight) == (1620,1,1), "Calendar split, pause or deduplication")
        try check(b.current.reaction(for: split.id) != nil && b.current.reaction(for: pending.id) == nil, "Invalid feedback")
        let shifted = PawBook([split, intro], at: midnight, zone: TimeZone(secondsFromGMT: 8*3600)!)
        try check(shifted.current.seconds == 2100 && shifted.yesterday.seconds == 0, "Local time zone was ignored")
        let dst = ISO8601DateFormatter().date(from: "2026-03-08T05:00:00Z")!
        let long = record(dst.timeIntervalSince1970, 86400, "DST")
        let shortDay = PawBook([long], at: dst, zone: TimeZone(identifier: "America/New_York")!)
        try check(shortDay.current.seconds == 82800 && shortDay.day(dst.addingTimeInterval(86400)).seconds == 3600,
                  "Spring forward boundary")
        let stages = [(0,0),(299,0),(300,1),(1499,1),(1500,2),(3000,3),(4500,4),(6000,5),(7500,5)]
        for (seconds, stage) in stages {
            try check(PawDay(seconds: seconds).stage == stage, "Scene threshold \(seconds)")
        }
        try check(PawDay(seconds: 5100).compact == "1h25m" && PawDay(seconds: 7500).prints == 5, "Over 100 min")
        print("PASS local midnight, DST, active exclusion, pauses, early saves, deduplication, 27 min, weekly totals and scenes")

        // A separate library exercises the calendar month controls and
        // read-only per-day details with native AppKit accessibility actions.
        let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(43200)
        var sample = ClockSample(wall: noon.timeIntervalSince1970, uptime: 60, boot: "paw-tests")
        let shelf = Studio(directory: dir.appendingPathComponent("paw-library"), clock: { sample })
        shelf.networkUp = false
        shelf.data.endpoint = ""
        lang.choice = .zhHans
        let status = NSButton(frame: .zero)
        let binding = bindPawStatus(status, studio: shelf)
        defer { binding.cancel() }
        try check(status.title.isEmpty && status.image != nil, "Empty day should have just the paw")
        try check(shelf.quickStart(seconds: 1500, task: "读完第三章"), "Start of the day")
        try check(shelf.firstFocus?.id == shelf.active?.id && shelf.paws.current.seconds == 0, "First greeting")
        try check(status.title == "25:00" && status.image == nil, "Focus timer must replace the paw")
        try check(shelf.pause(shelf.active!.id) && status.title.hasPrefix("Ⅱ "), "Paused status")
        try check(shelf.resume(shelf.active!.id), "Resume")
        sample.uptime += 1198
        sample.wall += 1198
        try check(shelf.finish(shelf.active!.id), "First save")
        try check(shelf.quickStart(seconds: 1500, task: "整理读书笔记"), "Second start")
        sample.uptime += 423
        sample.wall += 423
        let lastID = shelf.active!.id
        try check(shelf.finish(lastID) && shelf.paws.current.seconds == 1621 &&
                  shelf.paws.current.reaction(for: lastID)?.contains("第一枚") == true, "Early threshold")
        try check(status.title == "27m" && status.image != nil && status.imagePosition == .imageLeading,
                  "Saved status should show paw and 27m")
        rest.start(minutes: 5, studio: shelf)
        try check(status.title.hasPrefix("休 ") && status.image == nil, "Rest priority")
        rest.skip()
        try check(status.title == "27m", "Rest must restore the saved total")
        let menu27 = mounted(MenuContent().frame(width: 348).fixedSize(horizontal: false, vertical: true), studio: shelf, width: 348)
        try shot(menu27, "paws-27-zh")
        _ = try button("menu.paws", in: menu27)
        lang.choice = .english
        try shot(menu27, "paws-27-en")
        menu27.close()
        let profile = BrewStyle.shared
        profile.iconOnly = true
        try check(status.title.isEmpty && status.image != nil && status.toolTip?.contains("27m") == true,
                  "Icon preference should hide only the idle digits")
        profile.decorations = Set(PawDecor.allCases)
        try check(BrewStyle().iconOnly && BrewStyle().unlocked(1623).isEmpty && BrewStyle().unlocked(21600).count == 3,
                  "Preferences, locks and persistence")
        profile.iconOnly = false
        profile.decorations = []
        let anchor = shelf.paws.today.timeIntervalSince1970 + 3600
        let samples = [0, 7, 25, 50, 75, 100, 125]
        for (i, minutes) in samples.enumerated() {
            shelf.data.snapshot.sessions = minutes > 0 ? [record(anchor, minutes*60, "Reading")] : []
            let screen = mounted(MenuContent().frame(width: 348).fixedSize(horizontal: false, vertical: true), studio: shelf, width: 348)
            try shot(screen, "paws-stage-\(i)")
            screen.close()
        }
        let names = ["Review notes", "Read a chapter", "Write a summary"]
        var fixtures = [record(anchor, 25*60, names[0]), record(anchor+3600, 50*60, names[1]), record(anchor+7200, 25*60, names[2])]
        for i in [1, 3, 4, 6, 9, 10, 12, 13, 17, 20, 21, 23, 26, 29] {
            fixtures.append(record(anchor-Double(i*86400), 300 + (i % 5)*1500, "Reading"))
        }
        shelf.data.snapshot.sessions = fixtures
        let desk = mounted(MenuContent(dressing: true).frame(width: 348).fixedSize(horizontal: false, vertical: true),
                           studio: shelf, width: 348)
        for item in PawDecor.allCases {
            try press("decor." + item.rawValue, in: desk)
        }
        try check(BrewStyle().unlocked(shelf.growth.investedSeconds).count == 3, "Select all desk items")
        try shot(desk, "desk-en")
        desk.close()
        profile.decorations = []
        let archive = try Data(contentsOf: shelf.file)
        let path = WorkspaceNavigation()
        let calendar = mounted(WorkspaceView(navigation: path), studio: shelf)
        try press("focus.paws", in: calendar)
        try check(path.showingPaws, "Calendar route")
        try shot(calendar, "calendar-en")
        try press("paws.previous", in: calendar)
        try press("paws.next", in: calendar)
        try press("paws.today", in: calendar)
        lang.choice = .zhHans
        for (i, task) in ["整理读书笔记", "读完第三章", "写一段总结"].enumerated() {
            fixtures[i].task = task
        }
        shelf.data.snapshot.sessions = fixtures
        try shot(calendar, "calendar-zh")
        calendar.setContentSize(NSSize(width: 540, height: 470))
        try shot(calendar, "calendar-compact")
        try press("paws.entry." + fixtures[2].id, in: calendar)
        try check(path.panel?.id == "edit-" + fixtures[2].id, "Wrong record detail")
        calendar.close()
        try check(try Data(contentsOf: shelf.file) == archive, "Calendar changed saved records")
        sample.wall += 86400
        sample.uptime += 86400
        shelf.refreshPaws()
        try check(shelf.paws.current.seconds == 0 && shelf.paws.yesterday.prints == 4, "Day rollover")
        try check(status.title.isEmpty && status.image != nil, "Status should clear at midnight")
        print("PASS AppKit status button, focus and break priority, icon-only mode, desktop selections and midnight")
        print("PASS first greeting, two early rounds, preference persistence, native calendar navigation, record detail, read-only browsing and rollover")
    }
}
