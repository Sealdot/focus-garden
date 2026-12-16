import SwiftUI
@testable import FocusGarden

// Separately link against the Mac Acceptance module. Never order a window on screen.
// Verifies the desktop pet panel: non-activating, frame memory, hit regions and
// that display-only operations leave persisted business state intact.
@main enum CompanionWindowCheck {
    @MainActor static func main() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        application.finishLaunching()
        let arguments = CommandLine.arguments
        guard arguments.count == 6, arguments[2] == "--profile", arguments[4] == "--library",
              LibraryProfile.name?.hasPrefix("qa-") == true else {
            throw Failure("Use seed or reopen, --profile DIR and --library qa-UNIQUE")
        }
        let root = URL(fileURLWithPath: arguments[3], isDirectory: true)
        let seed = arguments[1] == "seed"
        guard seed || arguments[1] == "reopen" else { throw Failure("Unknown window stage") }
        let fm = FileManager.default
        let marker = root.appendingPathComponent(".companion-window-qa")
        if seed {
            guard !fm.fileExists(atPath: root.path) else { throw Failure("Need a new QA directory") }
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            try Data(UUID().uuidString.utf8).write(to: marker)
        }
        let suite = "studio.qa." + (try String(contentsOf: marker, encoding: .utf8))
        guard let prefs = UserDefaults(suiteName: suite) else { throw Failure("Cannot open test preferences") }
        // Run the break against a separate, idle store. Advance the wall clock
        // across these two processes without touching any system setting.
        let idle = Studio(directory: root.appendingPathComponent("rest", isDirectory: true))
        idle.networkUp = false
        let now = Date(timeIntervalSince1970: seed ? 1_800_000_000 : 1_800_000_700)
        let coffee = DeskCoffee(defaults: prefs, now: { now })
        if seed {
            try expect(coffee.brew(), "Start one hour coffee")
        } else {
            try expect(coffee.picture == CoffeePicture(depth: 10), "Recover coffee without replaying the pour")
            print("PASS fresh Mac process retains 10 of 12 coffee rows after 700 seconds")
        }
        let rest = CoffeeBreak(defaults: prefs, now: { now })
        rest.attach(idle)
        if seed {
            rest.start(minutes: 15, studio: idle)
            try expect(rest.remaining == 900, "Started a fifteen-minute rest")
        } else {
            try expect(rest.remaining == 200 && idle.active == nil && idle.records.isEmpty,
                       "Fresh process restored the original break deadline")
            rest.skip()
            print("PASS fresh Mac process retains 200 of 900 rest seconds after a 700-second gap")
        }
        let store = Studio(directory: root.appendingPathComponent("profile", isDirectory: true))
        store.networkUp = false
        if seed {
            try expect(store.quickStart(seconds: 180), "Quick start")
            guard let active = store.active else { throw Failure("Expected active session") }
            try expect(store.pause(active.id), "Freeze timer for exact image comparison")
        }
        guard let active = store.active else { throw Failure("Expected same paused session") }
        let before = try Data(contentsOf: store.file)
        let target = NSRect(x: 90, y: 108, width: 377, height: 217)
        let first = mount(store: store, prefs: prefs)
        settle(first)
        try expect(!first.isVisible, "Hidden real AppKit pet panel stays off screen")
        try expect(!first.canBecomeKey && !first.canBecomeMain && !first.isOpaque,
                   "Pet panel never takes keyboard focus and stays transparent")
        try expect(first.styleMask.contains(.nonactivatingPanel), "Non-activating panel style")
        if seed {
            try expect(DesktopCompanion.shared.displayScope == .current, "Single desktop by default")
            try checkScope(first)
            DesktopCompanion.shared.setDisplayScope(.follow)
            try expect(first.level == .floating, "Floating above ordinary windows")
            first.setFrame(target, display: false)
            // A user drag ends with persistFrame through PetHost.onMoved; the scripted
            // setFrame does the same write explicitly.
            DesktopCompanion.persistFrame(first.frame)
            settle(first)
            let portrait = try capture(first)
            try portrait.write(to: root.appendingPathComponent("partner.png"))
            first.close()
            first.contentView = nil
            let second = mount(store: store, prefs: prefs)
            settle(second)
            try expect(second.frame.equalTo(target) && !second.isVisible,
                       "Same-process pet panel reopened with exact geometry")
            second.close()
            print("PASS hidden Mac pet panel: non-activating, floating, transparent, 377x217 at 90,108, close and reopen")
        } else {
            try expect(first.frame.equalTo(target), "Fresh process restores pet geometry")
            try expect(DesktopCompanion.shared.displayScope == .follow, "Fresh process restores display scope")
            DesktopCompanion.shared.setDisplayScope(.current)
            LibraryProfile.defaults.removeObject(forKey: PetDisplayScope.key)
            print("PASS display scope: restart restores follow preference")
            first.close()
            prefs.removePersistentDomain(forName: suite)
            LibraryProfile.defaults.removeObject(forKey: DesktopCompanion.frameName)
            print("PASS fresh Mac process retains pet geometry")
        }
        let after = try Data(contentsOf: store.file)
        try expect(before == after && store.active?.id == active.id, "Display-only operations left persisted business state intact")
    }

    @MainActor private static func checkScope(_ panel: CompanionWindow) throws {
        let saved = DesktopCompanion.persistedFrame()
        let old = panel.frame
        for scope in PetDisplayScope.allCases {
            panel.collectionBehavior = scope.behavior
            try expect(panel.collectionBehavior.contains(.canJoinAllSpaces) == (scope != .current),
                       "Panel uses the expected Space policy")
        }
        let main = PetScreen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                             visible: CGRect(x: 0, y: 0, width: 1440, height: 870))
        let external = PetScreen(frame: CGRect(x: 1440, y: -37, width: 1920, height: 1080),
                                 visible: CGRect(x: 1440, y: -37, width: 1920, height: 1050))
        let above = PetScreen(frame: CGRect(x: -1024, y: 900, width: 1024, height: 768),
                              visible: CGRect(x: -1024, y: 930, width: 1024, height: 710))
        var screens = [main, external, above]
        let start = CGRect(x: 1191, y: 102, width: 186, height: 107)
        panel.setFrame(start, display: false)
        var point = CGPoint(x: 120, y: 85)
        var reads = 0
        let prefs = LibraryProfile.defaults
        defer { prefs.removeObject(forKey: PetDisplayFollower.anchorKey) }
        let follower = PetDisplayFollower(screens: { screens }, pointer: { reads += 1; return point })
        follower.update(panel: panel, scope: .all, hidden: false) {}
        try expect(!follower.running && reads == 0, "No sampling on all desktops")
        follower.update(panel: panel, scope: .follow, hidden: false) {}
        func tick(_ time: Double, held: Bool = false) -> Bool {
            follower.place(panel, dragging: held, now: time)
        }
        try expect(follower.running && !tick(0) && panel.frame == start, "Keep existing desktop position")
        point = CGPoint(x: 1439, y: 895)
        try expect(!tick(1) && !tick(2) && panel.frame == start, "Toolbar and menu bar on the same screen")
        point = CGPoint(x: 1600, y: 1000)
        try expect(!tick(3) && !tick(3.2), "No jump while crossing")
        point = CGPoint(x: 500, y: 85)
        try expect(!tick(3.3) && panel.frame == start, "Cancel transient crossing")
        point = CGPoint(x: 1700, y: 1035)
        try expect(!tick(4) && !tick(5, held: true) && !tick(6), "Dragging cancels the dwell")
        try expect(tick(6.5) && external.visible.contains(panel.frame) &&
                   panel.frame.origin == CGPoint(x: 3087, y: 89), "Follow pointer without an app window")
        let moved = panel.frame
        point = CGPoint(x: -50, y: 100)
        try expect(!tick(7) && !tick(8) && panel.frame == moved, "Ignore a gap in the desktop layout")
        point = CGPoint(x: 2300, y: 600)
        panel.setFrameOrigin(CGPoint(x: 2307, y: 435))
        follower.didDrag(panel)
        try expect(!tick(9) && panel.frame.origin == CGPoint(x: 2307, y: 435), "Manual position stays put")
        point = CGPoint(x: 100, y: 20)
        try expect(!tick(10) && tick(10.5) && panel.frame.origin == CGPoint(x: 627, y: 382),
                   "Drag changes relative position on other displays")
        point = CGPoint(x: -100, y: 1000)
        try expect(!tick(11) && tick(11.5) && above.visible.contains(panel.frame), "Display above and left")
        screens = [main]
        point = CGPoint(x: 720, y: 400)
        follower.update(panel: panel, scope: .follow, hidden: false) {}
        try expect(main.visible.contains(panel.frame), "Reclaim after display removal")
        follower.update(panel: panel, scope: .follow, hidden: true) {}
        let sampleCount = reads
        try expect(!follower.running && !tick(12) && reads == sampleCount, "Stop tracking when hidden")
        panel.setFrame(start, display: false)
        let restarted = PetDisplayFollower(screens: { screens }, pointer: { point })
        restarted.update(panel: panel, scope: .follow, hidden: false) {}
        try expect(panel.frame.origin == CGPoint(x: 627, y: 382), "Restore dragged position on relaunch")
        panel.setFrameOrigin(CGPoint(x: -80, y: 850))
        point = CGPoint(x: 1, y: 868)
        restarted.didDrag(panel)
        try expect(panel.frame.origin == CGPoint(x: 0, y: 763), "Keep the entire pet in the visible area")
        panel.setContentSize(CGSize(width: 375, height: 216))
        restarted.update(panel: panel, scope: .follow, hidden: false) {}
        try expect(panel.frame.origin == CGPoint(x: 0, y: 654), "Reapply edge anchor after scaling")
        restarted.update(panel: panel, scope: .current, hidden: false) {}
        try expect(!restarted.running && !panel.isVisible && DesktopCompanion.persistedFrame() == saved,
                   "Switching back leaves fixed geometry intact")
        panel.collectionBehavior = PetDisplayScope.current.behavior
        panel.setFrame(old, display: false)
        print("PASS display scope: same screen, dwell, no window, drag, restart, unplug, scale, hidden, fixed geometry")
    }

    @MainActor private static func mount(store: Studio, prefs: UserDefaults) -> CompanionWindow {
        let window = CompanionWindow(
            contentRect: NSRect(origin: .zero, size: DesktopCompanion.baseSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.contentView = PetHost(rootView: DesktopPetView().environmentObject(store).defaultAppStorage(prefs))
        // Same read/write path as production ensureWindow: restoreFrame applies the
        // validated persisted rect or claims the first-launch corner.
        DesktopCompanion.restoreFrame(window)
        return window
    }

    @MainActor private static func settle(_ window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    @MainActor private static func capture(_ window: NSWindow) throws -> Data {
        guard let view = window.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw Failure("No offscreen view")
        }
        view.cacheDisplay(in: view.bounds, to: image)
        guard let png = image.representation(using: .png, properties: [:]) else { throw Failure("PNG encoding failed") }
        return png
    }

    private struct Failure: LocalizedError {
        var errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
    private static func expect(_ ok: Bool, _ message: String) throws {
        guard ok else { throw Failure(message) }
    }
}
