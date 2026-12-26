#if os(macOS)
import AppKit
import Combine
import CryptoKit

/// One optional label per eligible project invitation or chosen task.
/// No title, note or user-entered topic on the desktop. Only send() asks a model.
@MainActor final class WaitingGuide: ObservableObject {
    static let shared = WaitingGuide()
    @Published var visible = false
    @Published var prefs = WaitingPreferences() {
        didSet {
            if prefs.enabled != oldValue.enabled { updateInvitations() }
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
    @Published private(set) var answer = ""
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

    init(defaults: UserDefaults = LibraryProfile.defaults, client: (() -> TaskStatusReading)? = nil) {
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
        guard prefs.enabled else {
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
        discard()
        pins = [:]
        visible = false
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
        guard prefs.enabled, let studio else { return }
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
        let urgent = inbox.feed.updates.contains { $0.kind == .decision || now.timeIntervalSince($0.time) < 90 }
        let busy = desk.pending || desk.muted || urgent || pet.panelHidden || pet.mouseThrough ||
            pet.environment == .meeting || studio.active?.phase == .running ||
            MenuPresentation.shared.popover?.isShown == true || visible || self.busy || !reply.isEmpty || preview != nil
        guard gate.ready(now: now, began: target.started, idle: DesktopCompanion.inputIdle, allowed: prefs.enabled,
                         quietUntil: prefs.quietUntil, last: prefs.last, busy: busy),
              let session = CGSessionCopyCurrentDictionary() as? [String:Any],
              session["CGSSessionScreenIsLocked"] as? Bool != true,
              session["kCGSSessionOnConsoleKey"] as? Bool != false,
              CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
        let pool = prefs.candidates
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

    func open(_ studio: Studio, invited: Bool = false) {
        self.studio = studio
        if key == nil { load(studio.systemLibraryID) }
        visible = true
        let rows = choices
        gate.observe(Set(rows.map(\.id)), now: Date())
        gate.consumed()
        let selection = invited && prefs.enabled ? invitation : nil
        invitation = nil
        let target = rows.first { $0.id == selection?.id } ?? rows.first ?? .init(
            id: "free-" + (studio.selected?.id ?? ""), source: nil, session: nil, started: Date())
        if !reply.isEmpty || preview != nil || busy || !answer.isEmpty { return }
        if !invited, let work, rows.contains(where: { $0.id == work.id }) || work.id == target.id { return }
        choose(target, topic: selection?.topic)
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

    func personal(_ topic: String? = nil) {
        let old = idea?.topic
        reset()
        work?.label = nil
        let pool = prefs.candidates
        guard let chosen = topic ?? (pool.isEmpty ? nil : pool[index % pool.count]) else { return }
        index += 1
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
        if let previous = idea?.topic {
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
        cancel()
        answer = ""
        reply = ""
        check = ""
        idea = nil
    }

    func cancel() {
        expiry?.cancel()
        expiry = nil
        chat?.close()
        chat = nil
        issue = ""
        busy = false
        sending = false
        preview = nil
        offer = nil
    }

    var canPrepare: Bool {
        guard !busy, work != nil, let idea else { return false }
        return (!idea.openEnded && answer.isEmpty) || !reply.trimmed.isEmpty
    }

    func prepare() {
        guard canPrepare, let work, let idea else { return }
        var shown = idea
        shown.check = idea.topic == nil ? check : ""
        let prompt = answer.isEmpty ? reply : tr("上一条回答：", "Previous answer: ") + String(answer.prefix(450)) + "\n" + reply
        let extra = prefs.style?.instruction.map { "\n" + $0 } ?? ""
        let draft = preview ?? (shown.preview(work: work, reply: prompt) + extra)
        prepareOnce(draft)
    }

    /// Preview only. No project metadata, remembered interests or hidden context
    /// are appended to drafts supplied by the computer care panel.
    func prepareOnce(_ draft: String) {
        guard !busy else { return }
        cancel()
        // Cancelling a follow-up should bring the previous answer back.
        preview = draft
        let client = makeClient()
        chat = client
        busy = true
        client.read(.prepareChat) { [weak self, weak client] result in
            guard let self, let client, self.chat === client else { return }
            self.busy = false
            if case .offer(let ticket) = result {
                self.offer = ticket
                self.expiry = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 175_000_000_000)
                    guard !Task.isCancelled, self?.offer == ticket else { return }
                    self?.fail(.expired)
                }
            } else { self.fail(result) }
        }
    }

    static let maxBytes = 3200
    var excessBytes: Int { max(0, (preview?.utf8.count ?? 0) - Self.maxBytes) }

    var canSend: Bool {
        guard let preview else { return false }
        return offer != nil && !busy && excessBytes == 0 &&
            !preview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func send() {
        guard canSend, let draft = preview, let client = chat, let offer else { return }
        self.offer = nil
        expiry?.cancel()
        busy = true
        sending = true
        client.read(.ask(ticket: offer.ticket, preview: draft)) { [weak self, weak client] result in
            guard let self, let client, self.chat === client else { return }
            if case .answer(let text) = result {
                self.cancel()
                self.answer = text
                self.reply = ""
            } else { self.fail(result) }
        }
    }

    private func fail(_ result: StatusResult) {
        let saved = preview
        cancel()
        preview = saved
        switch result {
        case .exhausted: issue = tr("订阅额度不足。可以先保留草稿。", "No allowance left. Keep the draft for later.")
        case .expired: issue = tr("确认已过期，请重新检查。", "Confirmation expired. Check again.")
        case .missingCLI, .noChatGPT: issue = tr("请先在本机 Codex 登录 ChatGPT。", "Sign into ChatGPT in local Codex.")
        case .unsupported: issue = tr("本机版本无法隔离工具，请复制问题。", "Tool isolation unavailable. Copy the question.")
        default: issue = tr("未能确认结果。草稿已保留，不会自动重发。", "No confirmed result. Draft kept. No auto-retry.")
        }
    }
}
#endif
