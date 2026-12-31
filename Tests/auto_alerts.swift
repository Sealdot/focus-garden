import Foundation
@testable import FocusGarden

@main @MainActor enum AutoAlertsTest {
    @MainActor final class TestSource: TaskStatusReading {
        var rows = [LocalTurn]()
        var approvals: [DecisionSignal]? = []
        var checksActivity = false
        var failRemoval = false
        var configured = [WatchSource]()
        private let owner = UUID()
        func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
            switch request {
            case .discover: reply(.activity(rows))
            case .configureDecisions(let source, let enabled):
                if !enabled && failRemoval { reply(.unavailable); return }
                configured.append(source)
                reply(.configured(enabled))
            case .inspect: reply(.inspection(.init(state: .registered, automatic: false)))
            case .decisions(_, let enabled):
                checksActivity = enabled
                if let approvals { reply(.signals(approvals)) } else { reply(.unavailable) }
            case .usageSample:
                reply(.sample(.init(continuity: owner, windows: [.init(percentLeft: 0, minutes: 300, resets: nil)])))
            default: preconditionFailure("Unexpected request")
            }
        }
        func close() {}
    }

    static func approvalDelivery() async throws {
        let suite = "studio.approval-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = TestSource()
        var delivered = [TaskAlert]()
        let inbox = LiveInbox(defaults: defaults, report: { delivered.append($0) }, makeClient: { client })
        inbox.toggleUsage(true)
        precondition(inbox.top?.isQuota == true && inbox.permission.isEmpty && client.configured.isEmpty)
        inbox.toggleUsage(false)
        inbox.configure(.codex, true)
        precondition(inbox.permission == [.codex] && inbox.sources.isEmpty && client.configured == [.codex])
        precondition(inbox.received.isEmpty && inbox.checks[.codex]?.state == .registered)
        let event = DecisionSignal(source: .codex, session: "local", turn: "pending", requested: Date())
        client.approvals = [event]
        inbox.recheck()
        let note = inbox.top!
        precondition(inbox.received[.codex] == event.requested && !inbox.canAcknowledge(note))
        try await Task.sleep(nanoseconds: 1_100_000_000)
        inbox.open(note)
        inbox.acknowledge(note)
        inbox.dismiss(note)
        inbox.toggle(.codex, true)
        inbox.toggle(.codex, false)
        precondition(inbox.top == note && inbox.permission == [.codex] && client.configured == [.codex])
        client.failRemoval = true
        inbox.configure(.codex, false)
        precondition(inbox.permissionError != nil && inbox.top == note && inbox.received[.codex] != nil)
        client.failRemoval = false
        inbox.deferDecision(note, true)
        inbox.visible = false
        inbox.recheck()
        precondition(inbox.badge == 1 && inbox.top?.deferred == true && inbox.feed.reading == nil)
        client.approvals = nil
        inbox.recheckDecisions(.codex)
        precondition(inbox.errors["decision.Codex"] != nil && inbox.top?.deferred == true)
        client.approvals = [event]
        inbox.recheckDecisions(.codex)
        inbox.deferDecision(note, false)
        let restored = LiveInbox(defaults: defaults, report: { delivered.append($0) }, makeClient: { client })
        restored.start()
        precondition(restored.top == note && restored.badge == 1)
        try await Task.sleep(nanoseconds: 1_100_000_000)
        precondition(inbox.errors["decision.Codex"] == nil && inbox.top == note && delivered == [note])
        client.approvals = []
        inbox.recheckDecisions(.codex)
        precondition(inbox.badge == 0 && inbox.feed.lastCleared == note)
        inbox.configure(.codex, false)
        precondition(!inbox.any && inbox.feed.lastCleared == nil && client.configured == [.codex, .codex])
        print("PASS isolated opt-in, actual approval, disconnect, defer, retry without replay and revocation")
    }

    static func devinApprovalDelivery() async throws {
        let suite = "studio.devin-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = TestSource()
        var delivered = [TaskAlert]()
        let inbox = LiveInbox(defaults: defaults, report: { delivered.append($0) }, makeClient: { client })
        func request(age: TimeInterval = 0) -> DecisionSignal {
            .init(source: .devin, session: "local", turn: "one", requested: Date().addingTimeInterval(-age))
        }
        client.approvals = [request()]
        inbox.configure(.devin, true)
        precondition(!client.checksActivity && inbox.badge == 0 && inbox.received.isEmpty)
        client.approvals = []
        inbox.recheckDecisions(.devin)
        precondition(inbox.feed.lastCleared == nil && inbox.badge == 0)
        inbox.toggle(.devin, true)
        precondition(client.checksActivity)
        client.approvals = [request(age: 2)]
        inbox.recheckDecisions(.devin)
        try await Task.sleep(for: .milliseconds(250))
        let persistent = request()
        client.approvals = [persistent]
        inbox.recheckDecisions(.devin)
        try await Task.sleep(for: .seconds(1.2))
        precondition(inbox.badge == 0 && inbox.received.isEmpty && delivered.isEmpty)
        client.approvals = nil
        inbox.recheckDecisions(.devin)
        precondition(inbox.errors["decision.Devin"] != nil && inbox.badge == 0)
        client.approvals = [persistent]
        inbox.recheckDecisions(.devin)
        precondition(inbox.badge == 0 && inbox.received.isEmpty)
        try await Task.sleep(for: .seconds(2.1))
        precondition(inbox.badge == 1 && inbox.top?.time == persistent.requested)
        inbox.recheckDecisions(.devin)
        try await Task.sleep(for: .seconds(1.1))
        precondition(delivered.count == 1 && delivered.first == inbox.top)
        inbox.toggle(.devin, false)
        precondition(!client.checksActivity && inbox.badge == 1)
        client.approvals = []
        inbox.recheckDecisions(.devin)
        precondition(inbox.badge == 0 && inbox.feed.lastCleared == delivered.first)
        client.approvals = [request(age: 2.5)]
        inbox.recheckDecisions(.devin)
        inbox.configure(.devin, false)
        try await Task.sleep(for: .seconds(1.6))
        precondition(inbox.badge == 0 && inbox.received.isEmpty && delivered.count == 1)
        print("PASS Devin: brief, replaced and revoked signals silent, retry, activity opt-in, sustained approval delivered once")
    }

    static func devinBurst(_ start: Date) {
        var policy = DevinApprovalBubbles()
        func at(_ t: Double) -> Date { start.addingTimeInterval(t) }
        func note(_ session: String, _ t: Double) -> TaskAlert {
            TaskAlert(id: session + String(t), source: .devin, kind: .decision,
                      session: session, message: "", time: at(t))
        }
        let first = note("one", 0)
        precondition(policy.candidates([first], excluding: [], now: at(3)) == [first.notice])
        policy.reported(first, now: at(4))
        // The burst can span several turns and more than two minutes in total.
        for t in [47.0, 142.0, 164.0] {
            let next = note("one", t)
            precondition(policy.candidates([next], excluding: [], now: at(t + 3)).isEmpty)
            precondition(policy.candidates([next], excluding: [next.notice], now: at(t + 6)).isEmpty)
        }
        let last = note("one", 164), other = note("two", 171)
        let seen: Set<TaskAlert.Notice> = [last.notice]
        precondition(policy.candidates([last, other], excluding: seen, now: at(174)) == [other.notice])
        precondition(policy.candidates([last], excluding: seen, now: at(283.99)).isEmpty)
        precondition(policy.candidates([last], excluding: seen, now: at(284)) == seen)
        policy.reported(last, now: at(285))
        precondition(policy.candidates([last], excluding: seen, now: at(290)).isEmpty)
        let deferred = note("one", 300)
        precondition(policy.candidates([deferred], excluding: [], now: at(303)).isEmpty)
        policy.cancel(deferred)
        precondition(policy.candidates([deferred], excluding: [deferred.notice], now: at(425)).isEmpty)
        let later = note("one", 430)
        precondition(policy.candidates([later], excluding: [], now: at(433)) == [later.notice])
        print("PASS Devin rolling 120s by session, one sustained follow-up, defer, independent session and later request")
    }

    static func devinFinalCheck() async throws {
        let suite = "studio.devin-final." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = TestSource()
        var delivered = [TaskAlert]()
        let inbox = LiveInbox(defaults: defaults, report: { delivered.append($0) }, makeClient: { client })
        let start = Date().addingTimeInterval(-30)
        func request(_ i: Int) -> DecisionSignal {
            .init(source: .devin, session: "one", turn: "turn-\(i / 2)",
                  requested: start.addingTimeInterval(Double(i) * 4))
        }
        client.approvals = [request(0)]
        inbox.configure(.devin, true)
        precondition(inbox.badge == 1)
        client.approvals = []
        try await Task.sleep(for: .seconds(1.15))
        precondition(inbox.badge == 0 && delivered.isEmpty)
        for i in 1...4 {
            client.approvals = [request(i)]
            inbox.recheckDecisions(.devin)
            precondition(inbox.badge == 1 && inbox.top?.time == request(i).requested)
            try await Task.sleep(for: .seconds(1.15))
            precondition(delivered.count == 1 && delivered.first?.time == request(1).requested)
            client.approvals = []
            inbox.recheckDecisions(.devin)
            precondition(inbox.badge == 0)
        }
        inbox.configure(.devin, false)
        inbox.configure(.devin, true)
        client.approvals = [request(5)]
        inbox.recheckDecisions(.devin)
        client.approvals = nil
        try await Task.sleep(for: .seconds(1.15))
        precondition(inbox.badge == 1 && delivered.count == 1)
        client.approvals = [request(5)]
        inbox.recheckDecisions(.devin)
        try await Task.sleep(for: .seconds(1.15))
        precondition(delivered.count == 2 && delivered.last == inbox.top)
        inbox.configure(.devin, false)
        print("PASS Devin cleared during batching, four approvals one bubble, live card, revoke, failed final read and recovery")
    }

    static func expiry(_ now: Date) {
        var feed = ActivityFeed()
        feed.start(.codex, at: now)
        let task = LocalTurn(source: .codex, session: "local", turn: "pending", started: now, changed: now, state: .running)
        let event = DecisionSignal(source: .codex, session: task.session, turn: task.turn, requested: now)
        let issue = LocalTurn(source: .codex, session: task.session, turn: "other", started: now.addingTimeInterval(-1),
                              changed: now.addingTimeInterval(1), state: .failed)
        feed.decisions([event], from: .codex, now: now)
        feed.apply([task, issue], from: .codex, now: now)
        let note = feed.unread[0]
        precondition(note.kind == .decision && feed.runningWithoutApproval.isEmpty)
        feed.archiveReviewed(note)
        feed.deferDecision(note, true)
        feed.limits(.init(continuity: UUID(), windows: [.init(percentLeft: 0, minutes: 300, resets: nil)]), now: now)
        feed.beginReading(feed.updates.first { $0.kind == .problem }!)
        feed.beginReading(feed.updates.first { $0.isQuota }!)
        feed.endReading()
        precondition(feed.unread.map(\.kind) == [.decision, .problem])
        feed.decisions([event], from: .codex, now: now.addingTimeInterval(599))
        precondition(feed.unread[0].deferred && !feed.unread[0].needsReview)
        feed.decisions([], from: .codex, now: now.addingTimeInterval(600))
        feed.decisions([], from: .codex, now: now.addingTimeInterval(700))
        precondition(feed.unread[0].needsReview && feed.lastCleared == nil && feed.runningWithoutApproval.isEmpty)
        var archived = feed
        archived.archiveReviewed(archived.unread[0])
        precondition(archived.unread.map(\.kind) == [.problem] && archived.lastCleared == nil)
        let next = DecisionSignal(source: .codex, session: task.session, turn: task.turn, requested: now.addingTimeInterval(701))
        feed.decisions([next], from: .codex, now: next.requested)
        precondition(feed.unread.count == 2 && !feed.unread[0].needsReview && !feed.unread[0].deferred)
        feed.decisions([], from: .codex, now: next.requested.addingTimeInterval(2))
        precondition(feed.unread.map(\.kind) == [.problem] && feed.runningWithoutApproval == [task])
        print("PASS same-session isolation, separate balance and issue, expiry, manual verification and new request")
    }

    static func noticeDelivery() async throws {
        let suite = "studio.alert-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = TestSource()
        var delivered = [TaskAlert]()
        let inbox = LiveInbox(defaults: defaults, report: { delivered.append($0) }, makeClient: { client })
        inbox.toggle(.codex, true)
        func result(_ turn: Int, _ state: CodexTurn.State = .done) -> LocalTurn {
            .init(source: .codex, session: "background", turn: String(turn), started: Date().addingTimeInterval(-5),
                  changed: Date(), state: state)
        }
        client.rows = (1...12).map { result($0) }
        inbox.recheck()
        inbox.recheck()
        try await Task.sleep(nanoseconds: 1_100_000_000)
        precondition(inbox.badge == 0 && inbox.top == nil && delivered.isEmpty)
        precondition(inbox.feed.quiet.count == 12 && inbox.feed.quietSessions.map(\.count) == [12])
        print("PASS 12 routine completions, two polls: 0 bubbles, 0 unread, 1 collapsed session")
        inbox.setNotifyAll(true)
        precondition(LiveInbox(defaults: defaults).feed.notifyAll)
        client.rows.append(result(13))
        inbox.recheck()
        precondition(inbox.badge == 1 && inbox.top?.kind == .routine)
        inbox.setNotifyAll(false)
        precondition(inbox.badge == 0 && inbox.feed.quiet.count == 13)
        try await Task.sleep(nanoseconds: 1_100_000_000)
        precondition(delivered.isEmpty && !LiveInbox(defaults: defaults).feed.notifyAll)
        let live = result(14, .running)
        client.rows = [live]
        inbox.recheck()
        inbox.toggleReminder(for: live)
        client.rows = [result(14), result(15, .failed), result(16)]
        inbox.recheck()
        try await Task.sleep(nanoseconds: 1_100_000_000)
        precondition(delivered.map(\.kind) == [.problem] && inbox.badge == 2)
        precondition(inbox.feed.updates.map(\.kind) == [.problem, .completion] && inbox.feed.quiet.count == 14)
        let issue = inbox.top!
        inbox.open(issue)
        precondition(inbox.badge == 1 && inbox.top?.kind == .completion && inbox.feed.reading == issue.notice)
        precondition(inbox.feed.updates.contains(issue) && !issue.readOnClose)
        inbox.visible = false
        precondition(!inbox.feed.updates.contains(issue) && inbox.badge == 1)
        inbox.toggle(.codex, false)
        precondition(inbox.feed.quiet.isEmpty && inbox.badge == 0)
        print("PASS live delivery: preference persistence, pending bubble cancellation, mixed priority and stop")
    }

    @MainActor final class QuotaReader: TaskStatusReading {
        var remaining = 12
        var error = false
        var salt: UUID?
        var owner = UUID()
        var reset = Date().addingTimeInterval(250_000)

        func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
            guard case .devinAllowance(let value) = request else { preconditionFailure() }
            salt = value
            if error { reply(.unavailable); return }
            reply(.sample(.init(continuity: owner, windows: [
                .init(percentLeft: 77, minutes: 1440, resets: Date().addingTimeInterval(18000)),
                .init(percentLeft: remaining, minutes: 10080, resets: reset)
            ])))
        }

        func close() {}
    }

    static func quotaRelaunch() async throws {
        let suite = "studio.quota-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = QuotaReader()
        var delivered = [TaskAlert.Kind]()
        func launch() -> LiveInbox {
            let inbox = LiveInbox(defaults: defaults, report: { delivered.append($0.kind) }, makeClient: { client })
            inbox.start()
            return inbox
        }

        let first = launch()
        first.toggleUsage(true, source: .devin)
        let salt = client.salt
        try await Task.sleep(for: .seconds(1.2))
        precondition(delivered == [.low] && first.badge == 1 && salt != nil)
        first.acknowledge(first.top!)
        client.reset.addTimeInterval(300)
        let resumed = launch()
        precondition(resumed.devinUsage && resumed.badge == 0 && client.salt == salt)
        client.error = true
        resumed.toggleUsage(true, source: .devin)
        precondition(resumed.errors["devinUsage"] != nil && resumed.devinWindows.isEmpty)
        client.error = false
        client.remaining = 8
        resumed.recheck()
        precondition(resumed.badge == 0 && resumed.devinWindows.last?.percentLeft == 8)
        resumed.toggleUsage(false, source: .devin)
        resumed.toggleUsage(true, source: .devin)
        try await Task.sleep(for: .seconds(1.2))
        precondition(delivered == [.low] && resumed.badge == 0)
        client.remaining = 0
        resumed.toggleUsage(true, source: .devin)
        try await Task.sleep(for: .seconds(1.2))
        precondition(delivered == [.low, .exhausted] && resumed.badge == 1)
        let empty = launch()
        try await Task.sleep(for: .seconds(1.2))
        precondition(empty.badge == 0 && delivered == [.low, .exhausted])
        // An upgrade with no stage history must not replay a recent low.
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: "auto.devinUsage")
        defaults.set("ready", forKey: "garden.check.devinUsage")
        defaults.set(Date().addingTimeInterval(-300), forKey: "garden.sample.devinUsage")
        client.remaining = 12
        let upgraded = launch()
        try await Task.sleep(for: .seconds(1.2))
        precondition(upgraded.feed.quotaHint?.kind == .low && delivered == [.low, .exhausted])
        let again = launch()
        precondition(again.badge == 0 && again.devinWindows.last?.percentLeft == 12)
        print("PASS upgrade retains the balance and first hint without another bubble")
        print("PASS weekly 12%, relaunch, drift, unavailable, retry, off/on, 8%, zero and relaunch deliver low and empty once each")
    }

    static func quotaCycles(_ start: Date) {
        let suite = "studio.quota-cycles." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let owner = UUID(), other = UUID()
        var feed = ActivityFeed(defaults: defaults)
        let salt = feed.reminderSalt
        func check(_ remaining: Int, _ at: Double, _ end: Double?, _ expected: TaskAlert.Kind?,
                   source: WatchSource = .devin, minutes: Int = 10080, account: UUID? = nil) {
            let window = CodexWindow(percentLeft: remaining, minutes: minutes,
                                     resets: end.map { start.addingTimeInterval($0) })
            feed.limits(.init(continuity: account ?? owner, windows: [window]),
                        now: start.addingTimeInterval(at), source: source)
            precondition(feed.unread.map(\.kind) == (expected.map { [$0] } ?? []),
                         "Unexpected stage at \(at), balance \(remaining)")
            feed = ActivityFeed(defaults: defaults)
            precondition(feed.reminderSalt == salt)
        }

        check(16, 0, 10000, nil)
        check(15, 1, 10000, .low)
        check(16, 2, 10300, nil)
        check(11, 3, 10100, nil)
        check(10, 4, nil, nil)
        check(12, 5, 10000, .low, account: other)
        check(12, 6, 10000, nil)
        check(12, 7, 10000, .low, minutes: 1440)
        check(12, 8, 10000, .low, source: .codex)
        check(12, 9, 10000, nil, source: .codex)
        check(0, 10, 10000, .exhausted)
        check(1, 11, 10000, nil)
        check(0, 12, 10000, nil)
        check(12, 10001, 10600, nil, source: .codex)
        check(0, 10001, 10600, nil)
        check(100, 10800, 614800, .reset)
        check(98, 10801, 614820, nil)
        check(12, 10802, 614820, .low)
        check(12, 615000, 1219620, .low)
        check(11, 615001, 1219620, nil)
        check(0, 1219700, 1824420, .exhausted)
        check(1, 1219701, 1824420, nil)
        precondition(ActivityFeed().reminderSalt != salt)
        print("PASS separate accounts, providers, day/week, threshold bounce, rounded resets, recovery, skipped cycle, zero first")
    }

    static func main() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        quotaCycles(now)
        try await quotaRelaunch()
        var gate = WaitGate()
        func ready(_ wait: Double = 300, idle: Double = 35, busy: Bool = false, allowed: Bool = true,
                   quiet: Date? = nil, last: Date? = nil) -> Bool {
            gate.ready(now: now, began: now.addingTimeInterval(-wait), idle: idle, allowed: allowed,
                       quietUntil: quiet, last: last, busy: busy)
        }
        precondition(!ready())
        gate.observe(["a"], now: now)
        precondition(!ready(299) && !ready(idle: 29) && !ready(idle: 151) && !ready(busy: true))
        precondition(!ready(allowed: false) && !ready(quiet: now.addingTimeInterval(1)))
        precondition(!ready(last: now.addingTimeInterval(-1799)) && ready())
        gate.consumed()
        gate.observe(["a","b"], now: now)
        gate.observe(["b"], now: now)
        precondition(!ready())
        gate.observe([], now: now)
        gate.observe(["b"], now: now.addingTimeInterval(12))
        precondition(!ready())
        gate.observe(["c"], now: now)
        precondition(ready())
        var profile = WaitingPreferences()
        precondition(!profile.enabled && !profile.labels && profile.candidates.isEmpty)
        profile.add("  pottery  "); profile.add("pottery"); profile.add("gardening")
        profile.feedback("pottery", more: true); profile.feedback("gardening", more: false)
        precondition(profile.candidates == ["pottery", "pottery"])
        profile.remove("pottery")
        precondition(profile.candidates.isEmpty && profile.preferred.isEmpty)
        let free = WaitingWork(id:"free", source:nil, session:nil, started:now)
        let questions = (0..<3).map { WaitingIdea.project(free, reminder:nil, variant:$0) }
        precondition(Set(questions.map(\.question)).count == 3)
        precondition(questions.allSatisfy { $0.preview(work:free, reply:"hello") == "hello" })
        let blank = WaitingWork(id:"empty", source:.codex, session:"test", started:now,
                                label:.init(project:"Paper Kite", title:"", scope:"scope"))
        let question = WaitingIdea.project(blank, reminder:nil, variant:0)
        precondition(!question.question.contains(blank.project) && question.publicQuestion == nil)
        precondition(question.preview(work:blank, reply:"").components(separatedBy:blank.project).count == 2)
        let reminder = WaitingIdea.project(blank, reminder:String(repeating:"长", count:120), variant:0)
        precondition(reminder.question.count < 90 && reminder.check.count == 120)
        print("PASS conversation starters, single project label and bounded reminder excerpt")
        let ref = WaitingWork(id:"row", source:.devin, session:"session", started:now,
                              label:.init(project:"Acorn", title:"quota issue", scope:"digest"))
        let project = WaitingIdea.project(ref, reminder:nil, variant:0)
        var privateWork = ref
        privateWork.note = "private"
        precondition(WaitingIdea.project(privateWork, reminder:nil, variant:0).publicQuestion == nil)
        precondition(WaitingIdea.project(ref, reminder:"private", variant:0).publicQuestion == nil)
        precondition(project.publicQuestion != nil && !project.publicQuestion!.contains("Acorn"))
        let interest = WaitingIdea.personal("pottery", variant:0, preferred:false)
        let blended = project.connecting("english").preview(work:ref, reply:"thanks")
        precondition(blended.contains("sign off") && blended.contains("Acorn") && blended.contains(project.check))
        let privateText = interest.preview(work:ref, reply:"thanks")
        precondition(!privateText.contains("Acorn") && !privateText.contains("quota") && privateText.contains("pottery"))
        precondition(WaitingIdea.project(ref, reminder:"Review", variant:0).check == "Review")
        print("PASS wait gate, cooldown, urgent priority, overlapping work, feedback, project perspective + private isolation")
        try await noticeDelivery()
        try await approvalDelivery()
        try await devinApprovalDelivery()
        devinBurst(now)
        try await devinFinalCheck()
        expiry(now)
        var feed = ActivityFeed()
        func row(_ source: WatchSource, _ id: String, _ state: CodexTurn.State, _ delta: Double) -> LocalTurn {
            .init(source: source, session: "sample", turn: id, started: now.addingTimeInterval(delta - 1),
                  changed: now.addingTimeInterval(delta), state: state)
        }
        let live = row(.codex, "a", .unconfirmed, -10)
        let stale = row(.codex, "old", .done, -20)
        let complete = row(.codex, "a", .done, 1)
        let fast = row(.devin, "devin-2", .done, 2)
        feed.apply([live], from: .codex, now: now)
        precondition(feed.running.isEmpty)
        feed.start(.codex, at: now)
        feed.start(.devin, at: now)
        feed.apply([live, stale], from: .codex, now: now)
        precondition(feed.updates.isEmpty && feed.quiet.isEmpty && feed.running.count == 1)
        feed.toggleReminder(for: live)
        feed.setNotifyAll(true)
        feed.apply([fast], from: .devin, now: now)
        let event = DecisionSignal(source: .codex, session: live.session, turn: live.turn, requested: now)
        feed.decisions([event], from: .codex, now: now)
        feed.decisions([event], from: .codex, now: now)
        precondition(feed.updates.count == 2 && feed.updates[0].kind == .decision)
        feed.beginReading(feed.updates[0])
        precondition(feed.reading == nil && feed.unread.count == 2)
        feed.dismiss(feed.updates[0].id)
        feed.decisions([event], from: .codex, now: now)
        precondition(feed.updates.count == 2 && feed.runningWithoutApproval.isEmpty)
        feed.apply([complete], from: .codex, now: now)
        feed.apply([complete], from: .codex, now: now)
        feed.decisions([event], from: .codex, now: now)
        precondition(feed.updates.map(\.kind) == [.completion, .routine] && feed.running.isEmpty && feed.reminders.isEmpty)
        feed.dismiss(complete.id)
        feed.apply([complete], from: .codex, now: now)
        precondition(feed.updates.map(\.id) == [fast.id])
        feed.stop(.devin)
        feed.apply([fast], from: .devin, now: now)
        precondition(feed.updates.isEmpty)
        let manual = CodexTurn(thread: UUID(), id: UUID(), started: now, state: .running)
        let pinned = LocalTurn(source: .codex, session: manual.thread.uuidString, turn: manual.id.uuidString,
                               started: now, changed: now, state: .done)
        feed.apply([pinned], from: .codex, now: now, manual: manual)
        precondition(feed.updates.isEmpty && feed.quiet.isEmpty)
        feed.setNotifyAll(false)
        let checked = row(.codex, "checklist", .done, 2)
        let stopped = row(.codex, "interrupt", .stopped, 3)
        let routine = row(.codex, "next", .done, 4)
        feed.apply([checked, stopped, routine], from: .codex, now: now, pinned: [checked.id])
        precondition(feed.updates.map(\.id) == [stopped.id, checked.id] && feed.quiet.map(\.id) == [routine.id])
        let pending = DecisionSignal(source: .codex, session: "other", turn: "blocked", requested: now)
        feed.decisions([pending], from: .codex, now: now)
        let many = (5...45).map { row(.codex, "batch-\($0)", .done, Double($0)) }
        feed.apply(many, from: .codex, now: now)
        precondition(feed.updates.map(\.kind) == [.decision, .problem, .completion])
        precondition(feed.quiet.count == 30 && feed.quiet.first?.id == many.last?.id)
        feed.start(.devin, at: now)
        let devinLive = row(.devin, "running", .unconfirmed, 46)
        feed.apply([devinLive], from: .devin, now: now)
        feed.toggleReminder(for: devinLive)
        feed.toggleReminder(for: devinLive)
        feed.apply([row(.devin, "running", .done, 47)], from: .devin, now: now)
        precondition(feed.reminders.isEmpty && feed.quietSessions.map(\.count) == [1, 29])
        feed.stop(.codex)
        precondition(feed.updates.map(\.kind) == [.decision] && feed.updates.first?.session == "other")
        feed.stopDecisions(.codex)
        precondition(feed.updates.isEmpty && feed.quiet.map(\.source) == [.devin])
        feed.stop(.devin)
        print("PASS explicit follow, checklist, manual dedup, interruption, independent capacities and source cleanup")
        let account = UUID()
        func sample(_ left: Int, _ reset: Double, _ time: Double, owner: UUID = account) {
            feed.limits(.init(continuity: owner, windows: [.init(percentLeft: left, minutes: 300,
                                                                 resets: now.addingTimeInterval(reset))]),
                        now: now.addingTimeInterval(time))
        }
        sample(64, 5, 0)
        sample(15, 5, 1)
        precondition(feed.updates.count == 1 && feed.updates[0].kind == .low)
        precondition(feed.homeMessages.isEmpty && feed.quotaHint?.readOnClose == true)
        let alert = feed.updates[0]
        sample(13, 5, 1.5)
        precondition(feed.updates.count == 1 && feed.updates[0].time == alert.time &&
                     feed.updates[0].id == alert.id && feed.updates[0].message.contains("13%"))
        feed.dismiss(feed.updates[0].id)
        sample(12, 5, 2)
        precondition(feed.updates.isEmpty)
        sample(0, 5, 3)
        sample(0, 5, 7)
        precondition(feed.updates.count == 1 && feed.updates[0].kind == .exhausted)
        precondition(feed.quotaHint == nil && feed.homeMessages.first?.readOnClose == false)
        sample(97, 50, 8)
        precondition(feed.updates.count == 1 && feed.updates[0].kind == .reset)
        precondition(feed.homeMessages.isEmpty && feed.quotaHint?.kind == .reset)
        sample(96, 50, 9)
        precondition(feed.updates.count == 1 && feed.updates[0].kind == .reset)
        sample(100, 100, 51, owner: UUID())
        precondition(feed.updates.isEmpty)
        feed.stopQuota()
        let stable = "studio.shijing.focusgarden"
        let new = stable + ".waitpreview"
        precondition(!MacStartup.hasOtherPet(own: new, running: [new, "com.example"]))
        precondition(MacStartup.hasOtherPet(own: new, running: [stable]))
        precondition(MacStartup.hasOtherPet(own: new, running: [stable, new]))
        precondition(!MacStartup.hasOtherPet(own: new, running: [new]))
        precondition(!MacStartup.hasOtherPet(own: stable + ".acceptance", running: [new]))
        print("PASS other edition before startup, late launch, exit recovery, unrelated apps")
        func devin(_ left: Int, _ resets: Double, _ delta: Double) {
            let window = CodexWindow(percentLeft: left, minutes: 1440, resets: now.addingTimeInterval(resets))
            feed.limits(.init(continuity: account, windows: [window]), now: now.addingTimeInterval(delta), source: .devin)
        }
        sample(13, 8, 0)
        devin(12, 7, 0)
        precondition(feed.updates.count == 2 && Set(feed.updates.map(\.source)).count == 2)
        feed.stopQuota()
        precondition(feed.updates.count == 1 && feed.updates[0].source == .devin)
        devin(0, 7, 3)
        devin(1, 60, 8)
        precondition(!feed.updates.contains { $0.kind == .reset })
        devin(100, 86400, 120)
        precondition(feed.updates.count == 1 && feed.updates.first?.kind == .reset)
        feed.stopQuota(.devin)
        precondition(feed.updates.isEmpty)
        devin(2, 400, 140)
        let daily = feed.quotaHint!
        feed.beginReading(daily)
        devin(1, 460, 150)
        precondition(feed.unread.isEmpty && feed.updates.first?.message.contains("1%") == true)
        devin(0, 460, 160)
        feed.endReading()
        precondition(feed.homeMessages.map(\.kind) == [.exhausted])
        devin(2, 87000, 500)
        let next = feed.quotaHint!
        precondition(next.id == daily.id && next.notice != daily.notice)
        feed.beginReading(daily)
        precondition(feed.reading == nil && feed.unread == [next])
        feed.stopQuota(.devin)
        print("PASS viewed low quota stays read through drift, exhaustion and next cycle are independent")
        print("PASS independent allowances, threshold, countdown rounding and confirmed daily reset")
        print("PASS automatic discovery, baseline, short tasks, approval priority, dismissal, deduplication, opt-out, threshold, exhaustion, confirmed reset, account change")
    }
}
