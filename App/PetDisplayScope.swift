#if os(macOS)
import AppKit

enum PetDisplayScope: String, CaseIterable, Identifiable {
    case current, all, follow
    var id: Self { self }

    static let key = "shijing.pet.displayScope"
    static func load(from defaults: UserDefaults = LibraryProfile.defaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .current
    }

    var title: String {
        switch self {
        case .current: return tr("固定当前桌面", "This desktop")
        case .all: return tr("所有桌面显示", "All desktops")
        case .follow: return tr("跟随当前活跃窗口", "Follow active window")
        }
    }

    var symbol: String {
        switch self {
        case .current: return "pin"
        case .all: return "square.stack"
        case .follow: return "macwindow"
        }
    }

    var detail: String {
        switch self {
        case .current: return tr("留在这个桌面，切换桌面时不跟随。", "Keep the cat here when you switch desktops.")
        case .all: return tr("切换桌面时，猫咪留在屏幕上的同一位置。", "Keep the same screen position on every desktop.")
        case .follow: return tr("跟随前台窗口右下角，不截屏、不读取标题。", "Stay near the lower right of the active window.")
        }
    }

    var behavior: NSWindow.CollectionBehavior {
        switch self {
        case .current: return []
        case .all, .follow: return [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
        }
    }
}

/// Quartz coordinates grow down from the primary display's top left. AppKit
/// coordinates grow up from its bottom left, even on displays above or to its left.
enum PetPlacement {
    static func frontFrame(in windows: [[String: Any]], pid: pid_t, primaryTop: CGFloat) -> CGRect? {
        for row in windows {
            guard row[kCGWindowOwnerPID as String] as? pid_t == pid,
                  row[kCGWindowLayer as String] as? Int == 0,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = row[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.minX.isFinite, rect.maxX.isFinite, rect.minY.isFinite, rect.maxY.isFinite,
                  rect.width >= 100, rect.height >= 64 else { continue }
            return CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }

    static func origin(for size: CGSize, window: CGRect, screens: [CGRect]) -> CGPoint? {
        // Pick the largest visible portion of the window, never the union of
        // displays: that union may include a gap with no physical pixels.
        let regions = screens.map { (screen: $0, overlap: $0.intersection(window)) }
        guard let host = regions.filter({ !$0.overlap.isEmpty }).max(by: {
            $0.overlap.width * $0.overlap.height < $1.overlap.width * $1.overlap.height
        }) else { return nil }
        let view = host.screen, area = host.overlap
        let x = area.maxX - size.width - min(16, max(0, (area.width - size.width) / 2))
        let y = area.minY + min(12, max(0, (area.height - size.height) / 2))
        return CGPoint(x: max(view.minX, min(x.rounded(), view.maxX - size.width)),
                       y: max(view.minY, min(y.rounded(), view.maxY - size.height)))
    }

    @MainActor static func activeOrigin(for size: CGSize) -> CGPoint? {
        let screens = NSScreen.screens
        guard let primary = screens.first, let app = NSWorkspace.shared.frontmostApplication,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]],
              let frame = frontFrame(in: windows, pid: app.processIdentifier,
                                     primaryTop: primary.frame.maxY) else { return nil }
        return origin(for: size, window: frame, screens: screens.map(\.visibleFrame))
    }
}

/// Only follow mode samples the front window. Polling covers moves, resizes
/// and switching between two windows of the same app without Accessibility.
@MainActor final class PetWindowFollower {
    private var timer: Timer?
    private var lastTarget: CGPoint?
    private let target: (CGSize) -> CGPoint?

    init(target: @escaping (CGSize) -> CGPoint?) { self.target = target }
    var running: Bool { timer != nil }

    func update(panel: CompanionWindow?, scope: PetDisplayScope, hidden: Bool,
                didMove: @escaping () -> Void) {
        timer?.invalidate()
        timer = nil
        lastTarget = nil
        guard let panel, scope == .follow, !hidden else { return }
        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self, weak panel] timer in
            MainActor.assumeIsolated {
                guard let self, let panel else { timer.invalidate(); return }
                if self.place(panel, dragging: NSEvent.pressedMouseButtons != 0) { didMove() }
            }
        }
        self.timer = timer
        timer.tolerance = 0.12
        RunLoop.main.add(timer, forMode: .default)
        if place(panel, dragging: NSEvent.pressedMouseButtons != 0) { didMove() }
    }

    // A manual drag is respected until the target changes. No automatic
    // movement is written to the user's saved desktop position.
    @discardableResult func place(_ panel: CompanionWindow, dragging: Bool) -> Bool {
        guard running, !dragging else { return false }
        guard let point = target(panel.frame.size) else { lastTarget = nil; return false }
        guard lastTarget != point else { return false }
        lastTarget = point
        guard panel.frame.origin != point else { return false }
        panel.setFrameOrigin(point)
        return true
    }
}
#endif
