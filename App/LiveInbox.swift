#if os(macOS)
import AppKit
import Combine

extension LocalTurn {
    func matches(_ manual: CodexTurn?) -> Bool {
        guard source == .codex, let manual else { return false }
        return UUID(uuidString: turn) == manual.id && UUID(uuidString: session) == manual.thread
    }
}

private extension DecisionSignal {
    var alertID: String { id + "/" + String(requested.timeIntervalSince1970) }
}

struct TaskAlert: Identifiable, Equatable {
    // The first new item in this order gets the bubble for a polling batch.
    enum Kind: Int { case decision, problem, exhausted, completion, low, reset, routine }
    let id: String
    let source: WatchSource
    let kind: Kind
    let session: String?
    var message: String
    let time: Date
    var decisionTurnID: String? = nil
    var brief: String? = nil
    var deferred = false
    var needsReview = false

    var isQuietQuota: Bool { kind == .low || kind == .reset }
    var isQuota: Bool { isQuietQuota || kind == .exhausted }
    var readOnClose: Bool { isQuietQuota || kind == .routine }
    var isDevinApproval: Bool { kind == .decision && source == .devin }

    // A quota slot reuses its ID across cycles. Its first notification time
    // stays fixed while a percentage or an estimated reset time changes.
    struct Notice: Hashable {
        let id: String
        let time: Date
    }
    var notice: Notice { Notice(id: id, time: time) }
}

/// Only the interruption is grouped. The inbox always shows the current
/// request, even when a single session asks for several approvals in a row.
struct DevinApprovalBubbles {
    private static let interval: TimeInterval = 120
    private var quietUntil = [String: Date]()
    private var waiting = [TaskAlert.Notice: Date]()

    mutating func reported(_ note: TaskAlert, now: Date) {
        if let session = note.session { quietUntil[session] = now.addingTimeInterval(Self.interval) }
    }

    mutating func cancel(_ note: TaskAlert) { waiting[note.notice] = nil }
    mutating func retry(_ note: TaskAlert) { waiting[note.notice] = .distantPast }

    /// Advance only on a successful permission snapshot. Repeated samples of
    /// the same request must neither extend the window nor rearm a bubble.
    mutating func candidates(_ unread: [TaskAlert], excluding seen: Set<TaskAlert.Notice>,
                             now: Date) -> Set<TaskAlert.Notice> {
        let approvals = unread.filter { $0.isDevinApproval && !$0.deferred && !$0.needsReview }
        let live = Set(approvals.map(\.notice))
        waiting = waiting.filter { live.contains($0.key) }
        quietUntil = quietUntil.filter { $0.value > now }
        var ready = Set<TaskAlert.Notice>()
        for note in approvals {
            if !seen.contains(note.notice), let session = note.session {
                if quietUntil[session] != nil {
                    quietUntil[session] = now.addingTimeInterval(Self.interval)
                    waiting[note.notice] = note.time.addingTimeInterval(Self.interval)
                } else {
                    ready.insert(note.notice)
                }
            }
            if let due = waiting[note.notice], now >= due {
                waiting[note.notice] = nil
                ready.insert(note.notice)
            }
        }
        return ready
    }
}

/// Only the progress through a quota cycle survives a relaunch. Unread
/// messages, one-time chat identities and approval watches remain separate.
private struct QuotaHistory: Codable {
    private enum Stage: Int, Codable { case normal, low, empty }
    private struct Window: Codable {
        let key: String
        var reset: Date?
        var remaining: Int
        var stage = Stage.normal
    }

    static let defaultsKey = "garden.allowance.cycles.v1"
    private(set) var salt = UUID()
    private var windows = [Window]()

    mutating func observe(_ sample: CodexWindow, key: String, source: WatchSource, now: Date) -> TaskAlert.Kind? {
        var old = Window(key: key, reset: nil, remaining: sample.percentLeft)
        if let index = windows.firstIndex(where: { $0.key == key }) {
            old = windows.remove(at: index)
        }
        let left = sample.percentLeft
        var recovered = false
        if let next = sample.resets {
            // Devin reports a rounded countdown, sometimes only to the hour.
            // Distinguish advancing to a new window from small changes to this estimate.
            let halfCycle = Double(sample.minutes ?? 1440) * 30
            let advance = old.reset.map { next.timeIntervalSince($0) } ?? 0
            let newPeriod = advance > halfCycle
            let codexRecovery = source == .codex && advance > 0 && left > 15 && left > old.remaining
            if let end = old.reset, end <= now, next > now, newPeriod || codexRecovery {
                // A whole cycle may elapse offline, leaving the same low balance.
                old.stage = .normal
                recovered = left > old.remaining
            }
            // Don't lose the previous deadline if a new estimate arrives early.
            if !newPeriod || old.reset.map({ $0 <= now }) == true { old.reset = next }
        }

        let notice: TaskAlert.Kind?
        if left == 0, old.stage != .empty {
            old.stage = .empty
            notice = .exhausted
        } else if left > 0, left <= 15, old.stage == .normal {
            old.stage = .low
            notice = .low
        } else {
            notice = recovered && left > 15 ? .reset : nil
        }
        old.remaining = left
        // Keep recent accounts when the user switches back, without an unbounded log.
        windows.append(old)
        if windows.count > 64 { windows.removeFirst() }
        return notice
    }
}

struct ActivityFeed {
    struct QuietSession: Identifiable {
        let source: WatchSource
        let session: String
        let time: Date
        let count: Int
        var id: String { source.rawValue + "/" + session }
    }

    private var since: [WatchSource: Date] = [:]
    private var history: [String: LocalTurn] = [:]
    // A disappearing signal after the hook's ten-minute window is not proof
    // that the user handled it. Keep the metadata in memory until verified.
    private static let signalLifetime: TimeInterval = 600
    private(set) var lastCleared: TaskAlert?
    private var quotaOwners = [WatchSource: UUID]()
    private let quotaDefaults: UserDefaults?
    private var quotaHistory: QuotaHistory
    var reminderSalt: UUID { quotaHistory.salt }

    init(defaults: UserDefaults? = nil) {
        quotaDefaults = defaults
        quotaHistory = defaults?.data(forKey: QuotaHistory.defaultsKey)
            .flatMap { try? JSONDecoder().decode(QuotaHistory.self, from: $0) } ?? QuotaHistory()
    }

    private(set) var updates = [TaskAlert]()
    // Keep the opened row available for reading and follow-up actions, but
    // remove it from every unread surface immediately.
    private(set) var reading: TaskAlert.Notice?
    var opened: TaskAlert? { updates.first { $0.notice == reading } }
    var unread: [TaskAlert] { updates.filter { $0.notice != reading } }
    var homeMessages: [TaskAlert] { unread.filter { !$0.isQuietQuota } }
    var quotaHint: TaskAlert? { unread.first(where: \.isQuietQuota) }
    private(set) var quiet = [TaskAlert]()
    private(set) var reminders = Set<String>()
    private(set) var notifyAll = false
    var running: [LocalTurn] {
        history.values.filter { !$0.state.terminal }.sorted { $0.started > $1.started }
    }
    // Keep progress controls with the first approval for this exact turn.
    // Folding a request never puts its turn back in the running list.
    func approval(for task: LocalTurn) -> TaskAlert? {
        updates.first { $0.decisionTurnID == task.id }
    }

    var runningWithoutApproval: [LocalTurn] { running.filter { approval(for: $0) == nil } }

    var quietSessions: [QuietSession] {
        Dictionary(grouping: quiet) { $0.source.rawValue + "/" + ($0.session ?? "") }
            .values.compactMap { group -> QuietSession? in
                guard let latest = group.first, let session = latest.session else { return nil }
                return QuietSession(source: latest.source, session: session, time: latest.time, count: group.count)
            }.sorted { $0.time > $1.time }
    }

    mutating func start(_ source: WatchSource, at now: Date) {
        since[source] = now
    }

    mutating func stop(_ source: WatchSource) {
        since[source] = nil
        history = history.filter { $0.value.source != source }
        updates.removeAll { $0.source == source && $0.session != nil && $0.kind != .decision }
        quiet.removeAll { $0.source == source }
        reminders = reminders.filter { !$0.hasPrefix(source.rawValue + "/") }
        if lastCleared?.source == source { lastCleared = nil }
    }

    mutating func toggleReminder(for row: LocalTurn) {
        guard let current = history[row.id], !current.state.terminal else { return }
        if !reminders.insert(row.id).inserted { reminders.remove(row.id) }
    }

    mutating func setNotifyAll(_ enabled: Bool) {
        notifyAll = enabled
        // Downgrade pending routine results immediately. Opting back in
        // affects future turns only, even after the next discovery poll.
        guard !enabled else { return }
        for note in updates where note.kind == .routine { remember(note) }
        updates.removeAll { $0.kind == .routine }
    }

    private mutating func remember(_ note: TaskAlert) {
        guard !quiet.contains(where: { $0.id == note.id }) else { return }
        quiet.append(note)
        quiet.sort { $0.time > $1.time }
        quiet = Array(quiet.prefix(30))
    }

    mutating func stopQuota(_ source: WatchSource = .codex) {
        // A failed check or disabled watch clears live status, not the cycle.
        quotaOwners[source] = nil
        if opened?.source == source && opened?.isQuota == true { reading = nil }
        updates.removeAll { $0.source == source && $0.isQuota }
    }

    mutating func beginReading(_ note: TaskAlert) {
        guard note.kind != .decision, reading != note.notice,
              updates.contains(where: { $0.notice == note.notice }) else { return }
        // Opening a balance from an issue card must leave the issue available.
        if note.isQuota && opened?.kind == .problem { reading = nil }
        else { endReading() }
        reading = note.notice
    }

    mutating func endReading() {
        if let opened { dismiss(opened.id) }
        reading = nil
    }

    mutating func dismiss(_ id: String) {
        guard let index = updates.firstIndex(where: { $0.id == id && $0.kind != .decision }) else { return }
        let note = updates.remove(at: index)
        if reading == note.notice { reading = nil }
        if note.kind == .routine { remember(note) }
    }

    mutating func deferDecision(_ note: TaskAlert, _ deferred: Bool) {
        guard let index = updates.firstIndex(where: { $0.notice == note.notice && $0.kind == .decision }) else { return }
        updates[index].deferred = deferred
    }

    mutating func archiveReviewed(_ note: TaskAlert) {
        updates.removeAll { $0.notice == note.notice && $0.needsReview }
    }

    mutating func clearResolvedDevinApproval(_ note: TaskAlert) {
        guard let i = updates.firstIndex(where: { $0.isDevinApproval && $0.notice == note.notice && !$0.needsReview })
        else { return }
        lastCleared = updates.remove(at: i)
    }

    mutating func stopDecisions(_ source: WatchSource) {
        updates.removeAll { $0.source == source && $0.kind == .decision }
        if lastCleared?.source == source { lastCleared = nil }
    }

    private mutating func add(_ note: TaskAlert) {
        // Quiet history must never compete for unread slots, even in a burst.
        if note.kind == .routine && !notifyAll { remember(note); return }
        guard !updates.contains(where: { $0.id == note.id }) else { return }
        updates.append(note)
        updates.sort {
            $0.kind == $1.kind ? $0.time > $1.time : $0.kind.rawValue < $1.kind.rawValue
        }
        // A burst of requests must not evict an older, still active approval.
        updates = Array(updates.prefix(max(30, updates.prefix { $0.kind == .decision }.count)))
    }

    mutating func apply(_ rows: [LocalTurn], from source: WatchSource, now: Date,
                        manual: CodexTurn? = nil, pinned: Set<String> = []) {
        guard let start = since[source] else { return }
        let matching = rows.filter { $0.source == source }
        let newest = Dictionary(grouping: matching, by: \.sessionKey).compactMapValues { $0.max { $0.started < $1.started } }
        for row in matching {
            let old = history[row.id]
            if old?.state.terminal == true { continue }
            if !row.state.terminal && (newest[row.sessionKey]?.id != row.id ||
                (row.state == .unconfirmed && old == nil && row.changed < start.addingTimeInterval(-3600))) { continue }
            history[row.id] = row
            guard row.state.terminal else { continue }
            let requested = reminders.remove(row.id) != nil
            if let note = approval(for: row), note.time <= row.changed {
                lastCleared = note
                updates.removeAll { $0.decisionTurnID == row.id && $0.time <= row.changed }
            }
            // Never replay old completions at onboarding, including older
            // turns that reappear when the recent window shifts.
            guard old != nil || row.changed >= start else { continue }
            if row.matches(manual) { continue }
            let kind: TaskAlert.Kind
            let label: String
            switch row.state {
            case .done:
                if pinned.contains(row.id) {
                    kind = .completion
                    label = tr("这轮已结束，看看你留的验收项", "Turn finished · Review your checklist")
                } else if requested {
                    kind = .completion
                    label = tr("你关注的这轮已结束", "The turn you followed has finished")
                } else {
                    kind = .routine
                    label = tr("这轮已结束", "Turn finished")
                }
            case .stopped:
                kind = .problem
                label = tr("任务中断", "Task interrupted")
            case .failed:
                kind = .problem
                label = tr("任务失败", "Task failed")
            default: continue
            }
            add(.init(id: row.id, source: source, kind: kind, session: row.session,
                      message: label, time: row.changed))
        }
        let valid = Set(matching.map(\.id))
        history = history.filter { row in
            if row.value.source != source { return true }
            if row.value.state.terminal { return valid.contains(row.key) || now.timeIntervalSince(row.value.changed) < 86400 }
            return valid.contains(row.key)
        }
        // A new user turn supersedes an unconfirmed older one.
        history = history.filter { _, row in
            row.state.terminal || row.source != source || row.id == newest[row.sessionKey]?.id
        }
    }

    mutating func expireDecisions(from source: WatchSource, now: Date) {
        for i in updates.indices where updates[i].source == source && updates[i].kind == .decision &&
            !updates[i].needsReview && now.timeIntervalSince(updates[i].time) >= Self.signalLifetime {
            updates[i].needsReview = true
            updates[i].message = tr("请求已过期 · 状态待核对", "Request expired · Check status")
        }
    }

    mutating func decisions(_ events: [DecisionSignal], from source: WatchSource, now: Date = Date()) {
        expireDecisions(from: source, now: now)
        let active = events.filter { $0.source == source && now.timeIntervalSince($0.requested) < Self.signalLifetime }
        let ids = Set(active.map(\.alertID))
        // A successful snapshot before expiry reflects PostToolUse / Stop.
        // A failed read never calls this path. A new request supersedes the
        // previous one in the same turn, with its own alert and controls.
        for note in updates where note.source == source && note.kind == .decision && !ids.contains(note.id) {
            if note.needsReview && !active.contains(where: { $0.id == note.decisionTurnID }) { continue }
            lastCleared = note
            updates.removeAll { $0.id == note.id }
        }
        for event in active {
            let id = event.alertID
            if let turn = history[event.id], turn.state.terminal && turn.changed >= event.requested { continue }
            if lastCleared?.source == source { lastCleared = nil }
            add(.init(id: id, source: source, kind: .decision, session: event.session,
                      message: tr("有操作等你确认", "Approval requested · Check the app"), time: event.requested, decisionTurnID: event.id))
        }
    }

    mutating func limits(_ sample: UsageSample, now: Date, source: WatchSource = .codex) {
        if sample.continuity != quotaOwners[source] { stopQuota(source) }
        quotaOwners[source] = sample.continuity
        for (index, window) in sample.windows.enumerated() {
            let interval = window.minutes.map(String.init) ?? "slot-\(index)"
            let key = "quota/" + source.rawValue + "/" + interval + "/"
            let name = window.minutes.map { mins in
                mins % 1440 == 0 ? String(mins / 1440) + tr("天", "d") :
                mins % 60 == 0 ? String(mins / 60) + tr("小时", "h") : String(mins) + tr("分", "m")
            } ?? tr("当前", "Current")
            let left = window.percentLeft
            let notice = quotaHistory.observe(window, key: key + sample.continuity.uuidString, source: source, now: now)
            let label = source == .devin ? (window.minutes == 1440 ? tr("日", "Daily") : tr("周", "Weekly")) : name
            let prefix = label + tr("额度", " allowance")
            let pending = updates.first { $0.id.hasPrefix(key) }
            if left <= 15 {
                let exhausted = left == 0
                let kind: TaskAlert.Kind = exhausted ? .exhausted : .low
                // An unread item can update in place. Acknowledged items stay gone.
                guard notice == kind || pending?.kind == kind else {
                    updates.removeAll { $0.id.hasPrefix(key) }
                    continue
                }
                updates.removeAll { $0.id.hasPrefix(key) }
                let reset = window.resets.map { tr(" · 预计 ", " · Est. ") +
                    $0.formatted(date: .abbreviated, time: .shortened) + tr(" 重置", " reset") } ?? ""
                let status = exhausted ? tr("已用尽", " exhausted") : tr("剩余 ", " remaining ") + String(left) + "%"
                var brief = tr(prefix + status, label + " " + String(left) + "% left")
                if let date = window.resets, Calendar.current.isDate(date, inSameDayAs: now) {
                    let clock = date.formatted(date: .omitted, time: .shortened)
                    brief += tr(" · 预计 " + clock + " 重置", " · Est. reset " + clock)
                }
                add(.init(id: key + (exhausted ? "empty" : "low"), source: source, kind: kind, session: nil,
                          message: prefix + status + reset, time: notice == nil ? pending?.time ?? now : now,
                          brief: exhausted ? nil : brief))
            } else if notice == .reset {
                updates.removeAll { $0.id.hasPrefix(key) }
                add(.init(id: key + "reset", source: source, kind: .reset, session: nil,
                          message: prefix + tr("已重置", " reset"), time: now))
            } else if pending?.kind == .low || pending?.kind == .exhausted {
                updates.removeAll { $0.id.hasPrefix(key) }
            }
        }
        if let quotaDefaults, let data = try? JSONEncoder().encode(quotaHistory) {
            quotaDefaults.set(data, forKey: QuotaHistory.defaultsKey)
        }
    }
}

@MainActor final class LiveInbox: ObservableObject {
    static let shared = LiveInbox()
    @Published var visible = false {
        didSet { if !visible, feed.reading != nil { feed.endReading() } }
    }
    @Published private(set) var feed: ActivityFeed
    @Published private(set) var sources: Set<WatchSource> = []
    @Published private(set) var permission: Set<WatchSource> = []
    @Published private(set) var usage = false
    @Published private(set) var devinUsage = false
    @Published private(set) var directoryReview = false
    @Published private(set) var devinWindows = [CodexWindow]()
    @Published private(set) var checks = [WatchSource: HookCheck]()
    @Published private(set) var inspecting = Set<WatchSource>()
    @Published private(set) var received = [WatchSource: Date]()
    @Published private(set) var changing: Set<WatchSource> = []
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var checked: [String: Date] = [:]
    @Published private(set) var windows = [CodexWindow]()
    @Published private(set) var permissionError: String?
    var badge: Int { feed.unread.count }
    private var jobs = [String: Task<Void, Never>]()
    private var clients = [String: TaskStatusReading]()
    private let makeClient: @MainActor () -> TaskStatusReading
    private let report: @MainActor (TaskAlert) -> Void
    private let defaults: UserDefaults
    private static let notifyAllKey = "auto.notifyAllCompletions"
    private var started = false
    private var announce: Task<Void, Never>?
    private var fresh = Set<TaskAlert.Notice>()
    private var devinBubbles = DevinApprovalBubbles()
    private var legacyChecks = [String: Date]()

    init(defaults: UserDefaults = LibraryProfile.defaults,
         report: @escaping @MainActor (TaskAlert) -> Void = { TaskDesk.shared.reportAutomatic($0) },
         makeClient: @escaping @MainActor () -> TaskStatusReading = { StatusClient() }) {
        self.defaults = defaults
        self.feed = ActivityFeed(defaults: defaults)
        self.report = report
        self.makeClient = makeClient
        feed.setNotifyAll(defaults.bool(forKey: Self.notifyAllKey))
        // Older versions saved the last poll time, but no per-account stages.
        if defaults.data(forKey: QuotaHistory.defaultsKey) == nil {
            for key in ["usage", "devinUsage"] where defaults.bool(forKey: "auto." + key)
                && defaults.string(forKey: "garden.check." + key) == "ready" {
                legacyChecks[key] = defaults.object(forKey: "garden.sample." + key) as? Date
            }
        }
    }

    func start() {
        guard !started else { return }
        started = true
        for source in WatchSource.allCases {
            if defaults.bool(forKey: "auto." + source.rawValue) { toggle(source, true) }
            if defaults.bool(forKey: "decision." + source.rawValue) {
                received[source] = defaults.object(forKey: "events.last." + source.rawValue) as? Date
                watchDecisions(source)
            }
        }
        if defaults.bool(forKey: "auto.usage") { toggleUsage(true) }
        if defaults.bool(forKey: "auto.devinUsage") { toggleUsage(true, source: .devin) }
    }

    var top: TaskAlert? { feed.unread.first }
    var any: Bool { !sources.isEmpty || usage || devinUsage || !permission.isEmpty }

    func open(_ note: TaskAlert? = nil) {
        TaskDesk.shared.dismissBubble()
        if let note, canAcknowledge(note) { feed.beginReading(note) }
        visible = true
    }

    // Closing a notification must never discard an approval or a saved check.
    func canAcknowledge(_ note: TaskAlert) -> Bool {
        note.kind != .decision && WaitingGuide.shared.pins[note.id] == nil
    }

    func acknowledge(_ note: TaskAlert) {
        guard canAcknowledge(note) else { return }
        dismiss(note)
    }

    func deferDecision(_ note: TaskAlert, _ deferred: Bool) {
        feed.deferDecision(note, deferred)
        if deferred {
            fresh.remove(note.notice)
            devinBubbles.cancel(note)
        }
    }

    func archiveReviewed(_ note: TaskAlert) {
        feed.archiveReviewed(note)
    }

    func dismiss(_ note: TaskAlert) {
        guard note.kind != .decision, feed.updates.contains(where: { $0.notice == note.notice }) else { return }
        if self === LiveInbox.shared { WaitingGuide.shared.forgetPin(note.id) }
        feed.dismiss(note.id)
    }

    func setNotifyAll(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.notifyAllKey)
        feed.setNotifyAll(enabled)
    }

    func toggleReminder(for row: LocalTurn) {
        feed.toggleReminder(for: row)
    }

    func toggle(_ source: WatchSource, _ on: Bool) {
        let key = source.rawValue
        defaults.set(on, forKey: "auto." + key)
        stop(key)
        if on {
            guard !sources.contains(source) else { watch(source); return }
            sources.insert(source)
            feed.start(source, at: Date())
            watch(source)
        } else {
            sources.remove(source)
            feed.stop(source)
            if self === LiveInbox.shared { WaitingGuide.shared.revoke(source) }
            TaskDesk.shared.dismissBubble()
            // Progress, approval hooks and allowance checks are separate grants.
        }
        if source == .devin { recheckDecisions(source) }
    }

    private func watch(_ source: WatchSource) {
        schedule(source.rawValue, seconds: 12, request: .discover(source)) { [weak self] result in
            guard let self, case .activity(let tasks) = result else { return false }
            self.feed.apply(tasks, from: source, now: Date(), manual: TaskDesk.shared.disconnected ? nil : TaskDesk.shared.round?.turn,
                            pinned: Set(WaitingGuide.shared.pins.keys))
            return true
        }
    }

    func toggleUsage(_ on: Bool, source: WatchSource = .codex) {
        let key = source == .codex ? "usage" : "devinUsage"
        if source == .codex { usage = on } else { devinUsage = on; directoryReview = false }
        defaults.set(on, forKey: "auto." + key)
        stop(key)
        if !on {
            legacyChecks[key] = nil
            defaults.removeObject(forKey: "garden.check." + key)
            feed.stopQuota(source)
            if source == .codex { windows = [] } else { devinWindows = [] }
            TaskDesk.shared.dismissBubble()
            return
        }
        let request: StatusRequest = source == .codex
            ? .usageSample(reminderSalt: feed.reminderSalt) : .devinAllowance(reminderSalt: feed.reminderSalt)
        schedule(key, seconds: source == .codex ? 180 : 600, request: request) { [weak self] result in
            guard let self else { return false }
            guard case .sample(let sample) = result, !sample.windows.isEmpty else {
                if source == .codex { self.windows = [] } else { self.devinWindows = [] }
                self.feed.stopQuota(source)
                return false
            }
            if source == .devin { self.directoryReview = false }
            self.feed.limits(sample, now: Date(), source: source)
            if source == .codex { self.windows = sample.windows } else { self.devinWindows = sample.windows }
            return true
        }
    }

    func inspect(_ source: WatchSource) {
        guard permission.contains(source), !inspecting.contains(source) else { return }
        inspecting.insert(source)
        let key = "inspect." + source.rawValue
        let client = makeClient()
        clients[key] = client
        client.read(.inspect(source)) { [weak self, weak client] response in
            guard let self, let client, self.clients[key] === client else { return }
            self.stop(key)
            self.inspecting.remove(source)
            if case .inspection(let check) = response {
                self.checks[source] = check
                self.defaults.set(String(describing: check.state), forKey: "garden.check." + key)
            } else {
                self.checks[source] = HookCheck(state: .unknown, automatic: false)
                self.defaults.set("unknown", forKey: "garden.check." + key)
            }
        }
    }

    func recheck() {
        for source in sources { toggle(source, true) }
        for source in permission where !changing.contains(source) { recheckDecisions(source) }
        if usage && errors["usage"] != nil { toggleUsage(true) }
        if devinUsage && errors["devinUsage"] != nil { toggleUsage(true, source: .devin) }
    }

    func configure(_ source: WatchSource, _ enabled: Bool) {
        guard !changing.contains(source) else { return }
        permissionError = nil
        changing.insert(source)
        let key = "config." + source.rawValue
        let client = makeClient()
        clients[key] = client
        // Retain the active listener until the tool confirms removal.
        client.read(.configureDecisions(source, enabled: enabled)) { [weak self] response in
            guard let self else { return }
            self.stop(key)
            self.changing.remove(source)
            guard case .configured(let value) = response, value == enabled else {
                self.permissionError = tr("未能更新配置，请核对文件后重试。", "Could not update config. Check the file and retry.")
                if !enabled { self.errors["decision." + source.rawValue] = self.permissionError }
                return
            }
            self.defaults.set(enabled, forKey: "decision." + source.rawValue)
            if enabled {
                self.watchDecisions(source)
            } else {
                self.stop("decision." + source.rawValue)
                self.stop("inspect." + source.rawValue)
                self.inspecting.remove(source)
                self.checks[source] = nil
                self.received[source] = nil
                self.defaults.removeObject(forKey: "events.last." + source.rawValue)
                self.defaults.removeObject(forKey: "garden.check.inspect." + source.rawValue)
                self.permission.remove(source)
                if source == .devin { self.devinBubbles = DevinApprovalBubbles() }
                self.feed.stopDecisions(source)
                self.errors["decision." + source.rawValue] = nil
            }
        }
    }

    func recheckDecisions(_ source: WatchSource) {
        guard permission.contains(source), !changing.contains(source) else { return }
        stop("decision." + source.rawValue)
        watchDecisions(source)
    }

    private func watchDecisions(_ source: WatchSource) {
        permission.insert(source)
        inspect(source)
        let request = StatusRequest.decisions(source, checkActivity: source == .devin && sources.contains(source))
        schedule("decision." + source.rawValue, seconds: 3, request: request) { [weak self] response in
            guard let self else { return false }
            guard case .signals(let events) = response else {
                self.feed.expireDecisions(from: source, now: Date())
                return false
            }
            if let last = events.filter({ $0.source == source }).map(\.requested).max(),
               last > (self.received[source] ?? .distantPast) {
                self.received[source] = last
                self.defaults.set(last, forKey: "events.last." + source.rawValue)
            }
            self.feed.decisions(events, from: source)
            return true
        }
    }

    private func stop(_ key: String) {
        jobs.removeValue(forKey: key)?.cancel()
        clients.removeValue(forKey: key)?.close()
        checked[key] = nil
        errors[key] = nil
    }

    private func schedule(_ key: String, seconds: UInt64, request: StatusRequest,
                          accept: @escaping (StatusResult) -> Bool) {
        let client = makeClient()
        clients[key] = client
        // One early retry for a transient local usage failure only.
        // Never retry missing binaries, folder approval or chat requests here.
        var retryAvailable = true
        func sample() {
            let sampledAt = Date()
            client.read(request) { [weak self, weak client] result in
                guard let self, let client, self.clients[key] === client else { return }
                // A slow reply must never qualify a pre-deadline snapshot. Only a
                // fresh read can publish a request or advance the replay watermark.
                var response = result
                var recheckAt: Date?
                if case .decisions(.devin, _) = request, case .signals(let events) = result {
                    recheckAt = events.map(\.reviewAt).filter { $0 > sampledAt }.min()
                    response = .signals(events.filter { $0.reviewAt <= sampledAt })
                }
                var seen = Set(self.feed.unread.map(\.notice))
                // Restore pending requests after relaunch without replaying old bubbles.
                if case .decisions(let source, _) = request, let last = self.received[source],
                   case .signals(let events) = response {
                    for event in events where event.source == source && event.requested <= last {
                        seen.insert(.init(id: event.alertID, time: event.requested))
                    }
                }
                if accept(response) {
                    // On upgrade only, keep a recent same-window low in the menu
                    // without interrupting again. Never silence exhaustion.
                    if let last = self.legacyChecks.removeValue(forKey: key),
                       (0...Double(seconds)).contains(sampledAt.timeIntervalSince(last)),
                       case .sample(let sample) = response {
                        let source: WatchSource = key == "usage" ? .codex : .devin
                        for window in sample.windows {
                            guard let end = window.resets, let minutes = window.minutes,
                                  end > sampledAt, end.timeIntervalSince(last) <= Double(minutes) * 60 else { continue }
                            let id = "quota/" + source.rawValue + "/" + String(minutes) + "/low"
                            if let note = self.feed.unread.first(where: { $0.id == id }) { seen.insert(note.notice) }
                        }
                    }
                    self.errors[key] = nil
                    self.checked[key] = Date()
                } else {
                    switch response {
                    case .missingCLI: self.errors[key] = key == "devinUsage" ? tr("找不到 Devin.app", "Devin.app not found") : tr("未找到本机 Codex", "Local Codex not found")
                    case .needsDirectoryReview:
                        self.directoryReview = true
                        self.errors[key] = tr("请先核对 Devin 的额度目录", "Review the Devin usage folder first")
                    case .noChatGPT: self.errors[key] = tr("请在 Codex 登录 ChatGPT", "Sign into ChatGPT in Codex")
                    default: self.errors[key] = tr("暂不可用，将重试", "Unavailable · Retrying")
                    }
                    client.close()
                }
                if key == "usage" || key == "devinUsage" {
                    self.defaults.set(self.errors[key] == nil ? "ready" : "unavailable", forKey: "garden.check." + key)
                    self.defaults.set(Date(), forKey: "garden.sample." + key)
                }
                if case .decisions(.devin, _) = request, case .signals = response {
                    self.queueNotice(self.devinBubbles.candidates(self.feed.unread, excluding: seen, now: Date()))
                } else {
                    self.queueNotice(Set(self.feed.unread.map(\.notice)).subtracting(seen))
                }
                var interval = seconds
                if key == "devinUsage" {
                    if case .unavailable = response, retryAvailable {
                        retryAvailable = false
                        interval = 45
                    } else if self.errors[key] == nil { retryAvailable = true }
                }
                let delay = min(Double(interval), max(0, recheckAt?.timeIntervalSinceNow ?? Double(interval)))
                self.jobs[key] = Task {
                    try? await Task.sleep(for: .seconds(delay))
                    if !Task.isCancelled { sample() }
                }
            }
        }
        sample()
    }

    private func queueNotice(_ arrived: Set<TaskAlert.Notice>) {
        if arrived.isEmpty { return }
        fresh.formUnion(arrived)
        guard announce == nil else { return }
        announce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self else { return }
            self.announce = nil
            defer { self.fresh.removeAll() }
            if let alert = self.feed.unread.first(where: { !($0.deferred || $0.needsReview) && self.fresh.contains($0.notice) }) {
                if alert.isDevinApproval { self.confirmDevinApproval(alert) }
                else { self.report(alert) }
            }
        }
    }

    // The hook may clear or replace a request during the 900 ms batching
    // delay. Check the exact notice again on the existing, authorized watch.
    private func confirmDevinApproval(_ note: TaskAlert) {
        let key = "decision." + WatchSource.devin.rawValue
        guard let client = clients[key] else { return }
        client.read(.decisions(.devin, checkActivity: sources.contains(.devin))) { [weak self, weak client] result in
            guard let self, let client, self.clients[key] === client else { return }
            let now = Date()
            self.feed.expireDecisions(from: .devin, now: now)
            guard let current = self.feed.unread.first(where: { $0.notice == note.notice }),
                  !current.deferred, !current.needsReview else { return }
            guard case .signals(let events) = result else {
                self.devinBubbles.retry(current)
                return
            }
            guard events.contains(where: { $0.source == .devin && $0.alertID == current.id }) else {
                self.feed.clearResolvedDevinApproval(current)
                return
            }
            self.devinBubbles.reported(current, now: now)
            self.report(current)
        }
    }
}
#endif
