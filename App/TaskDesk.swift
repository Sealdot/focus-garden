#if os(macOS)
import AppKit
import Combine

@MainActor protocol TaskStatusReading: AnyObject {
    func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void)
    func close()
}

/// One connection per user-initiated read or active watch. Late replies never
/// reach a different watch. The last passive task watch releases its reader.
@MainActor final class StatusClient: TaskStatusReading {
    private var connection: NSXPCConnection?
    private var pending: [UUID: (StatusResult) -> Void] = [:]

    func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
        guard let bundle = Bundle.main.bundleIdentifier,
              let data = try? JSONEncoder().encode(request) else { reply(.unavailable); return }
        if connection == nil {
            let link = NSXPCConnection(serviceName: bundle + ".status")
            link.remoteObjectInterface = NSXPCInterface(with: GardenStatusAPI.self)
            link.resume()
            connection = link
        }
        let id = UUID()
        pending[id] = reply
        let finish: (StatusResult) -> Void = { [weak self] result in
            DispatchQueue.main.async { self?.pending.removeValue(forKey: id)?(result) }
        }
        guard let remote = connection?.remoteObjectProxyWithErrorHandler({ _ in finish(.unavailable) })
                as? GardenStatusAPI else { finish(.unavailable); return }
        remote.read(data) { response in
            finish((try? JSONDecoder().decode(StatusResult.self, from: response)) ?? .unavailable)
        }
        let timeout: TimeInterval
        if case .ask = request { timeout = 95 } else { timeout = 28 }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.pending.removeValue(forKey: id)?(.unavailable)
        }
    }

    func close() {
        pending.removeAll()
        connection?.invalidate()
        connection = nil
    }
}

extension CodexTurn {
    var caption: String {
        switch state {
        case .running: return tr("进行中", "Running")
        case .unconfirmed: return tr("还没收到回复", "Awaiting update")
        case .done: return tr("这轮已结束，请看结果", "Result ready")
        case .stopped: return tr("任务已中断", "Interrupted")
        case .failed: return tr("任务失败", "Task failed")
        }
    }
    var detail: String { started.formatted(date: .abbreviated, time: .shortened) + " · " + shortID }
}

@MainActor final class TaskDesk: ObservableObject {
    static let shared = TaskDesk()
    enum Page { case home, waiting, choose, review, ask, usage }
    struct Round {
        let started = Date()
        let scope: String
        let session: String?
        let project: String
        var turn: CodexTurn?
        var check = ""
        var checked = false
        var draft = ""
        var next = ""
    }

    @Published private(set) var round: Round?
    @Published private(set) var page = Page.home
    @Published private(set) var pending = false
    @Published private(set) var disconnected = false
    @Published private(set) var busy = false
    @Published private(set) var rows = [CodexTurn]()
    @Published private(set) var usage: [CodexWindow]?
    @Published private(set) var issue: String?
    @Published var linkText = ""
    @Published var muted = false {
        didSet {
            LibraryProfile.defaults.set(muted, forKey: "garden.task.silent")
            if muted { bubbles.dismiss() }
        }
    }
    private let reads = StatusClient()
    private let monitor: TaskStatusReading
    private var watch = UUID()
    private var scheduled: Task<Void, Never>?
    private let bubbles = DeskBubble()
    private var libraryWatch: AnyCancellable?
    var isWaiting: Bool { round != nil }
    var showsCard: Bool { page != .home && isWaiting }
    var working: Bool { round?.turn != nil && round?.turn?.state.terminal == false && !disconnected }
    var onReport: (() -> Void)?

    init(monitor: TaskStatusReading? = nil) {
        self.monitor = monitor ?? StatusClient()
        muted = LibraryProfile.defaults.bool(forKey: "garden.task.silent")
    }

    func attach(_ studio: Studio) {
        libraryWatch = studio.$data.map { [$0.identity?.key ?? "", $0.spaceID ?? ""] }
            .removeDuplicates().dropFirst().sink { [weak self] _ in self?.finish() }
    }

    private func scope(_ studio: Studio) -> String {
        studio.systemLibraryID + "/" + (studio.active?.projectID ?? studio.selected?.id ?? "")
    }

    func begin(_ studio: Studio) {
        if round == nil {
            round = Round(scope: scope(studio), session: studio.active?.id,
                          project: studio.selected?.name ?? tr("日常", "Everyday"))
        }
        go(pending ? .review : .waiting)
    }

    func go(_ target: Page) {
        reads.close()
        busy = false
        rows = []
        usage = nil
        issue = nil
        page = target
    }

    // The paw opens the summary. A specific bubble still goes straight to
    // its own message. Neither path resets notes or changes a running timer.
    func openHome() {
        bubbles.dismiss()
        WaitingGuide.shared.visible = false
        LiveInbox.shared.visible = false
        if page != .home { go(.home) }
    }

    func openMenu(inbox suppliedInbox: LiveInbox? = nil) {
        let inbox = suppliedInbox ?? LiveInbox.shared
        bubbles.dismiss()
        if WaitingGuide.shared.visible || inbox.visible { return }
        if inbox.badge > 0 && (!pending || inbox.top?.kind == .decision) {
            inbox.open()
        } else if pending { go(.review) }
        else if page == .home && round != nil { go(.waiting) }
    }

    func finish() {
        detach()
        round = nil
        linkText = ""
        go(.home)
    }

    func detach() {
        watch = UUID()
        scheduled?.cancel()
        scheduled = nil
        monitor.close()
        disconnected = false
        pending = false
        round?.turn = nil
        bubbles.dismiss()
    }

    func update<Value>(_ key: WritableKeyPath<Round, Value>, _ value: Value) {
        round?[keyPath: key] = value
    }

    func inspect(_ request: StatusRequest) {
        guard !busy, round != nil else { return }
        busy = true
        issue = nil
        rows = []
        usage = nil
        reads.read(request) { [weak self] result in
            guard let self else { return }
            self.reads.close()
            self.busy = false
            switch result {
            case .turns(let tasks):
                self.rows = tasks
                if tasks.isEmpty { self.issue = tr("没找到近期任务，可以粘贴对话链接。", "No recent tasks. Paste a local chat link.") }
            case .usage(let windows): self.usage = windows
            case .missingCLI: self.issue = tr("未找到 Codex 客户端或命令行工具。仍可以只计时。", "Codex not found. Manual waiting still works.")
            case .notFound: self.issue = tr("找不到这轮任务，请检查本机对话。", "Turn not found. Check the local chat.")
            case .noChatGPT: self.issue = tr("未确认 ChatGPT 登录。请在 Codex 中检查账号。", "Check your ChatGPT sign-in in Codex.")
            case .jobs, .activity, .signals, .configured, .sample, .unavailable, .inspection, .needsDirectoryReview, .offer, .answer, .context, .expired, .unsupported, .exhausted: self.issue = tr("暂时连不上 Codex。可稍后重试或手动等。", "Codex unavailable. Retry later or wait manually.")
            }
        }
    }

    static func threadID(_ value: String) -> UUID? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: text) { return id }
        guard let url = URL(string: text), url.scheme == "codex", url.host == "threads",
              url.pathComponents.count == 2 else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    func inspectLink() {
        guard let id = Self.threadID(linkText) else {
            issue = tr("请粘贴 codex://threads/… 链接或对话 ID。", "Paste a codex://threads/… link or thread ID.")
            return
        }
        inspect(.turn(thread: id, turn: nil))
    }

    func select(_ selected: CodexTurn) {
        guard round != nil else { return }
        detach()
        linkText = ""
        round?.turn = selected
        go(selected.state.terminal ? .review : .waiting)
        if !selected.state.terminal { poll(selected, delay: 0) }
    }

    private func poll(_ turn: CodexTurn, delay: UInt64) {
        scheduled?.cancel()
        let identity = watch
        scheduled = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.monitor.read(.turn(thread: turn.thread, turn: turn.id)) { [weak self] result in
                guard let self, self.watch == identity, self.working else { return }
                guard case .turns(let tasks) = result, tasks.count == 1, let next = tasks.first,
                      next.thread == turn.thread, next.id == turn.id else {
                    self.disconnected = true
                    self.monitor.close()
                    return
                }
                self.receive(next)
                if self.working { self.poll(next, delay: 8) }
            }
        }
    }

    func receive(_ next: CodexTurn) {
        guard let old = round?.turn, old.id == next.id, old.thread == next.thread,
              !old.state.terminal, !disconnected else { return }
        if old.state != next.state { round?.turn = next }
        guard next.state.terminal else { return }
        monitor.close()
        pending = true
        onReport?()
    }

    func retry() {
        guard disconnected, let turn = round?.turn else { return }
        disconnected = false
        poll(turn, delay: 0)
    }

    func returnToFocus(_ studio: Studio, resume: Bool) {
        guard let round else { return }
        if resume {
            guard let id = round.session, studio.active?.id == id, scope(studio) == round.scope,
                  studio.active?.phase != .paused || studio.resume(id) else {
                issue = tr("这轮专注已变化，请回到计时查看。", "This focus changed. Check the timer.")
                return
            }
        }
        if !round.next.trimmed.isEmpty {
            LibraryProfile.defaults.set(round.next.trimmed, forKey: "garden.task.next." + round.scope)
        }
        finish()
    }

    func nextStep(_ studio: Studio) -> String? {
        LibraryProfile.defaults.string(forKey: "garden.task.next." + scope(studio))
    }

    func clearNext(_ studio: Studio) {
        LibraryProfile.defaults.removeObject(forKey: "garden.task.next." + scope(studio))
        objectWillChange.send()
    }

    static func compose(_ text: String) -> URL? {
        guard !text.trimmed.isEmpty, text.utf8.count <= 1800 else { return nil }
        var link = URLComponents()
        link.scheme = "codex"
        link.host = "new"
        link.queryItems = [URLQueryItem(name: "prompt", value: text)]
        link.percentEncodedQuery = link.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return link.url
    }

    func openCodex(_ url: URL?) {
        guard let url, let app = NSWorkspace.shared.urlForApplication(toOpen: url),
              Bundle(url: app)?.bundleIdentifier == "com.openai.codex" else {
            issue = tr("未找到 Codex 桌面端。文字还在这里。", "Codex desktop not found. Your text is still here.")
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { [weak self] _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { self?.issue = tr("打开失败，文字已保留。", "Could not open Codex. Draft retained.") }
        }
    }

    func petGreeting(cup: Bool) {
        guard MenuPresentation.shared.popover?.isShown != true else { return }
        if !cup && !pending && LiveInbox.shared.badge == 0 &&
            (isWaiting || !LiveInbox.shared.feed.running.isEmpty || WaitingGuide.shared.prefs.frontier == true) {
            bubbles.present(.chat, desk:self)
        } else {
            bubbles.present(cup ? .cup : .hello, desk:self)
        }
    }

    func report() {
        guard !muted, pending, MenuPresentation.shared.popover?.isShown != true else { return }
        bubbles.present(.report, desk: self)
    }

    func previewAlert() -> Bool {
        guard !muted else { return false }
        return bubbles.present(.preview, desk: self)
    }

    func reportAutomatic(_ alert: TaskAlert) {
        guard !muted, MenuPresentation.shared.popover?.isShown != true else { return }
        bubbles.present(.automatic, desk: self, alert: alert)
    }

    func invite(personal: Bool, question: String? = nil, story: FrontierStory? = nil) -> Bool {
        guard !muted, !pending else { return false }
        return bubbles.present(personal ? .interest : .invitation, desk: self, question: question, story: story)
    }

    func suggest(_ tip: FeatureTip) -> Bool {
        guard !muted, !pending, LiveInbox.shared.badge == 0 else { return false }
        return bubbles.present(.suggestion, desk: self, tip: tip)
    }

    @discardableResult func computerNotice(_ text: String, queue: Bool = false) -> Bool {
        guard !muted, !pending, LiveInbox.shared.badge == 0, MenuPresentation.shared.popover?.isShown != true else { return false }
        return bubbles.present(queue ? .queue : .computer, desk: self, question: text)
    }

    func requestDecision(_ job: GateJob, reason: String) -> Bool {
        guard ComputerCare.screenAvailable, MenuPresentation.shared.popover?.isShown != true else { return false }
        let text = job.tool.rawValue + " · " + job.displayProject + "\n" + job.taskTitle + "\n" + reason
        return bubbles.present(.queue, desk: self, question: text, decision: job.id)
    }

    func dismissBubble() { bubbles.dismiss() }
}
#endif
