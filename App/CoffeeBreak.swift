#if os(macOS)
import Foundation
import Combine

/// A local rest is independent of focus history. Only its start and chosen
/// length survive relaunch. Missed ticks never extend the deadline.
@MainActor final class CoffeeBreak: ObservableObject {
    static let shared = CoffeeBreak()
    static let storageKey = "shijing.brew.break.v1"
    private static let options = [1, 5, 15]

    private struct Rest: Codable {
        let started: Date
        let minutes: Int
    }

    @Published private(set) var remaining = 0
    var isRunning: Bool { remaining > 0 }

    private let defaults: UserDefaults
    private let now: () -> Date
    private var rest: Rest?
    private var lastReading: Date?
    private var ticks: AnyCancellable?
    private var changes: AnyCancellable?
    private weak var studio: Studio?

    #if ACCEPTANCE
    var hasTicker: Bool { ticks != nil }
    #endif

    init(defaults: UserDefaults = LibraryProfile.defaults, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        guard defaults.object(forKey: Self.storageKey) != nil else { return }
        guard let bytes = defaults.data(forKey: Self.storageKey),
              let saved = try? JSONDecoder().decode(Rest.self, from: bytes),
              Self.options.contains(saved.minutes) else {
            defaults.removeObject(forKey: Self.storageKey)
            return
        }
        rest = saved
        refresh()
    }

    func attach(_ studio: Studio) {
        if self.studio !== studio {
            self.studio = studio
            // @Published delivers before the setter returns. The incoming
            // snapshot catches starts from every surface, including sync.
            changes = studio.$data.sink { [weak self] incoming in
                guard let self, self.rest != nil,
                      incoming.snapshot.sessions.contains(where: \.active) else { return }
                self.skip()
            }
        }
        refresh()
    }

    func start(minutes: Int, studio: Studio) {
        guard Self.options.contains(minutes) else { return }
        attach(studio)
        guard !isRunning, studio.active == nil else { return }
        let value = Rest(started: now(), minutes: minutes)
        guard let bytes = try? JSONEncoder().encode(value) else { return }
        defaults.set(bytes, forKey: Self.storageKey)
        rest = value
        refresh()
    }

    func skip() {
        ticks = nil
        lastReading = nil
        rest = nil
        defaults.removeObject(forKey: Self.storageKey)
        if remaining != 0 { remaining = 0 }
    }

    func refresh() {
        guard let rest else { return }
        let instant = now()
        let elapsed = instant.timeIntervalSince(rest.started)
        let duration = Double(rest.minutes * 60)
        guard studio?.active == nil, instant >= (lastReading ?? rest.started),
              elapsed.isFinite, elapsed >= 0, elapsed < duration else {
            skip()
            return
        }
        lastReading = instant
        let seconds = Int(ceil(duration - elapsed))
        if remaining != seconds { remaining = seconds }
        if ticks == nil {
            ticks = Timer.publish(every: 1, on: .main, in: .common)
                .autoconnect().sink { [weak self] _ in self?.refresh() }
        }
    }
}
#endif
