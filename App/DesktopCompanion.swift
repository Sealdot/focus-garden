#if os(macOS)
import SwiftUI
import AppKit
import Combine

/// Design grid shared by the pet artwork and its pointer-hit regions (y grows downward).
enum PetMetrics {
    static let envelopeSize: CGFloat = 28
    static func hitsEnvelope(_ point: CGPoint, in size: CGSize) -> Bool {
        CGRect(x: size.width - envelopeSize, y: 0, width: envelopeSize, height: envelopeSize).contains(point)
    }
    static let grid = CGSize(width: 125, height: 72)
    static func fit(in size: CGSize) -> CGRect {
        let scale = min(size.width / grid.width, size.height / grid.height)
        let fitted = CGSize(width: grid.width * scale, height: grid.height * scale)
        return CGRect(x: (size.width - fitted.width) / 2,
                      y: (size.height - fitted.height) / 2,
                      width: fitted.width, height: fitted.height)
    }
    /// Hit test against the artwork's own alpha silhouette — the transparent gaps around
    /// ears, tail and leaves pass through to the desktop. `point` is top-down view space.
    static func hitTopDown(_ point: CGPoint, in size: CGSize, mask: [UInt8]) -> Bool {
        let box = fit(in: size)
        guard box.contains(point), mask.count == Int(grid.width * grid.height) else { return false }
        let gx = Int((point.x - box.minX) / box.width * grid.width)
        let gy = Int((point.y - box.minY) / box.height * grid.height)
        guard (0..<Int(grid.width)).contains(gx), (0..<Int(grid.height)).contains(gy) else { return false }
        return mask[gy * Int(grid.width) + gx] > 0
    }
    /// Hit-testing first checks the exact alpha mask. Map only the glazed mug and
    /// saucer to a time peek. The animated steam is decorative.
    static func isCup(_ point: CGPoint, in size: CGSize) -> Bool {
        let box = fit(in: size)
        guard box.contains(point) else { return false }
        let x = Int((point.x - box.minX) / box.width * grid.width) + 10
        let y = Int((point.y - box.minY) / box.height * grid.height) + 55
        switch y {
        case 95...99: return (38...61).contains(x)
        case 100...114: return (39...60).contains(x) || ((61...67).contains(x) && (101...112).contains(y))
        case 115...123: return (34...66).contains(x)
        default: return false
        }
    }

    private static var maskCache: (art: BrewFrame, mask: [UInt8])?
    static func silhouette(stage: Int) -> [UInt8] { silhouette(art: BrewFrame(growth: stage)) }

    /// Cache only the frame on screen. A union of different poses would block
    /// transparent pixels left behind by a tail, flower or a moving curl of steam.
    static func silhouette(art: BrewFrame) -> [UInt8] {
        if let cached = maskCache, cached.art == art { return cached.mask }
        var rgba = [UInt8](repeating: 0, count: Int(grid.width * grid.height) * 4)
        rgba.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress, let cg = CGContext(
                data: base, width: Int(grid.width), height: Int(grid.height),
                bitsPerComponent: 8, bytesPerRow: Int(grid.width) * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            // The artwork is authored top-down; the bitmap context is bottom-up.
            cg.translateBy(x: 0, y: grid.height)
            cg.scaleBy(x: 1, y: -1)
            StudioPicture.PetPicture.draw(cg, size: grid, art: art)
        }
        let mask = stride(from: 3, to: rgba.count, by: 4).map { rgba[$0] }
        maskCache = (art, mask)
        return mask
    }
}

/// The desktop pet never takes key status or the active app away from the user's work.
final class CompanionWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func redrawPet() {
        contentView?.needsDisplay = true
        displayIfNeeded()
    }
}

/// Drawing, window click-through and mouse gestures must agree about the badge.
enum PetEnvelope: Equatable {
    case queue(UUID)
    case tasks

    @MainActor static func target(queue: CareCoordination, desk: TaskDesk, inbox: LiveInbox) -> Self? {
        if let id = queue.decisionID { return .queue(id) }
        return desk.pending || inbox.badge > 0 ? .tasks : nil
    }

    @MainActor static var current: Self? {
        target(queue: .shared, desk: .shared, inbox: .shared)
    }

    @MainActor func open() {
        switch self {
        case .queue:
            TaskDesk.shared.dismissBubble()
            MenuPresentation.shared.showPage?(.queue)
        case .tasks:
            WaitingGuide.shared.visible = false
            MenuPresentation.shared.showTask?()
        }
    }
}

/// Hosting view that owns pointer handling so a nonactivating panel can still be dragged,
/// petted and pinch-scaled while transparent corners ignore the click.
final class PetHost<Content: View>: NSHostingView<Content> {
    @MainActor @preconcurrency required init(rootView: Content) {
        super.init(rootView: rootView)
        // The pet panel must accept any persisted/scaled frame; the default sizing
        // options would clamp the window to the artwork's intrinsic size.
        sizingOptions = []
    }
    required init?(coder: NSCoder) { fatalError("PetHost is created in code") }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }
    var envelope: () -> PetEnvelope? = { PetEnvelope.current }
    private func envelopeAt(_ point: CGPoint) -> PetEnvelope? {
        PetMetrics.hitsEnvelope(point, in: bounds.size) ? envelope() : nil
    }
    var onTap: (Bool) -> Void = { _ in }
    var onMoved: () -> Void = {}
    var onMenu: (NSEvent) -> Void = { _ in }
    var onMagnify: (Double) -> Void = { _ in }
    /// Live alpha mask of the actual frame, excluding the optional clock label.
    var mask: () -> [UInt8] = { PetMetrics.silhouette(stage: 6) }
    private var grab: (screen: NSPoint, origin: NSPoint, cup: Bool, envelope: PetEnvelope?)?
    private var dragging = false
    /// View coordinates -> top-down artwork space, honoring whatever isFlipped the system gave us.
    private func topDown(_ point: CGPoint) -> CGPoint {
        isFlipped ? point : CGPoint(x: point.x, y: bounds.height - point.y)
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        // Returning self keeps the native mouseDown/Dragged/Up path even if newer
        // SwiftUI creates internal subviews inside the hosting view.
        let local = topDown(convert(point, from: superview))
        return envelopeAt(local) != nil || PetMetrics.hitTopDown(local, in: bounds.size, mask: mask())
            ? self : nil
    }
    // Like the reminder bubble, handle the first click while another app is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func mouseDown(with event: NSEvent) {
        let point = topDown(convert(event.locationInWindow, from: nil))
        dragging = false
        grab = (NSEvent.mouseLocation, window?.frame.origin ?? .zero, PetMetrics.isCup(point, in: bounds.size), envelopeAt(point))
    }
    override func mouseDragged(with event: NSEvent) {
        guard let grab, let window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - grab.screen.x, dy = now.y - grab.screen.y
        guard dragging || hypot(dx, dy) >= 4 else { return }
        dragging = true
        window.setFrameOrigin(NSPoint(x: grab.origin.x + dx, y: grab.origin.y + dy))
    }
    override func mouseUp(with event: NSEvent) {
        guard let start = grab else { return }
        grab = nil
        let now = NSEvent.mouseLocation
        if dragging || hypot(now.x - start.screen.x, now.y - start.screen.y) >= 4 {
            onMoved()
        } else if let target = start.envelope {
            // Never redirect a click if the queue or alert cleared mid-gesture.
            let point = topDown(convert(event.locationInWindow, from: nil))
            if envelopeAt(point) == target { target.open() }
        } else {
            onTap(start.cup)
        }
    }
    override func rightMouseDown(with event: NSEvent) { onMenu(event) }
    override func magnify(with event: NSEvent) { onMagnify(event.magnification) }
}

/// Pauses the idle animation while the panel is occluded (same policy as the studio artwork).
private struct CompanionVisibilityProbe: NSViewRepresentable {
    @Binding var visible: Bool
    final class Probe: NSView {
        var report: ((Bool) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                    name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            refresh()
        }
        @objc func refresh() {
            let value = window?.occlusionState.contains(.visible) == true
            DispatchQueue.main.async { [weak self] in self?.report?(value) }
        }
        deinit { NotificationCenter.default.removeObserver(self) }
    }
    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.report = { value in if visible != value { visible = value } }
        return probe
    }
    func updateNSView(_ view: Probe, context: Context) {}
}

struct DesktopPetView: View {
    @ObservedObject private var guide = FocusGuide.shared
    var isPreview = false
    @ObservedObject private var desk = TaskDesk.shared
    @ObservedObject private var inbox = LiveInbox.shared
    @ObservedObject var queue = CareCoordination.shared
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject private var style = BrewStyle.shared
    @ObservedObject private var weather = LocalWeather.shared
    @ObservedObject private var rest = CoffeeBreak.shared
    @ObservedObject private var coffee = DeskCoffee.shared
    @State private var expiredResponse: Date?
    @State private var volumeHint: String?
    @State private var stillDate = Date()
    @EnvironmentObject var studio: Studio
    @ObservedObject private var companion = DesktopCompanion.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true
    @ObservedObject private var computer = ComputerCare.shared
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    static func pose(studio: Studio, petAt: Date, inputIdle: TimeInterval, at date: Date) -> CatPose {
        if date.timeIntervalSince(petAt) < 4 { return .pet }
        if let session = studio.active {
            if session.remaining(at: studio.now) == 0 { return .due }
            if session.phase == .paused { return .paused }
            // The last stretch of a session turns the companion alert instead of loafing;
            // a running session stays quiet throughout.
            let left = session.remaining(at: studio.now)
            return left <= max(30, session.duration / 10) ? .focus : .working
        }
        if let response = studio.response, (0..<BrewProgress.responseDuration).contains(date.timeIntervalSince(response.date)) {
            return studio.data.snapshot.sessions.contains { $0.id == response.session && $0.phase == .completed } ? .growth : .finished
        }
        // Untimed desk work has its own accompany posture; real idle time makes the pet wait.
        return inputIdle < 120 ? .accompany : .waiting
    }

    var body: some View {
        let growth = studio.growth
        let animated = StudioArt.isAnimated(motion: studio.personalPreset.motion ?? true,
                                             reduceMotion: reduceMotion || computer.reduceActivity, visible: visible)
        let day = studio.paws.current
        let greeting = studio.firstFocus.flatMap { $0.id == studio.active?.id ? $0.date : nil }
        let flash = studio.active == nil ? studio.response?.date : greeting
        let decor = style.unlocked(growth.investedSeconds)
        let responseExpired = expiredResponse != nil && expiredResponse == flash
        let message: String? = {
            guard !isPreview, let flash, !responseExpired, rest.remaining == 0,
                  (0..<BrewProgress.responseDuration).contains(Date().timeIntervalSince(flash)) else { return nil }
            if greeting != nil {
                return studio.paws.yesterday.prints > 0
                    ? tr("昨天的爪印收好啦", "Yesterday’s prints saved!")
                    : tr("今天也一起加油呀", "Let's focus together!")
            }
            guard let response = studio.response else { return nil }
            return day.reaction(for: response.session)
        }()
        // A static preview still needs occasional updates as the bodies rise and set.
        let staticSky = style.showDayCycle && visible && !animated
        let audioNotice = isPreview || desk.muted || companion.meetingHidden ? nil : volumeHint
        TimelineView(.animation(minimumInterval: lowPower ? 3 : 0.8, paused: !animated)) { tick in
            let date = Date()
            let progress = BrewProgress.read(studio, breakLeft: rest.remaining, at: date)
            let pose = Self.pose(studio: studio, petAt: companion.petAt,
                                 inputIdle: DesktopCompanion.inputIdle, at: date)
            let listening = companion.environment == .listening
            let drink = coffee.picture.displayed(moving: animated && !lowPower,
                weather: style.showDayCycle && weather.enabled ? weather.reading?.condition(at: date) : nil,
                hovering: !isPreview && companion.cupHovered)
            let art = BrewFrame(coat: style.coat ?? studio.personalProject?.coat ?? .honey,
                                pose: pose, frame: StudioArt.frame(at: tick.date, animated: animated),
                                growth: growth.stage, cup: style.cup,
                                charm: style.equipped(invested: growth.investedSeconds), level: progress.level, coffee: drink,
                                dailyStage: day.stage, decor: decor, liveSky: style.showDayCycle,
                                listening: listening)
            let sky = DeskSky.scene(at: staticSky ? stillDate : date, enabled: style.showDayCycle,
                                    moving: animated && !lowPower, focusing: studio.active != nil,
                                    site: weather.site, weather: weather.reading?.condition(at: date))
            let skyDetail = sky.map { " · " + [$0.weather?.name, $0.phaseName].compactMap { $0 }.joined(separator: " · ") } ?? ""
            let cup = style.cup.title + tr("杯，", " cup, ")
            let detail = art.charm.title + tr("，杯碟 ", ", saucer ") + String(art.level) + "/4 · "
                + (coffee.hasCoffee ? coffee.title : tr("空杯", "Empty cup"))
            Canvas { context, size in
                context.withCGContext { cg in
                    StudioPicture.PetPicture.draw(cg, size: size, art: art, sky: sky,
                                                  notes: listening ? (animated && !lowPower ? art.frame : 0) : nil)
                }
            }
            .onChange(of: art, initial: true) { _, current in
                if !isPreview { companion.displayedArt = current }
            }
            .overlay(alignment: .topTrailing) {
                if !isPreview && PetEnvelope.target(queue: queue, desk: desk, inbox: inbox) != nil {
                    Image(systemName: "envelope.badge.fill").foregroundStyle(Color.terra, Color.ink)
                        .font(.system(size: 16))
                        .frame(width: PetMetrics.envelopeSize, height: PetMetrics.envelopeSize)
                        .background(Color.paper, in: Circle()).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                let peek = DesktopCompanion.peekLabel(progress, studio: studio)
                let greeting = coffee.picture.reaction == .morning && !isPreview
                    ? tr("早呀，今天也一起开工吧", "Morning! Let's get started") : nil
                if let label = companion.peeking ? peek : (isPreview ? message : ((desk.muted ? nil : guide.bubble) ?? audioNotice ?? message ?? greeting)) {
                    Text(label)
                        .font(.gardenDetail.weight(.semibold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(Color.paper)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.ink, in: Capsule())
                        .allowsHitTesting(false)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(style.name(fallback: studio.personalProject?.cat) + tr("，", ", ") + progress.caption + (isPreview ? "" : queue.decisionPrompt.map { " · " + $0 } ?? ""))
            .accessibilityValue(cup + detail + " · " + day.countText + skyDetail + (listening ? tr(" · 听歌中", " · Listening") : "") + ((audioNotice ?? message).map { " · " + $0 } ?? ""))
        }
        .aspectRatio(PetMetrics.grid.width / PetMetrics.grid.height, contentMode: .fit)
        .background(CompanionVisibilityProbe(visible: $visible))
        .onReceive(VolumeCare.shared.$hint) { volumeHint = $0 }
        .environment(\.locale, language.locale)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: staticSky) {
            guard staticSky else { return }
            stillDate = Date()
        }
        .onReceive(studio.$paws) { _ in
            // Studio also publishes this on wake and system time or time zone changes.
            if staticSky { stillDate = Date() }
        }
        .task(id: staticSky ? stillDate : nil) {
            guard staticSky else { return }
            let refresh = stillDate.addingTimeInterval(180)
            let next = min(refresh, DeskSky.Period.nextChange(after: stillDate) ?? refresh)
            do { try await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow))) }
            catch { return }
            stillDate = Date()
        }
        .task(id: flash) {
            // In reduced-motion mode there may be no animation tick to release
            // completion feedback. Refresh once without running a second clock.
            guard let flash, !responseExpired else { return }
            let delay = min(BrewProgress.responseDuration,
                            flash.addingTimeInterval(BrewProgress.responseDuration).timeIntervalSinceNow)
            guard delay > 0 else { return }
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !Task.isCancelled { expiredResponse = flash }
        }
    }
}

/// Owns the transparent desktop panel, the optional studio window and the pet's context menu.
@MainActor
final class DesktopCompanion: NSObject, ObservableObject {
    static let shared = DesktopCompanion()

    private(set) var studio: Studio?
    private(set) var window: CompanionWindow?
    private var studioWindow: NSWindow?
    private let navigation = WorkspaceNavigation()
    private var studioTitle: AnyCancellable?
    private var observers: [NSObjectProtocol] = []
    private var passTimer: Timer?
    private var displayAsleep = false
    private let follower = PetDisplayFollower()
    @Published private(set) var displayScope = PetDisplayScope.load()

    /// Only an explicit hide persists. A call can temporarily suppress the panel
    /// without changing its position, Space, click-through or focus session.
    @Published private(set) var petHidden: Bool
    @Published private(set) var environment = PetEnvironment.Mode.normal
    @Published private(set) var audioUnavailable = false
    @Published private(set) var showDuringMeeting = false
    @Published var awareness = PetAwareness.load(LibraryProfile.defaults) {
        didSet {
            awareness.save(LibraryProfile.defaults)
            syncAwareness()
        }
    }
    var meetingHidden: Bool { environment == .meeting && !showDuringMeeting }
    private var anotherEdition = false
    var panelHidden: Bool { petHidden || meetingHidden || awaitingFirstCheck || anotherEdition }
    func shareDesktop(_ occupied: Bool) {
        anotherEdition = occupied
        guard window != nil else { return }
        if occupied { TaskDesk.shared.dismissBubble() }
        syncVisibility()
    }
    private var awaitingFirstCheck = false
    private var audioTask: Task<Void, Never>?
    private var signals = PetEnvironment()
    @Published private(set) var mouseThrough: Bool
    @Published private(set) var scale: Double
    @Published private(set) var petAt = Date.distantPast
    @Published private(set) var cupHovered = false
    @Published private(set) var peeking = false
    private var peekTask: Task<Void, Never>?
    fileprivate var displayedArt = BrewFrame()
    /// Secondary publish: re-renders the pet when a flash window expires while the
    /// animation timeline is paused (reduce motion / occlusion / low power).
    @Published private(set) var petStamp = 0

    enum Keys {
        static let hidden = "shijing.pet.hidden"
        static let through = "shijing.pet.through"
        static let scale = "shijing.pet.scale"
    }
    static let frameName = "shijing.pet.frame" + LibraryProfile.suffix
    /// Pet content at scale 1. The default scale keeps the pixel art chunky on Retina panels.
    static let baseSize = CGSize(width: PetMetrics.grid.width, height: PetMetrics.grid.height)
    static var durations: [(String, Int)] {
        FocusSession.presets.map { (uiDuration($0), $0) }
    }

    /// Passive console idle counter — seconds since the last input event system-wide.
    /// It carries no keystroke content, so the accompany posture never fabricates invested time.
    static var inputIdle: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
    }

    private override init() {
        let defaults = LibraryProfile.defaults
        petHidden = defaults.bool(forKey: Keys.hidden)
        mouseThrough = defaults.bool(forKey: Keys.through)
        scale = defaults.object(forKey: Keys.scale) as? Double ?? 1.6
    }

    func attach(_ studio: Studio) {
        guard self.studio == nil else { return }
        self.studio = studio
        ensureWindow()
        observers = [
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.reclaim()
                    self.syncFollowing()
                    self.refreshFollowDisplay()
                }
            },
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.refreshFollowDisplay() }
            },
        ]
        let center = NSWorkspace.shared.notificationCenter
        for (note, asleep) in [(NSWorkspace.screensDidSleepNotification, true),
                                (NSWorkspace.screensDidWakeNotification, false)] {
            observers.append(center.addObserver(forName: note, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.displayAsleep = asleep
                    self?.syncPointerPass()
                    if !asleep { self?.refreshPointerPass() }
                }
            })
        }
        displayAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        syncAwareness(initial: true)
    }

    private func refreshFollowDisplay() {
        guard displayScope == .follow, !panelHidden, !NSScreen.screens.isEmpty, let window else { return }
        window.redrawPet()
        if !window.isVisible { window.orderFrontRegardless() }
        refreshPointerPass()
    }

    private func ensureWindow() {
        guard window == nil, let studio else { return }
        let panel = CompanionWindow(
            contentRect: NSRect(origin: .zero, size: Self.baseSize.scaled(by: scale)),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.collectionBehavior = displayScope.behavior
        panel.ignoresMouseEvents = mouseThrough
        let host = PetHost(rootView: DesktopPetView().environmentObject(studio))
        host.onTap = { [weak self] cup in
            if cup && FocusGuide.shared.notice != nil { MenuPresentation.shared.showGuide?() }
            else if cup { self?.tapCup() }
            else { self?.pet(); TaskDesk.shared.petGreeting(cup: false) }
        }
        host.onMoved = { [weak self] in
            guard let self, let window = self.window else { return }
            TaskDesk.shared.dismissBubble()
            if self.displayScope == .follow {
                self.follower.didDrag(window)
                self.refreshPointerPass()
            } else {
                Self.persistFrame(window.frame)
            }
        }
        host.onMenu = { [weak self] event in
            guard let view = self?.window?.contentView else { return }
            NSMenu.popUpContextMenu(self?.buildMenu() ?? NSMenu(), with: event, for: view)
        }
        host.onMagnify = { [weak self] factor in self?.magnify(by: factor) }
        host.mask = { [weak self] in PetMetrics.silhouette(art: self?.displayedArt ?? BrewFrame()) }
        panel.contentView = host
        window = panel
        // Geometry persists through the explicit named-defaults helpers — the same
        // read/write path the hidden-window regression exercises.
        if Self.restoreFrame(panel) { scale = panel.frame.width / Self.baseSize.width }
        reclaim()
    }

    /// Explicit geometry persistence in the named profile's defaults. Frame autosave is
    /// unreliable for a panel that has never been ordered on screen, so the pet's frame
    /// is written and restored by this single code path in production and in the
    /// hidden-window regression.
    static func persistFrame(_ rect: CGRect) {
        LibraryProfile.defaults.set(NSStringFromRect(rect), forKey: frameName)
    }
    static func persistedFrame() -> CGRect? {
        guard let raw = LibraryProfile.defaults.string(forKey: frameName) else { return nil }
        let frame = NSRectFromString(raw)
        guard frame.width.isFinite, frame.height.isFinite,
              frame.origin.x.isFinite, frame.origin.y.isFinite,
              frame.width >= 24, frame.height >= 24,
              frame.width <= 10000, frame.height <= 10000 else { return nil }
        return frame
    }
    /// Applies the persisted frame, or claims the first-launch home corner and records it.
    /// Callers then reclaim() against the actual screens.
    @discardableResult
    static func restoreFrame(_ panel: NSWindow) -> Bool {
        if let saved = persistedFrame() {
            panel.setFrame(saved, display: false)
            return true
        }
        let size = panel.frame.size
        panel.setFrame(NSRect(origin: homeCorner(for: size), size: size), display: false)
        persistFrame(panel.frame)
        return false
    }

    /// Bottom-right of the main screen's visible frame — a real corner, not the union rect.
    static func homeCorner(for size: CGSize) -> NSPoint {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return .zero }
        let v = screen.visibleFrame
        return NSPoint(x: v.maxX - size.width - 36, y: v.minY + 24)
    }

    var catName: String {
        BrewStyle.shared.name(fallback: studio?.personalProject?.cat)
    }

    static func peekLabel(_ progress: BrewProgress, studio: Studio) -> String {
        let task = FocusGuide.shared.options.showGoal ? (studio.active?.task.trimmed ?? "") : ""
        return progress.caption + (task.isEmpty ? "" : " · " + String(task.prefix(18)))
    }

    /// The normal cup bubble links to the same card as the cat. Option-click
    /// retains the original compact brew menu when the cup is empty.
    private func tapCup() {
        let coffee = DeskCoffee.shared
        coffee.refresh()
        guard NSApp.currentEvent?.modifierFlags.contains(.option) == true,
              !coffee.hasCoffee, let studio else { TaskDesk.shared.petGreeting(cup: true); return }
        let progress = BrewProgress.read(studio, breakLeft: CoffeeBreak.shared.remaining, at: Date())
        let menu = cupMenu(caption: Self.peekLabel(progress, studio: studio))
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    func cupMenu(caption: String) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let header = NSMenuItem(title: caption, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let action = item(DeskCoffee.shared.title, #selector(menuBrew))
        action.image = NSImage(systemSymbolName: "cup.and.saucer", accessibilityDescription: nil)
        action.isEnabled = !DeskCoffee.shared.hasCoffee
        menu.addItem(action)
        return menu
    }

    /// No window or event monitor is needed. The clock is drawn above the pet and
    /// excluded from the pointer mask, even during a break or an active drag.
    func peek() {
        peekTask?.cancel()
        peeking = true
        peekTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { self?.peeking = false }
        }
    }

    func pet() {
        petAt = Date()
        // Explicit refresh even while the timeline is paused: the heart pose lands now,
        // then a second publish releases it after the flash window — static but instant.
        petStamp &+= 1
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_300_000_000)
            self?.petStamp &+= 1
        }
    }

    func setScale(_ value: Double) {
        let clamped = min(3, max(0.5, value))
        scale = clamped
        LibraryProfile.defaults.set(clamped, forKey: Keys.scale)
        guard let window else { return }
        var frame = window.frame
        if displayScope == .follow, let saved = Self.persistedFrame() { frame = saved }
        let anchor = NSPoint(x: frame.midX, y: frame.minY)
        frame.size = Self.baseSize.scaled(by: clamped)
        frame.origin = NSPoint(x: anchor.x - frame.width / 2, y: anchor.y)
        Self.persistFrame(frame)
        if displayScope == .follow { frame.origin = window.frame.origin }
        window.setFrame(frame, display: true)
        reclaim()
        syncFollowing()
    }

    func magnify(by factor: Double) { setScale(scale * (1 + factor)) }

    private func syncFollowing() {
        follower.update(panel: window, scope: displayScope, hidden: panelHidden) { [weak self] in
            self?.refreshPointerPass()
        }
    }

    func setDisplayScope(_ scope: PetDisplayScope) {
        TaskDesk.shared.dismissBubble()
        let wasFollowing = displayScope == .follow
        displayScope = scope
        LibraryProfile.defaults.set(scope.rawValue, forKey: PetDisplayScope.key)
        guard let panel = window else { return }
        if scope == .current {
            // A non-activating panel never becomes key, so moveToActiveSpace
            // alone cannot re-pin it when chosen from a different Space.
            // A fresh panel is created on this desktop without activating it.
            panel.orderOut(nil)
            panel.contentView = nil
            window = nil
            ensureWindow()
        } else {
            panel.collectionBehavior = scope.behavior
            if wasFollowing && scope != .follow {
                Self.restoreFrame(panel)
                reclaim()
            }
        }
        syncFollowing()
        if !panelHidden { window?.orderFrontRegardless() }
        syncPointerPass()
    }

    /// Whole-pet pass-through; the menu bar item is the undo path while the pet is unreachable.
    func setMouseThrough(_ on: Bool) {
        TaskDesk.shared.dismissBubble()
        mouseThrough = on
        window?.ignoresMouseEvents = on
        LibraryProfile.defaults.set(on, forKey: Keys.through)
        syncPointerPass()
    }

    func setPetHidden(_ hide: Bool) {
        petHidden = hide
        LibraryProfile.defaults.set(hide, forKey: Keys.hidden)
        syncAwareness(initial: true)
    }

    private func syncAwareness(initial: Bool = false) {
        guard studio != nil else { return }
        audioTask?.cancel()
        audioTask = nil
        if petHidden || (!awareness.meetings && !awareness.music) {
            signals = PetEnvironment()
            applyEnvironment(.normal, unavailable: false, refresh: true)
            return
        }
        // Avoid flashing the pet at launch in a meeting already in progress.
        if initial {
            awaitingFirstCheck = awareness.meetings
            if !awaitingFirstCheck { syncVisibility() }
        }
        audioTask = Task { [weak self] in
            while !Task.isCancelled {
                let sample = await PetAudioSource.read()
                guard !Task.isCancelled else { return }
                self?.receiveAudio(sample, now: ProcessInfo.processInfo.systemUptime)
                do { try await Task.sleep(for: .seconds(sample == nil ? 10 : 2)) }
                catch { return }
            }
        }
    }

    func receiveAudio(_ sample: [AudioActivity]?, now: TimeInterval) {
        guard !petHidden else { return }
        let mode = signals.update(sample ?? [], options: awareness, now: now)
        applyEnvironment(mode, unavailable: sample == nil, refresh: awaitingFirstCheck)
    }

    private func applyEnvironment(_ mode: PetEnvironment.Mode, unavailable: Bool, refresh: Bool) {
        let wasHidden = panelHidden
        awaitingFirstCheck = false
        if audioUnavailable != unavailable { audioUnavailable = unavailable }
        if environment != mode {
            environment = mode
            showDuringMeeting = false
        }
        if refresh || wasHidden != panelHidden { syncVisibility() }
    }

    private func syncVisibility() {
        TaskDesk.shared.dismissBubble()
        guard window != nil else { return }
        if panelHidden { LocalWeather.shared.stop() }
        else if BrewStyle.shared.showDayCycle { LocalWeather.shared.start() }
        syncFollowing()
        if panelHidden { window?.orderOut(nil) }
        else { reclaim(); window?.orderFrontRegardless() }
        syncPointerPass()
    }

    func setShowDuringMeeting(_ show: Bool) {
        guard environment == .meeting else { return }
        showDuringMeeting = show
        syncVisibility()
    }

    /// Menu entry from the studio workspace.
    func revealPet() {
        if petHidden { setPetHidden(false) }
        if meetingHidden { setShowDuringMeeting(true) }
        if !panelHidden { window?.orderFrontRegardless() }
    }

    /// Reliable click-through: `hitTest` returning nil never forwards the click to the app
    /// below — the window still eats it. The only dependable mechanism is toggling
    /// `ignoresMouseEvents` while the cursor is over transparent margin. A fixed poll of
    /// the console mouse location keeps this working without event taps or permissions.
    /// The poll only runs while an interactive pet is actually on screen.
    private func syncPointerPass() {
        if !displayAsleep && !panelHidden && !mouseThrough && window != nil {
            if passTimer == nil {
                passTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refreshPointerPass() }
                }
            }
        } else {
            if cupHovered { cupHovered = false }
            passTimer?.invalidate()
            passTimer = nil
            if let window, !window.ignoresMouseEvents { window.ignoresMouseEvents = true }
        }
    }

    func refreshPointerPass() {
        guard let window, !displayAsleep, !panelHidden, !mouseThrough, let view = window.contentView else { return }
        // Never switch while a button is held: a drag keeps its route, and a drag that
        // began on the desktop or in another app is never captured by the pet.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let point = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let topDown = view.isFlipped ? point : CGPoint(x: point.x, y: view.bounds.height - point.y)
        // Use the same badge and artwork hit test as the mouse-down path.
        let inside = view.hitTest(view.convert(point, to: view.superview)) != nil
        let hover = inside && PetMetrics.isCup(topDown, in: view.bounds.size)
        if hover != cupHovered { cupHovered = hover }
        if window.ignoresMouseEvents == inside { window.ignoresMouseEvents = !inside }
    }

    /// Re-clamp the panel into the visible area after display changes. Reclaim happens per
    /// actual screen — the union rect can contain dead space between staggered displays
    /// where the pet would end up invisible (e.g. after disconnecting a monitor).
    func reclaim() {
        guard let window else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { window.orderOut(nil); return }
        var frame = window.frame
        if !frame.width.isFinite || frame.width < 20 { frame.size = Self.baseSize.scaled(by: scale) }
        let host = screens.max { frame.intersection($0.visibleFrame).petArea < frame.intersection($1.visibleFrame).petArea }
        if let host, frame.intersection(host.visibleFrame).petArea > 0 {
            var origin = frame.origin
            let v = host.visibleFrame
            let keepX = min(28, frame.width / 2), keepY = min(20, frame.height / 2)
            origin.x = min(max(origin.x, v.minX - frame.width + keepX), v.maxX - keepX)
            origin.y = min(max(origin.y, v.minY - frame.height + keepY), v.maxY - keepY)
            frame.origin = origin
            window.setFrame(frame, display: false)
        } else {
            frame.origin = Self.homeCorner(for: frame.size)
            window.setFrame(frame, display: false)
        }
        if displayScope != .follow { Self.persistFrame(window.frame) }
        refreshPointerPass()
    }

    /// Studio remains reachable as the history and settings surface; it never opens by itself.
    func openStudio() {
        MenuPresentation.shared.openStudio { [weak self] in self?.showStudio() }
    }

    func openNearby() { openLibrary(pair: true) }

    func openLibrary(pair: Bool = false) {
        MenuPresentation.shared.openStudio { [weak self] in
            guard let self, let studio = self.studio else { return }
            self.showStudio()
            guard self.navigation.panel == nil else { return }
            self.navigation.panel = .sync
            if pair && studio.data.identity == nil && studio.data.nearby == nil {
                studio.nearby.begin(String(format: "%06d", Int.random(in: 0...999999)))
            }
        }
    }

    func openRecord(_ id: String) {
        MenuPresentation.shared.openStudio { [weak self] in
            guard let self, self.studio?.records.contains(where: { $0.id == id }) == true else { return }
            self.showStudio()
            // Never replace an open sheet or a draft.
            if self.navigation.panel == nil { self.navigation.panel = .edit(id) }
        }
    }

    func openPaws() { openWorkspace(.paws) }

    func openWorkspace(_ page: WorkspaceNavigation.Destination) {
        MenuPresentation.shared.openStudio { [weak self] in
            guard let self else { return }
            if self.navigation.panel == nil { self.navigation.destination = page }
            self.showStudio()
        }
    }

    private func showStudio() {
        guard let studio else { return }
        if studioWindow == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 540),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false)
            studioTitle = AppLanguage.shared.$choice.sink { [weak w] choice in
                w?.title = choice.usesEnglish ? "Focus Garden Studio" : "时景工作室"
            }
            let route = navigation
            let host = NSHostingView(rootView: WorkspaceView(navigation: route).environmentObject(studio))
            host.sizingOptions = []
            w.contentView = host
            w.contentMinSize = NSSize(width: 540, height: 470)
            w.center()
            w.isReleasedWhenClosed = false
            studioWindow = w
        }
        guard let studioWindow else { return }
        if studioWindow.isMiniaturized { studioWindow.deminiaturize(nil) }
        studioWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func item(_ title: String, _ action: Selector, tag: Int = 0, checked: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.tag = tag
        item.state = checked ? .on : .off
        return item
    }

    /// The paw is for shortcuts. The full set of desk controls belongs to the pet.
    func pawMenu(for studio: Studio) -> NSMenu {
        let menu = NSMenu()
        if let current = studio.active {
            if current.remaining(at: studio.now) > 0 {
                menu.addItem(pauseItem(current))
            }
        } else {
            let seconds = studio.defaultTime
            menu.addItem(item(tr("开始专注 ", "Focus for ") + FocusDraft.label(seconds),
                              #selector(menuStart), tag: seconds))
        }
        menu.addItem(item(tr("打开工作室", "Open Studio"), #selector(menuStudio)))
        menu.addItem(.separator())
        let muted = TaskDesk.shared.muted
        menu.addItem(item(muted ? tr("恢复气泡", "Resume bubbles") : tr("暂停气泡", "Mute bubbles"), #selector(toggleQuiet)))
        let volume = VolumeCare.shared
        if volume.settings.enabled && !volume.otherGuard {
            let shortcut = volume.settings.pauseUntil == nil
                ? item(tr("暂停音量保护 15 分钟", "Pause volume protection for 15 min"), #selector(pauseVolume))
                : item(tr("恢复音量保护", "Resume volume protection"), #selector(resumeVolume))
            shortcut.identifier = NSUserInterfaceItemIdentifier("volume.shortcut")
            menu.addItem(shortcut)
        }
        if meetingHidden {
            menu.addItem(item(meetingOverrideTitle, #selector(menuMeeting)))
        } else if mouseThrough && !petHidden {
            menu.addItem(item(tr("恢复点击\(catName)", "Enable clicks"), #selector(menuThrough)))
        } else {
            menu.addItem(item(visibilityTitle, #selector(menuHide)))
        }
        menu.addItem(.separator())
        menu.addItem(item(tr("设置", "Settings"), #selector(pawSettings)))
        menu.addItem(item(tr("退出时景", "Quit Focus Garden"), #selector(menuQuit)))
        return menu
    }

    @objc private func pauseVolume() { VolumeCare.shared.pause(minutes: 15) }
    @objc private func resumeVolume() { VolumeCare.shared.resume() }
    @objc private func toggleQuiet() { TaskDesk.shared.muted.toggle() }
    @objc private func pawSettings() {
        DispatchQueue.main.async { MenuPresentation.shared.showPage?(.settings) }
    }

    func buildMenu() -> NSMenu {
        let menu = NSMenu()
        guard let studio else { return menu }
        let growth = studio.growth
        let header = NSMenuItem(title: catName + tr(" · 累计专注 ", " · Total focus ") + uiDuration(growth.investedSeconds),
                                action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if let session = studio.active {
            let remaining = session.remaining(at: studio.now)
            let state = NSMenuItem(title: (session.phase == .paused ? tr("已暂停 · ", "Paused · ") : tr("专注中 · ", "Focusing · ")) + (session.stopwatch ? "↑ " : "") + clockText(session.displaySeconds(at: studio.now)),
                                   action: nil, keyEquivalent: "")
            state.isEnabled = false
            menu.addItem(state)
            if remaining > 0 {
                menu.addItem(pauseItem(session))
            }
            let early = remaining > 0 && !session.stopwatch
            let finish = item(early ? tr("确认结束，不生成相片", "End without a photo") : tr("结束并保存", "End & save"), #selector(menuFinish))
            finish.representedObject = session.id
            if early {
                let parent = NSMenuItem(title: tr("提前结束", "End early"), action: nil, keyEquivalent: "")
                let choices = NSMenu()
                choices.addItem(withTitle: tr("保留实际专注时间", "Your focus time will be kept"), action: nil, keyEquivalent: "")
                choices.addItem(finish)
                parent.submenu = choices
                menu.addItem(parent)
            } else {
                menu.addItem(finish)
            }
        } else {
            let defaultTime = studio.defaultTime
            menu.addItem(item(tr("开始专注 ", "Focus for ") + FocusDraft.label(defaultTime), #selector(menuStart), tag: defaultTime))
            let more = NSMenuItem(title: tr("专注 · 其他时长", "Other durations"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (title, seconds) in Self.durations where seconds != defaultTime {
                sub.addItem(item(title, #selector(menuStart), tag: seconds))
            }
            sub.addItem(.separator())
            if let last = studio.repeatTime, last != defaultTime {
                sub.addItem(item(tr("上次 · ", "Last · ") + uiDuration(last), #selector(menuStart), tag: last))
            }
            sub.addItem(item(tr("计到我点结束", "Until I stop"), #selector(menuStart), tag: 0))
            sub.addItem(item(tr("自定义…", "Custom…"), #selector(customTime)))
            more.submenu = sub
            menu.addItem(more)
            let rest = CoffeeBreak.shared
            if rest.isRunning {
                menu.addItem(item(tr("结束休息 · ", "End break · ") + clockText(rest.remaining), #selector(menuSkipRest)))
            } else {
                let breaks = NSMenuItem(title: tr("休息一下", "Take a break"), action: nil, keyEquivalent: "")
                let options = NSMenu()
                for minutes in [1, 5, 15] {
                    options.addItem(item(uiDuration(minutes * 60), #selector(menuRest), tag: minutes))
                }
                breaks.submenu = options
                menu.addItem(breaks)
            }
        }
        menu.addItem(item(tr("我的待办", "My to-dos"), #selector(menuTodos)))
        menu.addItem(.separator())
        let interaction = NSMenuItem(title: tr("与\(catName)互动", "Play with \(catName)"), action: nil, keyEquivalent: "")
        let play = NSMenu()
        DeskCoffee.shared.refresh()
        if !DeskCoffee.shared.hasCoffee { play.addItem(item(DeskCoffee.shared.title, #selector(menuBrew))) }
        play.addItem(item(tr("查看杯子", "Check cup"), #selector(menuPeek)))
        play.addItem(item(tr("抚摸 ", "Pet ") + catName, #selector(menuPet)))
        interaction.submenu = play
        menu.addItem(interaction)
        menu.addItem(item(tr("桌宠与外观", "Pet & appearance"), #selector(menuAppearance)))
        let displayItem = NSMenuItem(title: tr("桌面显示", "Desktop display"), action: nil, keyEquivalent: "")
        let display = NSMenu()
        display.addItem(item(mouseThrough ? tr("恢复点击\(catName)", "Enable clicks") : tr("让鼠标点到后面的窗口", "Enable click-through"), #selector(menuThrough), checked: mouseThrough))
        if environment == .meeting {
            display.addItem(item(meetingOverrideTitle, #selector(menuMeeting)))
        }
        display.addItem(displayScopeItem())
        let sizeItem = NSMenuItem(title: tr("伙伴大小", "Companion size"), action: nil, keyEquivalent: "")
        let sizes = NSMenu()
        for percent in [50, 75, 100, 150, 200] {
            sizes.addItem(item("\(percent)%", #selector(menuScale), tag: percent,
                               checked: abs(scale - Double(percent) / 100) < 0.05))
        }
        sizeItem.submenu = sizes
        display.addItem(sizeItem)
        displayItem.submenu = display
        menu.addItem(displayItem)
        menu.addItem(item(visibilityTitle, #selector(menuHide)))
        menu.addItem(.separator())
        menu.addItem(item(tr("打开工作室", "Open Studio"), #selector(menuStudio)))
        menu.addItem(item(tr("退出时景", "Quit Focus Garden"), #selector(menuQuit)))
        return menu
    }

    func displayScopeItem() -> NSMenuItem {
        let root = NSMenuItem(title: tr("显示范围", "Display scope"), action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for scope in PetDisplayScope.allCases {
            let entry = item(scope.title, #selector(menuScope), checked: scope == displayScope)
            entry.representedObject = scope.rawValue
            entry.toolTip = scope.detail
            choices.addItem(entry)
        }
        root.submenu = choices
        return root
    }

    var visibilityTitle: String {
        if petHidden { return tr("叫\(catName)出来", "Show companion") }
        if meetingHidden { return tr("会后也保持隐藏", "Keep hidden after call") }
        return tr("让\(catName)回窝", "Hide companion")
    }

    var meetingOverrideTitle: String {
        showDuringMeeting ? tr("本次会议继续隐藏", "Hide for this call") : tr("本次会议显示桌宠", "Show for this call")
    }

    @objc private func menuMeeting() { setShowDuringMeeting(!showDuringMeeting) }
    @objc private func menuScope(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let scope = PetDisplayScope(rawValue: raw) else { return }
        setDisplayScope(scope)
    }

    @objc private func customTime() { MenuPresentation.shared.customTime?() }
    @objc private func menuStart(_ item: NSMenuItem) {
        _ = studio?.quickStart(seconds: item.tag == 0 ? 1500 : item.tag, countUp: item.tag == 0)
    }
    private func pauseItem(_ session: FocusSession) -> NSMenuItem {
        let paused = session.phase == .paused
        let command = item(paused ? tr("继续", "Resume") : tr("暂停", "Pause"),
                           #selector(menuTogglePause), tag: paused ? 1 : 0)
        command.representedObject = session.id
        return command
    }

    @objc private func menuTogglePause(_ item: NSMenuItem) {
        guard let studio, let session = studio.active, session.id == item.representedObject as? String,
              (session.phase == .paused) == (item.tag == 1), session.remaining(at: studio.now) > 0 else { return }
        if session.phase == .paused { _ = studio.resume(session.id) } else { _ = studio.pause(session.id) }
    }
    @objc private func menuFinish(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String, id == studio?.active?.id else { return }
        _ = studio?.finish(id)
    }
    @objc private func menuBrew(_ item: NSMenuItem) { DeskCoffee.shared.brew() }
    @objc private func menuPeek(_ item: NSMenuItem) { peek() }
    @objc private func menuRest(_ item: NSMenuItem) {
        guard let studio else { return }
        CoffeeBreak.shared.start(minutes: item.tag, studio: studio)
    }
    @objc private func menuSkipRest(_ item: NSMenuItem) { CoffeeBreak.shared.skip() }
    @objc private func menuPet(_ item: NSMenuItem) { pet() }
    @objc private func menuThrough(_ item: NSMenuItem) { setMouseThrough(!mouseThrough) }
    @objc private func menuHide(_ item: NSMenuItem) { setPetHidden(!petHidden) }
    @objc private func menuScale(_ item: NSMenuItem) { setScale(Double(item.tag) / 100) }
    @objc private func menuTodos() {
        DispatchQueue.main.async { MenuPresentation.shared.showPage?(.todos) }
    }
    @objc private func menuAppearance() {
        DispatchQueue.main.async { MenuPresentation.shared.showPage?(.desktop) }
    }
    @objc private func menuStudio(_ item: NSMenuItem) { openStudio() }
    @objc private func menuQuit(_ item: NSMenuItem) {
        DispatchQueue.main.async { MenuPresentation.shared.showPage?(.quit) }
    }
}

private extension CGSize {
    func scaled(by factor: Double) -> CGSize { CGSize(width: width * factor, height: height * factor) }
}
private extension CGRect {
    var petArea: CGFloat { isNull || isEmpty ? 0 : width * height }
}
#endif
