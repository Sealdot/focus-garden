#if os(macOS)
import Foundation

/// A local, read-only projection of the existing ledger. Days use local civil
/// boundaries, including DST. Nothing here creates or updates a sync record.
struct PawDay {
    static let interval = 25 * 60
    struct Entry: Identifiable {
        let session: FocusSession
        let seconds: Int
        var id: String { session.id }
    }
    var entries: [Entry] = []
    var seconds = 0
    var prints: Int { seconds / Self.interval }
    var remaining: Int { Self.interval - seconds % Self.interval }
    var stage: Int { seconds < 300 ? 0 : min(5, 1 + prints) }
    var compact: String {
        if seconds == 0 { return "" }
        if seconds < 60 { return "<1m" }
        let m = seconds / 60
        return m < 60 ? "\(m)m" : "\(m / 60)h" + (m % 60 == 0 ? "" : "\(m % 60)m")
    }
    var duration: String {
        if seconds < 60 { return uiDuration(seconds) }
        let m = seconds / 60
        return tr("\(m) 分钟", "\(m) min")
    }
    var countText: String {
        tr("\(prints) 枚爪印", "\(prints) " + (prints == 1 ? "paw print" : "paw prints"))
    }
    var nextText: String {
        if prints >= 4 { return tr("小毯子铺好啦", "Cozy blanket earned") }
        if seconds == 0 { return tr("每 25 分钟一枚爪印", "One print every 25 min") }
        let minutes = (remaining + 59) / 60
        return tr("下一枚还差 \(minutes) 分钟", "Next print in \(minutes) min")
    }
    func reaction(for id: String) -> String? {
        guard let entry = entries.first(where: { $0.id == id }) else { return nil }
        let before = (seconds - entry.seconds) / Self.interval
        if prints > before {
            switch prints {
            case 1: return tr("今天的第一枚爪印！", "First paw of the day!")
            case 2: return tr("第二枚！来块饼干吧", "Two prints! A cookie!")
            case 3: return tr("第三枚！靠枕来啦", "Three! A soft pillow!")
            case 4... where before < 4: return tr("今天的小毯子铺好啦", "Our blanket is ready!")
            default: return tr("今天有 \(prints) 枚爪印啦", "\(prints) prints today!")
            }
        }
        let time = PawDay(seconds: entry.seconds).duration
        return tr("又一起专注了 \(time)", "\(time) together!")
    }
}

struct PawBook {
    let calendar: Calendar
    let today: Date
    private(set) var days: [Date: PawDay] = [:]
    var current: PawDay { day(today) }
    var yesterday: PawDay { day(offset(today, days: -1)) }
    func day(_ date: Date) -> PawDay { days[calendar.startOfDay(for: date)] ?? PawDay() }
    func offset(_ date: Date, days: Int) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }
    func invested(through date: Date) -> Int {
        let last = calendar.startOfDay(for: date)
        return days.reduce(0) { $0 + ($1.key <= last ? $1.value.seconds : 0) }
    }
    func week(of date: Date) -> [Date] {
        let weekday = calendar.component(.weekday, from: date)
        return (0..<7).map { offset(date, days: $0 - (weekday + 5) % 7) }
    }
    func weekTotals(of date: Date) -> (seconds: Int, prints: Int, days: Int) {
        let weekDays = week(of: date).map(day)
        return (weekDays.reduce(0) { $0 + $1.seconds }, weekDays.reduce(0) { $0 + $1.prints },
                weekDays.filter { $0.seconds > 0 }.count)
    }

    init(_ sessions: [FocusSession] = [], at date: Date = Date(), zone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        cal.firstWeekday = 2
        calendar = cal
        today = cal.startOfDay(for: date)
        var seen = Set<String>()
        for s in sessions where !s.active && seen.insert(s.id).inserted {
            guard let end = s.ended, end > s.started, s.invested > 0 else { continue }
            // Split actual work around pauses first. Carry subsecond fractions
            // across boundaries so a split never earns an extra second.
            var parts = [Date: Int]()
            var elapsed = 0.0, assigned = 0
            let budget = s.invested
            var cursor = s.started
            func add(until limit: Double) {
                while cursor < limit && assigned < budget {
                    let instant = Date(timeIntervalSince1970: cursor)
                    guard let span = cal.dateInterval(of: .day, for: instant) else { break }
                    let stop = min(limit, span.end.timeIntervalSince1970)
                    guard stop > cursor else { break }
                    elapsed += stop - cursor
                    let whole = min(budget, Int(elapsed))
                    parts[span.start, default: 0] += whole - assigned
                    assigned = whole
                    cursor = stop
                }
            }
            for pause in (s.pauses + (s.exclusions ?? [])).sorted(by: { $0.start < $1.start }) {
                add(until: min(pause.start, end))
                cursor = max(cursor, pause.end ?? end)
            }
            add(until: end)
            if assigned < budget, let last = parts.keys.max() {
                parts[last, default: 0] += budget - assigned
            }
            for (key, seconds) in parts where seconds > 0 {
                days[key, default: PawDay()].seconds += seconds
                days[key, default: PawDay()].entries.append(.init(session: s, seconds: seconds))
            }
        }
    }
}

enum PawDecor: String, CaseIterable, Identifiable {
    case rug, shelf, dusk
    var id: String { rawValue }
    var seconds: Int {
        switch self { case .rug: return 1800; case .shelf: return 10800; case .dusk: return 21600 }
    }
    var title: String {
        switch self {
        case .rug: return tr("苔绿软垫", "Moss rug")
        case .shelf: return tr("迷你书架", "Bookcase")
        case .dusk: return tr("暮色主题", "Twilight")
        }
    }
}
#endif
