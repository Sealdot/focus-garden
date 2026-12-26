#if os(macOS)
import AppKit
import ServiceManagement
import SwiftUI

@MainActor final class MacStartup: ObservableObject {
    static let shared = MacStartup()
    @Published private(set) var status: SMAppService.Status = .notRegistered
    @Published private(set) var error = false
    @Published private(set) var otherPet = false
    private var observers = [NSObjectProtocol]()

    // Respect a user's existing instance and its timer, including during
    // upgrades. A second copy of this build has no reason to open a store.
    static var duplicate: Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let me = NSRunningApplication.current
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains {
            guard !$0.isTerminated && $0.processIdentifier != me.processIdentifier else { return false }
            if let a = $0.launchDate, let b = me.launchDate, a != b { return a < b }
            return $0.processIdentifier < me.processIdentifier
        }
    }

    static func hasOtherPet(own: String, running: Set<String>) -> Bool {
        let family: Set<String> = [
            "studio.shijing.focusgarden", "studio.shijing.focusgarden.waitpreview",
            "studio.shijing.focusgarden.volumepreview"
        ]
        return family.contains(own) && !family.subtracting([own]).isDisjoint(with: running)
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshPet() }
            })
        }
        refreshPet()
        refresh()
        // Only an explicit installation request applies once. Merely launching
        // or upgrading never overrides an opt-out in System Settings.
        let defaults = LibraryProfile.defaults
        if defaults.bool(forKey: "garden.login.enableOnce") {
            defaults.removeObject(forKey: "garden.login.enableOnce")
            if status == .notRegistered || status == .notFound { setEnabled(true) }
        }
    }

    private func refreshPet() {
        let ids = Set(NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.compactMap(\.bundleIdentifier))
        let other = Self.hasOtherPet(own: Bundle.main.bundleIdentifier ?? "", running: ids)
        guard other != otherPet else { return }
        otherPet = other
        DesktopCompanion.shared.shareDesktop(other)
    }

    func refresh() {
        status = SMAppService.mainApp.status
        LibraryProfile.defaults.set(status == .enabled ? "enabled" : status == .requiresApproval ? "approval" :
            status == .notRegistered ? "off" : "notFound", forKey: "garden.login.observed")
    }

    func setEnabled(_ value: Bool) {
        error = false
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { self.error = true }
        refresh()
    }
}

struct StartupControl: View {
    @ObservedObject private var service = MacStartup.shared
    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            Toggle(isOn: Binding(get: { service.status == .enabled || service.status == .requiresApproval },
                                 set: { service.setEnabled($0) })) {
                Label(tr("登录 Mac 时启动", "Launch at login"), systemImage: "power")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.toggleStyle(.switch).accessibilityIdentifier("garden.login")
            if service.status == .requiresApproval {
                Button(tr("待系统允许 · 打开登录项设置", "Approval needed · Open Login Items")) {
                    SMAppService.openSystemSettingsLoginItems()
                }.buttonStyle(.link)
            } else if service.error {
                Text(tr("更新失败，请在系统设置的登录项中检查。", "Update failed. Check Login Items in System Settings.")).font(.gardenMeta)
            }
        }.onAppear { service.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in service.refresh() }
    }
}
#endif
