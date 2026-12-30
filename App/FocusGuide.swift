#if os(macOS)
import SwiftUI
import Combine

struct GuideOptions: Codable, Equatable {
    var reminders = false
    var applications = [String: String]()
    var dwell = 90
    var away = false
    var absence = 300
    var showGoal = true
    var target: String?
    var domains = [String: String]()
    var sites = false
    var localMatching = false
    var enabled: Bool { away || (reminders && (!applications.isEmpty || (sites && !domains.isEmpty))) }
}

struct GuideNotice: Equatable {
    enum Reason: Equatable {
        case detour(String)
        case returned(Double, Double)
    }
    let id: String
    let reason: Reason
    let raised: Double

    var bubble: String {
        switch reason {
        case .detour: return tr("还继续吗？点杯子", "Still on task? Tap cup")
        case .returned: return tr("欢迎回来 · 点杯子", "Welcome back · Tap cup")
        }
    }
}

// No list of visited applications. Unmarked foreground apps arrive as nil.
// All times use the session's logical clock, including across sleep and wake.
struct GuideRound {
    var id: String?
    var prompt: GuideNotice?
    var absenceStart: Double?
    var lastIdleStart: Double?
    private var candidate: String?
    private var since = 0.0
    private var lastTick: Double?
    private var muted = Set<String>()
    private var reminded = false
    var hasReminded: Bool { reminded }
    private var lastResume: Double?

    mutating func dismiss(allow: Bool = false) {
        if allow, case .detour(let key) = prompt?.reason { muted.insert(key) }
        prompt = nil
        candidate = nil
    }

    mutating func sample(_ session: FocusSession, at now: Double, idle: Double, locked: Bool,
                         marked: String?, options: GuideOptions) {
        if id != session.id {
            self = GuideRound()
            id = session.id
        }
        if session.phase == .paused || !options.enabled {
            dismiss()
            absenceStart = nil
            lastIdleStart = nil
            return
        }
        let resume = session.pauses.last?.end ?? session.started
        if lastResume != resume {
            lastResume = resume
            candidate = nil
            absenceStart = nil
            lastIdleStart = nil
        }
        defer { lastTick = now }
        let end = min(now, session.ended ?? now)
        let start = max(resume, session.exclusions?.last?.end ?? resume)
        if options.away {
            let inactive = max(start, now - max(0, idle))
            // An input reset can happen between polls, including when the
            // deadline elapsed during sleep. Never ask before the return.
            if let previous = lastIdleStart, inactive > previous + 1,
               min(inactive, end) - previous >= Double(options.absence) {
                absenceStart = absenceStart ?? previous
            }
            lastIdleStart = inactive
            if locked || now - inactive >= Double(options.absence) {
                absenceStart = absenceStart ?? inactive
                candidate = nil
                if case .detour = prompt?.reason { dismiss() }
                return
            }
            if let away = absenceStart {
                let high = min(end, max(away, inactive))
                absenceStart = nil
                candidate = nil
                if high - away >= Double(options.absence) {
                    prompt = .init(id: session.id, reason: .returned(away, high), raised: now)
                    return
                }
            }
        }
        if case .returned = prompt?.reason { return }
        guard session.phase == .running, session.remaining(at: now) > 0, options.reminders, !locked else {
            dismiss()
            return
        }
        if let prompt {
            if now - prompt.raised >= 45 { dismiss() }
            return
        }
        guard !reminded, let key = marked, !muted.contains(key) else { candidate = nil; return }
        if candidate != key || now < since || now - (lastTick ?? now) > 5 {
            since = now
            candidate = key
        }
        if now - since >= Double(options.dwell) {
            reminded = true
            prompt = .init(id: session.id, reason: .detour(key), raised: now)
        }
    }
}

@MainActor final class FocusGuide: ObservableObject {
    static let shared = FocusGuide()
    private let key = "shijing.guide.options"
    private let defaults: UserDefaults
    @Published var options: GuideOptions {
        didSet {
            if let data = try? JSONEncoder().encode(options) { defaults.set(data, forKey: key) }
            if oldValue.sites != options.sites { denied.removeAll() }
            resetSite()
            refresh()
        }
    }
    @Published private(set) var denied = Set<String>()
    @Published private(set) var notice: GuideNotice?
    @Published private(set) var bubble: String?
    struct ReturnTarget {
        let app: NSRunningApplication
        let name: String
    }
    @Published private(set) var returnTarget: ReturnTarget?
    private var round = GuideRound()
    private weak var studio: Studio?
    private var timer: Timer?
    private var observers = Set<AnyCancellable>()
    private var sleeping = Set<String>()
    private var monitoringSince: Double?
    private var siteToken: UUID?
    private var sitePID: pid_t?
    private var resolvedSite: String?
    private var siteReadAt = -Double.infinity
    private var siteSession: String?
    private var siteTask: String?

    private func resetSite() {
        siteToken = nil
        sitePID = nil
        resolvedSite = nil
        siteSession = nil
        siteTask = nil
        siteReadAt = -Double.infinity
    }

    private func selectedSite(_ browser: String, pid: pid_t, session: FocusSession, now: Double) -> String? {
        guard !denied.contains(browser) else { return nil }
        if sitePID != pid || siteSession != session.id || siteTask != session.task {
            resetSite()
            sitePID = pid
            siteSession = session.id
            siteTask = session.task
        }
        if siteToken == nil && now - siteReadAt >= 2 {
            let token = UUID()
            siteToken = token
            siteReadAt = now
            let rules = options.domains
            let task = options.localMatching ? session.task : ""
            Task { [weak self] in
                let result = await Task.detached(priority: .utility) {
                    var value = SiteRules.read(browser, pid: pid, rules: rules)
                    if let domain = value.domain, let topic = rules[domain], SiteRules.related(task, to: topic) {
                        value.domain = nil
                    }
                    return value
                }.value
                guard let self, self.siteToken == token else { return }
                self.siteToken = nil
                self.resolvedSite = result.domain
                if result.denied { self.denied.insert(browser) }
            }
        }
        return now - siteReadAt <= 3 ? resolvedSite : nil
    }

    init(defaults: UserDefaults = LibraryProfile.defaults) {
        self.defaults = defaults
        options = defaults.data(forKey: "shijing.guide.options").flatMap {
            try? JSONDecoder().decode(GuideOptions.self, from: $0)
        } ?? GuideOptions()
    }

    func attach(_ studio: Studio) {
        guard self.studio !== studio else { return }
        self.studio = studio
        observers.removeAll()
        studio.$data.map { state in state.snapshot.sessions.first(where: \.active) }
            .removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &observers)
        let center = NSWorkspace.shared.notificationCenter
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ reason: String, _ state: Bool) {
            center.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] _ in
                guard let self else { return }
                if state { self.sleeping.insert(reason) } else { self.sleeping.remove(reason) }
                self.tick()
            }.store(in: &observers)
        }
        observe(center, NSWorkspace.willSleepNotification, "sleep", true)
        observe(center, NSWorkspace.didWakeNotification, "sleep", false)
        observe(center, NSWorkspace.screensDidSleepNotification, "display", true)
        observe(center, NSWorkspace.screensDidWakeNotification, "display", false)
        observe(center, NSWorkspace.sessionDidResignActiveNotification, "session", true)
        observe(center, NSWorkspace.sessionDidBecomeActiveNotification, "session", false)
        observe(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked"), "lock", true)
        observe(DistributedNotificationCenter.default(), .init("com.apple.screenIsUnlocked"), "lock", false)
        refresh()
    }

    private func refresh() {
        guard let studio else { return }
        if !options.away {
            round.absenceStart = nil
            round.lastIdleStart = nil
            if case .returned = round.prompt?.reason { round.dismiss() }
        }
        if !options.reminders, case .detour = round.prompt?.reason { round.dismiss() }
        if !options.enabled {
            round = GuideRound()
            stop()
            publish()
            return
        }
        if let active = studio.active, active.phase == .paused {
            round.sample(active, at: studio.now, idle: 0, locked: false, marked: nil, options: options)
            stop()
            publish()
            return
        }
        if studio.active == nil, round.absenceStart == nil {
            if !options.away || round.prompt?.id != studio.records.first?.id { round = GuideRound() }
            if case .detour = round.prompt?.reason { round = GuideRound() }
            stop()
            publish()
            return
        }
        if timer == nil {
            monitoringSince = studio.now
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            t.tolerance = 0.2
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        tick()
    }

    private func stop() {
        resetSite()
        timer?.invalidate()
        timer = nil
        monitoringSince = nil
    }

    private func tick() {
        guard timer != nil, let studio else { return }
        guard let session = studio.active ?? studio.records.first(where: { $0.id == round.id }) else {
            round = GuideRound()
            stop()
            publish()
            return
        }
        let now = studio.now
        let idle = options.away ? min(DesktopCompanion.inputIdle, max(0, now - (monitoringSince ?? now))) : 0
        let locked = !sleeping.isEmpty
        var marked: String?
        if options.reminders, session.phase == .running, !locked, !round.hasReminded,
           round.prompt == nil, round.absenceStart == nil, session.remaining(at: now) > 0,
           let front = NSWorkspace.shared.frontmostApplication, let app = front.bundleIdentifier {
            if options.sites && !options.domains.isEmpty && [SiteRules.chrome, SiteRules.safari].contains(app) {
                marked = selectedSite(app, pid: front.processIdentifier, session: session, now: now)
            } else {
                resetSite()
                if options.applications[app] != nil { marked = app }
            }
        } else { resetSite() }
        round.sample(session, at: now, idle: idle, locked: locked, marked: marked, options: options)
        publish()
        if !session.active && round.absenceStart == nil { stop() }
    }

    private func publish() {
        if notice != round.prompt { notice = round.prompt }
        let target = runningTarget()
        if target?.app != returnTarget?.app || target?.name != returnTarget?.name { returnTarget = target }
        let message = notice.flatMap { (studio?.now ?? 0) - $0.raised < 15 ? $0.bubble : nil }
        if bubble != message { bubble = message }
        if message != nil && timer == nil {
            let current = notice
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                if self?.notice == current { self?.bubble = nil }
            }
        }
    }

    #if ACCEPTANCE
    // Offscreen UI checks inject only the prompt. No permission or live sampling.
    func preview(_ prompt: GuideNotice?) {
        guard studio == nil else { return }
        round.prompt = prompt
        publish()
    }
    #endif

    func resolve(_ notice: GuideNotice, allow: Bool = false) {
        guard notice == self.notice else { return }
        round.dismiss(allow: allow)
        publish()
    }

    private func runningTarget() -> ReturnTarget? {
        guard case .detour = notice?.reason, let id = options.target,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first(where: { !$0.isTerminated && $0.isFinishedLaunching && $0.activationPolicy == .regular }),
              let name = app.localizedName?.trimmed, !name.isEmpty else { return nil }
        return ReturnTarget(app: app, name: name)
    }

    func back(_ notice: GuideNotice, to displayed: ReturnTarget?) {
        guard notice == self.notice else { return }
        // Only activate the exact running app named by the button, even if
        // the target exits or is replaced between rendering and the click.
        let current = runningTarget()
        resolve(notice)
        guard let displayed, current?.app == displayed.app, current?.name == displayed.name else { return }
        displayed.app.activate(options: [])
    }
}

struct GuidePrompt: View {
    @ObservedObject var guide = FocusGuide.shared
    @EnvironmentObject private var studio: Studio
    @State private var error = false
    @State private var confirmEndID: String?

    var body: some View {
        if let notice = guide.notice, let session = studio.data.snapshot.sessions.first(where: { $0.id == notice.id }),
           session.active || (studio.active == nil && studio.records.first?.id == session.id) {
            VStack(alignment: .leading, spacing: GardenSpace.related) {
                switch notice.reason {
                case .detour(let key):
                    let goal = studio.displayTitle(for: session).trimmed
                    let task = goal.isEmpty ? tr("这轮专注", "your task") : goal
                    let target = guide.returnTarget
                    let site = guide.options.domains[key] != nil
                    Text(tr("还要继续「\(task)」吗？", "Continue \(task)?")).lineLimit(2).fontWeight(.medium)
                    Text((guide.options.applications[key] ?? key) + " · " + uiDuration(guide.options.dwell))
                        .font(.gardenMeta).foregroundStyle(.secondary)
                    Button(target.map { tr("回到 \($0.name)", "Return to \($0.name)") } ?? tr("继续专注", "Continue focusing")) {
                        guide.back(notice, to: target)
                    }.buttonStyle(ActionStyle()).accessibilityIdentifier("guide.refocus")
                    HStack {
                        Button(site ? tr("本轮允许此网站", "Allow site this session")
                                    : tr("本轮允许此应用", "Allow app this session")) { guide.resolve(notice, allow: true) }
                            .accessibilityIdentifier("guide.allow")
                        Button(tr("暂停", "Pause")) {
                            if studio.pause(session.id) { guide.resolve(notice) } else { error = true }
                        }.accessibilityIdentifier("guide.pause")
                    }
                case .returned(let low, let high):
                    let amount = uiDuration(Int(high - low))
                    Text(tr("刚才这 \(amount) 也在专注吗？", "Count the last \(amount) as focus?")).fontWeight(.medium)
                    Text(tr("扣除只调整投入统计，计时终点不变。", "Excluding time keeps the original deadline.")).font(.gardenMeta)
                    HStack {
                        Button(tr("保留", "Keep")) { guide.resolve(notice) }.accessibilityIdentifier("guide.keep")
                        Button(tr("扣除", "Exclude")) {
                            if studio.changeSession(session.id, { $0.exclude(from: low, until: high) }) {
                                guide.resolve(notice)
                            } else { error = true }
                        }.accessibilityIdentifier("guide.exclude")
                        if session.active {
                            Button(tr("保留并结束", "Keep & end")) {
                                if !session.stopwatch && session.remaining(at: studio.now) > 0 {
                                    confirmEndID = session.id
                                } else if studio.finish(session.id) { guide.resolve(notice) }
                                else { error = true }
                            }
                        }
                    }
                }
                if confirmEndID == session.id && session.active {
                    Text(tr("提前结束会保留实际专注时间，但不会生成相片。", "Keep your focus time and end without a photo?"))
                    HStack {
                        Button(tr("确认结束", "Confirm end")) {
                            if studio.finish(session.id) { guide.resolve(notice) } else { error = true }
                            confirmEndID = nil
                        }
                        Button(tr("取消", "Cancel")) { confirmEndID = nil }
                    }
                }
                if error { Text(tr("操作失败，请重试", "Couldn't save. Try again.")).foregroundStyle(Color.terra) }
            }.onDisappear { confirmEndID = nil }
            .font(.gardenDetail).buttonStyle(ActionStyle(secondary: true, compact: true)).controlSize(.small)
                .padding(GardenSpace.group).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.moss.opacity(0.1), in: RoundedRectangle(cornerRadius: GardenRadius.control))
        }
    }
}
#endif
