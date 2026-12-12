#if os(macOS)
import SwiftUI

enum BrewCup: String, CaseIterable, Identifiable {
    case clay, mint, midnight
    var id: Self { self }
    var title: String {
        switch self {
        case .clay: return "陶土"
        case .mint: return "薄荷"
        case .midnight: return "夜蓝"
        }
    }
}

enum BrewCharm: String, CaseIterable, Identifiable {
    case none, scarf, flower, star
    var id: Self { self }
    var title: String {
        switch self {
        case .none: return "无"
        case .scarf: return "领巾"
        case .flower: return "小花"
        case .star: return "星星"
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
        static let coat = "shijing.brew.coat"
        static let cup = "shijing.brew.cup"
        static let charm = "shijing.brew.charm"
        static let nickname = "shijing.brew.nickname"
    }
    @Published var coat: Coat? { didSet { defaults.set(coat?.rawValue, forKey: Keys.coat) } }
    @Published var cup: BrewCup { didSet { defaults.set(cup.rawValue, forKey: Keys.cup) } }
    @Published var charm: BrewCharm { didSet { defaults.set(charm.rawValue, forKey: Keys.charm) } }
    @Published var nickname: String { didSet { defaults.set(String(nickname.prefix(12)), forKey: Keys.nickname) } }

    init(defaults: UserDefaults = LibraryProfile.defaults) {
        self.defaults = defaults
        coat = defaults.string(forKey: Keys.coat).flatMap(Coat.init(rawValue:))
        cup = defaults.string(forKey: Keys.cup).flatMap(BrewCup.init(rawValue:)) ?? .clay
        charm = defaults.string(forKey: Keys.charm).flatMap(BrewCharm.init(rawValue:)) ?? .none
        nickname = String((defaults.string(forKey: Keys.nickname) ?? "").prefix(12))
    }

    func name(fallback: String?) -> String {
        let display = String(nickname.prefix(12)).trimmingCharacters(in: .whitespacesAndNewlines)
        return display.isEmpty ? (fallback ?? "伙伴") : display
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
            let level = min(3, Int(session.elapsed(at: now) * 4 / Double(max(1, session.duration))))
            let prefix = session.phase == .paused ? "暂停 " : "专注 "
            return Self(level: level, caption: remaining == 0 ? "等待保存" : prefix + clockText(remaining))
        }
        if breakLeft > 0 { return Self(level: 4, caption: "休息 " + clockText(breakLeft)) }
        if let response = studio.response, (0..<responseDuration).contains(date.timeIntervalSince(response.date)),
           let session = studio.data.snapshot.sessions.first(where: { $0.id == response.session && !$0.active }) {
            return session.phase == .completed
                ? Self(level: 4, caption: "冲好了")
                : Self(level: 0, caption: "已收工")
        }
        return Self(level: 0, caption: "等你开工")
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
}

struct BrewPreview: View {
    @ObservedObject var studio: Studio
    var body: some View {
        DesktopPetView(isPreview: true).environmentObject(studio)
    }
}
#endif
