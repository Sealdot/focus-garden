#if os(macOS)
import SwiftUI

extension GateJob {
    var label: String {
        let kind = action == .build ? tr("编译", "Build") : tr("启动模拟器", "Boot simulator")
        return tool.rawValue + " · " + project + " · " + kind
    }

    var status: String {
        switch stage {
        case .running: return tr("已启动，等待原工具完成", "Started · waiting for completion")
        case .done: return tr("已完成", "Completed")
        case .failed: return tr("未成功，请查看原工具", "Failed · check the original tool")
        case .returned: return tr("已交还，没有启动", "Returned without starting")
        case .expired: return tr("等待超时，没有启动", "Timed out without starting")
        case .waiting: break
        }
        switch reason {
        case .memory: return tr("等内存缓过来", "Waiting for memory")
        case .cpu: return tr("等处理器空下来", "Waiting for CPU")
        case .paging: return tr("内存正在频繁换出", "Heavy memory swapping")
        case .disk: return tr("磁盘空间不足", "Low disk space")
        case .settling: return tr("正在确认电脑是否稳定", "Checking for sustained recovery")
        case .lock: return tr("另一项工作还在用电脑", "Another job holds the lock")
        case .unknown: return tr("读数不全，先等等", "Waiting for missing readings")
        case .approval, .ready: return tr("等原工具确认启动", "Waiting for startup confirmation")
        }
    }
}

/// Scheduling permissions live in this process only. The launcher owns the
/// command, locks, pressure recheck and final start/finish receipts.
struct GatePlan {
    private(set) var once = [UUID: String]()
    private(set) var today = [String: Date]()
    private(set) var returned = Set<UUID>()
    var reservedUntil: Date?

    mutating func allow(_ job: GateJob, forDay: Bool, now: Date) {
        guard job.pending, !returned.contains(job.id) else { return }
        if forDay {
            today[job.scope] = Calendar.current.dateInterval(of: .day, for: now)?.end
        } else { once[job.id] = job.scope }
    }

    mutating func withdraw(_ job: GateJob) {
        returned.insert(job.id)
        once[job.id] = nil
    }

    mutating func forget(_ scope: String) { today[scope] = nil }

    mutating func reconcile(_ jobs: [GateJob], now: Date) {
        let ids = Set(jobs.filter(\.pending).map(\.id))
        once = once.filter { ids.contains($0.key) }
        returned.formIntersection(ids)
        today = today.filter { $0.value > now }
        if let end = reservedUntil, end <= now { reservedUntil = nil }
    }

    func allowed(_ job: GateJob, now: Date) -> Bool {
        job.pending && !returned.contains(job.id) &&
            (once[job.id] == job.scope || (today[job.scope] ?? .distantPast) > now)
    }

    func policy(_ jobs: [GateJob], now: Date, clear: Bool) -> GatePolicy {
        let time = now.timeIntervalSince1970
        var policy = GatePolicy(issued: time, returned: Array(returned))
        guard clear, (reservedUntil ?? .distantPast) <= now else { return policy }
        policy.grants = jobs.filter { allowed($0, now: now) }.map { job in
            .init(id: job.id, scope: job.scope, until: today[job.scope]?.timeIntervalSince1970 ?? time + 7)
        }
        return policy
    }
}

@MainActor final class CareCoordination: ObservableObject {
    static let shared = CareCoordination()
    @Published private(set) var enabled = false
    @Published private(set) var jobs = [GateJob]()
    @Published private(set) var plan = GatePlan()
    @Published private(set) var unavailable = false
    private let client: TaskStatusReading
    private var timer: Timer?
    private var pending = false
    private var again = false
    private var generation = UUID()
    private var askID: UUID?
    private var lastStarted: UUID?
    @Published private(set) var lost = false
    private let defaults: UserDefaults
    private let key = "garden.care.queue"
    var needsDecision: GateJob? {
        jobs.first { $0.pending && !plan.returned.contains($0.id) && !plan.allowed($0, now: Date()) }
    }

    init(client: TaskStatusReading? = nil, defaults: UserDefaults = LibraryProfile.defaults) {
        self.client = client ?? StatusClient()
        self.defaults = defaults
    }

    func restore() {
        if defaults.bool(forKey: key) { setEnabled(true) }
    }

    func setEnabled(_ on: Bool) {
        guard enabled != on else { return }
        enabled = on
        defaults.set(on, forKey: key)
        if !on {
            invalidate()
            client.read(.gate(.init(issued: Date().timeIntervalSince1970, stopping: true))) { [weak self] _ in
                guard let self, !self.enabled else { return }
                self.client.close()
            }
        } else { refresh() }
    }

    func invalidate() {
        timer?.invalidate()
        generation = UUID()
        pending = false
        again = false
        askID = nil
        lastStarted = nil
        client.close()
        plan = GatePlan()
        jobs = []
        unavailable = false
        lost = false
    }

    func approve(_ job: GateJob, forDay: Bool) {
        guard enabled, jobs.contains(where: { $0.id == job.id && $0.scope == job.scope && $0.pending }) else { return }
        plan.allow(job, forDay: forDay, now: Date())
        refresh()
    }

    func handBack(_ job: GateJob) { plan.withdraw(job); refresh() }
    func revoke(_ scope: String) { plan.forget(scope); refresh() }
    func reserve() {
        plan.reservedUntil = plan.reservedUntil == nil ? Date().addingTimeInterval(600) : nil
        refresh()
    }

    var hasLiveJobs: Bool { jobs.contains { $0.pending || $0.stage == .running } }

    var restriction: String? {
        let care = ComputerCare.shared
        if !care.canCoordinate {
            return care.state.active ? care.headline : tr("等电脑稳定", "Waiting for the Mac to settle")
        }
        if DesktopCompanion.shared.environment == .meeting { return tr("会议结束后再安排", "Waiting for meeting to end") }
        if let end = plan.reservedUntil, end > Date() {
            return tr("已为你预留到 ", "Reserved until ") + end.formatted(date: .omitted, time: .shortened)
        }
        return nil
    }

    var headline: String {
        if unavailable || lost { return tr("没收到回执，请查看原工具", "No receipt · check the original tool") }
        if needsDecision != nil { return tr("有工作在等你安排", "A job needs your decision") }
        if let job = jobs.first { return job.pending ? (restriction ?? job.status) : job.status }
        return tr("暂无接入的任务", "No connected jobs")
    }

    func refresh() {
        guard enabled else { return }
        guard !pending else { again = true; return }
        timer?.invalidate()
        let token = generation
        pending = true
        let policy = plan.policy(jobs, now: Date(), clear: restriction == nil)
        client.read(.gate(policy)) { [weak self] result in
            guard let self, token == self.generation, self.enabled else { return }
            self.pending = false
            if case let .jobs(rows) = result {
                self.unavailable = false
                let remaining = Set(rows.map(\.id))
                if self.jobs.contains(where: { ($0.pending || $0.stage == .running) && !remaining.contains($0.id) }) {
                    self.lost = true
                }
                if self.lost && self.jobs.isEmpty && !rows.isEmpty { self.lost = false }
                if let started = rows.first(where: { job in
                    job.stage == .running && self.jobs.contains { $0.id == job.id && $0.pending }
                }) { self.lastStarted = started.id }
                self.plan.reconcile(rows, now: Date())
                if rows != self.jobs { self.jobs = rows }
                if LibraryProfile.name == nil, let job = self.needsDecision, job.id != self.askID,
                   ComputerCare.shared.canSpeak, !ComputerCare.shared.hasNotice,
                   TaskDesk.shared.computerNotice(tr("有工作在等。要我帮你错开时间吗？", "Want me to stagger a waiting job?"), queue: true) {
                    self.askID = job.id
                }
                if let id = self.lastStarted {
                    if !rows.contains(where: { $0.id == id && $0.stage == .running }) { self.lastStarted = nil }
                    else if self.needsDecision == nil && LibraryProfile.name == nil &&
                        ComputerCare.shared.canSpeak && !ComputerCare.shared.hasNotice &&
                        TaskDesk.shared.computerNotice(tr("等候的工作已启动，点这里看进度。", "The waiting job has started. View progress."), queue: true) {
                        self.lastStarted = nil
                    }
                }
            } else { self.unavailable = true }
            if self.again { self.again = false; self.refresh(); return }
            let delay: TimeInterval = self.jobs.contains(where: { $0.pending }) ? 3 : 10
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }
}

struct CoordinationPanel: View {
    @ObservedObject var queue: CareCoordination
    @ObservedObject var care: ComputerCare
    @Environment(\.colorScheme) private var scheme
    private var tint: Color { GardenPalette(scheme).accent }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            Toggle(tr("协调本机重任务", "Coordinate local jobs"), isOn: Binding(
                get: { queue.enabled }, set: { queue.setEnabled($0) }))
                .toggleStyle(.switch).disabled(!care.enabled || LibraryProfile.name != nil)
                .accessibilityIdentifier("queue.enabled")
            Text(LibraryProfile.name != nil && queue === CareCoordination.shared
                 ? tr("只在默认资料库接入本机任务。", "Available in the default library only.")
                 : tr("只安排通过 garden_run.py 接入的编译和模拟器启动。原工具保留命令和执行权。", "Only builds and simulator boots using garden_run.py. Commands stay with the original tool."))
                .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
            if queue.enabled {
                Divider()
                HStack {
                    Text(queue.headline).font(.gardenSection).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(queue.plan.reservedUntil == nil ? tr("留给我 10 分钟", "Reserve 10 min") : tr("结束预留", "Release")) {
                        queue.reserve()
                    }.foregroundStyle(tint).accessibilityIdentifier("queue.reserve")
                }
                if let end = queue.plan.reservedUntil {
                    Text(tr("新任务等到 ", "New jobs wait until ") + end.formatted(date: .omitted, time: .shortened)).font(.gardenMeta)
                }
                if queue.jobs.isEmpty {
                    Text(tr("接入后，在这里选「只排这次」或「今天同类」。已有任务会继续运行。", "Choose once or today when a request arrives. Running work continues."))
                        .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: GardenSpace.group) {
                            ForEach(queue.jobs) { job in row(job) }
                        }
                    }.frame(height: min(CGFloat(queue.jobs.count) * 130, 245))
                }
                if !queue.plan.today.isEmpty {
                    PawList(limit: 90) {
                        ForEach(queue.plan.today.keys.sorted(), id: \.self) { scope in
                            let fields = scope.components(separatedBy: "/")
                            HStack {
                                Text(fields[1] + " · " + fields[2] + " · " + (fields[3] == "build" ? tr("编译", "Build") : tr("模拟器", "Simulator")))
                                    .lineLimit(2).font(.gardenMeta)
                                Spacer()
                                Button(tr("撤回今天授权", "Revoke today")) { queue.revoke(scope) }.foregroundStyle(tint)
                            }
                        }
                    }
                }
                Text(tr("今天同类仅限同一目录、工具和动作，午夜或退出失效。关闭会交还等待项，不中断已启动的工作。",
                        "Today covers the same directory, tool and action until midnight or quit. Turning off returns pending work."))
                    .font(.gardenMeta).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ job: GateJob) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            Text(verbatim: job.label).font(.gardenLink).lineLimit(2)
            if queue.plan.returned.contains(job.id) {
                Text(tr("正在交还，等原工具确认", "Returning · awaiting confirmation")).font(.gardenDetail)
            } else {
                Text(job.pending && job.reason == .ready ? (queue.restriction ?? job.status) : job.status)
                    .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
                if job.pending {
                    HStack(spacing: GardenSpace.group) {
                        if !queue.plan.allowed(job, now: Date()) {
                            Button(tr("只排这次", "Once")) { queue.approve(job, forDay: false) }.accessibilityIdentifier("queue.once")
                            Button(tr("今天同类", "Today")) { queue.approve(job, forDay: true) }.accessibilityIdentifier("queue.day")
                        } else { Text(tr("已托付", "Scheduled")).font(.gardenMeta) }
                        Spacer()
                        Button(tr("交还", "Return")) { queue.handBack(job) }.accessibilityIdentifier("queue.return")
                    }.foregroundStyle(tint).frame(minHeight: 32)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(9)
            .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: GardenRadius.control))
    }
}
#endif
