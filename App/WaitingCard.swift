#if os(macOS)
import SwiftUI

struct WaitingButton: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject private var pet = DesktopCompanion.shared
    var body: some View {
        Button { WaitingGuide.shared.open(studio) } label: {
            Label(tr("和", "Talk to ") + pet.catName + tr("聊聊", ""), systemImage: "bubble.left.and.bubble.right")
                .font(.callout.weight(.semibold)).lineLimit(1).padding(.vertical, 4)
        }.accessibilityIdentifier("waiting.open")
    }
}

struct WaitingCard: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var guide: WaitingGuide
    @ObservedObject private var inbox = LiveInbox.shared
    @ObservedObject private var desk = TaskDesk.shared
    @Environment(\.colorScheme) private var scheme
    @State private var settings = false
    @State private var topic = ""
    private var accent: Color { scheme == .dark ? Color(hex: 0xB2DEC0) : .moss }
    private var secondary: Color { scheme == .dark ? Color(hex: 0xBDCCBF) : .muted }

    var body: some View {
        HStack {
            Button { guide.visible = false } label: {
                Image(systemName: "chevron.left").frame(width: 20, height: 24)
            }.accessibilityLabel(tr("返回", "Back")).accessibilityIdentifier("waiting.back")
            Text(DesktopCompanion.shared.catName + tr(" · 等候小聊", " · While we wait")).font(.headline).lineLimit(1)
            Spacer()
            Button(settings ? tr("聊聊", "Talk") : tr("偏好", "Preferences")) { settings.toggle() }
                .foregroundStyle(accent).accessibilityIdentifier("waiting.settings")
            Button(tr("收起", "Hide")) { MenuPresentation.shared.popover?.close() }.buttonStyle(.bordered)
        }
        if desk.pending || inbox.badge > 0 {
            Button {
                guide.visible = false
                inbox.visible = false
                desk.openMenu()
            } label: {
                Label(tr("先看任务消息 · 聊天会保留", "Review updates · Keep this chat"), systemImage: "envelope.badge")
                    .font(.callout.weight(.semibold)).foregroundStyle(accent)
            }.accessibilityIdentifier("waiting.alerts")
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if settings { preferences }
                else if guide.preview != nil { SendPreview(guide: guide) }
                else { conversation }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 4)
        }.frame(height: 406)
        .id(settings ? "settings" : guide.preview != nil ? "preview" : guide.answer.isEmpty ? "chat" : "answer")
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func mainButton(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).fontWeight(.semibold).frame(maxWidth: .infinity)
                .padding(.vertical, 9).background(Color.moss, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white)
        }
    }

    private func title(_ task: WaitingWork) -> String {
        (task.source?.rawValue ?? (task.manual ? tr("只计时", "Manual wait") : tr("当前项目", "Current project"))) +
            (task.session.map { " · " + String($0.suffix(6)) } ?? "") +
            (task.project.isEmpty ? "" : "  " + task.project)
    }

    @ViewBuilder private var conversation: some View {
        let personal = guide.idea?.topic != nil
        let rows = guide.choices
        if let work = guide.work, !personal {
            HStack {
                Text(title(work)).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer()
                if rows.contains(where: { $0.id != work.id }) {
                    Menu(tr("切换", "Switch")) {
                        ForEach(rows, id: \.id) { row in
                            Button(title(row) + " · " + row.started.formatted(date: .omitted, time: .shortened)) {
                                guide.choose(row)
                            }
                        }
                    }.fixedSize()
                }
            }
            if !work.title.isEmpty { caption(work.title) }
            else if !guide.prefs.labels {
                Button(tr("允许参考项目名和任务标题…", "Allow project and title…")) { settings = true }
                    .foregroundStyle(accent).font(.callout)
            } else if work.source != nil && !guide.loading { caption(tr("标题不可用，先聊一个通用问题。", "No title available. Here’s a general question.")) }
        }
        HStack {
            Button(tr("想想项目", "Project")) { guide.project() }
                .foregroundStyle(personal ? secondary : accent).accessibilityIdentifier("waiting.project")
            Divider().frame(height: 13)
            Button(tr("聊点自己的", "My interests")) {
                if guide.prefs.candidates.isEmpty { settings = true } else { guide.personal() }
            }.foregroundStyle(personal ? accent : secondary).accessibilityIdentifier("waiting.personal")
            Spacer()
            if !personal && !guide.prefs.candidates.isEmpty && guide.idea != nil {
                Menu(tr("换个角度", "Perspective")) {
                    ForEach(guide.prefs.topics.filter { !guide.prefs.less.contains($0) }, id: \.self) { name in
                        Button(name) { guide.bridge(name) }
                    }
                }.fixedSize().accessibilityIdentifier("waiting.bridge")
            } else if personal {
                Menu {
                    ForEach(guide.prefs.topics, id: \.self) { name in Button(name) { guide.personal(name) } }
                    Button(tr("更多兴趣…", "Add topics…")) { settings = true }
                } label: { Text(guide.idea?.topic ?? "").lineLimit(1) }.frame(maxWidth: 126)
            }
        }.font(.callout.weight(.semibold))
        if guide.loading { ProgressView().controlSize(.small) }
        if let idea = guide.idea {
            VStack(alignment: .leading, spacing: 8) {
                Text(idea.question).font(.system(size: 15, weight: .medium, design: .rounded))
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                HStack {
                    caption(idea.reason)
                    Spacer()
                    Button(tr("换一个", "Another")) { guide.another() }
                        .font(.callout).foregroundStyle(accent).accessibilityIdentifier("waiting.next")
                }
                if let name = idea.topic {
                    HStack {
                        Button(guide.prefs.preferred.contains(name) ? tr("已优先", "Prioritized") : tr("多来点", "More like this")) {
                            guide.prefs.feedback(name, more: true)
                        }.accessibilityIdentifier("waiting.more")
                        Button(tr("少聊这个", "Less of this")) {
                            guide.prefs.feedback(name, more: false)
                            if guide.prefs.candidates.isEmpty { guide.project() } else { guide.personal() }
                        }.accessibilityIdentifier("waiting.less")
                    }.buttonStyle(.bordered).controlSize(.small)
                }
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
            if !guide.answer.isEmpty {
                Label(tr("Codex 回答", "Codex reply"), systemImage: "sparkles").font(.callout.bold()).foregroundStyle(accent)
                Text(guide.answer).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !personal {
                    Button(tr("把回答放进验收草稿", "Use answer as draft")) { guide.check = String(guide.answer.prefix(120)) }
                        .font(.callout).foregroundStyle(accent)
                }
            }
            if !personal, let work = guide.work { checklist(work, active: rows.contains { $0.id == work.id }) }
            TextField(tr("说说你的想法…", "Your thoughts…"), text: $guide.reply, axis: .vertical)
                .lineLimit(1...4).textFieldStyle(.roundedBorder).accessibilityIdentifier("waiting.reply")
            mainButton(guide.answer.isEmpty ? tr("问 Codex · 先预览", "Ask Codex · Preview first") :
                tr("追问 Codex · 先预览", "Follow up · Preview first")) { guide.prepare() }
                .accessibilityIdentifier("waiting.prepare")
            caption(personal ? tr("私人话题不带入任务或项目。", "Personal chats omit task and project.") :
                    tr("目前只在本机。发送前可删改项目和标题。", "Local so far. Edit project and title before sending."))
        }
        HStack {
            Button(guide.prefs.enabled ? tr("今天安静", "Quiet today") : tr("设置主动搭话", "Set up invitations")) {
                if guide.prefs.enabled { guide.quiet(today: true); guide.visible = false } else { settings = true }
            }
            Spacer()
            Button(tr("清空这次聊天", "Clear chat")) { guide.discard(); guide.open(studio) }
        }.font(.caption).foregroundStyle(secondary)
    }

    @ViewBuilder private func checklist(_ row: WaitingWork, active: Bool) -> some View {
        if active || row.projectKey != nil {
            TextField(tr("结果回来先看什么", "What to verify"), text: Binding(get: { guide.check }, set: {
                guide.check = String($0.prefix(120))
            }), axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(1...4)
            HStack {
                if active {
                    let saved = guide.pins[row.id] == guide.check
                    Button(saved ? tr("已留到验收", "Saved for review") : tr("留到验收", "Save for review")) {
                        guide.pin()
                    }.disabled(saved || guide.check.isEmpty).accessibilityIdentifier("waiting.pin")
                }
                if let key = row.projectKey {
                    let saved = guide.prefs.reminders[key] == guide.check
                    Button(saved ? tr("取消项目提醒", "Forget reminder") : tr("下次这个项目也提醒", "Remember for project")) {
                        guide.prefs.reminders[key] = saved ? nil : guide.check
                    }.disabled(guide.check.isEmpty).accessibilityIdentifier("waiting.remember")
                }
            }.font(.callout).foregroundStyle(accent)
        }
    }

    @ViewBuilder private var preferences: some View {
        Toggle(isOn: $guide.prefs.enabled) {
            Text(tr("等 AI 时主动搭话", "Invite me while waiting")).frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).accessibilityIdentifier("waiting.enabled")
        caption(tr("等满 5 分钟，短暂空闲时才问。同一批只问一次。关闭后照常提醒。", "Once per batch, after five minutes and a short idle spell. Task alerts stay on."))
        if guide.prefs.enabled {
            let quiet = (guide.prefs.quietUntil ?? .distantPast) > Date()
            HStack {
                Button(quiet ? tr("恢复搭话", "Resume invitations") : tr("今天安静", "Quiet today")) { guide.quiet(today: !quiet) }
                Button(tr("以后只报结果", "Only task alerts")) { guide.prefs.enabled = false }
            }.font(.callout).foregroundStyle(accent)
        }
        Divider()
        Toggle(isOn: Binding(get: { guide.prefs.labels }, set: {
            guide.prefs.labels = $0
            if guide.idea?.topic == nil { guide.project() }
        })) {
            Text(tr("参考项目名和任务标题", "Use project and task title")).frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).accessibilityIdentifier("waiting.labels")
        caption(tr("项目邀约和小卡只取一条标题及目录名。不读文件或对话正文。不会自动问 AI。", "One label for a project invitation or card. No file or conversation text. No automatic AI requests."))
        Divider()
        Text(tr("我感兴趣的", "My interests")).font(.headline)
        HStack {
            TextField(tr("写一个你想聊的话题", "A topic to explore"), text: $topic)
                .textFieldStyle(.roundedBorder).onSubmit { add() }
            Button(tr("添加", "Add")) { add() }.disabled(topic.isEmpty || guide.prefs.topics.count >= 12)
                .foregroundStyle(accent).accessibilityIdentifier("waiting.add")
        }
        ForEach(guide.prefs.topics, id: \.self) { name in
            HStack {
                Button(name) { guide.personal(name); settings = false }.lineLimit(1)
                Spacer()
                if guide.prefs.less.contains(name) || guide.prefs.preferred.contains(name) {
                    Button(guide.prefs.less.contains(name) ? tr("恢复推荐", "Resume") : tr("取消优先", "Unprioritize")) {
                        guide.prefs.preferred.removeAll { $0 == name }
                        guide.prefs.less.removeAll { $0 == name }
                    }.font(.caption).foregroundStyle(accent)
                }
                Button { guide.prefs.remove(name); if guide.idea?.topic == name { guide.project() } } label: {
                    Image(systemName: "minus.circle").frame(width: 22, height: 22)
                }.accessibilityLabel(tr("删除", "Remove ") + name)
            }
        }
        Divider()
        Text(tr("希望 AI 怎么回", "Preferred AI replies")).font(.headline)
        Picker(tr("表达方式", "Style"), selection: Binding(get: { guide.prefs.style ?? .natural }, set: { guide.prefs.style = $0 })) {
            ForEach(WaitingPreferences.Style.allCases, id: \.self) { style in Text(style.name).tag(style) }
        }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("waiting.style")
        if !guide.prefs.reminders.isEmpty {
            Divider()
            Text(tr("项目提醒", "Project reminders")).font(.headline)
            ForEach(guide.prefs.reminders.keys.sorted(), id: \.self) { key in
                HStack {
                    Text(guide.prefs.reminders[key] ?? "").font(.callout)
                    Spacer()
                    Button(tr("忘掉", "Forget")) { guide.prefs.reminders[key] = nil }
                }
            }
        }
        caption(tr("兴趣和项目提醒只存在这台 Mac。略过不会改变偏好。", "Interests and reminders stay on this Mac. Ignoring an invitation changes nothing."))
    }

    private func add() {
        guard guide.prefs.topics.count < 12 else { return }
        let name = String(topic.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard !name.isEmpty else { return }
        guide.prefs.add(name)
        topic = ""
        guide.personal(name)
        settings = false
    }
}
struct SendPreview: View {
    @ObservedObject var guide: WaitingGuide
    @State private var copied = false
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { scheme == .dark ? Color(hex: 0xB2DEC0) : .moss }
    private var secondary: Color { scheme == .dark ? Color(hex: 0xBDCCBF) : .muted }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func mainButton(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).fontWeight(.semibold).frame(maxWidth: .infinity)
                .padding(.vertical, 9).background(Color.moss, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white)
        }
    }

    var body: some View {
        Text(tr("只发下面这段", "Only this text will be sent")).font(.headline)
        TextField(tr("发送内容", "Message"), text: Binding(get: { guide.preview ?? "" }, set: {
            guide.preview = $0; copied = false
        }), axis: .vertical).lineLimit(4...12).textFieldStyle(.roundedBorder).disabled(guide.busy)
        if let offer = guide.offer {
            caption("Codex · ChatGPT · " + offer.model)
            caption(tr("使用这台 Mac 上 Codex 当前登录的 ChatGPT 账号，计入订阅额度。只回答这一次，不执行操作。", "Uses your current subscription. Temporary conversation, no tools or changes to the task."))
            if (guide.preview?.utf8.count ?? 0) > 3200 { caption(tr("请缩短到 3200 字节内。", "Shorten to 3200 bytes.")) }
            mainButton(tr("这次发送给 Codex", "Send once to Codex")) { guide.send() }
                .disabled(!guide.canSend).opacity(guide.canSend ? 1 : 0.5).accessibilityIdentifier("waiting.send")
        } else if guide.busy {
            HStack {
                ProgressView().controlSize(.small)
                caption(tr("正在联系本机 Codex…", "Connecting to local Codex…"))
            }
        } else {
            caption(guide.issue)
            Button(tr("重新检查 Codex", "Check Codex again")) { if let draft = guide.preview { guide.prepareOnce(draft) } }.foregroundStyle(accent)
        }
        HStack {
            Button(tr("返回", "Back")) { guide.cancel() }.accessibilityIdentifier("waiting.cancel")
            Spacer()
            Button(copied ? tr("已复制", "Copied") : tr("复制给 Devin 或其他 AI", "Copy for Devin or another AI")) {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(guide.preview ?? "", forType: .string)
            }
        }.font(.callout.weight(.medium)).foregroundStyle(accent)
    }
}
#endif
