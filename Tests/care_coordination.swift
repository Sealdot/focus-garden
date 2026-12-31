import Foundation
@testable import FocusGarden

@main enum CareChecks {
    @MainActor private final class Mailbox: TaskStatusReading {
        var jobs = [GateJob]()
        var policies = [GatePolicy]()
        var available = true

        func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
            guard case .gate(let policy) = request else { return reply(.unsupported) }
            policies.append(policy)
            reply(available ? .jobs(jobs) : .unavailable)
        }

        func close() {}
    }

    @MainActor static func main() {
        var sample = CareReadings(memory: .warning, heat: .normal, busy: 0.3, freeGB: 30, swapMBps: 10)
        var state = CareState()
        func tick(_ s: Double) -> Bool { state.observe(sample, at: s, cpuTick: true, diskTick: false) }
        precondition(!tick(15) && state.priority == .paging && !state.noticeVisible(sample, at: 15))
        sample.memory = .normal
        sample.swapMBps = nil
        precondition(!tick(30) && state.recovery == nil)
        sample.swapMBps = 0
        for s in [45, 60, 75, 90, 105] { precondition(!tick(Double(s))) }
        precondition(!state.active)
        state = CareState()
        sample.swapMBps = 9
        precondition(!tick(15) && tick(30) && state.priority == .paging)
        var swap = SwapCounter()
        precondition(swap.rate(pages: 200, at: 0) == nil)
        precondition(swap.rate(pages: 100, at: 15) == nil)
        precondition(swap.rate(pages: 20000, at: 45) == nil)
        print("PASS rapid paging, secondary trigger, unavailable sample, recovery and reset")

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var tips = TipSchedule()
        func choose(_ diff: Double, _ idle: Double = 15, _ quiet: Bool = false) -> FeatureTip? {
            tips.candidate([.care,.tasks,.volume], at: now.addingTimeInterval(diff * 86400), idle: idle, quiet: quiet)
        }
        precondition(choose(0, 3) == nil && choose(0, 125) == nil && choose(0, 15, true) == nil)
        precondition(choose(0) == .care)
        tips.shown(.care, at: now)
        precondition(choose(2.99) == nil && choose(3) == .tasks && choose(21) == .care)
        tips.shown(.care, at: now, later: true)
        precondition(choose(6.9) == .tasks && choose(7) == .care)
        tips.hidden.insert("care")
        precondition(choose(99) == .tasks)
        tips.enabled = false
        precondition(choose(100) == nil)
        let store = "qa-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: store)!
        defer { defaults.removePersistentDomain(forName: store) }
        let prefs = FeatureTips(defaults: defaults)
        prefs.hide(.volume)
        precondition(FeatureTips(defaults: defaults).schedule.hidden.contains("volume"))
        prefs.restore(.volume)
        prefs.later(.care)
        precondition(FeatureTips(defaults: defaults).schedule.next["care"] != nil)
        defaults.set(false, forKey: "garden.care.enabled")
        precondition(!prefs.eligible(.care))
        print("PASS feature tips idle window, quiet, cooldown, later, never, restore, restart and explicit opt-out")

        func job(_ tool: GateJob.Tool = .codex, _ action: GateJob.Action = .build, _ project: String = "Garden") -> GateJob {
            GateJob(id: UUID(), tool: tool, action: action, project: project, folder: String(repeating:"a",count:64),
                    created: now.timeIntervalSince1970, updated: now.timeIntervalSince1970, stage: .waiting, reason: .ready)
        }
        let a = job(), b = job(), other = job(.devin), sim = job(.codex, .simulator), unrelated = job(.codex,.build,"Other")
        var plan = GatePlan()
        var release = a
        release.detail = .init(work: .compile, configuration: .release, platform: .mac)
        var tests = release
        tests.detail = .init(work: .test, configuration: .release, platform: .mac)
        var debug = release
        debug.detail?.configuration = .debug
        var ios = release
        ios.detail?.platform = .ios
        var scoped = GatePlan()
        scoped.allow(release, forDay: true, now: now)
        precondition(scoped.allowed(release, now: now))
        precondition(![tests, debug, ios, a].contains { scoped.allowed($0, now: now) })
        precondition(release.impact != tests.impact && tests.impact != sim.impact)
        precondition(release.taskTitle != debug.taskTitle && release.taskTitle != ios.taskTitle)
        precondition(scoped.policy([release], now: now, clear: true).reply(to: [tests], now: now.timeIntervalSince1970).permit.isEmpty)
        print("PASS per-operation permissions and disclosure")
        let jobs = [a,b,other,sim,unrelated]
        func permitted(_ clear: Bool = true, _ offset: Double = 0) -> [UUID] {
            plan.policy(jobs, now: now, clear: clear).reply(to: jobs, now: now.timeIntervalSince1970 + offset).permit
        }
        precondition(permitted().isEmpty)
        plan.allow(a, forDay: false, now: now)
        precondition(permitted() == [a.id] && permitted(false).isEmpty && permitted(true,8).isEmpty)
        precondition(!plan.allowed(b, now: now))
        plan.reservedUntil = now.addingTimeInterval(5)
        precondition(permitted().isEmpty)
        plan.reservedUntil = nil
        plan.withdraw(a)
        precondition(permitted().isEmpty)
        plan.allow(b, forDay: true, now: now)
        precondition(permitted() == [b.id] && plan.allowed(job(), now: now))
        precondition(![other,sim,unrelated].contains { plan.allowed($0, now: now) })
        precondition(!plan.allowed(b, now: now.addingTimeInterval(86400)))
        var running = b
        running.stage = .running
        precondition(plan.policy(jobs, now: now, clear: true).reply(to: [running], now: now.timeIntervalSince1970).permit.isEmpty)
        plan.forget(b.scope)
        precondition(permitted().isEmpty)
        plan.reconcile([], now: now)
        precondition(plan.returned.isEmpty)
        print("PASS one-off, scope, daily expiry, foreground reserve, stale permit, withdrawal, running receipt")

        var auto = release
        auto.schedule = .automatic
        var scheduler = GatePlan()
        let stamp = now.timeIntervalSince1970
        func start(_ job: GateJob, clear: Bool = true) -> [UUID] {
            scheduler.policy([job], now: now, clear: clear).reply(to: [job], now: stamp).permit
        }
        precondition(start(auto) == [auto.id] && start(auto, clear: false).isEmpty)
        precondition(start(release).isEmpty)
        scheduler.reservedUntil = now.addingTimeInterval(60)
        precondition(start(auto).isEmpty)
        scheduler.reservedUntil = nil
        var critical = auto
        critical.schedule = .critical
        let stale = scheduler.policy([auto], now: now, clear: true)
        precondition(stale.reply(to: [critical], now: stamp).permit.isEmpty)
        precondition(stale.reply(to: [release], now: stamp).permit.isEmpty)
        scheduler.observeResources([auto], critical: false, blocked: true, now: now)
        scheduler.observeResources([auto], critical: false, blocked: true, now: now.addingTimeInterval(299))
        precondition(start(auto) == [auto.id])
        scheduler.observeResources([auto], critical: false, blocked: true, now: now.addingTimeInterval(300))
        precondition(start(auto).isEmpty && scheduler.review[auto.id] == .prolonged)
        scheduler.observeResources([critical], critical: true, blocked: true, now: now)
        scheduler.allow(critical, forDay: true, now: now)
        precondition(scheduler.today.isEmpty && start(critical, clear: false).isEmpty)
        precondition(start(critical) == [auto.id])
        scheduler.withdraw(critical)
        precondition(start(critical).isEmpty)
        scheduler.observeResources([], critical: false, blocked: false, now: now)
        precondition(scheduler.review.isEmpty)
        print("PASS automatic ready, reservation, stale policy, sustained wait, critical, scoped recovery and return")

        let mailbox = Mailbox()
        mailbox.jobs = [release, running]
        let queue = CareCoordination(client: mailbox, defaults: defaults)
        let care = ComputerCare(defaults: defaults, queue: queue)
        defaults.set(true, forKey: "garden.care.alertsPaused")
        care.setEnabled(true)
        precondition(care.alertsPaused && !care.canSpeak)
        care.clearHistory()
        care.recordAlert(.space, at: Date().addingTimeInterval(-86401))
        precondition(care.history.isEmpty)
        for _ in 0...20 { care.recordAlert(.memory) }
        precondition(care.history.count == 20)
        queue.setEnabled(true)
        precondition(queue.needsDecision?.id == release.id && mailbox.policies.last?.grants.isEmpty == true)
        queue.approve(release, forDay: true)
        queue.reserve()
        let requests = mailbox.policies.count
        let reservation = queue.plan.reservedUntil
        let reading = care.readings.heat
        let history = care.history.map { $0.0 }
        care.setAlertsPaused(false)
        precondition(!care.alertsPaused)
        care.setAlertsPaused(true)
        precondition(care.enabled && care.alertsPaused && !care.canSpeak && care.readings.heat == reading)
        precondition(queue.enabled && queue.jobs == mailbox.jobs && queue.activeGrants == 1)
        precondition(queue.plan.reservedUntil == reservation && queue.needsDecision == nil)
        precondition(care.history.map { $0.0 } == history && mailbox.policies.count == requests)
        care.clearHistory()
        precondition(care.history.isEmpty && queue.activeGrants == 1 && queue.jobs == mailbox.jobs)
        care.recordAlert(.cpu)
        care.setEnabled(false)
        precondition(!care.enabled && !care.alertsPaused && care.readings.heat == nil)
        precondition(!queue.enabled && queue.plan.reservedUntil == nil && queue.activeGrants == 0)
        precondition(care.history.first?.1 == .cpu && queue.stopReceipt?.sent == true)
        precondition(queue.stopReceipt?.waiting == 1 && queue.stopReceipt?.running == 1 && queue.stopReceipt?.daily == 1)
        guard let policy = mailbox.policies.last, policy.stopping else { fatalError("Missing stop request") }
        let reply = policy.reply(to: mailbox.jobs, now: Date().timeIntervalSince1970)
        precondition(reply.cancel == [release.id] && reply.permit.isEmpty)
        care.clearHistory()
        precondition(care.history.isEmpty && !care.enabled)
        queue.setEnabled(true)
        mailbox.available = false
        queue.setEnabled(false)
        precondition(queue.stopReceipt?.sent == false)
        print("PASS alert pause, independent history and expiry, pending-only handback, running jobs, revoked grants and missing receipt")

        mailbox.available = true
        mailbox.jobs = [release, running]
        queue.setEnabled(true)
        precondition(queue.decisionPrompt?.contains(release.taskTitle) == true)
        mailbox.available = false
        queue.refresh()
        precondition(queue.decisionPrompt == nil && queue.liveSummary == nil && queue.missingReceipts.isEmpty)
        mailbox.available = true
        mailbox.jobs = [running]
        queue.refresh()
        precondition(queue.decisionPrompt == nil && queue.liveSummary == running.status)
        precondition(queue.missingReceipts == [release])
        mailbox.jobs = [sim]
        queue.refresh()
        precondition(queue.missingReceipts == [running, release])
        precondition(queue.decisionPrompt?.contains(sim.taskTitle) == true)
        queue.approve(sim, forDay: true)
        queue.reserve()
        let beforeDismissal = mailbox.policies.count
        queue.acknowledgeMissingReceipt(release.id)
        precondition(queue.missingReceipts == [running] && mailbox.policies.count == beforeDismissal)
        precondition(queue.jobs == [sim] && queue.activeGrants == 1 && queue.plan.reservedUntil != nil)
        queue.refresh()
        precondition(queue.missingReceipts == [running] && queue.decisionPrompt == nil)
        var done = running
        done.stage = .done
        mailbox.jobs = [sim, done]
        queue.refresh()
        precondition(queue.missingReceipts.isEmpty)
        mailbox.jobs = []
        queue.refresh()
        precondition(queue.missingReceipts == [sim] && queue.liveSummary == nil && queue.decisionPrompt == nil)
        queue.acknowledgeMissingReceipt(sim.id)
        queue.refresh()
        precondition(queue.missingReceipts.isEmpty)
        queue.setEnabled(false)
        print("PASS actionable prompts, reconnect, per-job dismissal, unchanged permissions, late results and empty refresh")
    }
}
