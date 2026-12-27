import Foundation
@testable import FocusGarden

@main @MainActor enum AutoAlertsTest {
    @MainActor final class TestSource: TaskStatusReading {
        var rows = [LocalTurn]()
        func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
            guard case .discover = request else { preconditionFailure("Unexpected request") }
            reply(.activity(rows))
        }
        func close() {}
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

    static func main() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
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
        feed.decisions([event], from: .codex)
        feed.decisions([event], from: .codex)
        precondition(feed.updates.count == 2 && feed.updates[0].kind == .decision)
        feed.beginReading(feed.updates[0])
        precondition(feed.reading == nil && feed.unread.count == 2)
        feed.dismiss(feed.updates[0].id)
        feed.decisions([event], from: .codex)
        precondition(feed.updates.count == 1)
        feed.apply([complete], from: .codex, now: now)
        feed.apply([complete], from: .codex, now: now)
        feed.decisions([event], from: .codex)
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
        feed.decisions([pending], from: .codex)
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
