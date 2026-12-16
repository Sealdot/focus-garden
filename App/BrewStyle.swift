#if os(macOS)
import SwiftUI

enum BrewCup: String, CaseIterable, Identifiable {
    case clay, mint, midnight
    var id: Self { self }
    var title: String {
        switch self {
        case .clay: return tr("陶土", "Clay")
        case .mint: return tr("薄荷", "Mint")
        case .midnight: return tr("夜蓝", "Midnight")
        }
    }
}

enum BrewCharm: String, CaseIterable, Identifiable {
    case none, scarf, flower, star
    var id: Self { self }
    var title: String {
        switch self {
        case .none: return tr("无", "None")
        case .scarf: return tr("领巾", "Scarf")
        case .flower: return tr("小花", "Flower")
        case .star: return tr("星星", "Star")
        }
    }
    var seconds: Int {
        switch self {
        case .none: return 0
        case .scarf: return 1
        case .flower: return 1_500
        case .star: return 7_200
        }
    }
}

/// Desktop-only preferences never change a project's coat or a historical scene.
@MainActor final class BrewStyle: ObservableObject {
    static let shared = BrewStyle()
    private let defaults: UserDefaults
    private enum Keys {
        static let showDayCycle = "shijing.brew.dayCycle"
        static let iconOnly = "shijing.paws.iconOnly"
        static let decorations = "shijing.paws.decor"
        static let coat = "shijing.brew.coat"
        static let cup = "shijing.brew.cup"
        static let charm = "shijing.brew.charm"
        static let nickname = "shijing.brew.nickname"
    }
    @Published var showDayCycle: Bool { didSet { defaults.set(showDayCycle, forKey: Keys.showDayCycle) } }
    @Published var iconOnly: Bool { didSet { defaults.set(iconOnly, forKey: Keys.iconOnly) } }
    @Published var decorations: Set<PawDecor> {
        didSet { defaults.set(decorations.map(\.rawValue).sorted(), forKey: Keys.decorations) }
    }
    func unlocked(_ invested: Int) -> Set<PawDecor> { decorations.filter { invested >= $0.seconds } }
    @Published var coat: Coat? { didSet { defaults.set(coat?.rawValue, forKey: Keys.coat) } }
    @Published var cup: BrewCup { didSet { defaults.set(cup.rawValue, forKey: Keys.cup) } }
    @Published var charm: BrewCharm { didSet { defaults.set(charm.rawValue, forKey: Keys.charm) } }
    @Published var nickname: String { didSet { defaults.set(String(nickname.prefix(12)), forKey: Keys.nickname) } }

    init(defaults: UserDefaults = LibraryProfile.defaults) {
        self.defaults = defaults
        showDayCycle = defaults.object(forKey: Keys.showDayCycle) as? Bool ?? true
        iconOnly = defaults.bool(forKey: Keys.iconOnly)
        decorations = Set((defaults.stringArray(forKey: Keys.decorations) ?? []).compactMap(PawDecor.init(rawValue:)))
        coat = defaults.string(forKey: Keys.coat).flatMap(Coat.init(rawValue:))
        cup = defaults.string(forKey: Keys.cup).flatMap(BrewCup.init(rawValue:)) ?? .clay
        charm = defaults.string(forKey: Keys.charm).flatMap(BrewCharm.init(rawValue:)) ?? .none
        nickname = String((defaults.string(forKey: Keys.nickname) ?? "").prefix(12))
    }

    func name(fallback: String?) -> String {
        let display = String(nickname.prefix(12)).trimmingCharacters(in: .whitespacesAndNewlines)
        return display.isEmpty ? (fallback ?? tr("伙伴", "Buddy")) : display
    }

    // Re-evaluate against this library's unique, saved focus time even after a switch.
    func equipped(invested: Int) -> BrewCharm {
        invested >= charm.seconds ? charm : .none
    }
}

/// Four marks correspond to elapsed quarters. A full cup is a receipt for a saved
/// completion or a sign of an explicit break, never an optimistic timer prediction.
struct BrewProgress: Equatable {
    let level: Int
    let caption: String
    static let responseDuration: TimeInterval = 6

    @MainActor static func read(_ studio: Studio, breakLeft: Int, at date: Date) -> Self {
        if let session = studio.active {
            let now = studio.now
            let remaining = session.remaining(at: now)
            let level = min(3, Int(session.elapsed(at: now) * 4 / Double(session.stopwatch ? 1500 : max(1, session.duration))))
            let prefix = session.phase == .paused ? tr("暂停 ", "Paused ") : tr("专注 ", "Focus ")
            return Self(level: level, caption: remaining == 0 ? tr("等待保存", "Saving…") : prefix + (session.stopwatch ? "↑ " : "") + clockText(session.displaySeconds(at: now)))
        }
        if breakLeft > 0 { return Self(level: 4, caption: tr("休息 ", "Break ") + clockText(breakLeft)) }
        if let response = studio.response, (0..<responseDuration).contains(date.timeIntervalSince(response.date)),
           let session = studio.data.snapshot.sessions.first(where: { $0.id == response.session && !$0.active }) {
            return session.phase == .completed
                ? Self(level: 4, caption: tr("冲好了", "Ready!"))
                : Self(level: 0, caption: tr("已结束", "Finished"))
        }
        let day = studio.paws.current
        if day.seconds > 0 {
            return Self(level: 0, caption: tr("今日 \(day.duration) · \(day.prints) 枚", "Today \(day.compact) · \(day.prints) paws"))
        }
        return Self(level: 0, caption: tr("等你开始专注", "Ready to focus"))
    }
}

/// Wall-clock decoration, independent of the calibrated session clock and saved scenes.
struct DeskSky: Equatable {
    enum Period: Int, CaseIterable {
        case dawn = 6, day = 9, sunset = 17, night = 19

        static func at(_ date: Date, in calendar: Calendar = .autoupdatingCurrent) -> Self {
            let hour = calendar.component(.hour, from: date)
            return allCases.last(where: { $0.rawValue <= hour }) ?? .night
        }

        static func nextChange(after date: Date, in calendar: Calendar = .autoupdatingCurrent) -> Date? {
            let hour = calendar.component(.hour, from: date)
            let next = allCases.first(where: { $0.rawValue > hour }) ?? .dawn
            return calendar.nextDate(after: date, matching: DateComponents(hour: next.rawValue, minute: 0),
                                     matchingPolicy: .nextTime)
        }
    }

    let period: Period
    let step: Int
    let position: SkyPosition
    let weather: SkyWeather?

    // Only one disk belongs in the small sky. Use the solar horizon for
    // this decision, independently of the twilight colors and Moon altitude.
    enum Light { case sun, moon }
    var light: Light { position.sun.visible ? .sun : .moon }

    var phaseName: String {
        let lit = position.illumination
        if lit < 0.015 { return tr("新月", "New moon") }
        if lit > 0.985 { return tr("满月", "Full moon") }
        if abs(lit - 0.5) < 0.055 {
            return position.waxing ? tr("上弦月", "First quarter") : tr("下弦月", "Last quarter")
        }
        if lit < 0.5 {
            return position.waxing ? tr("蛾眉月", "Waxing crescent") : tr("残月", "Waning crescent")
        }
        return position.waxing ? tr("盈凸月", "Waxing gibbous") : tr("亏凸月", "Waning gibbous")
    }

    static func scene(at date: Date, enabled: Bool, moving: Bool, focusing: Bool,
                      calendar: Calendar = .autoupdatingCurrent,
                      site: SkySite? = nil, weather: SkyWeather? = nil) -> Self? {
        guard enabled else { return nil }
        let interval = focusing ? 1.6 : 0.8
        let step = moving ? Int(floor(date.timeIntervalSince1970 / interval)) % 16 : 0
        let minute = Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60)
        let position = SkyPosition(at: minute, site: site, timeZone: calendar.timeZone)
        let period: Period
        if site == nil {
            period = .at(date, in: calendar)
        } else if position.sun.altitude < -6 {
            period = .night
        } else if position.sun.altitude < 8 {
            period = position.sun.east >= 0 ? .dawn : .sunset
        } else {
            period = .day
        }
        return Self(period: period, step: (step + 16) % 16, position: position, weather: weather)
    }
}

/// One immutable frame feeds the menu, desktop, hit testing and offscreen checks.
struct BrewFrame: Equatable {
    var coat: Coat = .honey
    var pose: CatPose = .waiting
    var frame: Int = 0
    var growth: Int = 0
    var cup: BrewCup = .clay
    var charm: BrewCharm = .none
    var level: Int = 0
    var dailyStage = 0
    var decor = Set<PawDecor>()
    var liveSky = false // Exclude the fixed Twilight moon from both the live art and its hit mask.
    var listening = false
}

struct BrewPreview: View {
    @ObservedObject var studio: Studio
    var body: some View {
        DesktopPetView(isPreview: true).environmentObject(studio)
    }
}
#endif
