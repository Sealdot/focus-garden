#if os(macOS)
import SwiftUI

extension GateJob {
    var displayProject: String {
        let generic = ["unknownproject", "源码", "源代码", "代码", "src", "sources", "source", "code"]
        return generic.contains(project.lowercased()) ? tr("项目未识别", "Unknown project") : project
    }

    var taskTitle: String {
        if action == .simulator { return tr("启动模拟器", "Start a simulator") }
        guard let detail else { return tr("执行 Xcode 构建", "Run an Xcode build") }
        let platform: String
        switch detail.platform {
        case .mac: platform = "Mac"
        case .ios: platform = "iOS"
        case .iosSimulator: platform = tr("iOS 模拟器", "iOS Simulator")
        case .watchSimulator: platform = tr("手表模拟器", "watchOS Simulator")
        case .tvSimulator: platform = tr("电视模拟器", "tvOS Simulator")
        case .visionSimulator: platform = tr("visionOS 模拟器", "visionOS Simulator")
        case nil: platform = ""
        }
        let config: String
        switch detail.configuration {
        case .debug: config = tr("调试版", "Debug")
        case .release: config = tr("发布版", "Release")
        case nil: config = ""
        }
        let variant = [platform, config].filter { !$0.isEmpty }.joined(separator: " ")
        let operation: String
        switch detail.work {
        case .compile:
            if variant.isEmpty { return tr("编译项目", "Compile the project") }
            return tr("编译 ", "Build for ") + variant
        case .archive: operation = tr("归档应用", "Archive the app")
        case .test: operation = tr("编译并运行测试", "Build and run tests")
        case .testOnly: operation = tr("运行已有测试", "Run existing tests")
        case .prepareTests: operation = tr("编译测试版本", "Build for testing")
        case .analyze: operation = tr("分析源代码", "Analyze source code")
        case .clean: return tr("清理构建产物", "Clean build products")
        case .packages: return tr("解析项目依赖", "Resolve dependencies")
        case .exportArchive: return tr("导出应用安装包", "Export the app package")
        }
        return variant.isEmpty ? operation : operation + " · " + variant
    }

    var impact: String {
        if action == .simulator {
            return tr("要加载一套模拟系统，运行期间会持续占用内存。",
                      "Loading a simulated device uses memory until it shuts down.")
        }
        guard let detail else {
            return tr("旧请求未提供具体步骤。构建可能占用处理器和内存，放行前请在原工具核对。",
                      "No step details. Builds can use CPU and memory. Check the original tool first.")
        }
        switch detail.work {
        case .test, .testOnly:
            return tr("运行测试可能同时启动应用或模拟器，增加处理器和内存占用。",
                      "Tests may start an app or simulator, increasing CPU and memory use.")
        case .archive:
            return tr("要编译并打包应用，可能同时占用处理器、内存和磁盘。",
                      "Compiling and packaging the app can use CPU, memory and disk.")
        case .analyze:
            return tr("要逐个检查源文件，分析代码时可能占用较多处理器和内存。",
                      "Checking source files can use substantial CPU and memory.")
        case .clean:
            return tr("要删除旧构建文件，文件多时磁盘会忙，通常比编译轻。",
                      "Removing old build files uses disk, usually less work than a build.")
        case .packages:
            return tr("可能需要下载并解压依赖，主要占用网络和磁盘。",
                      "Downloading and extracting packages can use network and disk.")
        case .exportArchive:
            return tr("要读取归档并压缩文件，可能占用处理器和磁盘。",
                      "Reading and compressing the archive can use CPU and disk.")
        case .compile where detail.configuration == .release:
            return tr("发布版通常要优化代码，可能占用较多处理器和内存。",
                      "Release builds usually optimize code, which can use more CPU and memory.")
        case .compile, .prepareTests:
            return tr("要编译并链接多个文件，可能短时占用较多处理器和内存。",
                      "Compiling and linking files may briefly use substantial CPU and memory.")
        }
    }

    var dayScope: String {
        let source = tr("仅限同一目录、同一项目中由 ", "Only in this folder and project, from ") + tool.rawValue
        if action == .simulator {
            return source + tr(" 发起的模拟器启动，不区分设备。", " · simulator starts on any device.")
        }
        if detail == nil {
            return source + tr(" 发起的旧版构建请求，无法区分操作、平台和配置。", " · legacy build requests without step, platform or configuration details.")
        }
        return source + tr(" 发起的「", " · ") + taskTitle + tr("」。", ".")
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
        case .memory: return tr("内存吃紧", "Low memory")
        case .cpu: return tr("处理器繁忙", "CPU busy")
        case .paging: return tr("等内存换出减少", "Waiting for swap activity to ease")
        case .disk: return tr("磁盘空间不足", "Low disk space")
        case .settling: return tr("正在确认电脑是否稳定", "Checking for sustained recovery")
        case .lock: return tr("另一项工作还在用电脑", "Another job holds the lock")
        case .unknown: return tr("读数不全，先等等", "Waiting for missing readings")
        case .approval, .ready: return tr("等待启动确认", "Awaiting start confirmation")
        }
    }
}

/// Scheduling permissions live in this process only. The launcher owns the
/// command, locks, pressure recheck and final start/finish receipts.
struct GatePlan {
    private(set) var once = [UUID: String]()
    struct DailyGrant {
        let expires: Date
        let job: GateJob
    }
    private(set) var today = [String: DailyGrant]()
    private(set) var returned = Set<UUID>()
    var reservedUntil: Date?
    private(set) var review = [UUID: GateJob.Schedule]()
    private var blockedSince = [UUID: Date]()

    mutating func observeResources(_ jobs: [GateJob], critical: Bool, blocked: Bool, now: Date) {
        let ids = Set(jobs.filter(\.pending).map(\.id))
        review = review.filter { ids.contains($0.key) }
        blockedSince = blockedSince.filter { ids.contains($0.key) }
        for job in jobs where job.pending && job.schedule != nil {
            if critical || job.reason == .memory || job.schedule == .critical {
                review[job.id] = .critical
            } else if job.schedule == .prolonged {
                review[job.id] = review[job.id] ?? .prolonged
            } else if blocked && job.reason != .lock {
                let start = blockedSince[job.id] ?? now
                blockedSince[job.id] = start
                if now.timeIntervalSince(start) >= 300 && review[job.id] == nil {
                    review[job.id] = .prolonged
                }
            } else { blockedSince[job.id] = nil }
        }
    }

    func automatic(_ job: GateJob) -> Bool {
        job.pending && job.schedule == .automatic && review[job.id] == nil && !returned.contains(job.id)
    }

    mutating func allow(_ job: GateJob, forDay: Bool, now: Date) {
        guard job.pending, !returned.contains(job.id) else { return }
        if forDay && job.schedule == nil {
            if let end = Calendar.current.dateInterval(of: .day, for: now)?.end {
                today[job.scope] = DailyGrant(expires: end, job: job)
            }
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
        today = today.filter { $0.value.expires > now }
        if let end = reservedUntil, end <= now { reservedUntil = nil }
    }

    func allowed(_ job: GateJob, now: Date) -> Bool {
        job.pending && !returned.contains(job.id) &&
            (once[job.id] == job.scope || (job.schedule == nil && (today[job.scope]?.expires ?? .distantPast) > now))
    }

    func policy(_ jobs: [GateJob], now: Date, clear: Bool) -> GatePolicy {
        let time = now.timeIntervalSince1970
        var policy = GatePolicy(issued: time, returned: Array(returned))
        guard clear, (reservedUntil ?? .distantPast) <= now else { return policy }
        policy.grants = jobs.filter { automatic($0) || allowed($0, now: now) }.map { job in
            let daily = job.schedule == nil ? today[job.scope]?.expires.timeIntervalSince1970 : nil
            return .init(id: job.id, scope: job.scope, until: daily ?? time + 7, automatic: automatic(job))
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
    struct StopReceipt {
        let waiting: Int
        let running: Int
        let daily: Int
        let sent: Bool
    }
    @Published private(set) var stopReceipt: StopReceipt?
    private let client: TaskStatusReading
    private var timer: Timer?
    private var pending = false
    private var again = false
    private var generation = UUID()
    @Published private(set) var decisionID: UUID?
    private var notified = Set<UUID>()
    private var lastStarted: UUID?
    @Published private(set) var missingReceipts = [GateJob]()
    private let defaults: UserDefaults
    private let key = "garden.care.queue"
    var pendingDecisions: [GateJob] {
        guard !unavailable else { return [] }
        let now = Date()
        return jobs.filter { $0.pending && !plan.returned.contains($0.id) && !plan.automatic($0) && !plan.allowed($0, now: now) }
    }
    var needsDecision: GateJob? { pendingDecisions.first }

    init(client: TaskStatusReading? = nil, defaults: UserDefaults = LibraryProfile.defaults) {
        self.client = client ?? StatusClient()
        self.defaults = defaults
    }

    func restore() {
        if defaults.bool(forKey: key) { setEnabled(true) }
    }

    var activeGrants: Int {
        let now = Date()
        return plan.today.values.filter { $0.expires > now }.count
    }

    func setEnabled(_ on: Bool) {
        guard enabled != on else { return }
        enabled = on
        defaults.set(on, forKey: key)
        stopReceipt = nil
        if !on {
            let previous = jobs
            let daily = activeGrants
            invalidate()
            let token = generation
            client.read(.gate(.init(issued: Date().timeIntervalSince1970, stopping: true))) { [weak self] result in
                guard let self, !self.enabled, self.generation == token else { return }
                // The service acknowledges writing the handback request, not a launcher exit.
                let rows: [GateJob]
                let sent: Bool
                if case let .jobs(updated) = result { rows = updated; sent = true }
                else { rows = previous; sent = false }
                self.stopReceipt = StopReceipt(waiting: rows.filter(\.pending).count,
                                               running: rows.filter { $0.stage == .running }.count,
                                               daily: daily, sent: sent)
                self.client.close()
            }
        } else { refresh() }
    }

    func invalidate() {
        timer?.invalidate()
        generation = UUID()
        pending = false
        again = false
        decisionID = nil
        notified.removeAll()
        lastStarted = nil
        client.close()
        plan = GatePlan()
        jobs = []
        unavailable = false
        missingReceipts = []
    }

    func acknowledgeMissingReceipt(_ id: UUID) {
        missingReceipts.removeAll { $0.id == id }
    }

    // Only a transition out of a live state creates a notice. Empty polls
    // cannot recreate a dismissed item, and a late receipt resolves it.
    private func reconcileReceipts(_ rows: [GateJob]) {
        let visible = Set(rows.map(\.id))
        let missing = jobs.filter { ($0.pending || $0.stage == .running) && !visible.contains($0.id) }
        let unresolved = missingReceipts.filter { !visible.contains($0.id) }
        let recent = Array((missing + unresolved).prefix(12))
        if recent != missingReceipts { missingReceipts = recent }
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
            if care.state.active || (care.readings.memory == .warning && !care.state.allowsWork(care.readings)) {
                return care.headline
            }
            return tr("等电脑稳定", "Waiting for the Mac to settle")
        }
        if DesktopCompanion.shared.environment == .meeting { return tr("会议结束后再安排", "Waiting for meeting to end") }
        if let end = plan.reservedUntil, end > Date() {
            return tr("已为你预留到 ", "Reserved until ") + end.formatted(date: .omitted, time: .shortened)
        }
        return nil
    }

    var decisionPrompt: String? {
        guard let job = needsDecision else { return nil }
        return tr("等你决定 · ", "Your decision · ") + job.displayProject + " · " + job.taskTitle
    }

    var liveSummary: String? {
        if let decisionPrompt { return decisionPrompt }
        guard !unavailable, let job = jobs.first(where: { $0.pending || $0.stage == .running }) else { return nil }
        guard job.pending else { return job.status }
        if plan.returned.contains(job.id) { return tr("交还中，等原工具确认", "Returning · awaiting confirmation") }
        if plan.automatic(job) { return tr("自动排队 · ", "Automatic · ") + (restriction ?? job.status) }
        return tr("已放行 · ", "Approved · ") + (restriction ?? job.status)
    }

    func retryDecision(_ id: UUID) { notified.remove(id) }

    private func updateDecision() {
        let next = needsDecision?.id
        if decisionID != next { decisionID = next }
        notified.formIntersection(jobs.filter { $0.pending && !plan.allowed($0, now: Date()) }.map(\.id))
    }

    func decisionReason(_ job: GateJob) -> String {
        switch plan.review[job.id] ?? job.schedule {
        case .critical: return tr("电脑曾进入危急状态", "Your Mac reached critical pressure")
        case .prolonged: return tr("已等电脑恢复 5 分钟", "Waiting for resources for 5 minutes")
        default: return tr("需要你放行", "Approval needed")
        }
    }

    func refresh() {
        guard enabled else { return }
        guard !pending else { updateDecision(); again = true; return }
        timer?.invalidate()
        let token = generation
        pending = true
        let care = ComputerCare.shared
        plan.observeResources(jobs, critical: care.readings.heat == .critical || care.readings.memory == .critical,
                              blocked: !care.canCoordinate && ComputerCare.screenAvailable, now: Date())
        updateDecision()
        let policy = plan.policy(jobs, now: Date(), clear: restriction == nil)
        client.read(.gate(policy)) { [weak self] result in
            guard let self, token == self.generation, self.enabled else { return }
            self.pending = false
            if case let .jobs(rows) = result {
                self.unavailable = false
                self.reconcileReceipts(rows)
                if let started = rows.first(where: { job in
                    job.schedule == nil && job.stage == .running && self.jobs.contains { $0.id == job.id && $0.pending }
                }) { self.lastStarted = started.id }
                self.plan.reconcile(rows, now: Date())
                if rows != self.jobs { self.jobs = rows }
                self.plan.observeResources(rows, critical: care.readings.heat == .critical || care.readings.memory == .critical,
                                           blocked: !care.canCoordinate && ComputerCare.screenAvailable, now: Date())
                self.updateDecision()
                if self === CareCoordination.shared, LibraryProfile.name == nil,
                   let job = self.pendingDecisions.first(where: { !self.notified.contains($0.id) }),
                   TaskDesk.shared.requestDecision(job, reason: self.decisionReason(job)) {
                    self.notified.insert(job.id)
                }
                if let id = self.lastStarted {
                    if !rows.contains(where: { $0.id == id && $0.stage == .running }) { self.lastStarted = nil }
                    else if self.needsDecision == nil && LibraryProfile.name == nil &&
                        ComputerCare.shared.canSpeak && !ComputerCare.shared.hasNotice &&
                        TaskDesk.shared.computerNotice(tr("等候的工作已启动，点这里看进度。", "The waiting job has started. View progress."), queue: true) {
                        self.lastStarted = nil
                    }
                }
            } else { self.unavailable = true; self.updateDecision() }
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

/// Both ways of stopping coordination have identical consequences for the launcher.
/// Keep this preview live as new receipts arrive, with no changes to scheduling.
struct CareStopReview: View {
    @ObservedObject var queue: CareCoordination
    let stopCare: Bool
    let cancel: () -> Void
    let confirm: () -> Void
    @Environment(\.colorScheme) private var scheme
    private var colors: GardenPalette { GardenPalette(scheme) }
    private var prefix: String { stopCare ? "care.stop" : "queue.stop" }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            Text(stopCare ? tr("停止照看电脑？", "Stop computer care?") : tr("停止协调重任务？", "Stop scheduling jobs?"))
                .font(.gardenQuestion)
            PawList(limit: 272) {
                Text(stopCare
                     ? tr("停止检查和提醒。保留最近 24 小时的提醒记录，退出时景时清空。", "Checks and alerts stop. The last 24 hours of alert history stay until you quit.")
                     : tr("电脑检查、提醒设置和历史记录保持不变。", "Checks, alert settings and alert history stay unchanged."))
                if queue.enabled {
                    if queue.unavailable {
                        Text(tr("回执不全，以下为上次状态。请到原工具核实。", "Some receipts are missing. Check the original tool for current status."))
                            .foregroundStyle(colors.warning)
                    }
                    if queue.jobs.count >= 12 {
                        Text(tr("仅显示前 12 项。其他排队任务请回原工具核实。", "Only 12 jobs are shown. Check additional jobs in their original tools."))
                            .foregroundStyle(colors.warning)
                    }
                    let waiting = queue.jobs.filter(\.pending)
                    let running = queue.jobs.filter { $0.stage == .running }
                    Text(tr("停止协调，撤销单次放行和 \(queue.activeGrants) 条今日授权，结束预留。", "Scheduling stops. One-time approvals, daily permissions (\(queue.activeGrants)) and reservations end."))
                    group(tr("交还排队中的 \(waiting.count) 项", "Return waiting jobs (\(waiting.count))"), jobs: waiting)
                    group(tr("已启动的 \(running.count) 项继续运行", "Keep running (\(running.count))"), jobs: running)
                    Text(tr("继续从原入口提交的任务可能等到超时。", "New submissions through the same launcher may time out."))
                        .foregroundStyle(colors.muted)
                }
            }.font(.gardenDetail)
            HStack {
                Button(tr("取消", "Cancel"), action: cancel)
                    .buttonStyle(ActionStyle(secondary: true, compact: true)).accessibilityIdentifier(prefix + ".cancel")
                Spacer()
                Button(tr("确认停止", "Confirm stop"), role: .destructive, action: confirm)
                    .buttonStyle(ActionStyle(compact: true)).accessibilityIdentifier(prefix + ".confirm")
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func group(_ title: String, jobs: [GateJob]) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            Text(title).font(.gardenLink)
            ForEach(jobs) { job in
                Text(verbatim: job.displayProject + " · " + job.tool.rawValue + " · " + job.taskTitle)
                    .foregroundStyle(colors.muted)
            }
        }
    }
}

struct QueueStopReceipt: View {
    @ObservedObject var queue: CareCoordination
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if let result = queue.stopReceipt {
            let detail = result.sent
                ? tr("已请求交还 \(result.waiting) 项，已启动的 \(result.running) 项继续运行。", "Return requests sent (\(result.waiting)). Jobs left running (\(result.running)).")
                : tr("未收到交还回执，请回原工具核实。", "No handback receipt. Check the original tool.")
            if result.waiting + result.running >= 12 {
                Text(tr("回执仅含前 12 项，其余任务请回原工具核实。", "Receipt limited to 12 jobs. Check the original tools for others."))
                    .font(.gardenDetail).foregroundStyle(GardenPalette(scheme).warning)
            }
            Text(tr("已停止协调，撤销 \(result.daily) 条今日授权。", "Scheduling stopped. Daily permissions revoked (\(result.daily)). ") + detail)
                .font(.gardenDetail).foregroundStyle(result.sent ? GardenPalette(scheme).muted : GardenPalette(scheme).warning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CoordinationPanel: View {
    @ObservedObject var queue: CareCoordination
    @ObservedObject var care: ComputerCare
    @State private var confirmingStop = false
    @Environment(\.colorScheme) private var scheme
    private var colors: GardenPalette { GardenPalette(scheme) }

    var body: some View {
        if confirmingStop && queue.enabled {
            CareStopReview(queue: queue, stopCare: false, cancel: { confirmingStop = false }) {
                confirmingStop = false
                queue.setEnabled(false)
            }
        } else {
            controls
        }
    }

    private var schedulingHint: String {
        if Bundle.main.bundleIdentifier == "studio.shijing.focusgarden.waitpreview" {
            return tr("已授权的助手任务会在电脑稳定后自动启动。危急、久等或旧版请求需要你决定。",
                      "Authorized agent jobs start automatically when stable. Critical pressure, long waits and legacy requests need your decision.")
        }
        return tr("先放行一次或授权今天的同类任务。电脑稳定后，已放行的任务才会启动。",
                  "Approve one job or similar jobs for today. Approved jobs start when your Mac is ready.")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            if queue.enabled {
                if queue.unavailable {
                    Text(tr("正在重试连接，任务状态可能有延迟。", "Reconnecting. Job status may be out of date."))
                        .font(.gardenDetail).foregroundStyle(colors.muted)
                } else if queue.jobs.isEmpty && queue.missingReceipts.isEmpty {
                    Text(tr("暂无接入的任务", "No connected jobs")).font(.gardenSection)
                }
                if !queue.jobs.isEmpty || !queue.missingReceipts.isEmpty {
                    PawList(limit: 326) {
                        // Keep the mailbox order so approving a job doesn't move another button under the pointer.
                        ForEach(queue.jobs) { job in
                            JobDecisionCard(queue: queue, job: job)
                                .id(job.id.uuidString + job.scope)
                        }
                        ForEach(queue.missingReceipts) { job in
                            missingReceipt(job)
                        }
                    }
                }
                if !queue.plan.today.isEmpty { dailyGrants }
                if queue.jobs.isEmpty && queue.missingReceipts.isEmpty && !queue.unavailable {
                    Text(schedulingHint)
                        .font(.gardenDetail).foregroundStyle(colors.muted)
                }
            }
            HStack(spacing: GardenSpace.related) {
                Toggle(tr("协调本机重任务", "Coordinate jobs"), isOn: Binding(
                    get: { queue.enabled }, set: { on in
                        if on { queue.setEnabled(true) } else { confirmingStop = true }
                    }))
                    .toggleStyle(.switch).controlSize(.small)
                    .disabled(!care.enabled || LibraryProfile.name != nil)
                    .accessibilityIdentifier("queue.enabled")
                    .help(tr("关闭会取消排队，不会停止运行中的工作。", "Turning this off cancels waiting jobs. Running work continues."))
                Spacer(minLength: 0)
                if queue.enabled {
                    Button(queue.plan.reservedUntil == nil ? tr("为我预留 10 分钟", "Reserve 10 min") : tr("结束预留", "End reservation")) {
                        queue.reserve()
                    }.foregroundStyle(colors.accent).frame(minHeight: GardenSurface.menu.tapHeight)
                        .accessibilityIdentifier("queue.reserve")
                        .help(tr("预留期间不启动新任务，已启动的工作继续。", "Hold new starts. Running jobs continue."))
                }
            }.font(.gardenDetail).foregroundStyle(colors.muted)
            if let end = queue.plan.reservedUntil {
                Text(tr("已启动的工作继续。新任务等到 ", "Running jobs continue. Hold new starts until ") + end.formatted(date: .omitted, time: .shortened))
                    .font(.gardenDetail).foregroundStyle(colors.muted)
            }
            if !queue.enabled {
                QueueStopReceipt(queue: queue)
                Text(LibraryProfile.name != nil && queue === CareCoordination.shared
                     ? tr("只在默认资料库接入本机任务。", "Available in the default library only.")
                     : schedulingHint)
                    .font(.gardenDetail).foregroundStyle(colors.muted)
            }
        }.foregroundStyle(colors.ink)
    }

    private func missingReceipt(_ job: GateJob) -> some View {
        let submitted = Date(timeIntervalSince1970: job.created)
            .formatted(.dateTime.month().day().hour().minute().locale(AppLanguage.shared.locale))
        let tool = job.tool.rawValue
        let message = job.pending
            ? tr("未确认是否启动，请在 \(tool) 核对。", "Start unconfirmed. Check \(tool).")
            : tr("未收到结果，请在 \(tool) 查看。", "No result received. Check \(tool).")
        return VStack(alignment: .leading, spacing: GardenSpace.label) {
            Text(verbatim: job.displayProject + " · " + job.taskTitle).font(.gardenLink)
            Text(tr("提交于 ", "Submitted ") + submitted)
                .font(.gardenDetail).foregroundStyle(colors.muted)
            HStack(spacing: GardenSpace.related) {
                Text(message).font(.gardenDetail).foregroundStyle(colors.muted)
                Spacer(minLength: 0)
                Button(tr("知道了", "Dismiss")) { queue.acknowledgeMissingReceipt(job.id) }
                    .buttonStyle(ActionStyle(secondary: true, compact: true)).fixedSize()
                    .accessibilityIdentifier("queue.dismissReceipt")
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private var dailyGrants: some View {
        PawList(limit: 90) {
            ForEach(queue.plan.today.keys.sorted(), id: \.self) { scope in
                if let job = queue.plan.today[scope]?.job {
                    HStack {
                        Text(verbatim: job.displayProject + " · " + job.tool.rawValue + " · " + job.taskTitle)
                            .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(tr("撤回今天授权", "Revoke today")) { queue.revoke(scope) }
                            .font(.gardenDetail).foregroundStyle(colors.accent).fixedSize()
                            .accessibilityIdentifier("queue.revoke")
                    }
                }
            }
        }
    }
}

private struct JobDecisionCard: View {
    @ObservedObject var queue: CareCoordination
    let job: GateJob
    @Environment(\.colorScheme) private var scheme
    @State private var confirmingDay = false
    private var colors: GardenPalette { GardenPalette(scheme) }
    private var automatic: Bool { queue.plan.automatic(job) }
    private var approved: Bool { queue.plan.allowed(job, now: Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                HStack(alignment: .firstTextBaseline, spacing: GardenSpace.related) {
                    Text(verbatim: job.displayProject).font(.gardenQuestion)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Text(verbatim: job.tool.rawValue).font(.gardenDetail).foregroundStyle(colors.muted).fixedSize()
                }
                Text(job.taskTitle).font(.gardenSection)
                if job.pending && !automatic && !approved && !queue.plan.returned.contains(job.id) {
                    Text(job.impact).font(.gardenDetail).foregroundStyle(colors.muted)
                        .padding(.top, GardenSpace.label)
                }
            }
            if queue.unavailable {
                Text(tr("暂时无法更新任务状态", "Job status unavailable")).font(.gardenLink)
            } else if queue.plan.returned.contains(job.id) {
                Text(tr("正在取消排队，等原工具确认", "Cancelling · awaiting confirmation")).font(.gardenLink)
            } else if job.pending {
                Divider()
                if automatic {
                    Text(tr("自动排队，电脑稳定后启动", "Queued · starts automatically when stable")).font(.gardenSection)
                    HStack {
                        Text(progress).font(.gardenDetail).foregroundStyle(colors.muted)
                        Spacer(minLength: 0)
                        cancelWait
                    }
                } else if approved {
                    HStack(spacing: GardenSpace.related) {
                        PawRowIcon(symbol: "checkmark.circle.fill")
                        Text(job.schedule != nil || (queue.plan.today[job.scope]?.expires ?? .distantPast) <= Date()
                             ? tr("本次已放行，尚未启动", "Approved once · not started")
                             : tr("今天同类已放行，尚未启动", "Approved today · not started"))
                            .font(.gardenSection)
                    }.foregroundStyle(colors.accent)
                    HStack {
                        Text(progress).font(.gardenDetail).foregroundStyle(colors.muted)
                        Spacer(minLength: 0)
                        cancelWait
                    }
                } else if confirmingDay {
                    dayConfirmation
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: GardenSpace.related) {
                        PawRowIcon(symbol: "clock")
                        Text(tr("等你决定", "Waiting for your approval"))
                    }.font(.gardenSection).foregroundStyle(colors.warning)
                    Text(approvalHint).font(.gardenDetail).foregroundStyle(colors.muted)
                    HStack(spacing: GardenSpace.related) {
                        Button(job.schedule == nil ? tr("放行这次", "Allow once") : tr("恢复后启动", "Start when ready")) { queue.approve(job, forDay: false) }
                            .buttonStyle(ActionStyle(compact: true)).accessibilityIdentifier("queue.once")
                        if job.schedule == nil {
                            Button(tr("放行同类…", "Allow today…")) { confirmingDay = true }
                                .buttonStyle(ActionStyle(secondary: true, compact: true)).accessibilityIdentifier("queue.day")
                        }
                        Spacer(minLength: 0)
                        cancelWait
                    }
                }
            } else {
                Text(job.status).font(.gardenLink)
                    .foregroundStyle(job.stage == .failed || job.stage == .expired ? colors.warning : colors.accent)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading).padding(GardenSpace.group)
        .background(colors.field, in: RoundedRectangle(cornerRadius: GardenRadius.card))
        .overlay(RoundedRectangle(cornerRadius: GardenRadius.card).strokeBorder(colors.rule))
        .onChange(of: approved) { _, _ in confirmingDay = false }
    }

    private var approvalHint: String {
        if job.schedule != nil {
            return queue.decisionReason(job) + tr("。等电脑稳定后启动，还是取消排队？", ". Start when stable or cancel the wait?")
        }
        let next = tr("放行后，电脑空闲时启动。", "Once approved, the job starts when your Mac is ready.")
        if job.reason == .approval || job.reason == .ready { return next }
        return job.status + tr("。", ". ") + next
    }

    private var progress: String {
        if queue.plan.reservedUntil != nil, let restriction = queue.restriction { return restriction }
        switch job.reason {
        case .memory: return tr("等内存恢复", "Waiting for memory to recover")
        case .cpu: return tr("等处理器空下来", "Waiting for CPU")
        case .ready, .approval: return queue.restriction ?? tr("正在等待启动回执", "Waiting for start confirmation")
        default: return job.status
        }
    }

    private var cancelWait: some View {
        Button { queue.handBack(job) } label: {
            Text(tr("取消排队", "Cancel wait")).font(.gardenDetail).foregroundStyle(colors.muted)
                .frame(minHeight: GardenSurface.menu.tapHeight).contentShape(Rectangle())
        }.fixedSize().accessibilityIdentifier("queue.return")
            .help(tr("只将这项等待交还原工具，今日授权不变。", "Return only this job. Daily permissions stay unchanged."))
    }

    private var dayConfirmation: some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            Text(tr("今天也放行同类任务？", "Allow matching jobs today?")).font(.gardenSection)
            Text(job.dayScope + tr("同类任务无需再确认，到午夜或退出时景时失效。", " Matching jobs skip approval until midnight or quit."))
                .font(.gardenDetail).foregroundStyle(colors.muted)
            HStack {
                Button(tr("返回", "Back")) { confirmingDay = false }
                    .buttonStyle(ActionStyle(secondary: true, compact: true)).accessibilityIdentifier("queue.day.cancel")
                Spacer()
                Button(tr("放行今天同类", "Allow for today")) {
                    confirmingDay = false
                    queue.approve(job, forDay: true)
                }.buttonStyle(ActionStyle(compact: true)).accessibilityIdentifier("queue.day.confirm")
            }
        }
    }
}
#endif
