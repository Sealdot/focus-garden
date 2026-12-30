#if os(macOS)
import SwiftUI

extension View {
    /// Only the message actually shown on Home is eligible. A badge, a count
    /// of additional items or an offscreen inbox row is not a read receipt.
    func readOnMenuClose(_ note: TaskAlert?, inbox: LiveInbox) -> some View {
        onReceive(NotificationCenter.default.publisher(for: NSPopover.willCloseNotification)) { event in
            guard let popover = event.object as? NSPopover, popover === MenuPresentation.shared.popover,
                  let note, note.readOnClose else { return }
            inbox.acknowledge(note)
        }
    }
}

/// Prioritize decisions, without sending the user away from an unfinished draft.
struct TaskSummary: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var desk: TaskDesk
    @ObservedObject var inbox: LiveInbox

    var body: some View {
        let messages = inbox.feed.homeMessages
        let message = messages.first
        let fromInbox = message?.kind == .decision || !desk.pending
        let total = messages.count + (desk.pending ? 1 : 0)
        let heading: String = {
            if !fromInbox { return tr("结果待核对", "Result to review") }
            if message?.needsReview == true { return tr("状态待核对", "Check status") }
            if message?.kind == .decision { return tr("要你决定", "Needs your decision") }
            return tr("新消息", "New update")
        }()
        Button {
            if fromInbox { inbox.open(message) } else { desk.go(.review) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    Text(heading).font(.gardenSection)
                    if fromInbox, let message {
                        Text(message.source.rawValue + " · " + message.message)
                    } else if let turn = desk.round?.turn {
                        Text("Codex · " + turn.caption)
                    }
                    if total > 1 {
                        Text(tr("还有 \(total - 1) 条消息", "\(total - 1) more")).font(.gardenDetail)
                    }
                }
                Spacer()
                Label(tr("查看", "View"), systemImage: "chevron.right").labelStyle(.iconOnly)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(GardenSpace.group)
                .background(GardenPalette(scheme).accent.opacity(0.12), in: RoundedRectangle(cornerRadius: GardenRadius.control))
                .contentShape(Rectangle())
        }.accessibilityIdentifier("menu.message")
            .readOnMenuClose(fromInbox ? message : nil, inbox: inbox)
    }
}

struct WaitProgress: View {
    @ObservedObject var desk: TaskDesk
    @State private var confirm = false

    var body: some View {
        if let round = desk.round {
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                HStack(spacing: GardenSpace.related) {
                    Text(desk.disconnected ? tr("已断连 · 无法提醒", "Offline · No alerts") :
                            round.turn.map { "Codex · " + $0.caption } ?? tr("等待计时 · 未设提醒", "Wait timer · No alert"))
                        .fontWeight(.medium).lineLimit(2).accessibilityIdentifier("menu.waitState")
                    Spacer(minLength: 0)
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let elapsed = max(0, Int(tick.date.timeIntervalSince(round.started)))
                        Text(tr("已等 ", "Waited ") + clockText(elapsed))
                            .font(.gardenDetail).monospacedDigit().fixedSize()
                    }
                }
                HStack(spacing: GardenSpace.related) {
                    if round.turn == nil {
                        Button(tr("选任务提醒我", "Set task alert")) { desk.go(.choose) }
                            .buttonStyle(ActionStyle(secondary: true, compact: true))
                            .accessibilityIdentifier("menu.waitConnect")
                    } else if !desk.disconnected && round.turn?.state.terminal == false {
                        Text(desk.muted ? tr("气泡已暂停", "Bubbles muted") : tr("已设提醒", "Alert set"))
                            .font(.gardenMeta).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button(round.turn?.state.terminal == true ? tr("去核对", "Review") : tr("详情", "Details")) { desk.go(round.turn?.state.terminal == true ? .review : .waiting) }
                        .buttonStyle(ActionStyle(secondary: true, compact: true)).accessibilityIdentifier("menu.waitDetails")
                    Button(tr("不等了", "Stop waiting")) {
                        if !round.draft.trimmed.isEmpty || round.turn?.state.terminal == true {
                            desk.go(.review)
                        } else if round.turn != nil || !round.check.isEmpty || !round.next.isEmpty {
                            confirm = true
                        } else { desk.finish() }
                    }.frame(minHeight: GardenSurface.menu.tapHeight).accessibilityIdentifier("menu.stopWait")
                }
            }.padding(GardenSpace.group).background(Color.moss.opacity(0.09), in: RoundedRectangle(cornerRadius: GardenRadius.control))
            if confirm {
                Text(tr("结束等待会清除本轮纸条和未保存的下一步。小卡提问草稿保留，专注和 AI 任务照常继续。",
                        "Ending the wait clears this note and unsaved next step. Your in-card draft stays. Focus and AI tasks continue."))
                    .fixedSize(horizontal: false, vertical: true).font(.gardenDetail)
                HStack {
                    Button(tr("继续等", "Keep waiting")) { confirm = false }
                    Spacer()
                    Button(tr("结束等待", "End wait")) {
                        if desk.round?.turn?.state.terminal == true || desk.round?.draft.trimmed.isEmpty == false {
                            desk.go(.review)
                        } else { desk.finish() }
                    }.accessibilityIdentifier("menu.endWait")
                }
            }
        }
    }
}


struct TaskCard: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var desk: TaskDesk
    @ObservedObject private var inbox = LiveInbox.shared
    @ObservedObject private var guide = WaitingGuide.shared
    @State private var editingNote = false
    @State private var copiedDraft: String?
    @State private var discardDraft = false
    @State private var copyFailed = false
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { GardenPalette(scheme).accent }

    private var secondary: Color { GardenPalette(scheme).muted }

    private var title: String {
        switch desk.page {
        case .waiting, .home:
            guard let turn = desk.round?.turn else { return tr("等待计时 · 未设提醒", "Wait timer · No alert") }
            return turn.state.terminal ? tr("Codex 任务已结束", "Codex task ended") : tr("等待 Codex", "Waiting for Codex")
        case .choose: return tr("选择 Codex 任务", "Choose a Codex task")
        case .review: return desk.round?.turn?.state.terminal == true ? tr("查看任务结果", "Task result") : tr("结束等待", "Finish waiting")
        case .ask: return tr("去 Codex 起草", "Draft in Codex")
        case .usage: return tr("Codex 额度", "Codex usage")
        }
    }

    var body: some View {
        if let round = desk.round {
            PawHeader(title: title, identifier: "task.back", back: {
                desk.go(desk.page == .waiting ? .home : .waiting)
            }) {
                if desk.page == .waiting {
                    Menu {
                        Button(tr("查看 Codex 额度", "Check Codex usage")) { desk.go(.usage) }
                        Button(tr("管理任务提醒", "Manage alerts")) { inbox.open() }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 28, height: 28)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel(tr("等待选项", "Wait options"))
                }
            }
            if inbox.badge > 0 { InboxButton(inbox: inbox) }
            if round.turn?.state.terminal == true && desk.page != .review {
                Button { desk.go(.review) } label: {
                    Label(tr("Codex 有新消息 · 现在看", "Codex update · Review now"), systemImage: "envelope.badge")
                        .foregroundStyle(accent).fontWeight(.semibold)
                }
            }
            switch desk.page {
            case .waiting: waiting(round)
            case .review: PawList { review(round) }
            case .choose: chooser
            case .ask: ask(round)
            case .usage: usage
            case .home: EmptyView()
            }
            if let issue = desk.issue {
                Text(issue).font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(ActionStyle())
    }

    private func field(_ label: String, _ path: WritableKeyPath<TaskDesk.Round, String>, limit: Int = 120) -> some View {
        GardenTextField(label, text: Binding(get: { desk.round?[keyPath: path] ?? "" }, set: {
            desk.update(path, String($0.prefix(limit)))
            if path == \.check { desk.update(\.checked, false) }
        }), axis: .vertical)
            .gardenField().lineLimit(1...3)
            .accessibilityLabel(label)
    }

    @ViewBuilder private func waiting(_ round: TaskDesk.Round) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                Text(round.turn == nil ? tr("只计时", "Timer only") : tr("已等待", "Elapsed")).font(.gardenDetail).foregroundStyle(secondary)
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    Text(clockText(max(0, Int(tick.date.timeIntervalSince(round.started)))))
                        .font(.gardenClock)
                }
                Text(round.project).lineLimit(1).font(.gardenMeta).foregroundStyle(secondary)
            }
            Spacer()
            BrewPreview(studio: studio).frame(width: 127, height: 76)
        }.padding(GardenSpace.group).background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: GardenRadius.card))
        if let turn = round.turn {
            VStack(alignment: .leading, spacing: GardenSpace.related) {
                Text(desk.disconnected ? tr("连接中断 · 暂时无法提醒", "Offline · No alerts")
                     : "Codex · " + turn.caption).font(.gardenSection)
                Text(turn.detail).font(.gardenMeta).foregroundStyle(secondary)
                if turn.state == .unconfirmed && !desk.disconnected {
                    Text(tr("还没收到结束信号，无法确定是否仍在运行。", "No final signal yet. Activity is unconfirmed."))
                        .font(.gardenMeta)
                }
                HStack {
                    if desk.disconnected { Button(tr("重连", "Reconnect")) { desk.retry() } }
                    if !turn.state.terminal {
                        Toggle(tr("暂停全部气泡", "Mute all bubbles"), isOn: $desk.muted).toggleStyle(.checkbox)
                    }
                    Spacer()
                    Button(tr("关闭任务提醒", "Stop watching")) { desk.detach() }
                }.foregroundStyle(accent)
            }
        } else {
            primary(tr("选任务提醒我", "Set a Codex task alert")) { desk.go(.choose) }
                .accessibilityIdentifier("task.connect")
        }
        HStack {
            Button(tr("去 Codex 起草 ↗", "Draft in Codex ↗")) { desk.go(.ask) }
                .frame(minHeight: GardenSurface.menu.tapHeight)
                .accessibilityIdentifier("task.ask")
            Spacer()
            WaitingButton()
        }.foregroundStyle(accent).font(.gardenDetail.weight(.medium))
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            if editingNote || !round.check.isEmpty {
                field(tr("本轮检查项", "Check for this wait"), \.check)
            }
            HStack {
                if !editingNote && round.check.isEmpty {
                    Button { editingNote = true } label: {
                        Label(tr("留纸条", "Add note"), systemImage: "note.text")
                    }.accessibilityIdentifier("task.note")
                } else {
                    Text(tr("仅本轮检查", "This wait only")).foregroundStyle(secondary)
                }
                Spacer()
                Button(tr("结束等待…", "Finish…")) { desk.go(.review) }.accessibilityIdentifier("task.review")
            }.frame(minHeight: GardenSurface.menu.tapHeight).foregroundStyle(accent).font(.gardenDetail.weight(.medium))
        }
    }

    @ViewBuilder private var chooser: some View {
        Text(tr("只提醒选中的这一轮。每 8 秒在本机查状态，不读对话，不调用模型。",
                "Only the selected turn. Checks local status every 8 seconds. No chat text or model calls."))
            .font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        if desk.muted {
            Text(tr("气泡已暂停，结果仅在爪印和小卡显示。", "Bubbles muted. Check the paw or card for updates."))
                .font(.gardenMeta).foregroundStyle(secondary)
        }
        primary(tr("查看近期任务", "Show recent tasks")) { desk.inspect(.recent) }
            .disabled(desk.busy)
        HStack {
            GardenTextField(tr("或粘贴 Codex 链接 / ID", "Or paste a Codex link / ID"), text: $desk.linkText)
                .gardenField().onSubmit { desk.inspectLink() }
            Button(tr("查找", "Find")) { desk.inspectLink() }.disabled(desk.busy || desk.linkText.isEmpty)
        }
        if desk.busy { Text(tr("正在核对…", "Checking…")).font(.gardenMeta) }
        if !desk.rows.isEmpty {
            Text(tr("开始时间 · 对话 ID 末六位", "Start time · Last 6 digits of chat ID")).font(.gardenMeta)
            ForEach(desk.rows) { turn in
                Button { desk.select(turn) } label: {
                    HStack {
                        Text(turn.detail).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer()
                        Text(turn.caption).foregroundStyle(accent)
                        Image(systemName: "chevron.right")
                    }.font(.gardenMeta).padding(.vertical, GardenSpace.label).contentShape(Rectangle())
                }
            }
        }
    }

    @ViewBuilder private func review(_ round: TaskDesk.Round) -> some View {
        let hasResult = round.turn?.state.terminal == true
        if let turn = round.turn {
            Text(desk.disconnected ? tr("连接中断，结果未知", "Connection lost") : "Codex · " + turn.caption)
                .font(.gardenSection)
            Text(turn.detail).font(.gardenMeta).foregroundStyle(secondary)
            let openTitle = turn.state == .failed ? tr("查看失败任务 ↗", "View failed task ↗") :
                turn.state == .stopped ? tr("查看中断任务 ↗", "View interrupted task ↗") :
                hasResult ? tr("查看结果 ↗", "View result ↗") : tr("回到原任务 ↗", "Open original task ↗")
            Button(openTitle) {
                desk.openCodex(URL(string: "codex://threads/" + turn.thread.uuidString.lowercased()))
            }.buttonStyle(ActionStyle(secondary: !hasResult)).accessibilityIdentifier("task.openOriginal")
            if !turn.state.terminal {
                Text(tr("结束等待后不再提醒这项任务。Codex 里的任务不受影响。", "Ending this wait stops alerts, not the Codex task."))
                    .font(.gardenMeta)
            }
        }
        let pinned = round.turn.flatMap { guide.pins[TodoCheck.turnKey($0)] }
        let check = round.check.trimmed.isEmpty ? (pinned ?? "") : round.check
        if !round.check.trimmed.isEmpty {
            Toggle(round.check, isOn: Binding(get: { desk.round?.checked == true },
                                              set: { desk.update(\.checked, $0) }))
                .toggleStyle(.checkbox).fixedSize(horizontal: false, vertical: true)
        } else if !check.trimmed.isEmpty {
            Label(check, systemImage: "checklist").font(.gardenDetail).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        TodoCheck(sourceID: TodoCheck.sourceID(for: round), check: check, identifier: "task.todo")
        field(tr("下次从哪继续？（选填）", "Next step (optional)"), \.next)
            .accessibilityIdentifier("task.next")
        Text(tr("结束等待会清除纸条，保留「在小卡里问」的草稿。填写的下一步会保存在这台 Mac。",
                "Ending saves the next step locally and clears this note. Your in-card draft stays."))
            .font(.gardenMeta).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        let hasDraft = !round.draft.trimmed.isEmpty
        if hasDraft {
            Text(tr("下方「去 Codex 起草」的内容会清除。请先复制，或选择放弃。", "The “Draft in Codex” text below will be cleared. Copy it or choose to discard it."))
                .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
            Text(verbatim: round.draft).lineLimit(2).font(.gardenMeta).foregroundStyle(secondary)
                .help(round.draft)
            HStack {
                copyDraft(round.draft)
                Spacer()
                Toggle(tr("放弃草稿", "Discard draft"), isOn: $discardDraft)
                    .toggleStyle(.checkbox).accessibilityIdentifier("task.discardDraft")
            }
            .onDisappear { discardDraft = false; copiedDraft = nil; copyFailed = false }
        }
        let protect = hasDraft && copiedDraft != round.draft && !discardDraft
        let resume = round.session != nil && round.session == studio.active?.id && studio.active?.phase == .paused
        if resume {
            Button(tr("结束等待并继续专注", "End wait & resume focus")) { desk.returnToFocus(studio, resume: true) }
                .buttonStyle(ActionStyle(secondary: hasResult)).disabled(protect)
                .accessibilityIdentifier("task.endAndResume")
        }
        HStack {
            Button(hasResult ? tr("稍后处理", "Later") : tr("继续等", "Keep waiting")) { desk.go(.waiting) }
                .frame(minHeight: GardenSurface.menu.tapHeight).accessibilityIdentifier("task.later")
            Spacer()
            let saveTitle = round.next.trimmed.isEmpty ? tr("结束等待", "End wait") : tr("保存并结束等待", "Save & end wait")
            Button(resume ? tr("只结束等待", "End wait only") : saveTitle) {
                desk.returnToFocus(studio, resume: false)
            }.buttonStyle(ActionStyle(secondary: hasResult || resume, compact: hasResult || resume))
                .disabled(protect).accessibilityIdentifier("task.endWait")
        }
    }

    @ViewBuilder private func copyDraft(_ draft: String) -> some View {
        Button(copiedDraft == draft ? tr("已复制", "Copied") : tr("复制草稿", "Copy draft")) {
            NSPasteboard.general.clearContents()
            copyFailed = !NSPasteboard.general.setString(draft, forType: .string)
            copiedDraft = copyFailed ? nil : draft
        }
        .buttonStyle(ActionStyle(secondary: true, compact: true))
        .disabled(draft.trimmed.isEmpty).accessibilityIdentifier("task.copyDraft")
        .onChange(of: draft) { _, _ in copiedDraft = nil; copyFailed = false; discardDraft = false }
        if copyFailed {
            Text(tr("复制失败", "Copy failed")).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning)
        }
    }

    @ViewBuilder private func ask(_ round: TaskDesk.Round) -> some View {
        field(tr("想问什么？", "What would you like to ask?"), \.draft, limit: 420)
            .accessibilityIdentifier("task.draft")
        if !round.check.trimmed.isEmpty && round.draft.isEmpty {
            Button(tr("用检查项起草", "Draft from my note")) {
                desk.update(\.draft, tr("给我一条可操作的验收建议。我要检查", "Suggest one actionable check for ") + round.check)
            }.foregroundStyle(accent)
        }
        Text(tr("只把上方文字填入 Codex 新对话，不会发送。请在 Codex 确认账号、用量和内容后发送。",
                "Only prefills a new Codex chat with the text above. Review account, usage and text in Codex before sending."))
            .foregroundStyle(secondary).font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
        primary(tr("填入 Codex 新对话 ↗", "Draft in new Codex chat ↗")) { desk.openCodex(TaskDesk.compose(round.draft)) }
            .disabled(TaskDesk.compose(round.draft) == nil)
            .accessibilityIdentifier("task.compose")
        HStack {
            Spacer()
            copyDraft(round.draft)
        }
    }

    @ViewBuilder private var usage: some View {
        Text(tr("查看当前 ChatGPT 账号还剩多少，不会向 AI 提问。恢复时间仅供参考。", "Check the local Codex ChatGPT account limits without inference. Reset times are estimates."))
            .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
        if let usage = desk.usage {
            Text(tr("已连接 ChatGPT", "Signed in with ChatGPT")).fontWeight(.medium)
            if usage.isEmpty { Text(tr("暂时查不到", "Limits unavailable")) }
            ForEach(Array(usage.enumerated()), id: \.offset) { _, window in
                VStack(alignment: .leading) {
                    Text((window.minutes.map { uiDuration($0 * 60) } ?? "Codex") + tr(" · 剩余 ", " · Left ") + String(window.percentLeft) + "%")
                    if let date = window.resets {
                        Text(tr("预计恢复 ", "Expected reset ") + date.formatted(date: .abbreviated, time: .shortened))
                            .font(.gardenMeta).foregroundStyle(secondary)
                    }
                }
            }
        }
        primary(desk.busy ? tr("查询中…", "Checking…") : tr("现在查一下", "Check usage now")) { desk.inspect(.usage) }
            .disabled(desk.busy)
    }
}
#endif
