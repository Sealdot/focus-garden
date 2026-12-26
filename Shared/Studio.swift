import Foundation
import Combine
import Network
#if os(macOS)
import AppKit
#endif

enum SaveStatusKind: String {
    case synced, pending, offline, unpaired, conflict, writeFailed, checking, needsAttention
}

struct SaveStatus {
    let kind: SaveStatusKind
    let title: String
    let detail: String
    let icon: String
}

struct UnsavedProgress: Identifiable {
    let id: String
    let space: String
    let text: String
    let isAddition: Bool
}

@MainActor
final class Studio: ObservableObject {
    @Published var nearbyPhase: NearbyPhase = .idle
    var nearbyRevision = UUID()
    #if os(macOS)
    lazy var nearby = NearbyLink(studio: self, host: true)
    #else
    lazy var nearby = NearbyLink(studio: self, host: false)
    #endif
    @Published var data = LocalState() {
        didSet {
            if data.snapshot != oldValue.snapshot || data.spaceID != oldValue.spaceID { nearbyRevision = UUID() }
            #if os(macOS)
            if data.snapshot.sessions != oldValue.snapshot.sessions || data.spaceID != oldValue.spaceID {
                refreshPaws()
            }
            #endif
        }
    }
    @Published var connection = "正在连接"
    @Published var notice: String?
    private var saveNotice: String?
    var presentedNotice: String? { notice == saveNotice ? nil : notice }

    func publishSaveNotice(_ message: String) {
        saveNotice = message
        notice = message
    }
    @Published var response: (session: String, date: Date)?
    let directory: URL
    let file: URL
    let systemEntries = StudioSystemEntries()
    let sample: () -> ClockSample
    var anchor: ClockAnchor
    let secrets: DeviceSecrets
    let monitor = NWPathMonitor()
    var networkUp = true
    var generation = UUID()
    var faultCount = 0
    var retryAt = Date.distantPast
    var credentialsNeeded = false
    var unsavedRevocations: [String: String] = [:]
    var mustRead = true
    var snapshotTag: String?
    var requiresCalibration = false
    var confirmedAt: Double?
    var visible = true
    var lastRead = Date.distantPast
    @Published var storageError: String?
    private var receiptWriteFailed = false
    @Published private(set) var hasSavedLocally = false
    @Published private var unsavedProgress: [UnsavedProgress] = []
    @Published var clockWarning: String?
    #if os(macOS)
    @Published private(set) var paws = PawBook()
    @Published private(set) var firstFocus: (id: String, date: Date)?
    private var dayChanges = Set<AnyCancellable>()
    func refreshPaws() {
        paws = PawBook(data.snapshot.sessions, at: Date(timeIntervalSince1970: now))
    }
    @Published private(set) var menuClockCaption = ""
    private var menuClockTimer: Timer?
    #if ACCEPTANCE
    private(set) var menuClockRefreshes = 0
    private(set) var menuClockPublishes = 0
    private(set) var menuClockTimerStarts = 0
    private(set) var menuClockTimerStops = 0
    var menuClockTimerActive: Bool { menuClockTimer != nil }
    #endif
    #endif
    var systemLibraryID: String { data.identity?.key ?? data.spaceID ?? "unbound" }
    var now: Double { anchor.time(sample()) }
    let transport: URLSession
    var syncing = false
    var storageReady = true
    private var loop: Task<Void, Never>?
    private var settleTask: Task<Void, Never>?
    private var settleRetryAt = Date.distantPast
    #if os(macOS)
    private var wakeObserver: NSObjectProtocol?
    #endif

    init(directory override: URL? = nil, clock: @escaping () -> ClockSample = ClockSample.current, vault: DeviceSecrets? = nil) {
        sample = clock
        anchor = ClockAnchor(clock())
        // Default keeps the original library so a normal upgrade is seamless. A named
        // `--library <name>` profile (same-container subdirectory) isolates test data and
        // preferences from the running 2.x install without touching it.
        directory = override ?? LibraryProfile.directory(
            in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
        file = directory.appendingPathComponent("studio.json")
        #if ACCEPTANCE
        secrets = vault ?? (override.map { AcceptanceSecrets(directory: $0.appendingPathComponent(".test-secrets")) as DeviceSecrets } ?? SecureDeviceSecrets())
        #else
        secrets = vault ?? SecureDeviceSecrets()
        #endif
        let config = URLSessionConfiguration.ephemeral
        // POST replies also advance our application ETag. URLCache can otherwise combine
        // a matching 304 with a GET body from before that write.
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 5
        transport = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        let builtEndpoint = Bundle.main.object(forInfoDictionaryKey: "ShijingEndpoint") as? String
        let production = Bundle.main.object(forInfoDictionaryKey: "ShijingEnvironment") as? String == "production"
        if let address = builtEndpoint, !address.trimmed.isEmpty { data.endpoint = address.trimmed }
        else if production { data.endpoint = "" }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if FileManager.default.fileExists(atPath: file.path) {
                let old = try Data(contentsOf: file)
                let decoded = try JSONDecoder().decode(LocalState.self, from: old)
                guard decoded.pending.allSatisfy({ ($0.project == nil) != ($0.session == nil) }) else { throw SyncFailure("本机待传队列无法识别，已保留原件") }
                guard (decoded.schemaVersion ?? 1) <= 2 else { throw SyncFailure("资料版本高于当前应用") }
                // First 3.0 launch against an existing library: take the one-time rollback
                // snapshot before any write or due-session settlement. A failure keeps the
                // old library untouched and reports storage paused.
                try preserveUpgradeSnapshot(original: old)
                if decoded.schemaVersion == nil {
                    try old.write(to: directory.appendingPathComponent("legacy-" + digest(old) + ".json"), options: .privateLibrary)
                }
                data = decoded
                hasSavedLocally = true
            } else {
                // A library created by 3.0 carries a light marker so its second launch is
                // never mistaken for an upgrade and never snapshots itself.
                try Data(#"{"createdBy":"focusgarden-3.0"}"#.utf8).write(
                    to: directory.appendingPathComponent("fresh-30.marker"), options: .privateLibrary)
            }
            if data.spaceID == nil { data.spaceID = UUID().uuidString }
            restoreClock(data)
            if data.schemaVersion != 2 || requiresCalibration != (data.needsClockCalibration ?? false) { _ = save(data) }
        } catch {
            if let bytes = try? Data(contentsOf: file) {
                try? bytes.write(to: directory.appendingPathComponent("unreadable-" + digest(bytes) + ".json"), options: .privateLibrary)
            }
            storageReady = false
            storageError = error.localizedDescription
            notice = "无法读取本机工作室，请检查存储空间与数据文件。"
        }
        #if os(macOS)
        refreshPaws()
        let center = NotificationCenter.default
        Publishers.MergeMany([
            center.publisher(for: .NSCalendarDayChanged),
            center.publisher(for: .NSSystemTimeZoneDidChange),
            center.publisher(for: .NSSystemClockDidChange),
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
        ]).receive(on: RunLoop.main).sink { [weak self] _ in
            self?.refreshPaws()
        }.store(in: &dayChanges)
        #endif
    }
    var active: FocusSession? { data.snapshot.sessions.first(where: \.active) }
    var selected: Project? {
        systemEntries.preselected(in: self) ?? projects.first { $0.id == data.recent } ?? projects.first
    }
    var projects: [Project] { data.snapshot.projects.filter { $0.id != "__personal_defaults__" }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    var records: [FocusSession] { data.snapshot.sessions.filter { !$0.active }.sorted { ($0.ended ?? 0) > ($1.ended ?? 0) } }
    var syncLabel: String { data.pending.isEmpty ? connection : "\(connection) · 待传 \(data.pending.count)" }
    var retainedProgress: [UnsavedProgress] { unsavedProgress.filter { $0.space == data.spaceID } }

    func unsavedProgressText(for id: String) -> String? { retainedProgress.first { $0.id == id }?.text }
    func unsavedProgressIsAddition(for id: String) -> Bool { retainedProgress.first { $0.id == id }?.isAddition == true }

    func retainUnsavedProgress(_ id: String, text: String, isAddition: Bool = true) {
        guard let space = data.spaceID, !text.trimmed.isEmpty else { return }
        unsavedProgress.removeAll { $0.id == id && $0.space == space }
        unsavedProgress.append(UnsavedProgress(id: id, space: space, text: text, isAddition: isAddition))
    }

    func clearUnsavedProgress(_ id: String, text: String) {
        guard !text.trimmed.isEmpty else { return }
        guard unsavedProgressText(for: id) == text else { return }
        unsavedProgress.removeAll { $0.id == id && $0.space == data.spaceID && $0.text == text }
    }

    var saveStatus: SaveStatus {
        let pending = data.pending.count
        let local = data.hasRecords && hasSavedLocally ? "已存本机" : "本机无记录"
        let queue = "待同步的更改 \(pending) 项。"
        if storageError != nil || !retainedProgress.isEmpty {
            if !storageReady {
                return SaveStatus(kind: .writeFailed, title: "本机资料读取失败 · 已暂停同步",
                                  detail: "原文件已保留。请从已核验的备份恢复。", icon: "exclamationmark.triangle")
            }
            if receiptWriteFailed && retainedProgress.isEmpty {
                return SaveStatus(kind: .writeFailed, title: local + " · 回执待确认",
                                  detail: queue + "服务回执未能写入本机，重试时沿用原操作编号。", icon: "exclamationmark.triangle")
            }
            return SaveStatus(kind: .writeFailed, title: "本次修改未保存", detail: "本次输入尚未同步。请检查可用空间后回到原输入重试。", icon: "exclamationmark.triangle")
        }
        if !openIssues.isEmpty {
            return SaveStatus(kind: .conflict, title: local + " · 同步有冲突", detail: "有 \(openIssues.count) 项需要核对，双方的进展都已保留。", icon: "arrow.triangle.branch")
        }
        if data.nearby != nil {
            if case .failed(let reason) = nearbyPhase {
                return SaveStatus(kind: .needsAttention, title: "连接需处理", detail: reason, icon: "exclamationmark.triangle")
            }
            let attached = nearbyPhase == .online
            let sending = !nearby.host && !data.pending.isEmpty
            let ready = nearby.host || confirmedAt != nil
            if !attached || credentialsNeeded {
                return SaveStatus(kind: .offline, title: local,
                                  detail: "连接恢复后可继续同步，也可立即重试。", icon: "wifi.slash")
            }
            return SaveStatus(kind: sending ? .pending : .synced,
                              title: sending ? "等待同步" : (ready ? "已连接" : "正在连接"),
                              detail: sending ? queue : local, icon: "wifi")
        }
        if data.identity == nil {
            return SaveStatus(kind: .unpaired, title: local,
                              detail: "配对后可在另一台设备继续。", icon: "internaldrive")
        }
        if credentialsNeeded || ["请配对正式资料库", "需要重新配对", "需要配对", "资料库身份已变化", "资料库只读", "服务缺少已确认历史"].contains(connection) {
            return SaveStatus(kind: .needsAttention, title: local + " · " + connection, detail: queue + "请核对当前资料库和配对。", icon: "person.crop.circle.badge.exclamationmark")
        }
        if ["离线", "暂未连通", "服务冷却中"].contains(connection) {
            return SaveStatus(kind: .offline, title: local + " · " + connection,
                              detail: queue + "连接恢复后可继续同步，也可立即重试。", icon: "icloud.slash")
        }
        if pending > 0 {
            return SaveStatus(kind: .pending, title: local + " · 等待同步", detail: queue + "正在等待服务确认。", icon: "arrow.triangle.2.circlepath")
        }
        if connection == "已同步", confirmedAt != nil {
            return SaveStatus(kind: .synced, title: local + " · 已同步", detail: "服务已确认，本机没有待同步的更改。", icon: "checkmark.icloud")
        }
        return SaveStatus(kind: .checking, title: local + " · 正在核对同步", detail: "正在核对当前资料库和已确认的记录。", icon: "icloud")
    }

    func restoreClock(_ state: LocalState) {
        let current = sample()
        requiresCalibration = state.needsClockCalibration ?? false
        clockWarning = requiresCalibration ? "设备已重启，等待时间校准。" : nil
        if let saved = state.anchor {
            if saved.boot == current.boot && current.uptime >= saved.monotonic { anchor = saved }
            else if state.snapshot.sessions.contains(where: \.active) {
                anchor = ClockAnchor(current, logical: saved.logical)
                requiresCalibration = true
                clockWarning = "设备已重启，已保留最后的计时基准，联网后校准。"
            } else { anchor = ClockAnchor(current) }
        } else { anchor = ClockAnchor(current) }
    }
    func activate() {
        systemEntries.publish(self)
        guard loop == nil else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let restored = !self.networkUp && up
                self.networkUp = up
                if restored { self.retry() }
            }
        }
        nearby.resume()
        monitor.start(queue: DispatchQueue(label: "studio.network"))
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sync()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        #if os(macOS)
        refreshMenuClock()
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.settleDueSessions() }
            }
        }
        #endif
        // Sessions that crossed their deadline while the app was away or asleep are
        // settled at their true due instant on launch and on wake.
        settleDueSessions()
        scheduleSettle()
    }
    #if os(macOS)
    private func refreshMenuClock() {
        #if ACCEPTANCE
        menuClockRefreshes += 1
        #endif
        let session = active
        let caption = session.map {
            ($0.phase == .paused ? "Ⅱ " : "") + ($0.stopwatch ? "↑ " : "") + clockText($0.displaySeconds(at: now))
        } ?? ""
        if caption != menuClockCaption {
            menuClockCaption = caption
            #if ACCEPTANCE
            menuClockPublishes += 1
            #endif
        }
        if session?.phase == .running {
            if menuClockTimer == nil {
                #if ACCEPTANCE
                menuClockTimerStarts += 1
                #endif
                menuClockTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refreshMenuClock() }
                }
            }
        } else if menuClockTimer != nil {
            menuClockTimer?.invalidate()
            menuClockTimer = nil
            #if ACCEPTANCE
            menuClockTimerStops += 1
            #endif
        }
    }
    #endif
    @discardableResult func save(_ proposed: LocalState, confirmingSync: Bool = false) -> Bool {
        var next = proposed
        next.schemaVersion = 2
        let instant = sample()
        next.anchor = ClockAnchor(instant, logical: anchor.time(instant))
        next.needsClockCalibration = requiresCalibration
        if let clockWarning, next.clockEvents?.last?.detail != clockWarning {
            next.clockEvents = Array(((next.clockEvents ?? []) + [ClockEvent(wall: instant.wall,logical: now,detail: clockWarning)]).suffix(24))
        }
        guard storageReady else { return false }
        do {
            try JSONEncoder().encode(next).write(to: file, options: .privateLibrary)
            data = next
            #if os(macOS)
            refreshMenuClock()
            #endif
            scheduleSettle()
            if !hasSavedLocally { hasSavedLocally = true }
            receiptWriteFailed = false
            storageError = nil
            systemEntries.publish(self)
            return true
        } catch {
            receiptWriteFailed = confirmingSync
            storageError = error.localizedDescription
            publishSaveNotice("本机写入失败，请检查可用空间后重试。")
            return false
        }
    }
    @discardableResult func commit(_ proposed: Change, recent: String? = nil, archiving issues: [SyncIssue] = [],
                                   prepare: (inout LocalState) -> Void = { _ in }) -> Bool {
        var next = data
        prepare(&next)
        var op = proposed
        if let p = op.project { op.baseProject = next.snapshot.projects.first { $0.id == p.id } }
        if let s = op.session { op.baseSession = next.snapshot.sessions.first { $0.id == s.id } }
        next.snapshot.apply(op)
        next.pending.append(op)
        if !issues.isEmpty { next.issues = (next.issues ?? []) + issues }
        if let recent { next.recent = recent }
        guard save(next) else { return false }
        Task { await sync() }
        return true
    }
    @discardableResult func create(name: String, cat: String, coat: Coat) -> Bool {
        guard !name.trimmed.isEmpty, !cat.trimmed.isEmpty else { return false }
        let project = Project(name: name.trimmed, cat: cat.trimmed, coat: coat)
        return commit(Change(project: project), recent: project.id)
    }
    func select(_ id: String) {
        guard projects.contains(where: { $0.id == id }) else { return }
        systemEntries.overrideForUserSelection(in: self)
        guard id != data.recent else { return }
        var next = data
        next.recent = id
        save(next)
    }
    @discardableResult func start(projectID: String, task: String, tags: [String], duration: Int, countUp: Bool = false) -> Bool {
        guard let project = projects.first(where: { $0.id == projectID }) else { return false }
        return startSession(in: project, task: task, tags: tags, duration: duration, countUp: countUp)
    }

    /// Stage local links and a possible first project in the same write as the timer.
    func startSession(in project: Project, task: String, tags: [String], duration: Int, countUp: Bool,
                      prepare: (inout LocalState, FocusSession) -> Void = { _, _ in }) -> Bool {
        guard active == nil, (1...FocusSession.limit).contains(duration) else { return false }
        var session = FocusSession(projectID: project.id, task: task.trimmed, tags: tags,
                                   duration: countUp ? FocusSession.limit : duration, started: now)
        session.countUp = countUp ? true : nil
        session.scene = captureScene(for: project)
        let saved = commit(Change(session: session), recent: project.id) { prepare(&$0, session) }
        #if os(macOS)
        if saved && paws.current.seconds == 0 { firstFocus = (session.id, Date()) }
        #endif
        return saved
    }
    func changeSession(_ id: String, _ update: (inout FocusSession) -> Bool) -> Bool {
        guard let original = data.snapshot.sessions.first(where: { $0.id == id }) else { return false }
        var session = original
        var inherited = original.entries ?? []
        if original.entries == nil && !original.note.isEmpty {
            // Both devices derive the same identity when first editing a pre-history note.
            inherited.append(ProgressEntry(id: "legacy-" + digest(Data((original.id + "/" + String(original.version)).utf8)),
                                           text: original.note, created: original.ended ?? original.started))
            session.entries = inherited
        }
        guard update(&session) else { return false }
        if original.note != session.note && !session.note.isEmpty && (session.entries ?? []) == inherited {
            session.entries = inherited + [ProgressEntry(text: session.note, created: now)]
        }
        session.version += 1
        return commit(Change(session: session))
    }
    @discardableResult func pause(_ id: String) -> Bool {
        changeSession(id) { $0.pause(at: now) }
    }
    @discardableResult func resume(_ id: String) -> Bool {
        changeSession(id) { $0.resume(at: now) }
    }
    /// `note` nil preserves the session's existing note and entries — the no-text
    /// entries (automatic settle, menu-bar and pet quick finish) must never blank a
    /// journal the user already wrote. Explicit text keeps its original semantics.
    @discardableResult func finish(_ id: String, note: String? = nil) -> Bool {
        let ok = changeSession(id) { session in
            guard session.finish(at: now, note: note) else { return false }
            if session.phase == .completed, session.scene != nil {
                do { session.scenePhoto = try makeScenePhoto(for: session) }
                catch { notice = "相片保存失败，可重试：" + error.localizedDescription; return false }
            }
            return true
        }
        if ok { response = (id, Date()); playCompletionSound(for: id) }
        return ok
    }
    @discardableResult func appendProgress(_ id: String, text: String) -> Bool {
        guard !text.trimmed.isEmpty else { return false }
        let saved = changeSession(id) {
            $0.entries = ($0.entries ?? []) + [ProgressEntry(text: text.trimmed, created: now)]
            $0.note = text.trimmed
            return true
        }
        if saved { clearUnsavedProgress(id, text: text) }
        else if storageError != nil { retainUnsavedProgress(id, text: text) }
        return saved
    }
    @discardableResult func annotate(_ id: String, task: String, tags: [String], note: String) -> Bool {
        changeSession(id) {
            $0.task = task.trimmed
            $0.tags = tags
            $0.note = note.trimmed
            return true
        }
    }

    // MARK: - Companion (3.0)

    /// Long-term growth is derived only from committed session IDs and the time they
    /// actually invested. Pending changes, sync replays and history rebuilds all funnel
    /// through `Snapshot.apply`, which deduplicates by session ID, so growth can never
    /// double-count. Completed sessions keep the legacy photo/reward semantics; early
    /// finishes keep their real invested time without a reward.
    struct GrowthStats: Equatable {
        var finishedSessions = 0
        var completedSessions = 0
        var investedSeconds = 0
        var stage = 0
    }
    var growth: GrowthStats {
        var stats = GrowthStats()
        var seen = Set<String>()
        for session in data.snapshot.sessions where !session.active && seen.insert(session.id).inserted {
            stats.finishedSessions += 1
            stats.investedSeconds += session.invested
            if session.phase == .completed { stats.completedSessions += 1 }
        }
        // Stage 1 is the first keepsake: any session with real invested time sprouts the
        // plant. Later leaves and the bloom follow the same deduplicated invested time
        // across weeks of use — read-only thresholds, no streaks, deductions or decay.
        stats.stage = Self.growthStage(invested: stats.investedSeconds)
        return stats
    }
    /// Visible growth tiers: sprout on the first real invested time, then 1/4/12/30/60
    /// accumulated hours add leaves and finally the bloom.
    static func growthStage(invested: Int) -> Int {
        guard invested > 0 else { return 0 }
        for (hours, stage) in [(60, 6), (30, 5), (12, 4), (4, 3), (1, 2)] where invested >= hours * 3600 {
            return stage
        }
        return 1
    }

    /// Quick start for an ordinary user with no pairing, project or task text. The first
    /// quick start creates the localized default project so journal, photos and sync keep working.
    @discardableResult func quickStart(seconds: Int = 1500, task: String = "", countUp: Bool = false) -> Bool {
        guard active == nil, (1...86400).contains(seconds) else { return false }
        if selected == nil {
            let cat = (personalProject?.cat ?? "").isEmpty ? tr("栗子", "Chestnut") : personalProject!.cat
            guard create(name: tr("日常", "Everyday"), cat: cat, coat: personalProject?.coat ?? .honey) else { return false }
        }
        guard let project = selected else { return false }
        return start(projectID: project.id, task: task, tags: [], duration: seconds, countUp: countUp)
    }

    /// Finish every session whose deadline already passed. `finish(at:)` ends the record at
    /// its true due instant (pauses excluded), so settling after a restart or a sleep/wake
    /// cycle never fabricates extra time. Repeats are no-ops: only active sessions qualify
    /// and rewards are keyed by session ID.
    @discardableResult func settleDueSessions() -> Int {
        var settled = 0
        for session in data.snapshot.sessions where session.active && session.remaining(at: now) == 0 {
            if finish(session.id) { settled += 1 }
            else if Date() >= settleRetryAt {
                // A failed write must not spin; retry at a bounded interval.
                settleRetryAt = Date().addingTimeInterval(30)
                scheduleSettleRetry()
            }
        }
        return settled
    }
    private func scheduleSettleRetry() {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled else { return }
            self?.settleDueSessions()
        }
    }
    /// One armed wake-up at most, at the next running session's deadline. Every save
    /// re-arms it, so pause/resume/finish stay exact. Only scheduled while the app is live.
    /// The settle itself always runs on a later main turn — never re-entrantly inside
    /// `save`, where an inner finish's write error could be cleared by the outer save.
    func scheduleSettle() {
        settleTask?.cancel()
        settleTask = nil
        guard loop != nil, let session = active, session.phase == .running else { return }
        let remaining = session.remaining(at: now)
        settleTask = Task { [weak self] in
            if remaining > 0 {
                try? await Task.sleep(nanoseconds: UInt64(remaining) * 1_000_000_000 + 60_000_000)
                guard !Task.isCancelled else { return }
            }
            self?.settleDueSessions()
        }
    }

    /// One-time rollback snapshot of an existing library. `preupgrade/` holds the original
    /// studio.json bytes plus hardlinked immutable originals (files/) and workspaces —
    /// staged in a same-volume temporary directory and published by a single rename, so a
    /// plain folder copy inside this directory rolls the whole library back. A qualified
    /// backup is reused and never overwritten; a 3.0-created library is skipped via the
    /// fresh marker. Failure throws: the caller pauses storage and leaves the old library
    /// untouched.
    private func preserveUpgradeSnapshot(original: Data) throws {
        let fm = FileManager.default
        let target = directory.appendingPathComponent("preupgrade", isDirectory: true)
        guard !fm.fileExists(atPath: target.appendingPathComponent("manifest.json").path),
              !fm.fileExists(atPath: directory.appendingPathComponent("fresh-30.marker").path) else { return }
        let staging = directory.appendingPathComponent(".preupgrade-staging", isDirectory: true)
        if fm.fileExists(atPath: staging.path) { try fm.removeItem(at: staging) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try original.write(to: staging.appendingPathComponent("studio.json"), options: .privateLibrary)
        var captured = ["studio.json"]
        for name in ["files", "workspaces"] {
            captured += try mirrorContents(directory.appendingPathComponent(name, isDirectory: true),
                                           into: staging.appendingPathComponent(name, isDirectory: true),
                                           prefix: name)
        }
        let manifest = try JSONSerialization.data(withJSONObject: [
            "capturedAt": Date().timeIntervalSince1970,
            "createdBy": "focusgarden-3.0",
            "studioBytes": original.count,
            "entries": captured,
        ] as [String: Any], options: [.sortedKeys])
        try manifest.write(to: staging.appendingPathComponent("manifest.json"), options: .privateLibrary)
        try fm.moveItem(at: staging, to: target)
    }

    /// Recursively mirrors a subtree into the snapshot: directories are recreated, files
    /// are hardlinked (the library only ever replaces files atomically, so the linked
    /// inode keeps the original bytes) with a copy fallback.
    private func mirrorContents(_ source: URL, into dest: URL, prefix: String) throws -> [String] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDir) else { return [] }
        var captured: [String] = []
        if isDir.boolValue {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            for entry in try fm.contentsOfDirectory(atPath: source.path) where !entry.hasPrefix(".") {
                captured += try mirrorContents(source.appendingPathComponent(entry),
                                               into: dest.appendingPathComponent(entry),
                                               prefix: prefix + "/" + entry)
            }
        } else {
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            do { try fm.linkItem(at: source, to: dest) }
            catch { try fm.copyItem(at: source, to: dest) }
            captured.append(prefix)
        }
        return captured
    }
}
