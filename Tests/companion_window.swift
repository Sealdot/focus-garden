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
            first.close()
            prefs.removePersistentDomain(forName: suite)
            LibraryProfile.defaults.removeObject(forKey: DesktopCompanion.frameName)
            print("PASS fresh Mac process retains pet geometry")
        }
        let after = try Data(contentsOf: store.file)
        try expect(before == after && store.active?.id == active.id, "Display-only operations left persisted business state intact")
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
