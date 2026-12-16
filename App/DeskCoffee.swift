#if os(macOS)
import AppKit
import Combine

/// A coffee is local to this Mac. Its deadline never depends on a focus or break clock.
struct CoffeePicture: Equatable {
    enum Reaction { case morning, refill, afternoon, night }
    var depth = 0     // 12 drawable rows inside the cup
    var pour: Int?    // 20 frames at 10 fps
    var reaction: Reaction?
    var grounds = false
    var cozy = false
    var highlighted = false

    var steam: Int { depth > 9 ? 2 : depth > 3 ? 1 : 0 }

    func displayed(moving: Bool, weather: SkyWeather?, hovering: Bool) -> Self {
        var result = self
        if !moving {
            result.pour = nil
            result.reaction = nil
        }
        result.cozy = result.reaction != nil && (weather == .rain || weather == .storm)
        result.highlighted = hovering && depth == 0
        return result
    }
}

@MainActor final class DeskCoffee: ObservableObject {
    static let shared = DeskCoffee()
    static let durations = [30, 60, 90]
    private enum Key {
        static let cup = "shijing.coffee.cup.v1"
        static let minutes = "shijing.coffee.minutes"
    }
    private struct Cup: Codable {
        let start: Date
        let minutes: Int
        var length: TimeInterval { Double(minutes * 60) }
    }
    private let defaults: UserDefaults
    private let now: () -> Date
    private let calendar: Calendar
    private var cup: Cup?
    private var greeting: CoffeePicture.Reaction?
    private var timer: AnyCancellable?
    private var observers = Set<AnyCancellable>()

    @Published private(set) var minutes: Int
    @Published private(set) var picture = CoffeePicture()
    var hasCoffee: Bool { picture.depth > 0 }
    var title: String {
        if hasCoffee {
            return tr("咖啡剩余 ", "Coffee left ") + "\(Int((Double(picture.depth) * 100 / 12).rounded()))%"
        }
        if let cup, calendar.isDate(cup.start, inSameDayAs: now()) {
            return tr("再来一杯", "Brew again")
        }
        return tr("来杯咖啡", "Brew coffee")
    }

    init(defaults: UserDefaults = LibraryProfile.defaults, calendar: Calendar = .autoupdatingCurrent,
         now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        let choice = defaults.integer(forKey: Key.minutes)
        minutes = Self.durations.contains(choice) ? choice : 60
        if let data = defaults.data(forKey: Key.cup),
           let saved = try? JSONDecoder().decode(Cup.self, from: data), Self.durations.contains(saved.minutes) {
            cup = saved
        }
        refresh()
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemClockDidChange))
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() }.store(in: &observers)
    }

    func choose(minutes: Int) {
        guard Self.durations.contains(minutes) else { return }
        self.minutes = minutes
        defaults.set(minutes, forKey: Key.minutes)
    }

    @discardableResult func brew() -> Bool {
        refresh()
        guard !hasCoffee else { return false }
        let start = now()
        let next = Cup(start: start, minutes: minutes)
        guard let data = try? JSONEncoder().encode(next) else { return false }
        let first = cup.map { !calendar.isDate($0.start, inSameDayAs: start) } ?? true
        switch calendar.component(.hour, from: start) {
        case 5..<12: greeting = first ? .morning : .refill
        case 12..<18: greeting = .afternoon
        default: greeting = .night
        }
        defaults.set(data, forKey: Key.cup)
        cup = next
        refresh()
        return true
    }

    /// Only the pour animates quickly. Afterwards schedule just the next visible
    /// change, including in Reduce Motion. A late wake skips missed frames.
    func refresh() {
        timer = nil
        guard let cup else { return }
        let elapsed = now().timeIntervalSince(cup.start)
        guard elapsed >= 0 && elapsed.isFinite else {
            self.cup = nil
            defaults.removeObject(forKey: Key.cup)
            greeting = nil
            picture = CoffeePicture()
            return
        }
        let step = cup.length / 12
        let rows = Int(min(12, elapsed / step))
        var image = CoffeePicture(depth: 12 - rows)
        var next = Double(rows + 1) * step
        if rows == 12 {
            image.grounds = elapsed < cup.length + 12
            next = cup.length + 12
        }
        if greeting != nil && elapsed < 4 {
            image.reaction = greeting
            if elapsed < 2 {
                let frame = Int(elapsed * 10)
                image.pour = frame
                next = Double(frame + 1) / 10
            } else {
                next = 4
            }
        } else {
            greeting = nil
        }
        if image != picture { picture = image }
        guard next > elapsed else { return }
        timer = Timer.publish(every: max(0.01, next - elapsed), on: .main, in: .common)
            .autoconnect().prefix(1).sink { [weak self] _ in self?.refresh() }
    }
}
#endif
