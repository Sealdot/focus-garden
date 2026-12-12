import SwiftUI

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
        // The whole first-run surface is the transparent pet plus this menu-bar extra;
        // no window opens by itself.
        MenuBarExtra {
            MenuContent().environmentObject(studio)
        } label: {
            MenuClock().environmentObject(studio)
        }.menuBarExtraStyle(.window)
        #else
        WindowGroup { WorkspaceView().environmentObject(studio) }
        #endif
    }
}

#if os(macOS)
final class CompanionAppDelegate: NSObject, NSApplicationDelegate {
    var studio: Studio?
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Agent-style: the pet and the menu bar are the primary surface; the app never
        // steals the Dock or the user's keyboard focus.
        NSApp.setActivationPolicy(.accessory)
        if let studio {
            studio.activate()
            CoffeeBreak.shared.attach(studio)
            DesktopCompanion.shared.attach(studio)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct MenuClock: View {
    @EnvironmentObject var studio: Studio
    @ObservedObject private var rest = CoffeeBreak.shared

    var body: some View {
        Group {
            if !studio.menuClockCaption.isEmpty {
                Text(studio.menuClockCaption).monospacedDigit()
            } else if rest.isRunning {
                Text("休 " + clockText(rest.remaining)).monospacedDigit()
            } else {
                Image(systemName: "pawprint.fill").accessibilityLabel("时景")
            }
        }.onAppear { studio.activate() }
    }
}
#endif
