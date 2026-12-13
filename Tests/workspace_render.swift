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
    }
}
