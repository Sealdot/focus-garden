#if os(macOS)
import SwiftUI

struct WaitingButton: View {
    @EnvironmentObject private var studio: Studio
    var body: some View {
        Button { WaitingGuide.shared.open(studio) } label: {
            Label(tr("在小卡里问", "Ask here"), systemImage: "bubble.left.and.bubble.right")
                .font(.gardenDetail.weight(.medium)).frame(minHeight: 28)
        }.accessibilityIdentifier("waiting.open")
    }
}

struct WaitingCard: View {
    private enum Page { case chat, options, note, settings, frontier, recent }
    private enum Change {
        case another, findStory, project, personal(String?), bridge(String), work(WaitingWork), less(String), clear
        case revisit(FrontierStory), labels(Bool), remove(String), frontier(follow: Bool)
    }

    @EnvironmentObject private var studio: Studio
    @ObservedObject var guide: WaitingGuide
    @ObservedObject private var inbox = LiveInbox.shared
    @ObservedObject private var desk = TaskDesk.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @State private var discardingPreview = false
    @State private var copiedLink: String?
    @State private var page = Page.chat
    @State private var newsEntry: Page?
    @State private var pending: Change?
    @State private var topic = ""
    @State private var note = ""

    private var accent: Color { GardenPalette(scheme).accent }
    private var secondary: Color { GardenPalette(scheme).muted }
    private var previewing: Bool { guide.preview != nil }
    private var personal: Bool { guide.idea?.topic != nil }
    private var reading: Bool {
        guide.readingNews || guide.newsIssue != nil ||
            (guide.story != nil && !guide.asking && guide.answer.isEmpty && guide.reply.isEmpty)
    }
    private var context: String? {
        if guide.story != nil { return tr("AI 前沿", "AI news") }
        if let topic = guide.idea?.topic { return topic }
        guard let row = guide.work else { return nil }
        if !row.project.isEmpty { return row.project }
        if !row.title.isEmpty { return row.title }
        return row.source?.rawValue
    }
    private var heading: String {
        if previewing { return tr("发送预览", "Review message") }
        switch page {
        case .recent: return tr("近期推荐", "Recent stories")
        case .frontier: return tr("AI 前沿", "AI news")
        case .chat: return reading ? tr("AI 前沿", "AI news") : DesktopCompanion.shared.catName
        case .options: return tr("聊天选项", "Chat options")
        case .note: return tr("检查提醒", "Review note")
        case .settings: return tr("聊天偏好", "Chat preferences")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            let chatting = page == .chat && !previewing
            PawHeader(title: heading, identifier: previewing ? "waiting.cancel" : "waiting.back", back: back,
                      pet: chatting && !reading, context: chatting && !reading ? context : nil) {
                if chatting && !guide.busy && !guide.readingNews {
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
            if discardingPreview && previewing {
                Text(tr("放弃预览里的修改？原来的问题仍会保留。", "Discard your preview edits? Your original question will be kept."))
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(tr("继续编辑", "Keep editing")) { discardingPreview = false }
                        .frame(minHeight: 28).accessibilityIdentifier("waiting.edit")
                    Spacer()
                    Button(tr("放弃修改", "Discard edits")) {
                        discardingPreview = false
                        guide.cancel()
                    }.frame(minHeight: 28).foregroundStyle(GardenPalette(scheme).warning)
                        .accessibilityIdentifier("waiting.discardEdits")
                }
            } else if pending != nil {
                Text(tr("继续会清空当前对话和未保存的草稿、检查提醒。", "This clears the chat, unsaved draft and review note."))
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
                case .frontier: introduction
                case .recent: recommendations
                case .options: options
                case .note: noteEditor
                case .settings: PawList { preferences }
                }
            }
        }.onExitCommand(perform: back)
        .onAppear {
            if guide.showNewsList {
                guide.showNewsList = false
                page = guide.recentStories.isEmpty ? .frontier : .recent
                newsEntry = page
            }
        }
    }

    private func back() {
        if discardingPreview { discardingPreview = false }
        else if pending != nil { pending = nil }
        else if previewing && guide.sending { guide.visible = false }
        else if previewing && guide.previewEdited { discardingPreview = true }
        else if previewing { guide.cancel() }
        else if page == newsEntry || page == .chat { guide.visible = false }
        else { page = page == .options || page == .frontier || page == .recent ? .chat : .options }
    }

    private func change(_ action: Change) {
        if !guide.reply.trimmed.isEmpty || !guide.answer.isEmpty || !guide.check.trimmed.isEmpty { pending = action }
        else { apply(action) }
    }

    private func apply(_ action: Change) {
        newsEntry = nil
        pending = nil
        page = .chat
        switch action {
        case .frontier(let follow):
            if follow { guide.prefs.frontier = true }
            guide.readFrontier()
        case .revisit(let item): guide.revisit(item)
        case .findStory: guide.findAnotherStory()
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
        case .clear: guide.discard(); guide.visible = false
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.gardenDetail).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func openFrontier() {
        if guide.prefs.frontier == true { change(.frontier(follow: false)) }
        else { page = .frontier }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            Text(tr("看看最近的 AI 文章", "Read a recent AI story"))
                .font(.gardenQuestion).fixedSize(horizontal: false, vertical: true)
            Text(tr("只选近 72 小时的文章和论文，来源包括 Hugging Face、NVIDIA、Google Research 和 AWS。",
                    "Papers and posts from the past 72 hours on Hugging Face, NVIDIA, Google Research and AWS."))
                .fixedSize(horizontal: false, vertical: true)
            caption(tr("关注后，等 AI 满 5 分钟且你空闲时，我会主动搭话。只在本机筛选，读新闻不占 Codex 额度。",
                       "Follow for an invitation during idle moments after a five-minute wait. Local selection. Reading uses no Codex quota."))
            Button(tr("先看一条", "Read one story")) { change(.frontier(follow: false)) }
                .buttonStyle(ActionStyle()).accessibilityIdentifier("waiting.once")
            if guide.prefs.frontier != true {
                Button(tr("关注并看一条", "Follow and read")) { change(.frontier(follow: true)) }
                    .frame(maxWidth: .infinity, minHeight: 28).foregroundStyle(accent)
                    .accessibilityIdentifier("waiting.follow")
            }
            if !guide.recentStories.isEmpty { recentButton }
        }
    }

    @ViewBuilder private var conversation: some View {
        if guide.readingNews {
            HStack {
                ProgressView().controlSize(.small)
                caption(tr("在找近 72 小时的技术文章…", "Looking for recent AI stories…"))
                Spacer()
                Button(tr("取消", "Cancel")) { guide.project() }.foregroundStyle(accent)
            }.frame(minHeight: 60)
        } else if let issue = guide.newsIssue {
            caption(issue)
            HStack {
                if !guide.recentStories.isEmpty { recentButton }
                else { Button(tr("随便聊聊", "Chat instead")) { guide.project() }.fixedSize() }
                Button(tr("重新查找", "Try again")) { guide.readFrontier(refresh: true) }
                    .buttonStyle(ActionStyle()).accessibilityIdentifier("waiting.retryNews")
            }
        } else if guide.loading {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 66)
        } else if let idea = guide.idea {
            if let story = guide.story {
                article(story)
            } else if guide.answer.isEmpty {
                Text(verbatim: idea.question)
                    .font(.gardenQuestion).lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                    .padding(GardenSpace.label)
                if !guide.check.isEmpty && !personal {
                    Button(action: openNote) {
                        Label(guide.check, systemImage: "checklist").lineLimit(2).font(.gardenDetail)
                    }.foregroundStyle(secondary).help(guide.check)
                }
            }
            if let last = guide.exchanges.last {
                WaitingTranscript(guide: guide, latest: last.id).id(last.id)
            }
            if guide.story == nil || guide.asking || !guide.answer.isEmpty || !guide.reply.isEmpty {
                composer
            }
        }
    }

    private var recentButton: some View {
        Button { page = .recent } label: {
            Label(tr("近期推荐", "Recent"), systemImage: "clock.arrow.circlepath")
                .labelStyle(PawRowLabelStyle()).font(.gardenDetail)
                .frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
        }.foregroundStyle(accent).accessibilityIdentifier("waiting.recent")
    }

    private var recommendations: some View {
        PawList {
            caption(tr("仅保留本次运行中最近 8 条推荐。清空列表不会重复推送。",
                       "Up to 8 stories from this session. Clearing won’t repeat invitations."))
            Button(tr("查找新文章", "Find a new story")) { change(.findStory) }
                .frame(minHeight: 30).foregroundStyle(accent).accessibilityIdentifier("waiting.findStory")
            ForEach(guide.recentStories, id: \.id) { item in
                Button {
                    if item == guide.story { newsEntry = nil; page = .chat }
                    else { change(.revisit(item)) }
                } label: {
                    VStack(alignment: .leading, spacing: GardenSpace.label) {
                        Text(verbatim: item.title).multilineTextAlignment(.leading).lineLimit(3)
                        caption(item.source.rawValue + " · " + item.dateLabel +
                                (guide.wasOpened(item) ? tr(" · 已打开原文", " · Opened") : ""))
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.help(item.title).accessibilityIdentifier("waiting.revisit." + item.id)
            }
            Button(tr("清空列表", "Clear list")) { guide.clearRecent(); newsEntry = nil; page = .chat }
                .foregroundStyle(secondary).frame(minHeight: 28).accessibilityIdentifier("waiting.clearRecent")
        }
    }

    private func read(_ story: FrontierStory) {
        copiedLink = nil
        openURL(story.url) { accepted in guide.openedSource(story, accepted: accepted) }
    }

    @ViewBuilder private func article(_ story: FrontierStory) -> some View {
        let compact = guide.asking || !guide.reply.isEmpty || !guide.answer.isEmpty
        let readLabel = guide.linkFailed ? tr("重新打开原文", "Retry link") : tr("读原文", "Read article")
        if !compact {
            Button { read(story) } label: {
                VStack(alignment: .leading, spacing: GardenSpace.related) {
                    caption(story.source.rawValue + " · " + story.dateLabel)
                    Text(verbatim: story.title).font(.gardenQuestion).lineSpacing(2)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.help(story.title).accessibilityIdentifier("waiting.headline")
            if !story.excerpt.isEmpty {
                Text(verbatim: story.excerpt).font(.gardenBody).lineLimit(4).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Button { read(story) } label: {
                Label(readLabel, systemImage: "arrow.up.right")
            }.buttonStyle(ActionStyle()).accessibilityIdentifier("waiting.source")
            linkRecovery(story)
            HStack {
                Button { guide.startQuestion() } label: {
                    Label(tr("问 AI", "Ask AI"), systemImage: "bubble.left")
                        .frame(minHeight: 32).contentShape(Rectangle())
                }.foregroundStyle(accent).accessibilityIdentifier("waiting.ask")
                Spacer()
                if guide.hasNextStory { nextStory }
                if !guide.recentStories.isEmpty { recentButton }
            }.font(.gardenDetail)
        } else {
            Button { read(story) } label: {
                HStack {
                    Text(verbatim: story.title).lineLimit(1)
                    Spacer(minLength: 0)
                    Label(readLabel, systemImage: "arrow.up.right").fixedSize()
                }.font(.gardenDetail.weight(.medium)).frame(minHeight: 32).contentShape(Rectangle())
            }.foregroundStyle(accent).help(story.title).accessibilityIdentifier("waiting.source")
            linkRecovery(story)
        }
        if compact && guide.answer.isEmpty && guide.reply.isEmpty {
            Button { guide.reply = story.angle.question } label: {
                Text(tr("试试问 ", "Try asking ") + story.angle.question)
                    .font(.gardenDetail).multilineTextAlignment(.leading)
                    .frame(minHeight: 30).contentShape(Rectangle())
            }.foregroundStyle(accent).accessibilityIdentifier("waiting.example")
        }
    }

    @ViewBuilder private func linkRecovery(_ story: FrontierStory) -> some View {
        if guide.linkFailed {
            HStack {
                caption(tr("未能打开浏览器。", "Couldn’t open the browser."))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    if NSPasteboard.general.setString(story.url.absoluteString, forType: .string) { copiedLink = story.id }
                } label: {
                    Text(copiedLink == story.id ? tr("已复制", "Copied") : tr("复制链接", "Copy link"))
                        .frame(minHeight: 30).contentShape(Rectangle())
                }.foregroundStyle(accent).accessibilityIdentifier("waiting.copyLink")
            }.font(.gardenDetail)
        }
    }

    private var nextStory: some View {
        Button { change(.another) } label: {
            Label(guide.story != nil ? tr("换一条", "Next") : tr("换一句", "New prompt"), systemImage: "shuffle")
                .font(.gardenDetail.weight(.medium)).frame(minHeight: 34)
                .contentShape(Rectangle())
        }.fixedSize().foregroundStyle(secondary).accessibilityIdentifier("waiting.next")
    }

    private var sendLabel: String {
        if guide.needsReview || guide.needsShortening { return tr("预览提问", "Review") }
        if guide.story != nil { return tr("发送给 Codex", "Send to Codex") }
        if !guide.reply.trimmed.isEmpty || guide.idea?.openEnded == true || !guide.answer.isEmpty {
            return tr("发送", "Send")
        }
        return tr("聊聊这句", "Discuss")
    }

    @ViewBuilder private var sendContext: some View {
        if let story = guide.story {
            let context = story.sourceScope + (guide.includesHistory ? tr("附近期对话。", " Includes recent chat.") : "")
            caption(context + (guide.answer.isEmpty ? tr("问文中细节时，请粘贴相关段落。", " Paste a passage to ask about its details.") : ""))
        } else {
            caption(guide.needsReview ? tr("含项目资料，确认后发送", "Review project details before sending") :
                    guide.answer.isEmpty ? tr("使用 Codex 订阅额度", "Uses your Codex allowance") :
                    tr("附近期对话，使用 Codex 额度", "Recent chat included · Uses Codex"))
        }
    }

    @ViewBuilder private var composer: some View {
        let news = guide.story != nil
        let placeholder = !guide.answer.isEmpty ? tr("接着问…", "Ask a follow-up…") :
            news ? tr("写问题，可粘贴想问的原文段落", "Ask a question or paste a passage") : tr("写下你的问题…", "Ask a question…")
        if news && !guide.busy { sendContext }
        GardenTextField(placeholder, text: $guide.reply, axis: .vertical)
            .lineLimit(1...4).gardenField().disabled(guide.busy)
            .accessibilityLabel(placeholder).accessibilityIdentifier("waiting.reply")
        if guide.busy {
            HStack {
                ProgressView().controlSize(.small)
                caption(guide.sending ? tr("等 Codex 回复…", "Waiting for Codex…") :
                        tr("检查订阅和连接…", "Checking subscription…"))
                Spacer()
                Button(guide.sending ? tr("停止等待", "Stop waiting") : tr("取消", "Cancel")) {
                    if guide.sending { guide.stopWaiting() } else { guide.cancel() }
                }
                    .foregroundStyle(accent).accessibilityIdentifier("waiting.stop")
            }.frame(minHeight: 36)
        } else if !guide.issue.isEmpty && !guide.reply.trimmed.isEmpty {
            caption(guide.issue)
            HStack(spacing: GardenSpace.group) {
                Button { guide.prepare() } label: {
                    Text(tr("预览并重新检查", "Review & recheck")).frame(minHeight: 30).contentShape(Rectangle())
                }.font(.gardenDetail).fixedSize().foregroundStyle(accent).accessibilityIdentifier("waiting.recheck")
                Button(tr("保留问题并收起", "Keep draft")) { guide.visible = false }
                    .buttonStyle(ActionStyle()).accessibilityIdentifier("waiting.keepDraft")
            }
        } else {
            if !guide.issue.isEmpty { caption(guide.issue) }
            HStack(spacing: GardenSpace.group) {
                let shortcut = !news && guide.answer.isEmpty && guide.reply.trimmed.isEmpty
                if !news || guide.hasNextStory { nextStory }
                if news && !guide.canPrepare {
                    Spacer(minLength: 0)
                    caption(tr("发送时使用 Codex 额度", "Sending uses Codex quota"))
                } else if !guide.answer.isEmpty && !guide.canPrepare {
                    Spacer(minLength: 0)
                    sendContext
                } else if shortcut && guide.idea?.openEnded == true {
                    Button(action: openFrontier) {
                        Label(tr("看看 AI 前沿", "Explore AI news"), systemImage: "newspaper")
                    }.buttonStyle(ActionStyle()).accessibilityIdentifier("waiting.news")
                } else {
                    if shortcut {
                        Button(action: openFrontier) {
                            Label(tr("AI 前沿", "AI news"), systemImage: "newspaper")
                                .font(.gardenDetail.weight(.medium)).frame(minHeight: 34)
                        }.fixedSize().foregroundStyle(accent).accessibilityIdentifier("waiting.news")
                    }
                    Button(sendLabel) { guide.post() }
                        .buttonStyle(ActionStyle()).disabled(!guide.canPrepare)
                        .keyboardShortcut(.return, modifiers: .command)
                        .accessibilityIdentifier("waiting.post")
                        .help(tr("⌘ 回车。使用 Codex 订阅，不执行操作。", "⌘ Return. Uses Codex quota, no actions."))
                }
            }
            if guide.canPrepare {
                HStack(spacing: GardenSpace.related) {
                    if news { caption(tr("使用 Codex 额度", "Uses Codex quota")) }
                    else { sendContext }
                    Spacer(minLength: 0)
                    if !guide.needsReview && !guide.needsShortening {
                        Button { guide.prepare() } label: {
                            Text(tr("预览发送内容", "Review message"))
                                .frame(minHeight: 30).contentShape(Rectangle())
                        }.fixedSize().foregroundStyle(accent)
                            .accessibilityLabel(tr("预览将发送的内容", "Review the message before sending"))
                            .accessibilityIdentifier("waiting.prepare")
                            .help(tr("查看、修改或复制将发给 Codex 的内容", "Review, edit or copy the message"))
                    }
                }.font(.gardenDetail)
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
            HStack(spacing: GardenSpace.related) {
                PawRowIcon(symbol: symbol).foregroundStyle(accent)
                Text(title)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(secondary)
            }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
        }.accessibilityIdentifier(id)
    }

    private func menuLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: GardenSpace.related) {
            PawRowIcon(symbol: symbol)
            Text(title)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.gardenMeta)
        }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
    }

    @ViewBuilder private var options: some View {
        let rows = guide.choices
        let labels = guide.prefs.topics.filter { !guide.prefs.less.contains($0) }
        PawList {
            if !guide.recentStories.isEmpty { recentButton }
            if let idea = guide.idea, !idea.openEnded { caption(idea.reason) }
            if guide.story == nil {
                option(tr("AI 前沿", "AI news"), "newspaper", "waiting.frontier", action: openFrontier)
            }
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
            } else if guide.story != nil {
                option(tr("回到项目", "Back to project"), "folder", "waiting.project") { change(.project) }
                newsPreference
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
            if guide.prefs.invites {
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

    @ViewBuilder private var newsPreference: some View {
        Toggle(isOn: Binding(get: { guide.prefs.frontier == true }, set: { guide.prefs.frontier = $0 })) {
            Text(tr("等 AI 时聊 AI 前沿", "AI news while waiting")).frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).accessibilityIdentifier("waiting.frontierEnabled")
        caption(tr("来源包括 Hugging Face、NVIDIA、Google Research 和 AWS。不会自动问 Codex。",
                   "Picks from Hugging Face, NVIDIA, Google Research and AWS. Never asks Codex automatically."))
    }

    @ViewBuilder private var preferences: some View {
        newsPreference
        Toggle(isOn: $guide.prefs.enabled) {
            Text(tr("等 AI 时聊项目和兴趣", "Projects and interests while waiting")).frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).accessibilityIdentifier("waiting.enabled")
        if guide.prefs.invites {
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

/// Keep a selectable answer intact, including line breaks and long paragraphs.
/// The scroller can expand into the menu's right inset without covering text.
private struct WaitingTranscript: View {
    @Environment(\.colorScheme) private var scheme
    let guide: WaitingGuide
    let latest: UUID
    private let limit: CGFloat = 320
    @State private var height: CGFloat?
    // Freeze the anchor for this mount. Only a new reply or a return to
    // the card should position the transcript, never a keystroke in the draft.
    @State private var initialProgress: CGFloat?

    init(guide: WaitingGuide, latest: UUID) {
        self.guide = guide
        self.latest = latest
        _initialProgress = State(initialValue: guide.readingProgress)
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    ForEach(guide.exchanges) { turn in
                        VStack(alignment: .leading, spacing: GardenSpace.group) {
                            if !turn.question.isEmpty {
                                Text(verbatim: turn.question)
                                    .font(.gardenBody).lineLimit(3).textSelection(.enabled)
                                    .padding(GardenSpace.related)
                                    .background(GardenPalette(scheme).secondary, in: RoundedRectangle(cornerRadius: GardenRadius.control))
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            Text(verbatim: turn.answer).font(.gardenInput).lineSpacing(4)
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, GardenSpace.related)
                        .id(turn.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, GardenSpace.section + GardenSpace.label)
                .padding(.bottom, GardenSpace.related)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .scrollView) }) { frame in
                    guard guide.exchanges.last?.id == latest else { return }
                    let measured = ceil(frame.height)
                    if height != measured { height = measured }
                    let range = measured - limit
                    guide.readingProgress = range > 0 ? min(1, max(0, -frame.minY / range)) : 0
                }
            }
            .defaultScrollAnchor(UnitPoint(x: 0, y: initialProgress ?? 0))
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(height ?? limit, limit))
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: GardenSpace.related)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: GardenSpace.related)
                }
            }
            .padding(.trailing, -GardenSpace.group)
            .onAppear {
                guard initialProgress == nil, guide.exchanges.count > 1 else { return }
                DispatchQueue.main.async { reader.scrollTo(latest, anchor: .top) }
            }
        }
    }
}

struct SendPreview: View {
    @ObservedObject var guide: WaitingGuide
    var separateDraft = false
    @State private var confirmDiscard = false
    @State private var copied = false
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { GardenPalette(scheme).accent }
    private var secondary: Color { GardenPalette(scheme).muted }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            HStack {
                Text(tr("只发送下方文字，可编辑", "Only the text below will be sent")).foregroundStyle(secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(guide.preview ?? "", forType: .string)
                } label: {
                    Text(copied ? tr("已复制", "Copied") : tr("复制", "Copy"))
                        .frame(minHeight: 28).contentShape(Rectangle())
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
                    if guide.sending {
                        Spacer()
                        Button(tr("停止等待", "Stop waiting")) { guide.stopWaiting() }
                            .frame(minHeight: 28).accessibilityIdentifier("waiting.stopPreview")
                    }
                }.foregroundStyle(secondary)
            } else {
                Text(guide.issue).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if !separateDraft {
                        Button(tr("保留草稿并收起", "Keep draft")) { guide.visible = false }
                            .buttonStyle(ActionStyle()).accessibilityIdentifier("waiting.keepDraft")
                    }
                    Button { if let draft = guide.preview { guide.prepareOnce(draft) } } label: {
                        Text(tr("重新检查 Codex", "Check Codex again")).frame(minHeight: 30).contentShape(Rectangle())
                    }.fixedSize().foregroundStyle(accent).accessibilityIdentifier("waiting.recheck")
                }
            }
            if separateDraft && guide.previewEdited && !guide.busy {
                HStack {
                    if confirmDiscard {
                        Button(tr("继续编辑", "Keep editing")) { confirmDiscard = false }
                        Spacer()
                        Button(tr("确认放弃", "Discard")) { guide.cancel() }
                            .foregroundStyle(GardenPalette(scheme).warning)
                    } else {
                        Text(tr("返回会保留修改", "Back keeps edits")).foregroundStyle(secondary)
                        Spacer()
                        Button(tr("放弃草稿…", "Discard draft…")) { confirmDiscard = true }
                    }
                }.font(.gardenDetail).frame(minHeight: 28)
            }
        }
    }
}
#endif
