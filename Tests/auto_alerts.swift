import Foundation
@testable import FocusGarden

@main @MainActor enum AutoAlertsTest {
    static func main() {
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
        precondition(feed.updates.isEmpty && feed.running.count == 1)
        feed.apply([fast], from: .devin, now: now)
        let event = DecisionSignal(source: .codex, session: live.session, turn: live.turn, requested: now)
        feed.decisions([event], from: .codex)
        feed.decisions([event], from: .codex)
        precondition(feed.updates.count == 2 && feed.updates[0].kind == .decision)
        feed.dismiss(feed.updates[0].id)
        feed.decisions([event], from: .codex)
        precondition(feed.updates.count == 1)
        feed.apply([complete], from: .codex, now: now)
        feed.apply([complete], from: .codex, now: now)
        feed.decisions([event], from: .codex)
        precondition(feed.updates.count == 2 && feed.running.isEmpty && feed.updates.allSatisfy { $0.kind == .completion })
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
        precondition(feed.updates.isEmpty)
        let account = UUID()
        func sample(_ left: Int, _ reset: Double, _ time: Double, owner: UUID = account) {
            feed.limits(.init(continuity: owner, windows: [.init(percentLeft: left, minutes: 300,
                                                                 resets: now.addingTimeInterval(reset))]),
                        now: now.addingTimeInterval(time))
        }
        sample(64, 5, 0)
        sample(15, 5, 1)
        precondition(feed.updates.count == 1 && feed.updates[0].kind == .low)
        let alert = feed.updates[0]
        sample(13, 5, 1.5)
        precondition(feed.updates.count == 1 && feed.updates[0].time == alert.time &&
                     feed.updates[0].id == alert.id && feed.updates[0].message.contains("13%"))
        feed.dismiss(feed.updates[0].id)
        sample(12, 5, 2)
        precondition(feed.updates.isEmpty)
        sample(0, 5, 3)
        sample(0, 5, 7)
        precondition(feed.updates.count == 1 && feed.updates[0].kind == .low)
        sample(97, 50, 8)
        precondition(feed.updates.count == 1 && feed.updates[0].kind == .reset)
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
        print("PASS independent allowances, threshold, countdown rounding and confirmed daily reset")
        print("PASS automatic discovery, baseline, short tasks, approval priority, dismissal, deduplication, opt-out, threshold, exhaustion, confirmed reset, account change")
    }
}
