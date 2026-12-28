#if os(macOS)
import SwiftUI
import Combine
import Darwin

/// All measurements are machine-wide. A warning says nothing about which
/// process caused it. The status readers have no authority over job starts.
struct CareReadings {
    enum Level { case normal, warning, critical }
    var memory: Level?
    var heat: Level?
    var busy: Double?
    var freeGB: Double?
    var swapMBps: Double?

    static func memoryLevel() -> Level? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        switch level { case 1: return .normal; case 2: return .warning; case 4: return .critical; default: return nil }
    }
}

struct SwapCounter {
    var previous: (UInt64, Double)?
    mutating func rate(pages: UInt64?, at now: Double) -> Double? {
        defer { previous = pages.map { ($0, now) } }
        guard let (last, time) = previous, let pages, pages >= last,
              now > time, now - time <= 25 else { return nil }
        return Double(pages - last) * Double(vm_kernel_page_size) / 1_048_576 / (now - time)
    }

    static func read() -> UInt64? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.stride)
        let capacity = Int(count)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        return result == KERN_SUCCESS ? vm.swapouts : nil
    }
}

struct CareState {
    enum Reason: String, CaseIterable {
        case hot, memory, space, cpu, paging
        var message: String {
            switch self {
            case .hot: return tr("电脑有点热", "Your Mac is getting hot")
            case .memory: return tr("内存有点紧", "Memory is running low")
            case .space: return tr("磁盘空间有点少", "Disk space is running low")
            case .paging: return tr("内存正频繁写入磁盘", "Heavy memory swapping")
            case .cpu: return tr("处理器忙了一会儿", "The processor has been busy")
            }
        }
    }

    private(set) var reasons = Set<Reason>()
    private(set) var recovery: TimeInterval?
    private(set) var priority: Reason?
    private var affected = Set<Reason>()
    private var memorySince: TimeInterval?
    private var busyCount = 0
    private var pagesBusy = 0
    private var diskSince: TimeInterval?
    private var lastDisk: TimeInterval?
    private var lastSample: TimeInterval?
    private var lastAlert: TimeInterval?
    private var criticalReported = false
    var active: Bool { priority != nil }
    var diskInterval: TimeInterval { diskSince != nil || reasons.contains(.space) ? 60 : 300 }

    /// Thermal and memory events may occur between ticks. They must not
    /// advance the two disk samples or six independent CPU intervals.
    mutating func observe(_ input: CareReadings, at now: TimeInterval,
                          cpuTick: Bool, diskTick: Bool) -> Bool {
        let wasBusy = active
        if let heat = input.heat {
            if heat == .normal { reasons.remove(.hot) } else { reasons.insert(.hot) }
        }
        if input.memory == .normal {
            memorySince = nil
            reasons.remove(.memory)
        } else if let memory = input.memory {
            if memorySince == nil { memorySince = now }
            if memory == .critical || now - (memorySince ?? now) >= 60 { reasons.insert(.memory) }
        } else { memorySince = nil }
        if cpuTick {
            if let lastSample, now - lastSample > 25 { busyCount = 0; pagesBusy = 0; recovery = nil }
            pagesBusy = (input.swapMBps ?? 0) >= 8 ? pagesBusy + 1 : 0
            if pagesBusy >= 2 || (pagesBusy == 1 && input.memory == .warning) { reasons.insert(.paging) }
            if let writes = input.swapMBps, writes < 2 { reasons.remove(.paging) }
            lastSample = now
            busyCount = (input.busy ?? 0) > 0.9 ? busyCount + 1 : 0
            if busyCount >= 6 { reasons.insert(.cpu) }
            if let value = input.busy, value < 0.75 { reasons.remove(.cpu) }
        }
        if diskTick {
            lastDisk = now
            if let free = input.freeGB, free < 10 {
                if let since = diskSince, now - since >= 60 { reasons.insert(.space) }
                if diskSince == nil { diskSince = now }
            } else {
                diskSince = nil
                if let free = input.freeGB, free >= 15 { reasons.remove(.space) }
            }
        }
        let critical = input.heat == .critical || input.memory == .critical
        affected.formUnion(reasons)
        if reasons.isEmpty {
            if wasBusy {
                // A missing sample or a rebound during the settling minute must
                // not turn into a recovery message, even before a fresh alert.
                guard !affected.contains(.memory) || input.memory == .normal,
                      !affected.contains(.hot) || input.heat == .normal,
                      !affected.contains(.cpu) || (input.busy ?? 1) < 0.75,
                      !affected.contains(.paging) || (input.swapMBps ?? 8) < 2,
                      !affected.contains(.space) || (input.freeGB ?? 0) >= 15 else {
                    recovery = nil
                    return false
                }
                if recovery == nil { recovery = now }
                if now - (recovery ?? now) >= 60 {
                    affected.removeAll()
                    priority = nil
                    recovery = nil
                    criticalReported = false
                }
            }
            return false
        }
        recovery = nil
        if input.heat == .critical { priority = .hot }
        else if input.memory == .critical { priority = .memory }
        else { priority = [Reason.hot, .memory, .paging, .cpu, .space].first { reasons.contains($0) } }
        let escalated = critical && !criticalReported
        if critical { criticalReported = true }
        if escalated || (!wasBusy && now - (lastAlert ?? -.infinity) >= 900) {
            lastAlert = now
            return true
        }
        return false
    }

    func shouldCheckDisk(at now: TimeInterval) -> Bool {
        now - (lastDisk ?? -.infinity) >= diskInterval
    }
}

private struct ProcessorTicks {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32

    static func read() -> Self? {
        var value = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: value) / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &value) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = value.cpu_ticks
        return Self(user: t.0, system: t.1, idle: t.2, nice: t.3)
    }

    func load(since older: Self) -> Double? {
        let working = Double(user &- older.user) + Double(system &- older.system) + Double(nice &- older.nice)
        let total = working + Double(idle &- older.idle)
        return total > 0 ? working / total : nil
    }
}

@MainActor final class ComputerCare: ObservableObject {
    static let shared = ComputerCare()
    @Published private(set) var enabled = false
    @Published private(set) var hasNotice = false
    @Published private(set) var state = CareState()
    @Published private(set) var readings = CareReadings()
    @Published private(set) var history = [(Date, CareState.Reason)]()
    @Published var tellWhenReady = false
    // This instance is never attached to a project or to the invitation timer.
    let question = WaitingGuide()
    private var pressure: DispatchSourceMemoryPressure?
    private var timer: Timer?
    private var observers = Set<AnyCancellable>()
    private var sleeping = Set<String>()
    private var previous: ProcessorTicks?
    private weak var studio: Studio?
    private let defaults = LibraryProfile.defaults
    private let key = "garden.care.enabled"
    private var generation = UUID()
    private var dismissed = false
    private var swap = SwapCounter()
    private var pendingAlert = false
    private var pendingRecovery = false
    private var sampledAt: Double?
    var reduceActivity: Bool {
        enabled && (state.active || readings.memory == .warning || (readings.swapMBps ?? 0) >= 8)
    }

    static var screenAvailable: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String:Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool != true &&
            session["kCGSSessionOnConsoleKey"] as? Bool != false && CGDisplayIsAsleep(CGMainDisplayID()) == 0
    }

    var canSpeak: Bool {
        enabled && sleeping.isEmpty && studio?.active?.phase != .running && Self.screenAvailable &&
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 4
    }

    var canCoordinate: Bool {
        guard let sampledAt, ProcessInfo.processInfo.systemUptime - sampledAt <= 25 else { return false }
        return enabled && sleeping.isEmpty && Self.screenAvailable && !state.active &&
            readings.memory == .normal && readings.heat == .normal &&
            (readings.busy ?? 1) < 0.90 && (readings.freeGB ?? 0) >= 10 && (readings.swapMBps ?? 0) < 8
    }

    var headline: String {
        if state.recovery != nil { return tr("电脑缓过来了，再观察一分钟", "Cooling down · checking for a minute") }
        if let reason = state.priority { return reason.message }
        if readings.memory == .warning || (readings.freeGB ?? 100) < 10 {
            return tr("正在确认电脑的情况", "Checking again shortly")
        }
        if readings.memory == nil || readings.heat == nil || readings.freeGB == nil || readings.busy == nil {
            return tr("部分数据还没拿到", "Some readings aren't available yet")
        }
        return tr("电脑现在挺顺畅", "Your Mac looks fine")
    }

    func start(_ studio: Studio) {
        self.studio = studio
        if defaults.bool(forKey: key) { setEnabled(true) }
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        enabled = value
        defaults.set(value, forKey: key)
        if !value {
            CareCoordination.shared.setEnabled(false)
            stopReading()
            observers.removeAll()
            sleeping.removeAll()
            clearHistory()
            tellWhenReady = false
            return
        }
        if let studio {
            studio.$data.map { [$0.identity?.key ?? "", $0.spaceID ?? ""] }
                .removeDuplicates().dropFirst().sink { [weak self] _ in
                    CareCoordination.shared.setEnabled(false)
                    self?.history.removeAll()
                    self?.question.discard()
                    self?.tellWhenReady = false
                }.store(in: &observers)
        }
        let center = NSWorkspace.shared.notificationCenter
        for (name, flag, off) in [
            (NSWorkspace.willSleepNotification, "power", true),
            (NSWorkspace.didWakeNotification, "power", false),
            (NSWorkspace.screensDidSleepNotification, "display", true),
            (NSWorkspace.screensDidWakeNotification, "display", false),
            (NSWorkspace.sessionDidResignActiveNotification, "session", true),
            (NSWorkspace.sessionDidBecomeActiveNotification, "session", false)
        ] {
            center.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] _ in
                guard let self, self.enabled else { return }
                if off { self.sleeping.insert(flag); self.stopReading() }
                else if self.sleeping.remove(flag) != nil && self.sleeping.isEmpty { self.read() }
            }.store(in: &observers)
        }
        NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.sample(tick: false) }.store(in: &observers)
        read()
        if LibraryProfile.name == nil { CareCoordination.shared.restore() }
    }

    private func read() {
        let token = UUID()
        generation = token
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, self.generation == token, let event = self.pressure?.data else { return }
            if event.contains(.critical) { self.readings.memory = .critical }
            else if event.contains(.warning) { self.readings.memory = .warning }
            else if event.contains(.normal) { self.readings.memory = .normal }
            self.sample(tick: false)
        }
        pressure = source
        source.resume()
        readings.memory = CareReadings.memoryLevel()
        sample(tick: true)
        let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if self?.generation == token { self?.sample(tick: true) }
            }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopReading() {
        generation = UUID()
        pressure?.cancel()
        pressure = nil
        timer?.invalidate()
        timer = nil
        state = CareState()
        readings = CareReadings()
        previous = nil
        swap = SwapCounter()
        sampledAt = nil
        pendingAlert = false
        pendingRecovery = false
        CareCoordination.shared.refresh()
        hasNotice = false
        dismissed = false
    }

    private func sample(tick: Bool) {
        guard enabled, sleeping.isEmpty else { return }
        if let last = history.last, last.0.timeIntervalSinceNow <= -86400 {
            history.removeAll { $0.0.timeIntervalSinceNow <= -86400 }
        }
        let now = ProcessInfo.processInfo.systemUptime
        var input = readings
        switch ProcessInfo.processInfo.thermalState {
        case .nominal, .fair: input.heat = .normal
        case .serious: input.heat = .warning
        case .critical: input.heat = .critical
        @unknown default: input.heat = nil
        }
        if tick {
            sampledAt = now
            if let memory = CareReadings.memoryLevel() { input.memory = memory }
            input.swapMBps = swap.rate(pages: SwapCounter.read(), at: now)
            let ticks = ProcessorTicks.read()
            input.busy = previous.flatMap { ticks?.load(since: $0) }
            previous = ticks
        }
        let disk = tick && state.shouldCheckDisk(at: now)
        if disk {
            let url = FileManager.default.homeDirectoryForCurrentUser
            let available = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            input.freeGB = available?.volumeAvailableCapacityForImportantUsage.map { Double($0) / 1e9 }
        }
        readings = input
        let wasBusy = state.active
        let notify = state.observe(input, at: now, cpuTick: tick, diskTick: disk)
        if notify || !state.active { dismissed = false }
        if hasNotice != (state.active && !dismissed) { hasNotice = state.active && !dismissed }
        let resolved = wasBusy && !state.active
        if notify, let reason = state.priority {
            history = [(Date(), reason)] + history.filter { $0.0.timeIntervalSinceNow > -86400 }.prefix(19)
        }
        if notify { pendingAlert = true }
        if !state.active { pendingAlert = false }
        if state.active { pendingRecovery = false }
        if resolved {
            pendingRecovery = tellWhenReady
            tellWhenReady = false
        }
        if notify || resolved || !tick { CareCoordination.shared.refresh() }
        guard canSpeak else { return }
        // Keep a missed alert only while it is still actionable. Do not spend
        // the cooldown on a bubble rejected during typing or a meeting.
        if pendingAlert && !dismissed && state.recovery == nil &&
            TaskDesk.shared.computerNotice(headline + tr("。我已减少动画，点这里看看。", ". I've reduced motion. View details.")) {
            pendingAlert = false
        }
        if pendingRecovery && readings.memory == .normal &&
            TaskDesk.shared.computerNotice(tr("电脑缓过来了。", "Your Mac has settled down.")) {
            pendingRecovery = false
        }
    }

    func dismiss() { dismissed = true; pendingAlert = false; hasNotice = false }
    func clearHistory() { history.removeAll(); question.discard() }

    static func questionText(_ reasons: [CareState.Reason]) -> String {
        let symptoms = reasons.map(\.message).joined(separator: tr("、", ", "))
        return tr("刚才 Mac 提示「\(symptoms)」。请用简单的话解释可能的原因，给一个不会丢失工作的建议。只给建议，不执行操作。",
                  "My Mac reported: \(symptoms). Explain possible causes simply and suggest one way to avoid losing work. Advice only, no actions.")
    }
}

struct CarePanel: View {
    @ObservedObject var care: ComputerCare
    @State private var showHistory = false
    @Environment(\.colorScheme) private var scheme
    private var muted: Color { GardenPalette(scheme).muted }
    @ObservedObject private var question: WaitingGuide

    init(care: ComputerCare) {
        self.care = care
        self.question = care.question
    }

    var body: some View {
        if care.enabled && question.preview != nil {
            SendPreview(guide: question)
        } else if care.enabled && !question.answer.isEmpty {
            Text(tr("Codex 的建议", "Advice from Codex")).font(.gardenSection)
            ScrollView { Text(verbatim: question.answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                .frame(height: 215)
            Text(tr("这是建议，时景没有操作电脑。", "Advice only. No action has been taken.")).foregroundStyle(muted)
            Button(tr("看完了", "Done")) { question.discard() }
        } else {
            PawList { settings }
        }
    }

    @ViewBuilder private var settings: some View {
        HStack {
            Text(tr("电脑忙时提醒我", "Alert when busy")).font(.gardenSection)
            Spacer()
            Button(care.enabled ? tr("关闭提醒", "Turn off") : tr("开启提醒", "Turn on")) {
                care.setEnabled(!care.enabled)
            }.buttonStyle(ActionStyle(secondary: true, compact: true)).accessibilityIdentifier("care.enable")
        }
        if care.enabled {
            Label(care.headline, systemImage: "desktopcomputer").font(.gardenSection)
            DisclosureGroup(tr("查看读数", "View readings")) {
                line(tr("内存", "Memory"), level(care.readings.memory))
                line(tr("内存换出", "Swap out"), care.readings.swapMBps.map { String(format: "%.1f MiB/s", $0) })
                line(tr("发热", "Temperature"), level(care.readings.heat))
                line(tr("处理器使用率", "Processor use"), care.readings.busy.map { "\(Int(($0 * 100).rounded()))%" })
                line(tr("主目录所在磁盘", "Home disk"), care.readings.freeGB.map {
                    tr("还剩 ", "Free ") + String(format: "%.1f GB", $0)
                })
            }.font(.gardenDetail)
            if care.state.active {
                if care.state.reasons.count > 1 {
                    Text(CareState.Reason.allCases.filter { care.state.reasons.contains($0) && $0 != care.state.priority }
                        .map(\.message).joined(separator: tr("、", ", "))).font(.gardenDetail)
                }
                Text(care.state.priority == .space
                     ? tr("先看看哪些文件不再需要。我不会删除文件。", "Review files you no longer need. I won't delete any.")
                     : tr("我已减少动画。建议暂缓编译，等电脑稳定一分钟。", "I've reduced animations. Consider waiting to start new work."))
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(tr("恢复时告诉我", "Tell me when it recovers"), isOn: $care.tellWhenReady).toggleStyle(.checkbox)
                if care.hasNotice { Button(tr("收起这次提醒", "Dismiss this alert")) { care.dismiss() } }
            }
            if care.state.active || !care.history.isEmpty {
                DisclosureGroup(tr("为什么要等", "Why wait?")) {
                    Text(tr("多项工作一起运行可能拖慢电脑。只能看到整台电脑的情况，无法判断是哪个应用引起的。",
                            "Several tasks can slow a Mac down. These readings can't identify which app caused it."))
                        .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                    Button(tr("问 Codex，先看要发的内容", "Ask Codex · preview first")) {
                        let active = CareState.Reason.allCases.filter { care.state.reasons.contains($0) }
                        let fallback = care.state.priority ?? care.history.first?.1
                        let reasons = active.isEmpty ? [fallback].compactMap { $0 } : active
                        guard !reasons.isEmpty else { return }
                        question.prepareOnce(ComputerCare.questionText(reasons))
                    }.accessibilityIdentifier("care.prepare")
                }
            }
            DisclosureGroup(tr("最近的提醒", "Recent alerts"), isExpanded: $showHistory) {
                if care.history.isEmpty { Text(tr("还没有提醒", "Nothing yet")) }
                else {
                    ForEach(care.history.prefix(3), id: \.0) { date, reason in
                        HStack { Text(date, style: .time); Spacer(); Text(reason.message) }.font(.gardenMeta)
                    }
                    Button(tr("清除记录", "Clear history")) { care.clearHistory() }
                }
            }
        }
        Text(care.enabled
             ? tr("关闭后停止检查，清除提醒记录。", "Turning off stops checks and clears alert history.")
             : tr("开启后，我会留意内存、发热、处理器和磁盘。电脑忙时减少动画，等你方便再提醒。不会关闭应用。",
                  "Checks memory, heat, processor and disk space locally. No screen or file contents."))
            .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ title: String, _ value: String?) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value ?? tr("暂时看不到", "Unavailable")).foregroundStyle(muted)
        }
    }

    private func level(_ value: CareReadings.Level?) -> String? {
        guard let value else { return nil }
        switch value {
        case .normal: return tr("正常", "Normal")
        case .warning: return tr("有点紧张", "High")
        case .critical: return tr("需要注意", "Critical")
        }
    }
}
#endif
