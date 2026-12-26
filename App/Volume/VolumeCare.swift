import AppKit
import Combine

/// Keep Core Audio off the UI thread, including calls that query slow external devices.
/// A stopped run cannot apply an old queued change to a new run.
private final class VolumeMonitor {
    private let queue: DispatchQueue
    private let audio: MonitoredOutput
    private let receive: @MainActor (VolumeReport, VolumeEvent?) -> Void
    private let lock = NSLock()
    private var stopped = false
    private var settings = VolumeSettings()
    private var app: String?
    private var policy = VolumePolicy()

    init(queue: DispatchQueue, audio: MonitoredOutput, receive: @escaping @MainActor (VolumeReport, VolumeEvent?) -> Void) {
        self.queue = queue
        self.audio = audio
        self.receive = receive
    }

    func start(_ settings: VolumeSettings, app: String?) {
        queue.async { [self] in
            guard active else { return }
            self.settings = settings
            self.app = app
            audio.startMonitoring { [weak self] in self?.evaluate(force: false) }
            evaluate(force: true)
        }
    }

    func update(_ settings: VolumeSettings, app: String?, wake: Bool = false) {
        queue.async { [self] in
            guard active else { return }
            // Presentation preferences never override a manual volume adjustment.
            var previous = self.settings
            previous.showNotice = settings.showNotice
            let changed = previous != settings
            self.settings = settings
            self.app = app
            if wake { audio.rebindMonitoring() }
            evaluate(force: wake || changed)
        }
    }

    private var active: Bool { lock.withLock { !stopped } }

    private func evaluate(force: Bool) {
        guard let (report, event) = policy.check(audio, settings: settings, app: app, force: force,
                                                 valid: { self.active }) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.active else { return }
            self.receive(report, event)
        }
    }

    func stop() {
        lock.withLock { stopped = true }
        queue.async { [self] in audio.stopMonitoring() }
    }
}

@MainActor final class VolumeCare: ObservableObject {
    static let shared = VolumeCare(defaults: LibraryProfile.defaults)
    private static let key = "garden.volume.v1"
    private let defaults: UserDefaults
    private let makeAudio: (DispatchQueue) -> MonitoredOutput
    private let standaloneRunning: () -> Bool
    private let events: NotificationCenter
    private let queue = DispatchQueue(label: "studio.shijing.output", qos: .userInitiated)
    private var monitor: VolumeMonitor?
    private var observers = Set<AnyCancellable>()
    private var resumeTimer: Timer?
    private var app: String?
    private var started = false
    @Published private(set) var settings: VolumeSettings
    @Published private(set) var report: VolumeReport?
    @Published private(set) var history = [VolumeEvent]()
    @Published private(set) var otherGuard = false
    @Published private(set) var hint: String?
    private var clearHint: Task<Void, Never>?
    private var lastHint = Date.distantPast

    init(defaults: UserDefaults,
         events: NotificationCenter = NSWorkspace.shared.notificationCenter,
         makeAudio: @escaping (DispatchQueue) -> MonitoredOutput = { SystemAudioController(queue: $0) },
         standaloneRunning: @escaping () -> Bool = {
             NSRunningApplication.runningApplications(withBundleIdentifier: "com.volumeguard.app").contains { !$0.isTerminated }
         }) {
        self.events = events
        self.makeAudio = makeAudio
        self.standaloneRunning = standaloneRunning
        self.defaults = defaults
        var value = defaults.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(VolumeSettings.self, from: $0)
        } ?? VolumeSettings()
        value.normalize()
        settings = value
    }

    func start() {
        guard !started else { return }
        started = true
        reconcile()
    }

    func change(_ edit: (inout VolumeSettings) -> Void) {
        var next = settings
        edit(&next)
        next.normalize()
        guard next != settings, let data = try? JSONEncoder().encode(next) else { return }
        defaults.set(data, forKey: Self.key)
        settings = next
        if !next.enabled { clearHistory() }
        if !next.showNotice || !next.enabled || next.pauseUntil != nil { hideHint() }
        if started {
            reconcile()
        } else if !next.enabled || next.pauseUntil != nil {
            report = nil
        }
    }

    func pause(minutes: Int?) {
        change { $0.pauseUntil = minutes.map { Date().addingTimeInterval(Double($0) * 60) } ?? .distantFuture }
    }

    func resume() { change { $0.pauseUntil = nil } }
    func clearHistory() { history.removeAll() }

    func receive(_ newReport: VolumeReport, event: VolumeEvent?) {
        guard settings.enabled && settings.pauseUntil == nil && !otherGuard else { return }
        if newReport != report { report = newReport }
        if let event {
            history = [event] + history.prefix(19)
            // Reuse the existing pet caption. A mute always supersedes a volume change.
            guard settings.showNotice, event.muted || event.date.timeIntervalSince(lastHint) >= 3 else { return }
            guard let caption = event.caption else { return }
            lastHint = event.date
            clearHint?.cancel()
            hint = caption
            clearHint = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                self?.hint = nil
            }
        }
    }

    private func hideHint() {
        clearHint?.cancel()
        if hint != nil { hint = nil }
    }

    private func updateApp(_ candidate: NSRunningApplication?) {
        guard let candidate, candidate.activationPolicy == .regular,
              candidate.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        app = candidate.bundleIdentifier
    }

    private func reconcile(wake: Bool = false) {
        resumeTimer?.invalidate()
        resumeTimer = nil
        if settings.enabled, let end = settings.pauseUntil, end <= Date() {
            resume()
            return
        }
        if settings.enabled && observers.isEmpty {
            events.publisher(for: NSWorkspace.didWakeNotification).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.reconcile(wake: true) }.store(in: &observers)
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                events.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    if app?.bundleIdentifier == "com.volumeguard.app" { self?.reconcile() }
                }.store(in: &observers)
            }
            events.publisher(for: NSWorkspace.didActivateApplicationNotification).receive(on: DispatchQueue.main)
                .sink { [weak self] note in
                    guard let self, let monitor = self.monitor else { return }
                    let before = self.app
                    self.updateApp(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
                    if self.app != before { monitor.update(self.settings, app: self.app) }
                }.store(in: &observers)
        }
        // Let the standalone utility keep control. Never quit it or import its preferences.
        otherGuard = settings.enabled && standaloneRunning()
        if settings.enabled, let end = settings.pauseUntil, end != .distantFuture {
            let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.reconcile() }
            }
            RunLoop.main.add(timer, forMode: .common)
            resumeTimer = timer
        }
        if !settings.enabled { observers.removeAll() }
        guard settings.enabled, settings.pauseUntil == nil, !otherGuard else {
            stopMonitoring()
            return
        }
        updateApp(NSWorkspace.shared.frontmostApplication)
        if let monitor {
            monitor.update(settings, app: app, wake: wake)
        } else {
            let monitor = VolumeMonitor(queue: queue, audio: makeAudio(queue)) { [weak self] in
                self?.receive($0, event: $1)
            }
            self.monitor = monitor
            monitor.start(settings, app: app)
        }
    }

    private func stopMonitoring() {
        hideHint()
        monitor?.stop()
        monitor = nil
        app = nil
        report = nil
    }

    func stop() {
        started = false
        observers.removeAll()
        resumeTimer?.invalidate()
        resumeTimer = nil
        stopMonitoring()
    }
}
