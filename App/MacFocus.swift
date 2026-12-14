#if os(macOS)
import SwiftUI

/// The timer, history and menu bar share Studio. Closing this window never
/// owns, cancels or starts a session.
struct WorkspaceView: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject private var rest = CoffeeBreak.shared
    @StateObject var navigation = WorkspaceNavigation()
    @State private var filter = JournalFilter()
    @State private var historyPosition: String?
    @State private var coat = Coat.honey

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if navigation.showingPaws {
                PawCalendar { navigation.panel = .edit($0) }
            } else if navigation.showingHistory {
                ScrollView {
                    Journal(filter: $filter, edit: { navigation.panel = .edit($0) },
                            focus: { navigation.showingHistory = false })
                        .padding(.horizontal, 30).padding(.vertical, 14)
                        .frame(maxWidth: 800).frame(maxWidth: .infinity)
                }.scrollPosition(id: $historyPosition)
            } else {
                focus
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.paper).foregroundStyle(Color.ink).tint(Color.moss)
        .preferredColorScheme(.light)
        .onAppear {
            studio.activate()
            rest.attach(studio)
        }
        .onChange(of: scenePhase) { _, phase in studio.setVisible(phase == .active) }
        .onChange(of: studio.systemLibraryID) { _, _ in
            navigation.panel = nil
            navigation.showingPaws = false
            navigation.showingHistory = false
            historyPosition = nil
            filter = JournalFilter()
        }
        .studioSystemRoutes(studio) { id in
            navigation.showingPaws = false
            navigation.showingHistory = id != nil
            navigation.panel = id.map { .edit($0) }
        }
        .sheet(item: $navigation.panel) { item in
            panel(item).environment(\.locale, language.locale)
        }
        .alert(tr("时景", "Focus Garden"), isPresented: Binding(
            get: { studio.presentedNotice != nil },
            set: { if !$0 { studio.notice = nil } }
        )) {
            Button(tr("知道了", "OK")) { studio.notice = nil }
        } message: { Text(uiMessage(studio.presentedNotice ?? "")) }
        .environment(\.locale, language.locale)
    }

    @ViewBuilder private func panel(_ item: WorkspacePanel) -> some View {
        switch item {
        case .newProject:
            FormPanel(title: tr("新建项目", "New project")) {
                ProjectForm(coat: $coat) { navigation.panel = nil }
            }
        case .sync: SyncSettings(address: studio.data.endpoint)
        case .settings(let project): ProjectSettings(project: project)
        case .room(let project): ProjectRoom(project: project)
        case .album(let id): AlbumView(projectID: id)
        case .edit(let id): RecordForm(id: id)
        case .finish(let id): RecordForm(id: id, startEditing: true)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                tab(false, tr("专注", "Focus"))
                tab(true, tr("专注记录", "History"))
                tab(false, tr("爪印日历", "Paw calendar"), paws: true)
            }
            .padding(3).background(Color(hex: 0xE6EADF), in: Capsule())
            .fixedSize()
            Spacer(minLength: 6)
            if studio.saveStatus.kind != .unpaired {
                status(studio.saveStatus)
            }
            LanguagePicker()
            more
        }
        .padding(.horizontal, 22).padding(.vertical, 15)
    }

    private func status(_ state: SaveStatus) -> some View {
        let warning = [.writeFailed, .conflict, .needsAttention, .offline].contains(state.kind)
        return Button { navigation.panel = .sync } label: {
            HStack(spacing: 5) {
                Image(systemName: state.icon)
                if warning { Text(state.uiTitle).lineLimit(2) }
            }.font(.caption).frame(minHeight: 28)
        }
        .buttonStyle(.plain).foregroundStyle(warning ? Color.terra : .muted)
        .accessibilityLabel(state.uiTitle).accessibilityIdentifier("save-status")
        .help(state.uiDetail)
    }

    private func tab(_ history: Bool, _ title: String, paws: Bool = false) -> some View {
        let selected = paws ? navigation.showingPaws : !navigation.showingPaws && navigation.showingHistory == history
        return Button {
            navigation.showingPaws = paws
            navigation.showingHistory = history
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 17).frame(height: 31)
                .foregroundStyle(selected ? Color.white : Color.muted)
                .background(selected ? Color.moss : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(paws ? "focus.paws" : history ? "focus.history" : "focus.home")
    }

    private var more: some View {
        Menu {
            if let project = studio.selected {
                Menu(tr("切换项目", "Switch project")) {
                    ForEach(studio.projects) { option in
                        Button { studio.select(option.id) } label: {
                            if project.id == option.id {
                                Label(option.name, systemImage: "checkmark")
                            } else { Text(option.name) }
                        }
                    }
                }
                Button(tr("项目设置", "Project settings")) { navigation.panel = .settings(project) }
            }
            Button(tr("新建项目", "New project")) { navigation.panel = .newProject }
            Divider()
            if let project = studio.selected {
                Button(tr("查看房间", "View room")) { navigation.panel = .room(project) }
                Button(tr("项目相册", "Project album")) { navigation.panel = .album(project.id) }
            }
            Button(tr("显示桌面伙伴", "Show desktop cat")) { DesktopCompanion.shared.revealPet() }
            Button(tr("同步与资料库", "Sync and library")) { navigation.panel = .sync }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 16))
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(tr("更多", "More")).help(tr("更多", "More"))
        .accessibilityIdentifier("focus.more")
    }

    private var focus: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            BrewPreview(studio: studio)
                .frame(width: 176, height: 102)
                .accessibilityHidden(true)
            if let active = studio.active {
                activeControls(active)
            } else if rest.isRunning {
                breakControls
            } else {
                let project = studio.selected
                let scope = studio.data.spaceID ?? studio.systemLibraryID
                FocusComposer(project: project, scope: scope)
                    .id(FocusComposer.draftKey(scope, project))
            }
            Spacer(minLength: 14)
            footer
        }
        .frame(maxWidth: 640).frame(maxWidth: .infinity)
    }

    private func activeControls(_ session: FocusSession) -> some View {
        let paused = session.phase == .paused
        let left = session.remaining(at: studio.now)
        let state = left == 0 ? tr("等待保存", "Waiting to save") :
            paused ? tr("已暂停", "Paused") : session.stopwatch ? tr("正计时", "Count up") : tr("专注中", "Focusing")
        return VStack(spacing: 14) {
            FocusDigits(seconds: session.displaySeconds(at: studio.now))
            Text(session.task.isEmpty ? state : state + " · " + session.task)
                .font(.body.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
                .help(session.task)
            if !session.stopwatch {
                ProgressView(value: Double(session.duration - left), total: Double(max(1, session.duration)))
                    .progressViewStyle(.linear).tint(Color.moss).frame(maxWidth: 280)
            }
            GuidePrompt().frame(maxWidth: 304)
            HStack(spacing: 10) {
                if left > 0 {
                    Button {
                        if paused { studio.resume(session.id) } else { studio.pause(session.id) }
                    } label: {
                        Label(paused ? tr("继续", "Resume") : tr("暂停", "Pause"),
                              systemImage: paused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(ActionStyle()).accessibilityIdentifier("focus.pause")
                }
                Button(left > 0 && !session.stopwatch ? tr("提前结束", "End early") : tr("保存记录", "Save session")) {
                    studio.finish(session.id)
                }
                .buttonStyle(ActionStyle(secondary: left > 0))
                .accessibilityIdentifier("focus.finish")
            }.frame(width: 280)
        }.frame(maxWidth: 410)
    }

    private var breakControls: some View {
        VStack(spacing: 16) {
            FocusDigits(seconds: rest.remaining)
            Text(tr("休息中 · 不计入专注时间", "Break time is excluded from focus totals."))
                .foregroundStyle(Color.muted)
            Button(tr("结束休息", "End break")) { rest.skip() }
                .buttonStyle(ActionStyle()).frame(width: 220)
                .accessibilityIdentifier("focus.break.skip")
        }
    }

    private var footer: some View {
        let current = studio.active.flatMap { session in studio.projects.first { $0.id == session.projectID } }
            ?? studio.selected
        return HStack(spacing: 14) {
            if let current {
                Label(current.name, systemImage: "folder")
                    .lineLimit(1).truncationMode(.middle).help(current.name)
            }
            Spacer(minLength: 0)
            if studio.active == nil && !rest.isRunning {
                Menu {
                    ForEach([1, 5, 15], id: \.self) { n in
                        Button(uiDuration(n * 60)) { rest.start(minutes: n, studio: studio) }
                    }
                } label: {
                    Label(tr("休息一下", "Take a break"), systemImage: "cup.and.saucer")
                }
                .menuStyle(.borderlessButton).fixedSize()
                .accessibilityIdentifier("focus.break")
            }
        }
        .font(.callout).foregroundStyle(Color.muted)
        .frame(height: 28).padding(.horizontal, 26).padding(.bottom, 16)
    }
}

private struct FocusDigits: View {
    let seconds: Int
    var body: some View {
        Text(verbatim: clockText(seconds))
            .font(.system(size: 74, weight: .medium, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
            .foregroundStyle(Color.ink)
            .accessibilityLabel(uiDuration(seconds))
    }
}

/// Persist edits in the same per-library/project namespace as earlier releases.
/// The project-less draft has a separate key until quick start creates its project.
private struct FocusComposer: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject private var language = AppLanguage.shared
    let project: Project?
    let scope: String
    @State private var draft: StartDraft
    @State private var customDuration = false
    @State private var showTags = false

    static func draftKey(_ scope: String, _ project: Project?) -> String {
        if let project { return "studio.draft.start.\(scope).\(project.id)" }
        return "studio.draft.quick.\(scope)"
    }

    init(project: Project?, scope: String) {
        self.project = project
        self.scope = scope
        let key = Self.draftKey(scope, project)
        _draft = State(initialValue: DraftStorage.read(StartDraft.self, key: key) ?? StartDraft())
    }

    private var seconds: Int {
        draft.seconds ?? studio.defaultTime
    }

    private var task: String {
        if let value = draft.task { return value }
        guard let project, let previous = studio.continuation(for: project) else { return "" }
        if let next = previous.nextStep, !next.trimmed.isEmpty { return next }
        return previous.task
    }

    var body: some View {
        VStack(spacing: 17) {
            duration
            HStack(spacing: 8) {
                TextField(tr("这次想做什么？（选填）", "What will you work on? (optional)"),
                          text: Binding(get: { task }, set: { draft.task = $0 }))
                    .textFieldStyle(.plain).font(.body)
                    .accessibilityLabel(tr("任务（选填）", "Task (optional)"))
                    .accessibilityIdentifier("focus.task")
                if project != nil { tags }
            }
            .padding(.horizontal, 14).frame(width: 322, height: 40)
            .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.rule).allowsHitTesting(false))
            Button(action: start) {
                Label(tr("开始专注", "Start focus"), systemImage: "play.fill")
            }
            .buttonStyle(ActionStyle()).frame(width: 220)
            .accessibilityIdentifier("focus.start")
        }
        .onChange(of: draft) { _, next in
            DraftStorage.write(next, key: Self.draftKey(scope, project))
        }
        .sheet(isPresented: $customDuration) {
            DurationForm(seconds: Binding(get: { seconds }, set: { draft.seconds = $0; draft.countUp = nil }),
                         saveDefault: project.map { project in
                { value in
                    studio.updateProject(project.id) {
                        var preset = $0.preset ?? StudioPreset()
                        preset.seconds = value
                        $0.preset = preset
                    }
                }
            })
        }
    }

    private var duration: some View {
        Menu {
            ForEach(FocusSession.presets, id: \.self) { n in
                Button {
                    draft.countUp = nil
                    draft.seconds = n
                } label: {
                    if n == seconds && draft.countUp != true { Label(uiDuration(n), systemImage: "checkmark") }
                    else { Text(uiDuration(n)) }
                }
            }
            Divider()
            if let last = studio.repeatTime {
                Button(tr("上次 · ", "Last · ") + uiDuration(last)) { draft.seconds = last; draft.countUp = nil }
            }
            Button(tr("正计时", "Count up")) { draft.countUp = true }
            Button(tr("自定义时长…", "Custom duration…")) { customDuration = true }
        } label: {
            HStack(spacing: 9) {
                if draft.countUp == true {
                    Label(tr("正计时", "Count up"), systemImage: "stopwatch").font(.title.bold())
                } else { FocusDigits(seconds: seconds) }
                Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.muted)
            }.contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(tr("调整本次时长", "Change focus duration"))
        .accessibilityValue(draft.countUp == true ? tr("正计时", "Count up") : uiDuration(seconds))
        .accessibilityIdentifier("focus.duration")
    }

    private var tags: some View {
        let hasTags = !(draft.tags ?? "").trimmed.isEmpty
        return Button { showTags.toggle() } label: {
            Image(systemName: hasTags ? "tag.fill" : "tag")
                .foregroundStyle(hasTags ? Color.moss : Color.muted)
                .frame(width: 24, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("标签", "Tags"))
        .help(hasTags ? (draft.tags ?? "") : tr("添加标签", "Add tags"))
        .popover(isPresented: $showTags) {
            StudioField(label: tr("标签", "Tags"), prompt: tr("多个用逗号分开", "Separate tags with commas"),
                        value: Binding(get: { draft.tags ?? "" }, set: { draft.tags = $0 }))
                .padding(16).frame(width: 260)
        }
    }

    private func start() {
        guard studio.active == nil, (studio.data.spaceID ?? studio.systemLibraryID) == scope,
              studio.selected?.id == project?.id else { return }
        let key = Self.draftKey(scope, project)
        let tags = tagList(draft.tags ?? "")
        let started: Bool
        if let project, !tags.isEmpty {
            started = studio.start(projectID: project.id, task: task, tags: tags, duration: seconds, countUp: draft.countUp == true)
        } else {
            started = studio.quickStart(seconds: seconds, task: task, countUp: draft.countUp == true)
        }
        if started {
            DraftStorage.remove(key)
        } else if project == nil, let created = studio.selected {
            // If project creation succeeded but saving the session failed, preserve
            // the task where the user will return to retry.
            DraftStorage.write(draft, key: Self.draftKey(scope, created))
            DraftStorage.remove(key)
        }
    }
}

private struct ProjectRoom: View {
    @EnvironmentObject private var studio: Studio
    let project: Project
    @State private var detail: FocusSession?

    var body: some View {
        FormPanel(title: project.name) {
            CompanionScene(project: project, closeUp: false, openPhoto: { id in
                detail = studio.data.snapshot.sessions.first { $0.id == id }
            })
            .clipShape(RoundedRectangle(cornerRadius: 10))
            if let pinned = studio.photos(for: project).first(where: { $0.id == project.pinnedSessionID })
                ?? studio.photos(for: project).first {
                Button(tr("打开相框里的记录", "Open the framed session")) { detail = pinned }
            }
        }.sheet(item: $detail) { record in RecordForm(id: record.id) }
    }
}
#endif
