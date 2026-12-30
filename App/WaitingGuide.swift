#if os(macOS)
import AppKit
import Combine
import CryptoKit

/// One optional label per eligible project invitation or chosen task.
/// No task title, note or private interest on the desktop. Model requests
/// always start with a user action, independent of the public news reader.
@MainActor final class WaitingGuide: ObservableObject {
    static let shared = WaitingGuide()
    @Published var visible = false
    @Published var prefs = WaitingPreferences() {
        didSet {
            if prefs.frontier != oldValue.frontier || prefs.enabled != oldValue.enabled {
                if oldValue.frontier == true && prefs.frontier != true { clearFeed() }
                updateInvitations()
            }
            guard let key, let data = try? JSONEncoder().encode(prefs) else { return }
            defaults.set(data, forKey: key)
        }
    }
    @Published private(set) var work: WaitingWork?
    @Published private(set) var idea: WaitingIdea?
    @Published private(set) var pins: [String:String] = [:]
    @Published var check = ""
    @Published var reply = ""
    @Published var preview: String?
    @Published private(set) var offer: ChatOffer?
    struct Exchange: Identifiable {
        let id = UUID()
        let question: String
        let answer: String
    }
    @Published private(set) var exchanges = [Exchange]()
    var answer: String { exchanges.last?.answer ?? "" }
    // A bookmark belongs to this transcript only. Scrolling shouldn't redraw
    // the rest of the menu or write to the library.
    var readingProgress: CGFloat?
    var canResume: Bool {
        !exchanges.isEmpty || story != nil || busy || preview != nil || !reply.trimmed.isEmpty
    }
    @Published private(set) var story: FrontierStory?
    @Published private(set) var asking = false
    @Published private(set) var linkFailed = false
    // Session-only. Seen IDs used for push deduplication are deliberately separate.
    @Published private var recommendations = [FrontierStory]()
    @Published private var opened = Set<String>()
    var recentStories: [FrontierStory] { recommendations.filter { $0.recent(at: Date()) } }
    func wasOpened(_ item: FrontierStory) -> Bool { opened.contains(item.id) }

    func clearRecent() {
        recommendations.removeAll()
        opened.removeAll()
    }

    func revisit(_ item: FrontierStory) {
        guard !busy, recentStories.contains(item) else { return }
        if story != item { show(item) }
    }

    func startQuestion() {
        guard story != nil else { return }
        asking = true
    }

    func openedSource(_ item: FrontierStory, accepted: Bool) {
        guard recentStories.contains(item) || story == item else { return }
        if accepted { opened.insert(item.id) }
        if story == item { linkFailed = !accepted }
    }

    @Published private(set) var readingNews = false
    @Published private(set) var newsIssue: String?
    private let fetchNews: FrontierNews.Fetch
    private var feedTask: Task<Void, Never>?
    private var stories = [FrontierStory]()
    private var refreshAfter = Date.distantPast
    private var newsFailed = false
    private var invitedStory: FrontierStory?
    @Published private(set) var issue = ""
    @Published private(set) var busy = false
    @Published private(set) var sending = false
    @Published private(set) var loading = false
    private var variant = 0
    private var index = 0
    private var key: String?
    private var gate = WaitGate()
    private var invitation: (id: String, topic: String?)?
    private weak var studio: Studio?
    private let defaults: UserDefaults
    private let makeClient: () -> TaskStatusReading
    private var invitationRead: TaskStatusReading?
    private var context: TaskStatusReading?
    private var chat: TaskStatusReading?
    private var timer: Task<Void, Never>?
    private var observer: AnyCancellable?
    private var expiry: Task<Void, Never>?

    init(defaults: UserDefaults = LibraryProfile.defaults,
         news: @escaping FrontierNews.Fetch = { try await FrontierNews.fetch() },
         client: (() -> TaskStatusReading)? = nil) {
        fetchNews = news
        self.defaults = defaults
        makeClient = client ?? { StatusClient() }
    }

    func start(_ studio: Studio) {
        self.studio = studio
        observer = studio.$data.map { $0.identity?.key ?? $0.spaceID ?? "unbound" }
            .removeDuplicates().sink { [weak self] scope in self?.load(scope) }
        updateInvitations()
    }

    private func updateInvitations() {
        guard prefs.invites else {
            timer?.cancel()
            timer = nil
            invitationRead?.close()
            invitationRead = nil
            invitation = nil
            return
        }
        #if !ACCEPTANCE
        guard observer != nil, timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
        #endif
    }

    func load(_ scope: String) {
        invitationRead?.close()
        invitationRead = nil
        clearFeed()
        discard()
        pins = [:]
        visible = false
        showNewsList = false
        invitation = nil
        gate = WaitGate()
        let name = "garden.companion.v1." + scope
        key = name
        let saved = defaults.data(forKey: name)
        var profile = saved.flatMap { try? JSONDecoder().decode(WaitingPreferences.self, from: $0) } ?? WaitingPreferences()
        if defaults.bool(forKey: "garden.companion.setupOnce") {
            if saved == nil {
                profile.enabled = true
                profile.labels = true
                for topic in defaults.stringArray(forKey: "garden.companion.seed") ?? [] { profile.add(topic) }
            }
            defaults.removeObject(forKey: "garden.companion.seed")
            defaults.removeObject(forKey: "garden.companion.setupOnce")
        }
        prefs = profile
    }

    var choices: [WaitingWork] {
        let desk = TaskDesk.shared, inbox = LiveInbox.shared
        var rows = inbox.feed.running.filter { inbox.errors[$0.source.rawValue] == nil }.map {
            WaitingWork(id: $0.id, source: $0.source, session: $0.session, started: $0.started)
        }
        if let r = desk.round, !desk.pending, !desk.disconnected {
            let session = r.turn?.thread.uuidString.lowercased()
            let id = session.flatMap { s in r.turn.map { "Codex/" + s + "/" + $0.id.uuidString.lowercased() } }
            rows.removeAll { $0.id == id }
            rows.insert(.init(id: id ?? "manual-\(r.started.timeIntervalSince1970)",
                              source: session == nil ? nil : .codex, session: session,
                              started: r.turn?.started ?? r.started, manual: true, note: r.check), at: 0)
        }
        return rows
    }

    private func tick(prepared: WaitingWork? = nil) {
        guard prefs.invites, let studio else { return }
        let inbox = LiveInbox.shared, desk = TaskDesk.shared, pet = DesktopCompanion.shared
        let now = Date()
        let rows = choices.filter { row in
            guard let source = row.source else { return row.manual }
            return row.manual || (now.timeIntervalSince(inbox.checked[source.rawValue] ?? .distantPast) < 45 &&
                inbox.feed.running.contains { $0.id == row.id && now.timeIntervalSince($0.changed) < 3600 })
        }
        gate.observe(Set(rows.map(\.id)), now: now)
        let batch = rows.map { SHA256.hash(data: Data($0.id.utf8)).prefix(12).map { String(format:"%02x",$0) }.joined() }.sorted()
        if !rows.isEmpty {
            if !Set(batch).isDisjoint(with: prefs.recentBatch ?? []) { gate.consumed() }
            if gate.invited && prefs.recentBatch != batch { prefs.recentBatch = batch }
        }
        guard let target = rows.first(where: { now.timeIntervalSince($0.started) >= 300 }) else { return }
        let urgent = inbox.feed.unread.contains { $0.kind == .decision || now.timeIntervalSince($0.time) < 90 }
        let busy = desk.pending || desk.muted || urgent || pet.panelHidden || pet.mouseThrough ||
            pet.environment == .meeting || studio.active?.phase == .running ||
            MenuPresentation.shared.popover?.isShown == true || visible || self.busy || !reply.isEmpty ||
            !check.isEmpty || !answer.isEmpty || preview != nil || readingNews
        guard gate.ready(now: now, began: target.started, idle: DesktopCompanion.inputIdle, allowed: prefs.invites,
                         quietUntil: prefs.quietUntil, last: prefs.last, busy: busy),
              let session = CGSessionCopyCurrentDictionary() as? [String:Any],
              session["CGSSessionScreenIsLocked"] as? Bool != true,
              session["kCGSSessionOnConsoleKey"] as? Bool != false,
              CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
        // Return through the full idle/quiet gate after the network completes.
        // Do not read a task label or call a model to choose a story.
        if inviteFrontier(at: now, target: target.id, batch: batch, present: {
            desk.invite(personal: true, story: $0)
        }) { return }
        guard prefs.enabled, answer.isEmpty else { return }
        let pool = prefs.candidates.filter { prefs.frontier != true || !WaitingPreferences.isAI($0) }
        let topic = prefs.rotation % 2 == 1 && !pool.isEmpty ? pool[(prefs.rotation / 2) % pool.count] : nil
        guard invitationRead == nil, prepared == nil || prepared?.id == target.id else { return }
        if topic == nil, prefs.labels, prepared == nil, let source = target.source, let id = target.session {
            let reader = makeClient()
            invitationRead = reader
            reader.read(.context(source, session:id)) { [weak self, weak reader] result in
                guard let self, let reader, reader === self.invitationRead else { return }
                self.invitationRead = nil
                reader.close()
                var record = target
                if case .context(let label) = result { record.label = label }
                // Re-evaluate focus, foreground, permission and all urgent events after the async read.
                self.tick(prepared: record)
            }
            return
        }
        var question: String?
        if topic == nil, let row = prepared, prefs.labels {
            let reminder = row.projectKey.flatMap { prefs.reminders[$0] }
            let suggestion = WaitingIdea.project(row, reminder:reminder, variant:0)
            question = reminder == nil ? suggestion.publicQuestion :
                tr("上次留的验收提醒，这轮还适用吗？", "Still want to use the last check for this work?")
        }
        guard desk.invite(personal: topic != nil, question: question) else { return }
        prefs.recentBatch = batch
        invitedStory = nil
        invitation = (target.id, topic)
        gate.consumed()
        prefs.last = now
        prefs.rotation += 1
    }

    func quiet(today: Bool) {
        prefs.quietUntil = today ? Calendar.current.date(byAdding: .day, value: 1,
                                                        to: Calendar.current.startOfDay(for: Date())) : nil
        if today { TaskDesk.shared.dismissBubble() }
    }

    var showNewsList = false
    func openNews(_ studio: Studio) {
        self.studio = studio
        if key == nil { load(studio.systemLibraryID) }
        if work == nil {
            work = WaitingWork(id: "news", source: nil, session: nil, started: Date())
            suggest()
        }
        showNewsList = preview == nil && !busy
        visible = true
    }

    // A bubble can outlive the invitation that created it. Bind by item,
    // never advance the feed or overwrite another draft when it is clicked.
    func selectInvitation(_ item: FrontierStory, in studio: Studio, ask: Bool) -> Bool {
        guard item.recent(at: Date()), recentStories.contains(item) || story == item else { return false }
        self.studio = studio
        if item != story {
            guard reply.isEmpty, preview == nil, !busy, !readingNews, answer.isEmpty, check.isEmpty else {
                if ask { openNews(studio) }
                return false
            }
            if work == nil {
                work = WaitingWork(id: "news", source: nil, session: nil, started: Date())
            }
            show(item)
        }
        if invitedStory == item { invitation = nil; invitedStory = nil }
        if ask { startQuestion() }
        visible = ask
        return true
    }

    func open(_ studio: Studio, invited: Bool = false) {
        self.studio = studio
        if key == nil { load(studio.systemLibraryID) }
        visible = true
        let rows = choices
        gate.observe(Set(rows.map(\.id)), now: Date())
        gate.consumed()
        let selection = invited && prefs.invites ? invitation : nil
        let feature = selection != nil && prefs.frontier == true ? invitedStory : nil
        let invitedStoryToResume = recentStories.first { $0 == invitedStory && $0.fresh(at: Date()) }
        invitedStory = nil
        invitation = nil
        let target = rows.first { $0.id == selection?.id } ?? rows.first ?? .init(
            id: "free-" + (studio.selected?.id ?? ""), source: nil, session: nil, started: Date())
        if !reply.isEmpty || preview != nil || busy || readingNews { return }
        if !answer.isEmpty || !check.isEmpty { return }
        if let feature, feature.recent(at: Date()) {
            work = target
            show(feature)
            return
        }
        if !invited, let work, rows.contains(where: { $0.id == work.id }) || work.id == target.id {
            if let story {
                if story.fresh(at: Date()) && Date() < refreshAfter { return }
            } else if prefs.frontier != true { return }
        }
        if !invited && prefs.frontier == true {
            work = target
            if let missed = invitedStoryToResume { show(missed) }
            else { readFrontier() }
        } else {
            choose(target, topic: selection?.topic)
        }
    }

    func choose(_ row: WaitingWork, topic: String? = nil) {
        discard()
        work = row
        if let topic { personal(topic); return }
        project()
    }

    func project() {
        reset()
        variant = 0
        guard var row = work else { return }
        if !prefs.labels { row.label = nil; work = row; suggest(); return }
        if let source = row.source, let session = row.session {
            let reader = makeClient()
            context = reader
            loading = true
            reader.read(.context(source, session: session)) { [weak self, weak reader] result in
                guard let self, let reader, self.context === reader, self.work?.id == row.id, self.prefs.labels else { return }
                self.context = nil
                reader.close()
                self.loading = false
                if case .context(let label) = result { row.label = label }
                self.work = row
                self.suggest()
            }
        } else {
            if let studio {
                let scope = row.manual ? TaskDesk.shared.round?.scope : studio.selected.map { studio.systemLibraryID + "/" + $0.id }
                if let scope {
                    let hash = SHA256.hash(data: Data(scope.utf8)).map { String(format:"%02x", $0) }.joined()
                    row.label = WorkLabel(project: row.manual ? TaskDesk.shared.round?.project ?? "" : studio.selected?.name ?? "",
                                          title: "", scope: hash)
                }
            }
            work = row
            suggest()
        }
    }

    private func suggest() {
        guard let row = work else { return }
        idea = .project(row, reminder: row.projectKey.flatMap { prefs.reminders[$0] }, variant: variant)
        // A generated check is only a suggestion in the note editor. Don't
        // include it in an ordinary chat or treat it as an unsaved draft.
        check = ""
    }

    private func clearFeed() {
        feedTask?.cancel()
        feedTask = nil
        stories = []
        clearRecent()
        refreshAfter = .distantPast
        newsFailed = false
        invitedStory = nil
    }

    /// Called only once the normal waiting, idle, mute and batch gates pass.
    /// Keep the exact story attached to the bubble until it is opened.
    func inviteFrontier(at now: Date, target: String, batch: [String], present: (FrontierStory) -> Bool) -> Bool {
        guard prefs.frontier == true else { return false }
        if now >= refreshAfter {
            fetchStories()
            return true
        }
        // When only one publisher has fresh matches, skip another push for
        // twelve hours. Manual reading and explicit history stay available.
        let blocked = now.timeIntervalSince(prefs.lastNewsInvite ?? .distantPast) < 12 * 3600
            ? prefs.lastNewsPublisher : nil
        guard let item = unseenStory(at: now, excluding: blocked) else { return false }
        guard present(item) else { return true }
        prefs.lastNewsInvite = now
        prefs.lastNewsPublisher = item.source.publisher
        invitedStory = item
        remember(item)
        prefs.recentBatch = batch
        invitation = (target, nil)
        gate.consumed()
        prefs.last = now
        return true
    }

    func unseenStory(at now: Date, excluding publisher: String? = nil) -> FrontierStory? {
        let seen = Set(prefs.seenStories ?? []).union(recommendations.map(\.id))
        let candidates = stories.filter {
            $0.fresh(at: now) && $0.source.publisher != publisher && !seen.contains($0.id)
        }
        let previous = recommendations.prefix(2).map { $0.source.publisher }
        return FrontierNews.pick(candidates, after: previous.isEmpty ? prefs.recentPublishers ?? [] : previous,
                                 angle: recommendations.first?.angle)
    }

    private func remember(_ item: FrontierStory) {
        recommendations = [item] + recentStories.filter { $0.id != item.id }.prefix(7)
        opened.formIntersection(recommendations.map(\.id))
        guard prefs.frontier == true else { return }
        prefs.recentPublishers = [item.source.publisher] + (prefs.recentPublishers ?? []).prefix(1)
        var seen = prefs.seenStories ?? []
        guard !seen.contains(item.id) else { return }
        seen.append(item.id)
        prefs.seenStories = Array(seen.suffix(80))
    }

    private func fetchStories() {
        guard feedTask == nil else { return }
        let fetch = fetchNews
        feedTask = Task { [weak self] in
            let result = try? await fetch()
            guard !Task.isCancelled, let self else { return }
            let now = Date()
            self.feedTask = nil
            self.newsFailed = result == nil
            if let result { self.stories = FrontierNews.ranked(result, now: now) }
            self.refreshAfter = now.addingTimeInterval(result == nil ? 900 : 3600)
            if self.readingNews { self.displayNews() }
            else if self.prefs.frontier == true { self.tick() }
        }
    }

    func findAnotherStory() {
        guard !busy else { return }
        if let item = unseenStory(at: Date()) { show(item) }
        else { readFrontier(refresh: true) }
    }

    func readFrontier(refresh: Bool = false) {
        guard !busy, work != nil else { return }
        reset()
        work?.label = nil
        readingNews = true
        if refresh || Date() >= refreshAfter { fetchStories() }
        else { displayNews() }
    }

    private func displayNews() {
        readingNews = false
        let now = Date()
        if let item = unseenStory(at: now) {
            show(item)
        } else {
            newsIssue = newsFailed
                ? tr("暂时连不上技术来源，稍后再试。", "Can’t reach the feeds. Try again later.")
                : tr("近 72 小时没有更多新文章，稍后再来看看。", "No more new stories from the past 72 hours.")
        }
    }

    private func show(_ item: FrontierStory) {
        reset()
        work?.label = nil
        story = item
        remember(item)
        idea = WaitingIdea(topic: tr("AI 前沿", "AI news"), question: item.angle.question,
                           check: "", reason: item.source.rawValue + " · " + item.dateLabel)
    }

    var hasNextStory: Bool {
        unseenStory(at: Date()) != nil || Date() >= refreshAfter
    }

    func personal(_ topic: String? = nil) {
        let old = idea?.topic
        reset()
        work?.label = nil
        let pool = prefs.candidates
        guard let chosen = topic ?? (pool.isEmpty ? nil : pool[index % pool.count]) else { return }
        index += 1
        if prefs.frontier == true && WaitingPreferences.isAI(chosen) { readFrontier(); return }
        variant = old == chosen ? variant + 1 : prefs.rotation / max(1, 2 * pool.count + 1)
        idea = .personal(chosen, variant: variant, preferred: prefs.preferred.contains(chosen))
    }

    func bridge(_ interest: String) {
        guard let idea, idea.topic == nil, prefs.topics.contains(interest) else { return }
        let current = check
        reset()
        self.idea = idea.connecting(interest)
        check = current.isEmpty ? idea.check : current
    }

    func another() {
        if story != nil {
            findAnotherStory()
        } else if let previous = idea?.topic {
            personal(prefs.candidates.dropFirst(index % max(1, prefs.candidates.count)).first(where: { $0 != previous })
                     ?? prefs.candidates.first(where: { $0 != previous }) ?? previous)
        } else {
            let previous = idea?.question
            reset()
            variant += 1
            suggest()
            if idea?.question == previous { variant += 1; suggest() }
        }
    }

    func pin(_ value: String? = nil) {
        let check = value ?? self.check
        guard let row = work, !check.isEmpty, choices.contains(where: { $0.id == row.id }) else { return }
        if row.manual {
            TaskDesk.shared.update(\.check, check)
            TaskDesk.shared.update(\.checked, false)
            work?.note = check
        }
        pins[row.id] = check
    }

    func forgetPin(_ id: String) { pins[id] = nil }

    func revoke(_ source: WatchSource) {
        invitationRead?.close()
        invitationRead = nil
        invitation = nil
        pins = pins.filter { !$0.key.hasPrefix(source.rawValue + "/") }
        if work?.source == source { discard(); visible = false }
    }

    func discard() {
        reset()
        work = nil
        variant = 0
    }

    private func reset() {
        context?.close()
        context = nil
        loading = false
        if readingNews {
            feedTask?.cancel()
            feedTask = nil
        }
        readingNews = false
        story = nil
        asking = false
        linkFailed = false
        newsIssue = nil
        cancel()
        readingProgress = nil
        exchanges.removeAll()
        reply = ""
        check = ""
        idea = nil
    }

    func stopWaiting() {
        guard sending else { return }
        let draft = preview, baseline = originalPreview
        cancel()
        originalPreview = baseline
        preview = draft
        issue = tr("已停止等待。问题可能已送达，不会自动重发。", "Stopped waiting. The message may have arrived. No automatic retry.")
    }

    private var originalPreview: String?
    var previewEdited: Bool { preview != nil && originalPreview != preview }

    func cancel() {
        requestID = UUID()
        expiry?.cancel()
        expiry = nil
        chat?.close()
        chat = nil
        issue = ""
        busy = false
        sending = false
        preview = nil
        originalPreview = nil
        offer = nil
    }

    var canPrepare: Bool {
        guard !busy, work != nil, let idea else { return false }
        return (story == nil && !idea.openEnded && answer.isEmpty) || !reply.trimmed.isEmpty
    }

    // Only a deliberate review can send project data, a note or a reminder.
    // A personal starter is never silently prepended to the user's own question.
    var needsReview: Bool {
        guard answer.isEmpty, idea?.topic == nil, let work else { return false }
        if !reply.trimmed.isEmpty && check.isEmpty { return false }
        return !work.project.isEmpty || !work.title.isEmpty || !check.isEmpty ||
            !work.note.isEmpty || work.projectKey.flatMap { prefs.reminders[$0] } != nil
    }

    private var question: String {
        if !reply.trimmed.isEmpty { return reply }
        return idea?.question ?? ""
    }

    var includesHistory: Bool {
        !exchanges.isEmpty && message() != message(withHistory: false)
    }

    private func message(withHistory: Bool = true) -> String {
        guard let work, var idea else { return "" }
        var lines = [String]()
        if needsReview {
            idea.check = check
            lines.append(idea.preview(work: work, reply: reply))
        } else {
            if let story {
                lines.append(story.material)
                lines.append(tr("\n我的问题", "\nMy question"))
            }
            lines.append(question)
        }
        if let style = prefs.style?.instruction { lines.append(style) }
        let body = lines.joined(separator: "\n")
        guard withHistory, !exchanges.isEmpty else { return body }

        // Drop older context first, never trim the user's current message.
        var available = Self.maxBytes - body.utf8.count
        var history = ""
        for turn in exchanges.suffix(2).reversed() {
            let prefix = tr("上一条回答：", "Previous answer: "), suffix = "\n"
            let previous = turn.question.isEmpty ? "" : tr("之前的问题：", "Previous question: ") +
                String(turn.question.prefix(100)) + "\n"
            let budget = available - (prefix + suffix + previous).utf8.count
            guard budget >= 60 else { break }
            var excerpt = String(turn.answer.prefix(450))
            while excerpt.utf8.count > budget { excerpt.removeLast() }
            let text = previous + prefix + excerpt + suffix
            history = text + history
            available -= text.utf8.count
        }
        return history + body
    }

    /// Called only by the visible Send / Explain button or its key equivalent.
    func post() {
        guard canPrepare, preview == nil, !FocusInput.composing else { return }
        if needsReview { prepare(); return }
        let text = message()
        guard text.utf8.count <= Self.maxBytes else { prepare(); return }
        begin(text, direct: question)
    }

    func prepare() {
        guard canPrepare else { return }
        prepareOnce(preview ?? message())
    }

    /// Computer care always reviews the exact text, with no hidden additions.
    func prepareOnce(_ draft: String) {
        guard !busy else { return }
        begin(draft, direct: nil)
    }

    private var requestID = UUID()

    private func begin(_ draft: String, direct: String?) {
        let baseline = originalPreview
        cancel()
        let id = requestID
        if direct == nil {
            originalPreview = baseline ?? draft
            preview = draft
        }
        let client = makeClient()
        chat = client
        busy = true
        client.read(.prepareChat) { [weak self, weak client] result in
            guard let self, let client, self.chat === client, self.requestID == id,
                  self.busy, !self.sending else { return }
            guard case .offer(let ticket) = result else { self.fail(result); return }
            if let direct {
                self.deliver(draft, question: direct, client: client, offer: ticket)
            } else {
                self.busy = false
                self.offer = ticket
                self.expiry = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 175_000_000_000)
                    guard !Task.isCancelled, self?.offer == ticket else { return }
                    self?.fail(.expired)
                }
            }
        }
    }

    static let maxBytes = 3200
    var excessBytes: Int { max(0, (preview?.utf8.count ?? 0) - Self.maxBytes) }
    var needsShortening: Bool { canPrepare && message().utf8.count > Self.maxBytes }

    var canSend: Bool {
        guard let preview else { return false }
        return offer != nil && !busy && excessBytes == 0 && !preview.trimmed.isEmpty
    }

    func send() {
        guard canSend, !FocusInput.composing, let draft = preview, let client = chat, let offer else { return }
        // Edited previews can contain private context. Don't replay it as history.
        deliver(draft, question: "", client: client, offer: offer)
    }

    private func deliver(_ text: String, question: String, client: TaskStatusReading, offer: ChatOffer) {
        let id = requestID
        self.offer = nil
        expiry?.cancel()
        busy = true
        sending = true
        client.read(.ask(ticket: offer.ticket, preview: text)) { [weak self, weak client] result in
            guard let self, let client, self.chat === client, self.requestID == id else { return }
            if case .answer(let answer) = result {
                self.cancel()
                self.readingProgress = nil
                self.exchanges = Array(self.exchanges.suffix(3)) + [Exchange(question: question, answer: answer)]
                self.reply = ""
            } else { self.fail(result) }
        }
    }

    private func fail(_ result: StatusResult) {
        let saved = preview, baseline = originalPreview
        cancel()
        originalPreview = baseline
        preview = saved
        switch result {
        case .exhausted: issue = tr("订阅额度不足。可以先保留草稿。", "No allowance left. Keep the draft for later.")
        case .expired: issue = tr("连接已过期，请重新检查账号。", "Session expired. Check your account.")
        case .missingCLI, .noChatGPT: issue = tr("请先在本机 Codex 登录 ChatGPT。", "Sign into ChatGPT in local Codex.")
        case .unsupported: issue = tr("本机版本无法隔离工具，可从预览中复制问题。", "No tool isolation. Copy your question from Review.")
        default: issue = tr("未能确认结果。草稿已保留，不会自动重发。", "No confirmed result. Draft kept. No auto-retry.")
        }
    }
}
#endif
