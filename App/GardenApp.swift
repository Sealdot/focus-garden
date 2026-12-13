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
            DesktopCompanion.shared.attach(studio)
            statusMenu = StatusMenu(studio: studio)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Keep a single source of truth for visibility, even when Studio or an
/// outside click closes the popover before the next press on the status item.
@MainActor final class StatusMenu: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let studio: Studio
    private var captions: AnyCancellable?
    private let paw = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: nil)

    init(studio: Studio) {
        self.studio = studio
        super.init()
        popover.behavior = .transient
        popover.animates = false
        MenuPresentation.shared.popover = popover
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(toggle(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        paw?.isTemplate = true

        // Published delivers before the setter returns. Always render the incoming
        // values, including the language change on a paused or idle timer.
        captions = Publishers.CombineLatest3(studio.$menuClockCaption,
                                            CoffeeBreak.shared.$remaining,
                                            AppLanguage.shared.$choice)
            .sink { [weak self] caption, remaining, choice in
                guard let self, let button = self.item.button else { return }
                let english = choice.usesEnglish
                let name = english ? "Focus Garden" : "时景"
                let rest = remaining > 0 ? (english ? "Break " : "休 ") + clockText(remaining) : ""
                let title = caption.isEmpty ? rest : caption
                button.title = title
                button.image = title.isEmpty ? self.paw : nil
                button.imagePosition = title.isEmpty ? .imageOnly : .noImage
                button.setAccessibilityLabel(title.isEmpty ? name : name + " · " + title)
            }
    }

    @objc private func toggle(_ button: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            popover.close()
            NSMenu.popUpContextMenu(DesktopCompanion.shared.buildMenu(), with: event, for: button)
            return
        }
        if popover.isShown {
            popover.close()
            return
        }
        guard button.window != nil else { return }
        CoffeeBreak.shared.refresh()
        if popover.contentViewController == nil { prepareContent() }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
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
        fit(host.sizeThatFits(in: NSSize(width: 348, height: 800)))
    }

    private func fit(_ size: NSSize) {
        guard size.width > 0, size.height > 0 else { return }
        let measured = NSSize(width: ceil(size.width), height: ceil(size.height))
        if popover.contentSize != measured { popover.contentSize = measured }
    }
}
#endif
