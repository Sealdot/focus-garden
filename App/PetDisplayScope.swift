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
        case .follow: return tr("跟随当前屏幕", "Follow current screen")
        }
    }

    var symbol: String {
        switch self {
        case .current: return "pin"
        case .all: return "square.stack"
        case .follow: return "display"
        }
    }

    var detail: String {
        switch self {
        case .current: return tr("留在这个桌面，切换桌面时不跟随。", "Keep the cat here when you switch desktops.")
        case .all: return tr("切换桌面时，猫咪留在屏幕上的同一位置。", "Keep the same screen position on every desktop.")
        case .follow: return tr("鼠标在另一屏停留片刻，猫咪就会跟过去。同屏切换应用时位置不变。", "Pause the pointer on another screen to bring the cat over. Switching apps keeps it in place.")
        }
    }

    var behavior: NSWindow.CollectionBehavior {
        switch self {
        case .current: return []
        case .all, .follow: return [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
        }
    }
}

/// Match the pointer against the whole display (including menu bar and Dock).
/// Use only the available desktop area to position the entire companion.
struct PetScreen {
    let frame: CGRect
    let visible: CGRect

    static func containing(_ pointer: CGPoint, in screens: [Self]) -> Self? {
        screens.first { $0.frame.contains(pointer) && !$0.visible.isEmpty }
    }

    func anchor(for pet: CGRect) -> CGPoint {
        func fraction(_ distance: CGFloat, _ travel: CGFloat) -> CGFloat {
            travel > 0 ? min(1, max(0, distance / travel)) : 0
        }
        return CGPoint(x: fraction(pet.minX - visible.minX, visible.width - pet.width),
                       y: fraction(pet.minY - visible.minY, visible.height - pet.height))
    }

    func origin(for size: CGSize, anchor: CGPoint) -> CGPoint {
        CGPoint(x: visible.minX + (max(0, visible.width - size.width) * anchor.x).rounded(),
                y: visible.minY + (max(0, visible.height - size.height) * anchor.y).rounded())
    }
}

/// Only the screen under the pointer matters. A short dwell filters out
/// accidental crossings. The fixed desktop frame is never a follow target.
@MainActor final class PetDisplayFollower {
    static let anchorKey = "shijing.pet.followAnchor"
    private let defaults: UserDefaults
    private let screens: () -> [PetScreen]
    private let pointer: () -> CGPoint
    private var timer: Timer?
    private var pending: (frame: CGRect, since: TimeInterval)?
    private var anchor: CGPoint?
    var running: Bool { timer != nil }

    init(defaults: UserDefaults = LibraryProfile.defaults,
         screens: @escaping () -> [PetScreen] = {
             NSScreen.screens.map { PetScreen(frame: $0.frame, visible: $0.visibleFrame) }
         }, pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }) {
        self.defaults = defaults
        self.screens = screens
        self.pointer = pointer
    }

    private var savedAnchor: CGPoint? {
        guard let pair = defaults.array(forKey: Self.anchorKey) as? [Double], pair.count == 2,
              pair.allSatisfy({ (0...1).contains($0) }) else { return nil }
        return CGPoint(x: pair[0], y: pair[1])
    }

    func update(panel: CompanionWindow?, scope: PetDisplayScope, hidden: Bool,
                didMove: @escaping () -> Void) {
        timer?.invalidate()
        timer = nil
        pending = nil
        guard let panel, scope == .follow, !hidden else { anchor = nil; return }
        let displays = screens()
        let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        if let host = PetScreen.containing(center, in: displays) ?? displays.first {
            anchor = anchor ?? savedAnchor ?? host.anchor(for: panel.frame)
            if move(panel, to: host) { didMove() }
        }
        // A screen configuration change re-arms tracking after a hot-plug.
        guard displays.count > 1 else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self, weak panel] timer in
            MainActor.assumeIsolated {
                guard let self, let panel else { timer.invalidate(); return }
                if self.place(panel, dragging: NSEvent.pressedMouseButtons != 0) { didMove() }
            }
        }
        self.timer = timer
        timer.tolerance = 0.04
        RunLoop.main.add(timer, forMode: .default)
    }

    @discardableResult func place(_ panel: CompanionWindow, dragging: Bool,
                                  now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard running, !dragging, let target = PetScreen.containing(pointer(), in: screens()),
              !target.frame.contains(CGPoint(x: panel.frame.midX, y: panel.frame.midY)) else {
            pending = nil
            return false
        }
        guard let pending, pending.frame == target.frame else {
            pending = (target.frame, now)
            return false
        }
        guard now - pending.since >= 0.4 else { return false }
        self.pending = nil
        return move(panel, to: target)
    }

    func didDrag(_ panel: CompanionWindow) {
        pending = nil
        guard anchor != nil, let target = PetScreen.containing(pointer(), in: screens()) else { return }
        let point = target.anchor(for: panel.frame)
        anchor = point
        defaults.set([Double(point.x), Double(point.y)], forKey: Self.anchorKey)
        _ = move(panel, to: target)
    }

    private func move(_ panel: CompanionWindow, to target: PetScreen) -> Bool {
        guard let anchor else { return false }
        let origin = target.origin(for: panel.frame.size, anchor: anchor)
        guard panel.frame.origin != origin else { return false }
        // Retire the old transparent surface before changing displays. Reuse
        // one nonactivating panel and never reveal an offscreen/hidden panel.
        let visible = panel.isVisible
        if visible { panel.orderOut(nil) }
        panel.setFrameOrigin(origin)
        panel.redrawPet()
        if visible { panel.orderFrontRegardless() }
        return true
    }
}
#endif
