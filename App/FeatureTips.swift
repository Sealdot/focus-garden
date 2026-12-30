#if os(macOS)
import SwiftUI

enum FeatureTip: String, CaseIterable, Identifiable {
    case care, volume, tasks
    var id: String { rawValue }
    var page: PawPage {
        switch self { case .care: return .care; case .volume: return .volume; case .tasks: return .help }
    }
    var name: String { self == .tasks ? tr("任务提醒", "Task alerts") : page.title }
    var text: String {
        switch self {
        case .care: return tr("要我帮你照看电脑吗？内存吃紧时，我可以提醒你。", "Want me to watch your Mac and tell you when memory runs low?")
        case .volume: return tr("怕声音突然变大？我可以帮你守住音量上限。", "Worried about sudden loud sounds? I can keep the volume below a limit.")
        case .tasks: return tr("等 AI 的时候，想让它有结果就来报信吗？", "While you wait, would you like updates when an AI task is ready?")
        }
    }
}

struct TipSchedule: Codable {
    var enabled = true
    var hidden = Set<String>()
    var next = [String: Date]()
    var last: Date?

    func candidate(_ choices: [FeatureTip], at now: Date, idle: Double, quiet: Bool) -> FeatureTip? {
        guard enabled, !quiet, (8...120).contains(idle),
              now.timeIntervalSince(last ?? .distantPast) >= 3 * 86400 else { return nil }
        return choices.first { !hidden.contains($0.id) && (next[$0.id] ?? .distantPast) <= now }
    }

    mutating func shown(_ tip: FeatureTip, at now: Date, later: Bool = false) {
        last = now
        next[tip.id] = now.addingTimeInterval((later ? 7 : 21) * 86400)
    }
}

@MainActor final class FeatureTips: ObservableObject {
    static let shared = FeatureTips()
    private let defaults: UserDefaults
    private let key = "garden.pet.tips.v1"
    private var timer: Timer?
    private var began = Date()
    @Published private(set) var schedule: TipSchedule {
        didSet {
            if let data = try? JSONEncoder().encode(schedule) { defaults.set(data, forKey: key) }
        }
    }

    init(defaults: UserDefaults = LibraryProfile.defaults) {
        self.defaults = defaults
        schedule = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(TipSchedule.self, from: $0) } ?? TipSchedule()
    }

    func start() {
        timer?.invalidate()
        guard schedule.enabled else { return }
        began = Date()
        let task = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.consider() }
        }
        task.tolerance = 10
        RunLoop.main.add(task, forMode: .common)
        timer = task
    }

    func enable(_ value: Bool) { schedule.enabled = value; start() }
    func later(_ tip: FeatureTip) { schedule.shown(tip, at: Date(), later: true) }
    func hide(_ tip: FeatureTip) { schedule.hidden.insert(tip.id) }
    func restore(_ tip: FeatureTip) { schedule.hidden.remove(tip.id) }

    func eligible(_ tip: FeatureTip) -> Bool {
        guard schedule.enabled, !schedule.hidden.contains(tip.id) else { return false }
        switch tip {
        case .care:
            return !ComputerCare.shared.enabled && defaults.object(forKey: "garden.care.enabled") == nil
        case .tasks:
            return LiveInbox.shared.sources.isEmpty && WatchSource.allCases.allSatisfy {
                defaults.object(forKey: "auto." + $0.rawValue) == nil
            }
        case .volume:
            return !VolumeCare.shared.settings.enabled && defaults.object(forKey: "garden.volume.v1") == nil
        }
    }

    // Only consult state already available to the pet. Never start the monitor,
    // enumerate apps or fetch a task to decide whether to offer a feature.
    private func consider() {
        let pet = DesktopCompanion.shared, desk = TaskDesk.shared
        let guide = WaitingGuide.shared, inbox = LiveInbox.shared, now = Date()
        guard let studio = pet.studio, now.timeIntervalSince(began) >= 180,
              !desk.muted, !desk.pending, !pet.panelHidden, !pet.mouseThrough,
              pet.environment != .meeting, studio.active == nil, !guide.visible,
              !guide.canResume, !inbox.visible, inbox.badge == 0, guide.check.isEmpty,
              !ComputerCare.shared.state.active, CareCoordination.shared.needsDecision == nil,
              (guide.prefs.quietUntil ?? .distantPast) <= now,
              now.timeIntervalSince(guide.prefs.last ?? .distantPast) >= 1800,
              MenuPresentation.shared.popover?.isShown != true, ComputerCare.screenAvailable else { return }
        var choices = [FeatureTip]()
        if desk.isWaiting { choices.append(.tasks) }
        if desk.isWaiting || !inbox.feed.running.isEmpty || now.timeIntervalSince(began) >= 1200 { choices.append(.care) }
        if pet.environment == .listening { choices.append(.volume) }
        guard let tip = schedule.candidate(choices.filter(eligible), at: now,
                                           idle: DesktopCompanion.inputIdle, quiet: false),
              desk.suggest(tip) else { return }
        schedule.shown(tip, at: now)
    }
}

struct FeatureSuggestion: View {
    let tip: FeatureTip
    let close: () -> Void
    @ObservedObject var tips: FeatureTips
    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            HStack {
                Label(tip.name, systemImage: "pawprint.fill")
                    .font(.gardenMeta.weight(.semibold)).foregroundStyle(Color.moss)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .frame(width: GardenSurface.menu.tapHeight, height: GardenSurface.menu.tapHeight)
                        .contentShape(Rectangle())
                }.accessibilityLabel(tr("关闭气泡", "Close"))
            }
            Text(tip.text).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
            HStack(spacing: 8) {
                Button(tr("去看看", "View")) {
                    close()
                    MenuPresentation.shared.showPage?(tip.page)
                }.fontWeight(.semibold).foregroundStyle(Color.moss).accessibilityIdentifier("tips.view")
                Spacer(minLength: 0)
                Button(tr("稍后", "Later")) { tips.later(tip); close() }.accessibilityIdentifier("tips.later")
                Button(tr("不再提", "Never")) { tips.hide(tip); close() }.accessibilityIdentifier("tips.hide")
            }.font(.gardenDetail).frame(minHeight: 28)
        }
    }
}

struct TipPreferences: View {
    @ObservedObject var tips: FeatureTips
    var body: some View {
        Toggle(tr("桌宠偶尔介绍功能", "Occasional feature tips"), isOn:
            Binding(get: { tips.schedule.enabled }, set: { tips.enable($0) }))
            .toggleStyle(.switch).accessibilityIdentifier("tips.enabled")
        if tips.schedule.enabled {
            Text(tr("只在空闲时，三天最多一次。不会替你开启。", "At most once every three days, while idle. You choose what to enable."))
                .font(.gardenMeta).fixedSize(horizontal: false, vertical: true)
            ForEach(FeatureTip.allCases.filter { tips.schedule.hidden.contains($0.id) }) { tip in
                Button(tr("允许再次介绍 · ", "Allow tips again · ") + tip.name) { tips.restore(tip) }.font(.gardenDetail)
            }
        }
    }
}
#endif
