#if os(macOS)
import SwiftUI

struct InboxButton: View {
    @ObservedObject var inbox: LiveInbox
    var body: some View {
        Button { inbox.open() } label: {
            HStack(spacing: GardenSpace.label) {
                Image(systemName: inbox.badge > 0 ? "envelope.badge" : "bell")
                Text(inbox.badge > 0 ? tr("消息 ", "Inbox ") + String(inbox.badge)
                     : !inbox.feed.running.isEmpty ? tr("正在看进度 ", "Watching ") + String(inbox.feed.running.count)
                     : inbox.any ? tr("提醒已开启", "Alerts on") : tr("任务提醒", "Task alerts"))
            }.font(.gardenDetail.weight(.semibold)).fixedSize()
                .padding(.horizontal, GardenSpace.group).padding(.vertical, GardenSpace.related)
                .background(Color.moss.opacity(0.12), in: RoundedRectangle(cornerRadius: GardenRadius.control))
        }.accessibilityIdentifier("alerts.open")
    }
}

struct InboxCard: View {
    @ObservedObject var inbox: LiveInbox
    @ObservedObject var desk: TaskDesk
    @ObservedObject private var guide = WaitingGuide.shared
    @State private var settings = false
    @State private var confirm: WatchSource?
    @State private var stopProgress: WatchSource?
    @EnvironmentObject private var studio: Studio
    @State private var missingSession: String?
    @State private var attemptedSession: String?
    @State private var both = false
    @State private var previewBlocked = false
    @State private var showQuiet = false
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { GardenPalette(scheme).accent }
    private var secondary: Color { GardenPalette(scheme).muted }
    private var setup: Bool { settings || !inbox.any }

    private enum Detail: String { case single, sources, approvals, delivery, allowance }
    @State private var detail: Detail?

    private var title: String {
        if confirm != nil { return tr("允许修改配置？", "Allow configuration changes?") }
        if detail == .single { return tr("只跟这一轮", "One turn") }
        if detail == .sources { return tr("任务进度和异常", "Task activity") }
        if detail == .approvals { return tr("待确认提醒", "Approval alerts") }
        if detail == .allowance { return tr("额度提醒", "Usage alerts") }
        if detail == .delivery { return tr("提醒方式", "Notification options") }
        return setup ? tr("任务提醒", "Task alerts") : tr("任务消息", "Task updates")
    }

    private func back() {
        if stopProgress != nil { stopProgress = nil }
        else if confirm != nil { confirm = nil }
        else if detail != nil { detail = nil }
        else if settings && inbox.any { settings = false }
        else { inbox.visible = false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            PawHeader(title: title, identifier: "alerts.back", back: back) {
                if desk.muted && !setup {
                    Image(systemName: "bell.slash").accessibilityLabel(tr("已静音", "Muted"))
                }
                if detail == nil && confirm == nil && inbox.any {
                    Button(setup ? tr("消息", "Inbox") : tr("设置", "Settings")) { settings = !setup }
                        .foregroundStyle(accent).accessibilityIdentifier("alerts.switch")
                }
            }
            PawList {
                if let source = stopProgress {
                    Text(tr("关闭 \(source.rawValue) 的任务进度会清空相关对话、草稿和本轮提醒。待确认授权不变。",
                            "Turning off \(source.rawValue) activity clears its chat, draft and turn reminders. Approval alerts stay unchanged."))
                        .fixedSize(horizontal: false, vertical: true)
                    Button(tr("保留并返回", "Keep and go back")) { stopProgress = nil }
                        .buttonStyle(ActionStyle()).accessibilityIdentifier("alerts.stop.cancel")
                    Button(tr("清空并关闭进度", "Clear and turn off activity")) {
                        stopProgress = nil
                        inbox.toggle(source, false)
                    }.frame(minHeight: 28).foregroundStyle(GardenPalette(scheme).warning)
                        .accessibilityIdentifier("alerts.stop.confirm")
                } else if let source = confirm { permissionPrompt(source) }
                else if detail == .single { single }
                else if detail == .sources { sources }
                else if detail == .approvals { approvals }
                else if detail == .delivery { delivery }
                else if detail == .allowance { allowance }
                else if setup { controls }
                else { messages }
            }.id(title + (inbox.feed.opened?.id ?? ""))
        }.onExitCommand(perform: back)
    }

    private func action(_ label: String, _ f: @escaping () -> Void) -> some View {
        Button(label, action: f).buttonStyle(ActionStyle())
    }

    private func link(_ label: String, _ value: String, _ target: Detail) -> some View {
        Button { settings = true; detail = target } label: {
            HStack {
                Text(label)
                Spacer()
                Text(value).font(.gardenDetail).foregroundStyle(secondary)
                Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(secondary)
            }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
        }.accessibilityIdentifier("alerts." + target.rawValue)
    }

    @ViewBuilder private var controls: some View {
        Text(tr("想在什么时候收到提醒？", "When should I alert you?")).font(.gardenQuestion)
        link(tr("只跟这一轮", "Follow one turn"), "Codex", .single)
        link(tr("有操作等我确认", "Approval requested"), enabled(inbox.permission), .approvals)
        let quota = WatchSource.allCases.filter { $0 == .codex ? inbox.usage : inbox.devinUsage }
        link(tr("额度快用完", "Low allowance"), enabled(Set(quota)), .allowance)
        Divider()
        link(tr("关注任务进度和异常", "Task activity and issues"), enabled(inbox.sources), .sources)
        link(tr("提醒方式", "Notifications"), desk.muted ? tr("仅爪印", "Badge only") :
              inbox.feed.notifyAll ? tr("每轮完成", "Every turn") : tr("指定任务和异常", "Selected & issues"), .delivery)
        Text(tr("只有开启待确认提醒需要修改工具配置。普通完成默认只留记录。",
                "Only approval alerts change tool settings. Routine completions are quiet by default."))
            .font(.gardenMeta).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func enabled(_ sources: Set<WatchSource>) -> String {
        if sources.count == 2 { return tr("两项已开", "Both on") }
        return sources.first?.rawValue ?? tr("关闭", "Off")
    }

    @ViewBuilder private var single: some View {
        Text(tr("选择一轮 Codex 任务，只在它结束时提醒你。无需修改工具配置。",
                "Choose one Codex turn for an alert when it ends. No configuration changes."))
            .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
        let watching = desk.round?.turn != nil || desk.pending
        action(watching ? tr("查看已关注的任务", "View current turn") : tr("选择 Codex 任务", "Choose a Codex turn")) {
            inbox.visible = false
            desk.begin(studio)
            if !watching { desk.go(.choose) }
        }.accessibilityIdentifier("alerts.chooseTurn")
    }

    @ViewBuilder private var sources: some View {
        Text(tr("只查本机任务状态，不读对话，不调用模型。可在消息里单独关注某一轮，失败和中断会提醒。",
                "Local status only. No chat text or model calls. Follow individual turns in your inbox. Failures and interruptions trigger alerts."))
            .font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        ForEach(WatchSource.allCases) { source in
            VStack(alignment: .leading, spacing: GardenSpace.related) {
                Toggle(isOn: Binding(get: { inbox.sources.contains(source) }, set: { on in
                    if !on && ((guide.work?.source == source && (guide.canResume || !guide.check.isEmpty)) ||
                               guide.pins.keys.contains(where: { $0.hasPrefix(source.rawValue + "/") })) {
                        stopProgress = source
                    } else { inbox.toggle(source, on) }
                })) {
                    Text(source == .codex ? "Codex" : "Devin Local").font(.gardenSection).frame(maxWidth: .infinity, alignment: .leading)
                }.toggleStyle(.switch).disabled(inbox.changing.contains(source))
                .accessibilityIdentifier("alerts." + source.rawValue)
                if inbox.sources.contains(source) {
                    Text(status(source.rawValue)).font(.gardenMeta).foregroundStyle(secondary)
                    if inbox.permission.contains(source) {
                        Text(tr("关闭进度后，待确认提醒仍会保留。", "Approval alerts stay on if activity is off."))
                            .font(.gardenMeta).foregroundStyle(secondary)
                    }
                }
            }.padding(GardenSpace.group).background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: GardenRadius.control))
        }
        if inbox.sources.isEmpty {
            Button(tr("两个都关注", "Watch both Codex and Devin")) {
                for source in WatchSource.allCases { inbox.toggle(source, true) }
            }.foregroundStyle(accent).accessibilityIdentifier("alerts.both")
        } else {
            Button(tr("检查连接", "Check connections")) { inbox.recheck() }.foregroundStyle(accent)
        }
        if let error = inbox.permissionError { Text(error).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning) }
    }

    @ViewBuilder private var approvals: some View {
        Text(tr("选择工具，在原应用等你确认时提醒。时景不会代为批准。", "Choose a tool for approval alerts. Only you can approve in the original app."))
            .font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        ForEach(WatchSource.allCases) { source in
            let watching = inbox.permission.contains(source)
            VStack(alignment: .leading, spacing: GardenSpace.related) {
                HStack {
                    Text(source.rawValue).font(.gardenSection)
                    Spacer()
                    Button(watching ? tr("移除待确认提醒", "Remove approval alerts") : tr("开启待确认提醒…", "Add approval alerts…")) {
                        if watching { inbox.configure(source, false) } else { both = false; confirm = source }
                    }.disabled(inbox.changing.contains(source)).foregroundStyle(accent)
                        .accessibilityIdentifier("alerts.permission." + source.rawValue)
                }
                if inbox.changing.contains(source) {
                    Text(tr("正在更新配置…", "Updating settings…")).font(.gardenMeta)
                } else if watching { checkDetails(source) }
            }.padding(GardenSpace.group).background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: GardenRadius.control))
        }
        if let error = inbox.permissionError { Text(error).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning) }
        if inbox.permission.isEmpty && inbox.changing.isEmpty {
            Button(tr("同时开启待确认提醒…", "Add approvals for both…")) {
                both = true
                confirm = .codex
            }.foregroundStyle(accent).accessibilityIdentifier("alerts.permissions")
        }
        if !inbox.sources.isEmpty || !inbox.permission.isEmpty {
            Button { inbox.recheck() } label: {
                Label(tr("检查连接", "Check connections"), systemImage: "arrow.clockwise")
            }.foregroundStyle(accent).accessibilityIdentifier("alerts.recheck").disabled(!inbox.inspecting.isEmpty)
        }
    }

    @ViewBuilder private var delivery: some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            Toggle(isOn: Binding(get: { inbox.feed.notifyAll }, set: inbox.setNotifyAll)) {
                Text(tr("每轮完成都提醒", "Notify on every completion"))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.toggleStyle(.switch).accessibilityIdentifier("alerts.allCompletions")
            Text(inbox.feed.notifyAll
                 ? tr("包括定时和自动化任务。关闭后，普通完成消息会移到静默记录。", "Includes scheduled and automated tasks. Turn off to move routine updates to quiet history.")
                 : tr("普通完成只留记录。指定任务、留过检查项的任务和异常会提醒。", "Routine results stay here. Get alerts for selected turns, checklists, failures and interruptions."))
                .font(.gardenMeta).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        }
        Divider()
        Toggle(tr("只留爪印标记，不弹气泡", "Paw badge only"), isOn: $desk.muted).toggleStyle(.checkbox)
        Button { previewBlocked = !desk.previewAlert() } label: {
            Label(tr("测试气泡", "Test bubble"), systemImage: "bubble.left")
        }.foregroundStyle(accent).accessibilityIdentifier("alerts.preview")
        if previewBlocked {
            Text(tr("会议、静音或桌宠不可见时无法测试。", "Unavailable during calls, while muted or when hidden."))
                .font(.gardenDetail).foregroundStyle(secondary)
        }
    }

    @ViewBuilder private var allowance: some View {
        Text(tr("只查询额度，不修改提醒配置，也不会发送问题。", "Check usage without changing approval settings or sending a question."))
            .font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        ForEach(WatchSource.allCases) { source in
            let devin = source == .devin
            Toggle(isOn: Binding(get: { devin ? inbox.devinUsage : inbox.usage }, set: {
                settings = true
                inbox.toggleUsage($0, source: source)
            })) {
                Text(source.rawValue + tr(" 快用完时提醒", " allowance")).frame(maxWidth: .infinity, alignment: .leading)
            }.toggleStyle(.switch).accessibilityIdentifier(devin ? "alerts.devinQuota" : "alerts.quota")
        }
        Text(tr("每个周期剩余 15% 或更少时只提醒一次。用尽、确认恢复时各提醒一次。\nCodex 每 3 分钟检查一次，Devin 每 10 分钟在独立空目录运行 /usage。", "One alert per cycle at 15% or less, one at zero and one after a confirmed reset.\nCodex checks run every 3 min. Devin runs /usage in a dedicated empty folder every 10 min."))
            .font(.gardenMeta).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        if inbox.devinUsage && inbox.errors["devinUsage"] != nil { devinHelp }
        if inbox.usage || inbox.devinUsage {
            refreshBalances
        }
    }

    @ViewBuilder private func checkDetails(_ source: WatchSource) -> some View {
        let check = inbox.checks[source]
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            if let error = inbox.errors["decision." + source.rawValue] {
                Text(error).foregroundStyle(GardenPalette(scheme).warning)
            }
            if inbox.inspecting.contains(source) {
                Text(tr("核对权限中…", "Checking approvals…"))
            } else {
                switch check?.state {
                case .trusted: Label(tr("配置已就绪", "Approval hooks trusted"), systemImage: "checkmark.circle")
                case .registered: Label(tr("已添加，请在新对话里检查提醒能否生效", "Added · verify alerts in a new chat"), systemImage: "checkmark.circle")
                case .review: Text(tr("请在 Codex 打开 /hooks，审阅时景的 3 条命令。", "Review the 3 Focus Garden hooks in Codex /hooks.")).foregroundStyle(GardenPalette(scheme).warning)
                case .missing:
                    Button(tr("命令缺失或位置变更 · 重新登记…", "Missing or moved · Register again…")) {
                        both = false
                        confirm = source
                    }.foregroundStyle(GardenPalette(scheme).warning)
                default: Text(tr("未能核实 · 可重新检查连接", "Unverified · Check connections again"))
                }
            }
            if check?.automatic == true {
                Text(tr("检测到免审批设置。自动放行的操作不会提醒，实际以当前会话为准。", "Automatic mode detected. Only a session that asks for approval sends an alert."))
            }
            if let time = inbox.received[source] {
                Text(tr("最近收到请求 ", "Last request ") + time.formatted(date: .abbreviated, time: .shortened))
            } else {
                Text(tr("尚未收到真实请求", "No approval request received yet"))
            }
        }.font(.gardenMeta).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var devinHelp: some View {
        Text(inbox.errors["devinUsage"] ?? "").font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning)
        if inbox.directoryReview {
            Text(tr("在终端进入下方空目录并运行 devin。核对目录后按提示操作，退出后点「重新检查额度」。", "Run devin from this empty folder, review the prompt, quit and refresh the allowance."))
                .font(.gardenMeta).fixedSize(horizontal: false, vertical: true)
            Text("cd ~/Library/Application\\ Support/FocusGarden/Allowance && devin")
                .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
        }
        Link(tr("查看 Devin 套餐 ↗", "View Devin plan ↗"), destination: URL(string: "https://windsurf.com/subscription/manage-plan")!)
            .font(.gardenMeta).foregroundStyle(accent)
    }

    @ViewBuilder private func permissionPrompt(_ source: WatchSource) -> some View {
        Text((both ? "Codex + Devin" : source.rawValue) + tr(" 请求确认时提醒我", " approval alerts")).font(.gardenSection)
        Text(both ? "~/.codex/hooks.json\n~/.config/devin/config.json" : source == .codex ? "~/.codex/hooks.json" : "~/.config/devin/config.json")
            .font(.system(.caption, design: .monospaced)).foregroundStyle(accent)
        Text(tr("时景会备份原配置，添加本地提醒命令。退出时景后仍有效。时景不会代为批准。",
                "Focus Garden backs up the config and adds local alert commands. They stay after quit and cannot approve requests."))
            .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
        Text(tr("要撤回，请在「待确认提醒」中点「移除待确认提醒」。移动或卸载时景前请先移除。",
                "Use Remove approval alerts in Approval alerts to undo this before moving or uninstalling the app."))
            .font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        DisclosureGroup(tr("记录内容与生效条件", "Data and activation")) {
            Text(tr("只保留会话、轮次和请求时间，不记录工具参数。10 分钟后未收到处理结果会标为待核对。仅适用于信任配置的会话，可能需新开会话或审阅 /hooks。",
                    "Only session, turn and time are kept. No tool arguments. After 10 minutes, unverified requests need a manual check. Trusted sessions only. You may need a new chat or /hooks review."))
                .fixedSize(horizontal: false, vertical: true)
        }.font(.gardenMeta).foregroundStyle(secondary)
        action(tr("允许修改并开启", "Allow and enable")) {
            for item in (both ? WatchSource.allCases : [source]) { inbox.configure(item, true) }
            confirm = nil
        }.accessibilityIdentifier("alerts.allowHooks")
        Button(tr("暂不开启", "Not now")) { confirm = nil }.accessibilityIdentifier("alerts.cancelHooks")
    }

    private func status(_ key: String) -> String {
        if let error = inbox.errors[key] { return error }
        if let date = inbox.checked[key] {
            return tr("上次查询 ", "Checked ") + date.formatted(date: .omitted, time: .standard)
        }
        return tr("正在连接…", "Connecting…")
    }

    @ViewBuilder private func reminder(for task: LocalTurn) -> some View {
        if task.matches(desk.round?.turn) || guide.pins[task.id] != nil {
            Label(tr("已设提醒", "Alert set"), systemImage: "bell.fill")
        } else if !inbox.feed.notifyAll {
            let selected = inbox.feed.reminders.contains(task.id)
            Button { inbox.toggleReminder(for: task) } label: {
                Label(selected ? tr("取消本轮提醒", "Cancel alert") : tr("完成时提醒", "Notify when done"),
                      systemImage: selected ? "bell.fill" : "bell")
            }.accessibilityIdentifier("alerts.remind." + task.id)
        }
    }

    @ViewBuilder private var messages: some View {
        let running = inbox.feed.runningWithoutApproval
        let opened = inbox.feed.opened
        let showBalancesFirst = opened?.isQuota == true
        if showBalancesFirst { balances }
        if inbox.feed.updates.isEmpty && running.isEmpty {
            Text(tr("暂无新消息", "No new updates")).foregroundStyle(secondary)
        }
        let first = showBalancesFirst ? [] : opened.map { [$0] } ?? []
        ForEach(first + inbox.feed.unread) { note in
            message(note)
        }
        if let cleared = inbox.feed.lastCleared, let id = cleared.session {
            Label(cleared.source.rawValue + " · " + String(id.suffix(6)) +
                  tr(" · 原任务已不再请求确认", " · No longer requesting approval"), systemImage: "checkmark.circle")
                .font(.gardenMeta).foregroundStyle(secondary).accessibilityIdentifier("alerts.cleared")
        }
        if !running.isEmpty {
            Text(tr("正在关注", "Watching")).font(.gardenSection)
            ForEach(running) { task in
                VStack(alignment: .leading, spacing: GardenSpace.related) {
                    HStack {
                        Text(task.source.rawValue + " · " + String(task.session.suffix(6)) +
                             " · " + task.started.formatted(date: .omitted, time: .shortened))
                        Spacer()
                        target(task.source, task.session)
                    }
                    locationHelp(task.source, task.session)
                    HStack {
                        Text(task.state == .running ? tr("进行中", "Running") : tr("还没收到回复", "Awaiting update"))
                            .font(.gardenMeta).foregroundStyle(secondary)
                        Spacer()
                        reminder(for: task)
                    }
                    .font(.gardenDetail).foregroundStyle(accent)
                }.padding(GardenSpace.group).background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: GardenRadius.control))
            }
        }
        if !inbox.feed.quiet.isEmpty {
            let count = inbox.feed.quiet.count
            Button { showQuiet.toggle() } label: {
                HStack(spacing: GardenSpace.related) {
                    Label(tr("静默完成 · \(count) 轮", "Quiet completions · \(count)"), systemImage: "bell.slash")
                        .labelStyle(PawRowLabelStyle())
                    Spacer()
                    Image(systemName: showQuiet ? "chevron.down" : "chevron.right").font(.gardenMeta)
                }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
            }.foregroundStyle(accent).accessibilityIdentifier("alerts.quiet")
            if showQuiet {
                ForEach(inbox.feed.quietSessions) { group in
                    HStack {
                        VStack(alignment: .leading, spacing: GardenSpace.label) {
                            Text(group.source.rawValue + " · " + String(group.session.suffix(6)))
                            Text(tr("\(group.count) 轮 · 最近 ", "\(group.count) finished · Last ") +
                                 group.time.formatted(date: .omitted, time: .shortened))
                                .font(.gardenMeta).foregroundStyle(secondary)
                        }
                        Spacer()
                        target(group.source, group.session)
                    }.accessibilityIdentifier("alerts.history." + group.id)
                    locationHelp(group.source, group.session)
                }
                Text(tr("只保留本次启动后最近 30 轮。", "Up to 30 turns since launch."))
                    .font(.gardenMeta).foregroundStyle(secondary)
            }
        }
        ForEach(WatchSource.allCases.filter { inbox.sources.contains($0) }) { source in
            if let issue = inbox.errors[source.rawValue] {
                Text(source.rawValue + " · " + issue).font(.gardenDetail).foregroundStyle(secondary)
            }
        }
        if !showBalancesFirst && (inbox.usage || inbox.devinUsage) {
            if inbox.errors["devinUsage"] != nil || inbox.errors["usage"] != nil ||
                inbox.feed.updates.contains(where: { $0.kind == .low || $0.kind == .exhausted }) {
                balances
            } else {
                DisclosureGroup(tr("剩余额度", "Remaining usage")) { balances }
            }
        }
        if !inbox.feed.running.isEmpty {
            Divider()
            WaitingButton()
        }
    }

    @ViewBuilder private func message(_ note: TaskAlert) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            HStack {
                Text(note.source.rawValue).fontWeight(.semibold)
                if let id = note.session { Text(String(id.suffix(6))).font(.gardenMeta.monospaced()) }
                Spacer()
                Text(note.time, style: .time).font(.gardenMeta)
            }
            if note.deferred {
                Button { inbox.deferDecision(note, false) } label: {
                    HStack {
                        Text(note.needsReview ? tr("状态待核对", "Check status") : tr("仍待确认", "Approval pending"))
                        Spacer()
                        Label(tr("展开", "Show"), systemImage: "chevron.down")
                    }.contentShape(Rectangle())
                }.foregroundStyle(accent).accessibilityIdentifier("alerts.resume." + note.id)
            } else {
                Text(note.message).font(.gardenSection).fixedSize(horizontal: false, vertical: true)
                if note.kind == .decision {
                    decision(note)
                } else {
                    if let check = guide.pins[note.id] {
                        Label(check, systemImage: "checklist").font(.gardenDetail).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let id = note.session {
                        if note.kind == .problem {
                            target(note.source, id, note: note).buttonStyle(ActionStyle())
                        } else {
                            target(note.source, id, note: note)
                        }
                        locationHelp(note.source, id, note: note)
                    } else if note.isQuota {
                        Button(tr("查看额度详情", "View allowance")) { inbox.open(note) }
                            .foregroundStyle(accent).accessibilityIdentifier("alerts.balance." + note.id)
                    }
                    if let sourceID = TodoCheck.sourceID(for: note) {
                        TodoCheck(sourceID: sourceID, check: guide.pins[note.id] ?? "", identifier: "alerts.todo." + sourceID)
                    }
                    HStack {
                        Spacer()
                        Button(tr("知道了", "Dismiss")) { inbox.dismiss(note) }
                            .foregroundStyle(accent).accessibilityIdentifier("alerts.dismiss." + note.id)
                    }
                }
            }
        }.padding(GardenSpace.group).background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: GardenRadius.control))
    }

    @ViewBuilder private func decision(_ note: TaskAlert) -> some View {
        if let id = note.session {
            target(note.source, id, note: note).buttonStyle(ActionStyle())
            locationHelp(note.source, id, note: note)
        }
        if note.needsReview {
            Text(tr("已超过 10 分钟，无法确认结果。请在原任务里核对。", "After 10 minutes the outcome is unknown. Check the original task."))
                .font(.gardenMeta).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        }
        if let error = inbox.errors["decision." + note.source.rawValue] {
            HStack {
                Text(error).foregroundStyle(GardenPalette(scheme).warning)
                Button(tr("重新检查", "Retry")) { inbox.recheckDecisions(note.source) }
                    .foregroundStyle(accent).accessibilityIdentifier("alerts.retry." + note.id)
            }.font(.gardenMeta)
        }
        HStack {
            Button(tr("稍后处理", "Later")) { inbox.deferDecision(note, true) }
                .accessibilityIdentifier("alerts.later." + note.id)
            Spacer()
            if note.needsReview {
                Button(tr("已核对，移除", "Checked · Remove")) { inbox.archiveReviewed(note) }
                    .accessibilityIdentifier("alerts.reviewed." + note.id)
            } else if let task = inbox.feed.running.first(where: { inbox.feed.approval(for: $0)?.id == note.id }) {
                reminder(for: task)
            }
        }.font(.gardenDetail).foregroundStyle(accent)
    }

    private var refreshBalances: some View {
        Button {
            if inbox.usage { inbox.toggleUsage(true) }
            if inbox.devinUsage { inbox.toggleUsage(true, source: .devin) }
        } label: {
            Label(tr("重新检查额度", "Refresh allowance"), systemImage: "arrow.clockwise")
        }.foregroundStyle(accent).accessibilityIdentifier("alerts.refreshUsage")
    }

    @ViewBuilder private var balances: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            ForEach(WatchSource.allCases.filter { $0 == .codex ? inbox.usage : inbox.devinUsage }) { source in
                let devin = source == .devin
                let key = devin ? "devinUsage" : "usage"
                let windows = devin ? inbox.devinWindows : inbox.windows
                HStack {
                    Text(source.rawValue + tr(" 还能用多少", " remaining")).fontWeight(.semibold)
                    Spacer()
                    Text(status(key)).font(.gardenMeta).foregroundStyle(secondary)
                }
                if devin && inbox.errors[key] != nil { devinHelp }
                ForEach(Array(windows.enumerated()), id: \.offset) { _, window in
                    let percent = window.percentLeft
                    let label = devin ? (window.minutes == 1440 ? tr("日", "Daily") : tr("周", "Weekly")) :
                        (window.minutes.map { uiDuration($0 * 60) } ?? "Codex")
                    HStack(spacing: GardenSpace.related) {
                        Text(label).font(.gardenDetail).frame(minWidth: 38, alignment: .leading)
                        ProgressView(value: Double(percent), total: 100).tint(percent <= 15 ? GardenPalette(scheme).warning : accent)
                        Text(String(percent) + "%").monospacedDigit().fontWeight(.medium)
                    }
                    if let time = window.resets {
                        Text(tr("预计重置 ", "Estimated reset ") + time.formatted(date: .abbreviated, time: .shortened))
                            .font(.gardenMeta).foregroundStyle(secondary)
                    }
                }
            }
            refreshBalances
        }.padding(GardenSpace.group).background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: GardenRadius.control))
            .accessibilityIdentifier("alerts.balances")
    }

    private func target(_ source: WatchSource, _ id: String, note: TaskAlert? = nil) -> some View {
        let label: String
        if note?.kind == .decision {
            label = source == .codex ? tr("回原任务处理 ↗", "Review in Codex ↗") : tr("打开 Devin 处理 ↗", "Review in Devin ↗")
        } else if note?.kind == .problem {
            label = source == .codex ? tr("查看失败任务 ↗", "Review issue in Codex ↗") : tr("打开 Devin 查看异常 ↗", "Review issue in Devin ↗")
        } else {
            label = source == .codex ? tr("回到原任务 ↗", "Open chat ↗") : tr("打开 Devin ↗", "Open Devin ↗")
        }
        return Button(label) {
            attemptedSession = id
            missingSession = nil
            if source == .codex, let uuid = UUID(uuidString: id) {
                desk.openCodex(URL(string: "codex://threads/" + uuid.uuidString.lowercased()))
            } else if source == .devin {
                let app = URL(fileURLWithPath: "/Applications/Devin.app")
                NSWorkspace.shared.openApplication(at: app, configuration: .init()) { _, error in
                    if error != nil { DispatchQueue.main.async { missingSession = id } }
                }
            } else { missingSession = id }
        }.foregroundStyle(accent).accessibilityIdentifier("alerts.target." + (note?.id ?? source.rawValue + "/" + id))
    }

    @ViewBuilder private func locationHelp(_ source: WatchSource, _ id: String, note: TaskAlert? = nil) -> some View {
        if note?.kind == .decision && source == .codex && missingSession != id && attemptedSession != id {
            DisclosureGroup(tr("找不到原任务？", "Can’t find this task?")) {
                locate(source, id, note)
            }.font(.gardenDetail).foregroundStyle(secondary).accessibilityIdentifier("alerts.help." + (note?.id ?? id))
        } else if missingSession == id || (attemptedSession == id && source == .codex) ||
            (source == .devin && note != nil) {
            locate(source, id, note)
        }
    }

    @ViewBuilder private func locate(_ source: WatchSource, _ id: String, _ note: TaskAlert?) -> some View {
            Text(tr("请在 \(source.rawValue) 中按上方时间和会话 ID 末六位 \(id.suffix(6)) 查找原任务。",
                    "Find the original task in \(source.rawValue) by time and session ID ending in \(id.suffix(6))."))
                .font(.gardenMeta).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
            Button(tr("复制会话 ID", "Copy session ID")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(id, forType: .string)
            }.font(.gardenDetail).foregroundStyle(accent)
                .frame(minHeight: 28).accessibilityIdentifier("alerts.locate." + (note?.id ?? source.rawValue + "/" + id))
    }
}
#endif
