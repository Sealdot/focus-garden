#if os(macOS)
import SwiftUI

/// Prioritize decisions, without sending the user away from an unfinished draft.
struct TaskSummary: View {
    @ObservedObject var desk: TaskDesk
    @ObservedObject var inbox: LiveInbox

    var body: some View {
        let message = inbox.top
        let fromInbox = message?.kind == .decision || !desk.pending
        let total = inbox.badge + (desk.pending ? 1 : 0)
        Button {
            if fromInbox { inbox.open() } else { desk.go(.review) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message?.kind == .decision ? tr("要你决定", "Needs your decision") :
                        tr("新消息", "New update")).font(.headline)
                    if fromInbox, let message {
                        Text(message.source.rawValue + " · " + message.message)
                    } else if let turn = desk.round?.turn {
                        Text("Codex · " + turn.caption)
                    }
                    if total > 1 {
                        Text(tr("还有 \(total - 1) 条消息", "\(total - 1) more")).font(.caption)
                    }
                }
                Spacer()
                Label(tr("查看", "View"), systemImage: "chevron.right").labelStyle(.iconOnly)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .background(Color.terra.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.accessibilityIdentifier("menu.message")
    }
}

struct WaitProgress: View {
    @ObservedObject var desk: TaskDesk
    @State private var confirm = false

    var body: some View {
        if let round = desk.round {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(desk.disconnected ? tr("暂时连不上 Codex", "Codex unavailable") :
                            round.turn.map { "Codex · " + $0.caption } ?? tr("等 AI 回复", "Waiting for AI"))
                        .fontWeight(.medium).lineLimit(2)
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let elapsed = max(0, Int(tick.date.timeIntervalSince(round.started)))
                        Text(tr("已等 ", "Waited ") + clockText(elapsed) + (round.turn == nil ? tr(" · 只计时", " · timer only") : ""))
                            .font(.caption).monospacedDigit()
                    }
                }
                Spacer(minLength: 1)
                Button(tr("详情", "Details")) { desk.go(desk.pending ? .review : .waiting) }
                    .buttonStyle(.bordered).accessibilityIdentifier("menu.waitDetails")
                Button(tr("不等了", "Stop waiting")) {
                    if desk.pending || round.turn != nil || !round.draft.isEmpty || !round.check.isEmpty || !round.next.isEmpty {
                        confirm = true
                    } else { desk.finish() }
                }.accessibilityIdentifier("menu.stopWait")
            }.padding(10).background(Color.moss.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            if confirm {
                Text(tr("结束等待会清除本轮纸条和草稿。专注和 AI 任务照常继续。", "Ending the wait clears its note and draft. Focus and AI tasks continue."))
                    .fixedSize(horizontal: false, vertical: true).font(.callout)
                HStack {
                    Button(tr("继续等", "Keep waiting")) { confirm = false }
                    Spacer()
                    Button(tr("结束等待", "End wait")) { desk.finish() }.accessibilityIdentifier("menu.endWait")
                }
            }
        }
    }
}


struct TaskCard: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var desk: TaskDesk
    @ObservedObject private var pet = DesktopCompanion.shared
    @State private var copied = false
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { scheme == .dark ? Color(hex: 0xB2DEC0) : .moss }

    private var secondary: Color { scheme == .dark ? Color(hex: 0xBDCCBF) : .muted }

    var body: some View {
        if let round = desk.round {
            HStack {
                Button { desk.go(desk.page == .waiting ? .home : .waiting) } label: {
                    Image(systemName: "chevron.left").frame(width: 20, height: 24)
                }.accessibilityLabel(tr("返回", "Back")).accessibilityIdentifier("task.back")
                Text(pet.catName).lineLimit(1).font(.headline)
                Spacer()
                if desk.page != .usage {
                    Button(tr("还能用多少", "Limits")) { desk.go(.usage) }.foregroundStyle(accent)
                }
                Button(tr("收起", "Hide")) { MenuPresentation.shared.popover?.close() }
                    .buttonStyle(.bordered)
            }
            HStack { InboxButton(inbox: LiveInbox.shared); Spacer(); WaitingButton() }
            if desk.pending && desk.page != .review {
                Button { desk.go(.review) } label: {
                    Label(tr("Codex 有新消息 · 现在看", "Codex update · Review now"), systemImage: "envelope.badge")
                        .foregroundStyle(accent).fontWeight(.semibold)
                }
            }
            switch desk.page {
            case .waiting: waiting(round)
            case .review: review(round)
            case .choose: chooser
            case .ask: ask(round)
            case .usage: usage
            case .home: EmptyView()
            }
            if let issue = desk.issue {
                Text(issue).font(.callout).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                .foregroundStyle(Color.white)
                .background(Color.moss, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func field(_ label: String, _ path: WritableKeyPath<TaskDesk.Round, String>, limit: Int = 120) -> some View {
        TextField(label, text: Binding(get: { desk.round?[keyPath: path] ?? "" }, set: {
            desk.update(path, String($0.prefix(limit)))
            if path == \.check { desk.update(\.checked, false) }
        }), axis: .vertical)
            .textFieldStyle(.roundedBorder).lineLimit(1...3)
            .accessibilityLabel(label)
    }

    @ViewBuilder private func waiting(_ round: TaskDesk.Round) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("陪你等 AI", "Waiting for AI")).font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    Text(clockText(max(0, Int(tick.date.timeIntervalSince(round.started)))))
                        .font(.title.monospacedDigit())
                }
                Text(round.project).lineLimit(1).font(.caption).foregroundStyle(secondary)
            }
            Spacer()
            BrewPreview(studio: studio).frame(width: 127, height: 76)
        }.padding(10).background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        if let turn = round.turn {
            VStack(alignment: .leading, spacing: 6) {
                Text(desk.disconnected ? tr("连接中断，结果未知", "Disconnected · Result unknown")
                     : "Codex · " + turn.caption).font(.headline)
                Text(turn.detail).font(.caption).foregroundStyle(secondary)
                if turn.state == .unconfirmed && !desk.disconnected {
                    Text(tr("还没收到结束信号，无法确定是否仍在运行。", "No final signal yet. Activity is unconfirmed."))
                        .font(.caption)
                }
                HStack {
                    if desk.disconnected { Button(tr("重连", "Reconnect")) { desk.retry() } }
                    if !turn.state.terminal {
                        Toggle(tr("暂停提醒", "Mute"), isOn: $desk.muted).toggleStyle(.checkbox)
                    }
                    Spacer()
                    Button(tr("关闭任务提醒", "Stop watching")) { desk.detach() }
                }.foregroundStyle(accent)
            }
        } else {
            Text(tr("现在只计时。选一个 Codex 任务后，有结果会提醒你。", "Manual wait · Optionally pin one Codex turn.")).font(.callout)
            primary(tr("选择要提醒的 Codex 任务", "Choose a Codex task")) { desk.go(.choose) }
                .accessibilityIdentifier("task.connect")
        }
        Divider()
        Label(tr("留一条检查项", "Check when it returns"), systemImage: "note.text").font(.headline)
        field(tr("例如，缩到手机宽度看浅色字", "For example, check contrast on mobile"), \.check)
        Button(tr("要一条建议", "Ask for a suggestion")) { desk.go(.ask) }.foregroundStyle(accent)
        Divider()
        HStack {
            Button(tr("回到工作", "Review & return")) { desk.go(.review) }.accessibilityIdentifier("task.review")
                .fontWeight(.semibold).foregroundStyle(accent)
            Spacer()
            Button(tr("看计时", "Timer")) { desk.go(.home) }
        }
    }

    @ViewBuilder private var chooser: some View {
        Text(tr("选中一轮，只报这一轮", "Watch one Codex turn")).font(.headline)
        Text(tr("用本机 Codex 查询状态，每 8 秒核对一次。近期列表按本机会话文件的时间和编号查找，不加载聊天内容。不会调用模型。", "Check status via local Codex every 8 seconds. Recent uses local session dates and IDs. No messages or inference."))
            .font(.callout).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        primary(tr("查看近期任务", "Show recent tasks")) { desk.inspect(.recent) }
            .disabled(desk.busy)
        HStack {
            TextField(tr("或粘贴 Codex 链接 / ID", "Or paste a Codex link / ID"), text: $desk.linkText)
                .textFieldStyle(.roundedBorder).onSubmit { desk.inspectLink() }
            Button(tr("查找", "Find")) { desk.inspectLink() }.disabled(desk.busy || desk.linkText.isEmpty)
        }
        if desk.busy { Text(tr("正在核对…", "Checking…")).font(.caption) }
        if !desk.rows.isEmpty {
            Text(tr("开始时间 · 对话 ID 末六位", "Start time · Last 6 digits of chat ID")).font(.caption)
            ForEach(desk.rows) { turn in
                Button { desk.select(turn) } label: {
                    HStack {
                        Text(turn.detail).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer()
                        Text(turn.caption).foregroundStyle(accent)
                        Image(systemName: "chevron.right")
                    }.font(.caption).padding(.vertical, 5).contentShape(Rectangle())
                }
            }
        }
        Button(tr("只计时", "Wait manually")) { desk.go(.waiting) }.accessibilityIdentifier("task.manual")
    }

    @ViewBuilder private func review(_ round: TaskDesk.Round) -> some View {
        Text(tr("回到工作", "Back to work")).font(.title2.weight(.semibold))
        if let turn = round.turn {
            Text(desk.disconnected ? tr("连接中断，结果未知", "Connection lost") : "Codex · " + turn.caption)
                .font(.headline)
            Text(turn.detail).font(.caption).foregroundStyle(secondary)
            Button(tr("回到原任务 ↗", "Open original chat ↗")) {
                desk.openCodex(URL(string: "codex://threads/" + turn.thread.uuidString.lowercased()))
            }.foregroundStyle(accent)
            if !turn.state.terminal {
                Text(tr("结束等待后不再提醒这项任务。Codex 里的任务不受影响。", "Ending this wait stops alerts, not the Codex task."))
                    .font(.caption)
            }
        }
        if !round.check.trimmed.isEmpty {
            Toggle(round.check, isOn: Binding(get: { desk.round?.checked == true },
                                              set: { desk.update(\.checked, $0) }))
                .toggleStyle(.checkbox).fixedSize(horizontal: false, vertical: true)
        }
        Text(tr("下次的第一步", "First step next time")).font(.headline)
        field(tr("选填，保存在这台 Mac", "Optional · Saved on this Mac"), \.next)
        if let id = round.session, studio.active?.id == id, studio.active?.phase == .paused {
            primary(tr("确认并继续专注", "Save & resume")) { desk.returnToFocus(studio, resume: true) }
        }
        HStack {
            Button(tr("稍后", "Later")) { desk.go(.waiting) }.accessibilityIdentifier("task.later")
            Spacer()
            Button(tr("保存并结束等待", "Save & end wait")) {
                desk.returnToFocus(studio, resume: false)
            }.foregroundStyle(accent).fontWeight(.semibold)
        }
        Text(tr("结束后清除本轮纸条和草稿。", "Ending clears this note and draft.")).font(.caption).foregroundStyle(secondary)
    }

    @ViewBuilder private func ask(_ round: TaskDesk.Round) -> some View {
        Text(tr("用已有的 Codex", "Use your Codex account")).font(.headline)
        Text(tr("只将下方文字填入本机 Codex 的新对话。由你在那里选择账号、检查上下文并发送，用量按所选账号计算。无需给时景 API Key。", "Prefill only this text in a new Codex chat. Review context and billing there before sending. No API key needed here."))
            .font(.callout).fixedSize(horizontal: false, vertical: true)
        field(tr("想问什么？", "What would you like to ask?"), \.draft, limit: 420)
        if !round.check.trimmed.isEmpty && round.draft.isEmpty {
            Button(tr("用检查项起草", "Draft from my note")) {
                desk.update(\.draft, tr("给我一条可操作的验收建议。我要检查", "Suggest one actionable check for ") + round.check)
            }.foregroundStyle(accent)
        }
        primary(tr("到 Codex 确认发送 ↗", "Review in Codex ↗")) { desk.openCodex(TaskDesk.compose(round.draft)) }
            .disabled(TaskDesk.compose(round.draft) == nil)
        HStack {
            Button(tr("回去留纸条", "Back to my note")) { desk.go(.waiting) }
            Spacer()
            Button(copied ? tr("已复制", "Copied") : tr("复制给其他 AI", "Copy for another AI")) {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(round.draft, forType: .string)
            }.disabled(round.draft.trimmed.isEmpty)
        }.onChange(of: round.draft) { _, _ in copied = false }
    }

    @ViewBuilder private var usage: some View {
        Text(tr("Codex 还能用多少", "Codex usage")).font(.headline)
        Text(tr("查看当前 ChatGPT 账号还剩多少，不会向 AI 提问。恢复时间仅供参考。", "Check the local Codex ChatGPT account limits without inference. Reset times are estimates."))
            .font(.callout).fixedSize(horizontal: false, vertical: true)
        if let usage = desk.usage {
            Text(tr("已连接 ChatGPT", "Signed in with ChatGPT")).fontWeight(.medium)
            if usage.isEmpty { Text(tr("暂时查不到", "Limits unavailable")) }
            ForEach(Array(usage.enumerated()), id: \.offset) { _, window in
                VStack(alignment: .leading) {
                    Text((window.minutes.map { uiDuration($0 * 60) } ?? "Codex") + tr(" · 剩余 ", " · Left ") + String(window.percentLeft) + "%")
                    if let date = window.resets {
                        Text(tr("预计恢复 ", "Expected reset ") + date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(secondary)
                    }
                }
            }
        }
        primary(desk.busy ? tr("查询中…", "Checking…") : tr("现在查一下", "Check usage now")) { desk.inspect(.usage) }
            .disabled(desk.busy)
        Button(tr("回到等待", "Back to waiting")) { desk.go(.waiting) }
    }
}
#endif
