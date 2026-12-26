#if os(macOS)
import SwiftUI

struct WaitingButton: View {
    @EnvironmentObject private var studio: Studio
    var body: some View {
        Button { WaitingGuide.shared.open(studio) } label: {
            Label(tr("聊一句", "Chat"), systemImage: "bubble.left.and.bubble.right")
                .font(.gardenDetail.weight(.medium)).frame(minHeight: 28)
        }.accessibilityIdentifier("waiting.open")
    }
}

struct WaitingCard: View {
    private enum Page { case chat, options, note, settings }
    private enum Change {
        case another, project, personal(String?), bridge(String), work(WaitingWork), less(String), clear
        case labels(Bool), remove(String)
    }

    @EnvironmentObject private var studio: Studio
    @ObservedObject var guide: WaitingGuide
    @ObservedObject private var inbox = LiveInbox.shared
    @ObservedObject private var desk = TaskDesk.shared
    @Environment(\.colorScheme) private var scheme
    @State private var page = Page.chat
    @State private var pending: Change?
    @State private var topic = ""
    @State private var note = ""

    private var accent: Color { GardenPalette(scheme).accent }
    private var secondary: Color { GardenPalette(scheme).muted }
    private var previewing: Bool { guide.preview != nil }
    private var personal: Bool { guide.idea?.topic != nil }
    private var context: String? {
        if let topic = guide.idea?.topic { return topic }
        guard let row = guide.work else { return nil }
        if !row.project.isEmpty { return row.project }
        if !row.title.isEmpty { return row.title }
        return row.source?.rawValue
    }
    private var heading: String {
        if previewing { return tr("发送预览", "Review message") }
        switch page {
        case .chat: return DesktopCompanion.shared.catName
        case .options: return tr("聊天选项", "Chat options")
        case .note: return tr("检查提醒", "Review note")
        case .settings: return tr("聊天偏好", "Chat preferences")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            let chatting = page == .chat && !previewing
            PawHeader(title: heading, identifier: previewing ? "waiting.cancel" : "waiting.back", back: back,
                      pet: chatting, context: chatting ? context : nil) {
                if chatting {
                    if desk.pending || inbox.badge > 0 {
                        Button {
                            guide.visible = false
                            inbox.visible = false
                            desk.openMenu()
                        } label: {
                            Image(systemName: "envelope.badge").frame(width: 28, height: 28)
                        }.accessibilityLabel(tr("任务消息", "Task updates")).accessibilityIdentifier("waiting.alerts")
                            .help(tr("查看消息，保留聊天", "Review updates and keep this chat"))
                    }
                    Button { page = .options } label: {
                        Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(Rectangle())
                    }.accessibilityIdentifier("waiting.options")
                        .accessibilityLabel(tr("聊天选项", "Chat options"))
                        .help(tr("换话题、记提醒和聊天偏好", "Topics, reminders and preferences"))
                }
            }
            if pending != nil {
                Text(tr("继续会清空当前对话。", "This will clear the current conversation."))
                HStack {
                    Button(tr("取消", "Cancel")) { pending = nil }.accessibilityIdentifier("waiting.keep")
                    Spacer()
                    Button(tr("清空并继续", "Clear and continue")) {
                        if let pending { apply(pending) }
                    }.foregroundStyle(GardenPalette(scheme).warning)
                        .accessibilityIdentifier("waiting.confirm")
                }
            } else if previewing {
                SendPreview(guide: guide)
            } else {
                switch page {
                case .chat: conversation
                case .options: options
                case .note: noteEditor
                case .settings: PawList { preferences }
                }
            }
        }.onExitCommand(perform: back)
    }

    private func back() {
        if pending != nil { pending = nil }
        else if previewing { guide.cancel() }
        else if page == .chat { guide.visible = false }
        else { page = page == .options ? .chat : .options }
    }

    private func change(_ action: Change) {
        if !guide.reply.trimmed.isEmpty || !guide.answer.isEmpty { pending = action }
        else { apply(action) }
    }

    private func apply(_ action: Change) {
        pending = nil
        page = .chat
        switch action {
        case .another: guide.another()
        case .project: guide.project()
        case .personal(let topic): guide.personal(topic)
        case .bridge(let name): guide.bridge(name)
        case .work(let row): guide.choose(row)
        case .less(let name):
            guide.prefs.feedback(name, more: false)
            if guide.prefs.candidates.isEmpty { guide.project() } else { guide.personal() }
        case .labels(let enabled):
            guide.prefs.labels = enabled
            guide.project()
            page = .settings
        case .remove(let topic):
            guide.prefs.remove(topic)
            guide.project()
            page = .settings
        case .clear: guide.discard(); guide.open(studio)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var conversation: some View {
        if guide.loading {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 66)
        } else if let idea = guide.idea {
            if guide.answer.isEmpty {
                Text(verbatim: idea.question)
                    .font(.gardenQuestion).lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .padding(.horizontal, GardenSpace.label).padding(.vertical, GardenSpace.related)
                    .accessibilityAddTraits(.isHeader)
                if !guide.check.isEmpty && !personal {
                    Button(action: openNote) {
                        Label(guide.check, systemImage: "checklist").lineLimit(2).font(.gardenDetail)
                    }.foregroundStyle(secondary).help(guide.check)
                }
            } else {
                PawList(limit: 220) {
                    Text(tr("Codex 回复", "Codex reply")).font(.gardenDetail.weight(.semibold)).foregroundStyle(accent)
                    Text(verbatim: guide.answer).font(.gardenInput).lineSpacing(3)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            let placeholder = guide.answer.isEmpty ? tr("说说你的想法…", "Your thoughts…") : tr("接着问…", "Ask a follow-up…")
            GardenTextField(placeholder, text: $guide.reply, axis: .vertical)
                .lineLimit(1...4).gardenField()
                .accessibilityLabel(placeholder).accessibilityIdentifier("waiting.reply")
            HStack(spacing: GardenSpace.section) {
                Button { change(.another) } label: {
                    Label(tr("换一句", "New prompt"), systemImage: "shuffle")
                        .font(.gardenDetail.weight(.medium)).frame(minHeight: 34).padding(.horizontal, GardenSpace.label)
                        .contentShape(Rectangle())
                }.fixedSize().foregroundStyle(secondary).accessibilityIdentifier("waiting.next")
                Button(guide.answer.isEmpty ? tr("预览提问", "Preview question") : tr("预览追问", "Preview follow-up")) {
                    guide.prepare()
                }.buttonStyle(ActionStyle()).disabled(!guide.canPrepare).accessibilityIdentifier("waiting.prepare")
                    .help(tr("发送给 Codex 前可编辑", "Edit before sending to Codex"))
            }
        }
    }

    private func openNote() {
        let saved = guide.work.flatMap { guide.pins[$0.id] }
        note = guide.check.isEmpty ? (saved ?? guide.idea?.check ?? "") : guide.check
        page = .note
    }

    private func option(_ title: String, _ symbol: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: GardenSpace.group) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(accent)
                Text(title)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(secondary)
            }.frame(minHeight: 30).contentShape(Rectangle())
        }.accessibilityIdentifier(id)
    }

    private func menuLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: GardenSpace.group) {
            Image(systemName: symbol).frame(width: 20)
            Text(title)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.gardenMeta)
        }.frame(minHeight: 30).contentShape(Rectangle())
    }

    @ViewBuilder private var options: some View {
        let rows = guide.choices
        let labels = guide.prefs.topics.filter { !guide.prefs.less.contains($0) }
        PawList {
            if let idea = guide.idea, !idea.openEnded { caption(idea.reason) }
            if let work = guide.work, !personal {
                if !work.title.isEmpty { caption(work.title) }
                if rows.contains(where: { $0.id != work.id }) {
                    Menu {
                        ForEach(rows, id: \.id) { row in
                            let name = row.source?.rawValue ?? tr("只计时", "Timer only")
                            let suffix = row.session.map { " · " + String($0.suffix(6)) } ?? ""
                            Button(name + suffix + " · " + row.started.formatted(date: .omitted, time: .shortened)) {
                                change(.work(row))
                            }.disabled(row.id == work.id)
                        }
                    } label: {
                        menuLabel(tr("切换任务", "Switch task"), "folder")
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).accessibilityIdentifier("waiting.switch")
                }
                if work.projectKey != nil || !guide.check.isEmpty || rows.contains(where: { $0.id == work.id }) {
                    option(tr("记个检查提醒", "Review note"), "checklist", "waiting.note", action: openNote)
                }
                if !labels.isEmpty, let idea = guide.idea, !idea.check.isEmpty {
                    Menu {
                        ForEach(labels, id: \.self) { name in Button(name) { change(.bridge(name)) } }
                    } label: {
                        menuLabel(tr("换个角度", "Try a perspective"), "arrow.triangle.2.circlepath")
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).accessibilityIdentifier("waiting.bridge")
                }
                option(tr("聊点自己的", "My interests"), "bubble.left", "waiting.personal") {
                    if labels.isEmpty { page = .settings } else { change(.personal(nil)) }
                }
            } else if let name = guide.idea?.topic {
                option(tr("回到项目", "Back to project"), "folder", "waiting.project") { change(.project) }
                Menu(name) {
                    ForEach(guide.prefs.topics, id: \.self) { name in Button(name) { change(.personal(name)) } }
                    Button(tr("添加话题…", "Add a topic…")) { page = .settings }
                }
                HStack {
                    Button(guide.prefs.preferred.contains(name) ? tr("已优先", "Prioritized") : tr("多来点", "More like this")) {
                        guide.prefs.feedback(name, more: true)
                        page = .chat
                    }.accessibilityIdentifier("waiting.more")
                    Spacer()
                    Button(tr("少聊这个", "Less of this")) { change(.less(name)) }
                        .accessibilityIdentifier("waiting.less")
                }.foregroundStyle(accent)
            }
            Divider()
            option(tr("聊天偏好", "Chat preferences"), "slider.horizontal.3", "waiting.settings") { page = .settings }
            if guide.prefs.enabled {
                let quiet = (guide.prefs.quietUntil ?? .distantPast) > Date()
                Button {
                    guide.quiet(today: !quiet)
                    page = .chat
                } label: {
                    Label(quiet ? tr("恢复搭话", "Resume invitations") : tr("今天不再搭话", "Quiet today"), systemImage: "moon")
                        .frame(minHeight: 28)
                }
            }
            Button(tr("清空这次聊天", "Clear chat")) { change(.clear) }.foregroundStyle(secondary)
                .frame(minHeight: 28).accessibilityIdentifier("waiting.clear")
        }
    }

    @ViewBuilder private var noteEditor: some View {
        if let work = guide.work {
            if !work.project.isEmpty { caption(work.project) }
            GardenTextField(tr("结果回来先看什么？", "What should I check?"), text: $note, axis: .vertical)
                .gardenField().lineLimit(2...5)
                .onChange(of: note) { _, value in note = String(value.prefix(120)) }
                .accessibilityIdentifier("waiting.check")
            if !guide.answer.isEmpty {
                Button(tr("用回复起草", "Use reply")) { note = String(guide.answer.prefix(120)) }.foregroundStyle(accent)
            }
            if guide.check != note.trimmed {
                Button(note.trimmed.isEmpty ? tr("从问题中移除", "Remove from question") : tr("加入本次提问", "Include in question")) {
                    guide.check = note.trimmed
                    page = .chat
                }.foregroundStyle(accent).accessibilityIdentifier("waiting.useCheck")
            }
            if guide.choices.contains(where: { $0.id == work.id }) {
                let saved = guide.pins[work.id] == note.trimmed
                Button(saved ? tr("本轮已保存", "Saved for this turn") : tr("本轮结束时提醒", "Remind me after this turn")) {
                    guide.pin(note.trimmed)
                }.buttonStyle(ActionStyle()).disabled(saved || note.trimmed.isEmpty).accessibilityIdentifier("waiting.pin")
            }
            if let key = work.projectKey {
                let saved = guide.prefs.reminders[key] == note.trimmed
                Button(saved ? tr("取消项目提醒", "Forget reminder") : tr("下次做这个项目时提醒", "Remember for this project")) {
                    guide.prefs.reminders[key] = saved ? nil : note.trimmed
                }.disabled(note.trimmed.isEmpty).foregroundStyle(accent).accessibilityIdentifier("waiting.remember")
            }
        }
    }

    @ViewBuilder private var preferences: some View {
        Toggle(isOn: $guide.prefs.enabled) {
            Text(tr("等 AI 时主动搭话", "Invite me while waiting")).frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).accessibilityIdentifier("waiting.enabled")
        if guide.prefs.enabled {
            caption(tr("已开启。等待 5 分钟且空闲时，每批只问一次。", "On. Once per batch after five minutes and a short idle spell."))
        } else {
            caption(tr("已关闭。你随时可以点桌宠聊天。", "Off. You can still click the pet to chat."))
        }
        Divider()
        Toggle(isOn: Binding(get: { guide.prefs.labels }, set: {
            if personal { guide.prefs.labels = $0 } else { change(.labels($0)) }
        })) {
            Text(tr("参考项目名和任务标题", "Use project and task title")).frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).accessibilityIdentifier("waiting.labels")
        caption(tr("只取目录名和一条标题。不读正文，不自动发送。", "One label for a project invitation or card. No file or conversation text. No automatic AI requests."))
        Divider()
        Text(tr("我感兴趣的", "My interests")).font(.gardenSection)
        HStack {
            GardenTextField(tr("写一个你想聊的话题", "A topic to explore"), text: $topic)
                .gardenField().onSubmit { add() }
            Button(tr("添加", "Add")) { add() }.disabled(topic.isEmpty || guide.prefs.topics.count >= 12)
                .foregroundStyle(accent).accessibilityIdentifier("waiting.add")
        }
        ForEach(guide.prefs.topics, id: \.self) { name in
            HStack {
                Button(name) { change(.personal(name)) }.lineLimit(1)
                Spacer()
                if guide.prefs.less.contains(name) || guide.prefs.preferred.contains(name) {
                    Button(guide.prefs.less.contains(name) ? tr("恢复推荐", "Resume") : tr("取消优先", "Unprioritize")) {
                        guide.prefs.preferred.removeAll { $0 == name }
                        guide.prefs.less.removeAll { $0 == name }
                    }.font(.gardenMeta).foregroundStyle(accent)
                }
                Button {
                    if guide.idea?.topic == name { change(.remove(name)) } else { guide.prefs.remove(name) }
                } label: {
                    Image(systemName: "minus.circle").frame(width: 28, height: 28).contentShape(Rectangle())
                }.accessibilityLabel(tr("删除", "Remove ") + name)
            }
        }
        Divider()
        Text(tr("希望 AI 怎么回", "Preferred AI replies")).font(.gardenSection)
        Picker(tr("表达方式", "Style"), selection: Binding(get: { guide.prefs.style ?? .natural }, set: { guide.prefs.style = $0 })) {
            ForEach(WaitingPreferences.Style.allCases, id: \.self) { style in Text(style.name).tag(style) }
        }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("waiting.style")
        if !guide.prefs.reminders.isEmpty {
            Divider()
            Text(tr("项目提醒", "Project reminders")).font(.gardenSection)
            ForEach(guide.prefs.reminders.keys.sorted(), id: \.self) { key in
                HStack {
                    Text(guide.prefs.reminders[key] ?? "").font(.gardenDetail)
                    Spacer()
                    Button(tr("忘掉", "Forget")) { guide.prefs.reminders[key] = nil }
                }
            }
        }
        caption(tr("兴趣和提醒只保存在本机。", "Interests and reminders stay on this Mac."))
    }

    private func add() {
        guard guide.prefs.topics.count < 12 else { return }
        let name = String(topic.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard !name.isEmpty else { return }
        guide.prefs.add(name)
        topic = ""
        change(.personal(name))
    }
}

struct SendPreview: View {
    @ObservedObject var guide: WaitingGuide
    @State private var copied = false
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { GardenPalette(scheme).accent }
    private var secondary: Color { GardenPalette(scheme).muted }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            HStack {
                Text(tr("只发送下方文字，可编辑", "Only the text below will be sent")).foregroundStyle(secondary)
                Spacer()
                Button(copied ? tr("已复制", "Copied") : tr("复制", "Copy")) {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(guide.preview ?? "", forType: .string)
                }.foregroundStyle(accent).accessibilityIdentifier("waiting.copy")
            }.font(.gardenDetail)
            GardenTextField(tr("发送内容", "Message"), text: Binding(get: { guide.preview ?? "" }, set: {
                guide.preview = $0; copied = false
            }), axis: .vertical).lineLimit(4...10).gardenField().disabled(guide.busy)
                .accessibilityIdentifier("waiting.message")
            if guide.excessBytes > 0 {
                Text(tr("超出 \(guide.excessBytes) 字节，请缩短到 \(WaitingGuide.maxBytes) 字节内。",
                        "\(guide.excessBytes) bytes over the \(WaitingGuide.maxBytes)-byte limit."))
                    .font(.gardenDetail).foregroundStyle(GardenPalette(scheme).warning)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("waiting.tooLong")
            }
            if let offer = guide.offer {
                Text("Codex · " + offer.model).font(.gardenDetail.weight(.semibold))
                Text(tr("使用当前 ChatGPT 订阅额度。只回答一次，不执行操作。",
                        "Uses your current ChatGPT plan. One reply, no actions."))
                    .font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                Button(tr("发送给 Codex", "Send to Codex")) { guide.send() }
                    .buttonStyle(ActionStyle()).disabled(!guide.canSend).accessibilityIdentifier("waiting.send")
            } else if guide.busy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(guide.sending ? tr("等待 Codex 回复…", "Waiting for Codex…") :
                            tr("正在检查本机 Codex…", "Checking local Codex…"))
                }.foregroundStyle(secondary)
            } else {
                Text(guide.issue).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                Button(tr("重新检查 Codex", "Check Codex again")) {
                    if let draft = guide.preview { guide.prepareOnce(draft) }
                }.buttonStyle(ActionStyle())
            }
        }
    }
}
#endif
