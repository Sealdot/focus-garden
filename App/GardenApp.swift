import SwiftUI
#if os(macOS)
import AppKit
import Combine
#endif

@main
struct Entry {
    @MainActor static func main() {
        // A malformed --library flag fails before any store opens; it never falls back
        // to the original library.
        if let why = LibraryProfile.failure {
            fputs(why + "\n", stderr)
            exit(2)
        }
        #if ACCEPTANCE && os(macOS)
        if let i = CommandLine.arguments.firstIndex(of: "--verify-features"), i + 1 < CommandLine.arguments.count {
            do {
                try FeatureAcceptance.run(directory: URL(fileURLWithPath: CommandLine.arguments[i+1], isDirectory: true))
            } catch {
                fputs("Feature acceptance failed: " + error.localizedDescription + "\n", stderr)
                exit(1)
            }
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--verify-status"), index + 1 < CommandLine.arguments.count {
            StatusAcceptance.run(CommandLine.arguments[index + 1])
            return
        }
        if CommandLine.arguments.contains("--verify-companion") {
            do { try Companion30Acceptance.run() } catch {
                fputs("Companion acceptance failed: " + error.localizedDescription + "\n", stderr)
                exit(1)
            }
            return
        }
        if CommandLine.arguments.contains("--verify-brew") {
            do {
                try BreakAcceptance.run()
                try BrewAcceptance.run()
            } catch {
                fputs("Brew acceptance failed: " + error.localizedDescription + "\n", stderr)
                exit(1)
            }
            return
        }
        if CommandLine.arguments.contains("--verify") {
            AcceptanceBridge.runMac()
            return
        }
        #endif
        #if ACCEPTANCE && os(iOS)
        if CommandLine.arguments.contains("--standalone") {
            AcceptanceBridge.runStandalone()
            return
        }
        #endif
        #if os(macOS) && !ACCEPTANCE
        if MacStartup.duplicate { return }
        #endif
        GardenApp.main()
    }
}

struct GardenApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(CompanionAppDelegate.self) private var appDelegate
    #endif
    @StateObject private var studio: Studio
    @MainActor init() {
        #if ACCEPTANCE
        let store = AcceptanceBridge.makeStudio()
        AcceptanceBridge.attach(to: store)
        #else
        let store = Studio()
        #endif
        _studio = StateObject(wrappedValue: store)
        #if os(macOS)
        appDelegate.studio = store
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        // AppKit owns the menu and desktop panel. Launch without a document window.
        Settings { EmptyView() }
        #else
        WindowGroup { WorkspaceView().environmentObject(studio) }
        #endif
    }
}

#if os(macOS)
final class CompanionAppDelegate: NSObject, NSApplicationDelegate {
    var studio: Studio?
    private var statusMenu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Agent-style: the pet and the menu bar are the primary surface; the app never
        // steals the Dock or the user's keyboard focus.
        NSApp.setActivationPolicy(.accessory)
        if let studio {
            studio.activate()
            CoffeeBreak.shared.attach(studio)
            #if !ACCEPTANCE
            MacStartup.shared.start()
            VolumeCare.shared.start()
            #endif
            DesktopCompanion.shared.attach(studio)
            FocusGuide.shared.attach(studio)
            TaskDesk.shared.attach(studio)
            statusMenu = StatusMenu(studio: studio)
            ComputerCare.shared.start(studio)
            LiveInbox.shared.start()
            WaitingGuide.shared.start(studio)
            #if !ACCEPTANCE
            FeatureTips.shared.start()
            #endif
        }
    }
    func applicationWillTerminate(_ notification: Notification) { VolumeCare.shared.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Keep a single source of truth for visibility, even when Studio or an
/// outside click closes the popover before the next press on the status item.
@MainActor final class StatusMenu: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let studio: Studio
    private var captions: AnyCancellable?
    private var anchorChanges: AnyCancellable?

    init(studio: Studio) {
        self.studio = studio
        super.init()
        popover.behavior = .transient
        popover.animates = false
        MenuPresentation.shared.popover = popover
        guard let button = item.button else { return }
        MenuPresentation.shared.paw = button
        MenuPresentation.shared.showTask = { [weak self] in
            guard let self, let button = self.item.button else { return }
            TaskDesk.shared.openMenu()
            if !self.popover.isShown { self.show(button) }
        }
        MenuPresentation.shared.showPage = { [weak self] page in
            guard let self, let button = self.item.button else { return }
            if !self.popover.isShown { self.show(button) }
            DispatchQueue.main.async { NotificationCenter.default.post(name: .pawPage, object: page) }
        }
        TaskDesk.shared.onReport = { TaskDesk.shared.report() }
        button.target = self
        button.action = #selector(toggle(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        anchorChanges = observePawAnchor(button) { [weak popover] rect in
            guard let popover, popover.isShown else { return }
            popover.positioningRect = rect
        }
        captions = bindPawStatus(button, studio: studio)
        MenuPresentation.shared.showGuide = { [weak self] in
            guard let self, let button = self.item.button, !self.popover.isShown else { return }
            self.show(button)
        }
        MenuPresentation.shared.customTime = { [weak self] in
            guard let self, let button = self.item.button else { return }
            if !self.popover.isShown { self.show(button) }
            DispatchQueue.main.async { NotificationCenter.default.post(name: .customFocus, object: nil) }
        }
    }

    @objc private func toggle(_ button: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            popover.close()
            NSMenu.popUpContextMenu(DesktopCompanion.shared.pawMenu(for: studio), with: event, for: button)
            return
        }
        if popover.isShown {
            popover.close()
            return
        }
        TaskDesk.shared.openHome()
        show(button)
    }

    private func show(_ button: NSStatusBarButton) {
        guard button.window != nil else { return }
        TaskDesk.shared.dismissBubble()
        CoffeeBreak.shared.refresh()
        if popover.contentViewController == nil { prepareContent() }
        popover.show(relativeTo: .zero, of: button, preferredEdge: .minY)
        // Only text input should ask for keyboard focus, never a status update.
    }

    private func prepareContent() {
        let content = MenuContent().environmentObject(studio)
            .fixedSize(horizontal: true, vertical: true)
            .background { [weak self] in
                GeometryReader { [weak self] proxy in
                    Color.clear.onChange(of: proxy.size, initial: true) { [weak self] _, size in
                        // Defer AppKit layout until SwiftUI finishes this pass.
                        DispatchQueue.main.async { [weak self] in self?.fit(size) }
                    }
                }
            }
        let host = NSHostingController(rootView: content)
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        fit(host.sizeThatFits(in: NSSize(width: PawLayout.width, height: 800)))
    }

    private func fit(_ size: NSSize) {
        guard size.width > 0, size.height > 0 else { return }
        let measured = NSSize(width: ceil(size.width), height: ceil(size.height))
        if popover.contentSize != measured { popover.contentSize = measured }
    }
}
#endif
