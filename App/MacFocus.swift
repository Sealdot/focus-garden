#if os(macOS)
import SwiftUI

/// The timer, history and menu bar share Studio. Closing this window never
/// owns, cancels or starts a session.
struct WorkspaceView: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject private var rest = CoffeeBreak.shared
    @ObservedObject private var companion = DesktopCompanion.shared
    @StateObject var navigation = WorkspaceNavigation()
    @State private var filter = JournalFilter()
    @State private var historyPosition: String?
    @State private var todos = TodoFlow()
    @State private var pendingForms: [String: TodoFlow] = [:]
    @State private var coat = Coat.honey

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            switch navigation.destination {
            case .todos:
                TodoBoard(flow: todos, scope: studio.focusDraftScope, pick: { navigation.choose($0) },
                          useText: { navigation.choose(nil, text: $0) }, back: { navigation.destination = .home },
                          openRecord: { navigation.panel = .edit($0) })
                    .padding(.horizontal, GardenSurface.studio.pageInset).padding(.bottom, GardenSpace.section)
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
                    .buttonStyle(.plain).font(.gardenBody)
            case .paws:
                PawCalendar { navigation.panel = .edit($0) }
            case .history:
                ScrollView {
                    Journal(filter: $filter, edit: { navigation.panel = .edit($0) },
                            focus: { navigation.destination = .home })
                        .padding(.horizontal, GardenSurface.studio.pageInset).padding(.vertical, GardenSpace.group)
                        .frame(maxWidth: 800).frame(maxWidth: .infinity)
                }.scrollPosition(id: $historyPosition)
            case .home:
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
        .onReceive(NotificationCenter.default.publisher(for: NSText.didChangeNotification)) { FocusInput.changed($0) }
        .onChange(of: studio.focusDraftScope) { previous, current in
            if todos.hasDraft { pendingForms[previous] = todos }
            todos = pendingForms.removeValue(forKey: current) ?? TodoFlow()
            navigation.selectedTodoID = nil
            navigation.importedText = nil
        }
        .onChange(of: studio.active?.id) { _, id in
            if id != nil { navigation.selectedTodoID = nil }
        }
        .onChange(of: studio.systemLibraryID) { _, _ in
            pendingForms.removeAll()
            todos = TodoFlow()
            navigation.panel = nil
            navigation.destination = .home
            historyPosition = nil
            filter = JournalFilter()
        }
        .studioSystemRoutes(studio) { id in
            navigation.destination = id == nil ? .home : .history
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
        case .album(let id): AlbumView(projectID: id) {
            navigation.destination = .home
            navigation.panel = nil
        }
        case .edit(let id): RecordForm(id: id)
        case .finish(let id): RecordForm(id: id, startEditing: true)
        }
    }

    private var toolbar: some View {
        HStack(spacing: GardenSpace.group) {
            HStack(spacing: 2) {
                ForEach(WorkspaceNavigation.Destination.allCases, id: \.self) { tab($0) }
            }
            .padding(GardenSpace.label).background(Color.gardenSoft, in: Capsule())
            .fixedSize()
            Spacer(minLength: 6)
            if studio.saveStatus.kind != .unpaired {
                status(studio.saveStatus)
            }
            LanguagePicker()
            more
        }
        .padding(.horizontal, GardenSurface.studio.pageInset).padding(.vertical, GardenSpace.section)
    }

    private func status(_ state: SaveStatus) -> some View {
        let warning = [.writeFailed, .conflict, .needsAttention, .offline].contains(state.kind)
        return Button { navigation.panel = .sync } label: {
            HStack(spacing: GardenSpace.label) {
                Image(systemName: state.icon)
                if warning {
                    ViewThatFits(in: .horizontal) {
                        Text(state.uiTitle).fixedSize()
                        Color.clear.frame(width: 0, height: 0)
                    }
                }
            }.font(.gardenMeta).frame(minHeight: 28)
        }
        .buttonStyle(.plain).foregroundStyle(warning ? Color.terra : .muted)
        .accessibilityLabel(state.uiTitle).accessibilityIdentifier("save-status")
        .help(state.uiDetail)
    }

    private func tab(_ page: WorkspaceNavigation.Destination) -> some View {
        let selected = navigation.destination == page
        return Button {
            navigation.destination = page
        } label: {
            Text(page.title)
                .font(.gardenBody.weight(.semibold))
                .padding(.horizontal, GardenSpace.group).frame(height: 32)
                .foregroundStyle(selected ? Color.white : Color.muted)
                .background(selected ? Color.moss : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("focus." + page.rawValue)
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
                }.disabled(studio.active != nil)
                Button(tr("项目设置", "Project settings")) { navigation.panel = .settings(project) }
            }
            Button(tr("新建项目", "New project")) { navigation.panel = .newProject }
            Divider()
            if let project = studio.selected {
                Button(tr("查看房间", "View room")) { navigation.panel = .room(project) }
                Button(tr("项目相册", "Project album")) { navigation.panel = .album(project.id) }
            }
            if companion.meetingHidden {
                Button(companion.meetingOverrideTitle) { companion.revealPet() }
            } else if companion.petHidden {
                Button(tr("显示桌面伙伴", "Show desktop cat")) { companion.revealPet() }
            } else {
                Button(companion.visibilityTitle) { companion.setPetHidden(true) }
            }
            if companion.mouseThrough {
                Button(tr("恢复点击桌宠", "Enable pet clicks")) { companion.setMouseThrough(false) }
            }
            Divider()
            Button(tr("同步与资料库", "Sync and library")) { navigation.panel = .sync }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 16))
                .frame(width: GardenSurface.studio.tapHeight, height: GardenSurface.studio.tapHeight).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(tr("更多", "More")).help(tr("更多", "More"))
        .accessibilityIdentifier("focus.more")
    }

    private var focus: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            BrewPreview(studio: studio)
                .frame(width: 176, height: navigation.selectedTodoID == nil ? 102 : 76)
                .accessibilityHidden(true)
            if let active = studio.active {
                activeControls(active)
            } else if rest.isRunning {
                breakControls
            } else {
                let project = studio.selected
                let scope = studio.data.spaceID ?? studio.systemLibraryID
                FocusComposer(project: project, scope: scope, navigation: navigation)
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
        let name = studio.displayTitle(for: session)
        return VStack(spacing: GardenSpace.group) {
            FocusDigits(seconds: session.displaySeconds(at: studio.now))
            Text(name.isEmpty ? state : state + " · " + name)
                .font(.gardenBody.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
                .help(name)
            if !session.stopwatch {
                ProgressView(value: Double(session.duration - left), total: Double(max(1, session.duration)))
                    .progressViewStyle(.linear).tint(Color.moss).frame(maxWidth: 280)
            }
            GuidePrompt().frame(maxWidth: 304)
            FocusActions(session: session, scope: "focus").id(session.id).frame(width: 280)
        }.frame(maxWidth: 410)
    }

    private var breakControls: some View {
        VStack(spacing: GardenSpace.section) {
            FocusDigits(seconds: rest.remaining)
            if let id = navigation.selectedTodoID, let todo = studio.openTodos.first(where: { $0.id == id }) {
                Text(tr("休息后待开始 · ", "Ready after break · ") + todo.title).font(.gardenBody).lineLimit(1)
            }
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
        return HStack(spacing: GardenSpace.group) {
            if let current {
                if studio.active == nil && studio.projects.count > 1 {
                    Menu {
                        ForEach(studio.projects) { project in
                            Button(project.name) { studio.select(project.id) }
                        }
                        Divider()
                        Button(tr("新建项目", "New project")) { navigation.panel = .newProject }
                    } label: {
                        Label(current.name, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                    }
                    .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
                    .help(tr("切换项目", "Switch project")).accessibilityIdentifier("focus.switchProject")
                } else if studio.active != nil || !["日常", "Everyday"].contains(current.name) {
                    Label(current.name, systemImage: "folder").lineLimit(1).truncationMode(.middle).help(current.name)
                }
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
        .font(.gardenDetail).foregroundStyle(Color.muted)
        .frame(height: 28).padding(.horizontal, GardenSurface.studio.pageInset).padding(.bottom, GardenSpace.section)
    }
}

private struct FocusDigits: View {
    let seconds: Int
    var body: some View {
        Text(verbatim: clockText(seconds))
            .font(.studioClock)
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
    @ObservedObject var navigation: WorkspaceNavigation
    @State private var includeTitle = false
    @State private var draft: StartDraft
    @State private var customDuration = false
    @State private var showTags = false

    static func draftKey(_ scope: String, _ project: Project?) -> String {
        if let project { return "studio.draft.start.\(scope).\(project.id)" }
        return "studio.draft.quick.\(scope)"
    }

    init(project: Project?, scope: String, navigation: WorkspaceNavigation) {
        self.navigation = navigation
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
        guard studio.todo(forSession: previous.id) == nil else { return "" }
        if let next = previous.nextStep, !next.trimmed.isEmpty { return next }
        return previous.task
    }

    var body: some View {
        VStack(spacing: GardenSpace.section) {
            duration
            if let id = navigation.selectedTodoID {
                VStack(spacing: GardenSpace.label) {
                    HStack {
                        if let item = studio.openTodos.first(where: { $0.id == id }) {
                            VStack(alignment: .leading, spacing: GardenSpace.label) {
                                Text(verbatim: item.title).font(.gardenInput).lineLimit(1).help(item.title)
                                if !item.nextStep.isEmpty {
                                    Text(item.nextStep).font(.gardenDetail).foregroundStyle(Color.muted).lineLimit(1).help(item.nextStep)
                                }
                            }
                        } else {
                            Text(tr("待办已完成或移除", "To-do completed or removed")).font(.gardenDetail)
                        }
                        Spacer()
                        chooseTodo
                        Button { includeTitle = false; navigation.choose(nil) } label: {
                            Image(systemName: "xmark.circle").frame(width: 28, height: 28)
                        }.buttonStyle(.plain).accessibilityLabel(tr("取消选择", "Clear selection")).accessibilityIdentifier("focus.clearTodo")
                    }.gardenField(compound: true)
                    Toggle(studio.sharesFocusRecords ? tr("标题也写入同步记录", "Include title in synced record") :
                        tr("标题也写入专注记录", "Include title in focus record"), isOn: $includeTitle)
                        .font(.gardenDetail).accessibilityIdentifier("focus.includeTitle")
                }.frame(width: 350)
            } else {
                HStack(spacing: GardenSpace.label) {
                    GardenTextField(tr("这次想做什么？（选填）", "What will you work on? (optional)"),
                              text: Binding(get: { task }, set: { draft.task = $0 }))
                        .textFieldStyle(.plain).font(.gardenInput)
                        .accessibilityLabel(tr("任务（选填）", "Task (optional)"))
                        .accessibilityIdentifier("focus.task")
                    chooseTodo
                    if project != nil { tags }
                }
                .gardenField(compound: true).frame(width: 350)
            }
            Button(action: start) {
                Label(tr("开始专注", "Start focus"), systemImage: "play.fill")
            }
            .buttonStyle(ActionStyle()).frame(width: 220)
            .disabled(navigation.selectedTodoID.map { id in !studio.openTodos.contains { $0.id == id } } ?? false)
            .accessibilityIdentifier("focus.start")
        }
        .onAppear {
            if let text = navigation.importedText {
                draft.task = text
                navigation.importedText = nil
            }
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
            HStack(spacing: GardenSpace.related) {
                if draft.countUp == true {
                    Label(tr("正计时", "Count up"), systemImage: "stopwatch").font(.gardenTitle)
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

    private var chooseTodo: some View {
        Button { navigation.destination = .todos } label: {
            Image(systemName: "checklist").frame(width: 28, height: 28)
        }.buttonStyle(.plain).help(tr("选择待办", "Choose a to-do"))
            .accessibilityLabel(tr("选择待办", "Choose a to-do")).accessibilityIdentifier("focus.chooseTodo")
    }

    private var tags: some View {
        let hasTags = !(draft.tags ?? "").trimmed.isEmpty
        return Button { showTags.toggle() } label: {
            Image(systemName: hasTags ? "tag.fill" : "tag")
                .foregroundStyle(hasTags ? Color.moss : Color.muted)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("标签", "Tags"))
        .help(hasTags ? (draft.tags ?? "") : tr("添加标签", "Add tags"))
        .popover(isPresented: $showTags) {
            StudioField(label: tr("标签", "Tags"), prompt: tr("多个用逗号分开", "Separate tags with commas"),
                        value: Binding(get: { draft.tags ?? "" }, set: { draft.tags = $0 }))
                .padding(GardenSpace.section).frame(width: 260)
        }
    }

    private func start() {
        guard !FocusInput.composing, studio.active == nil, (studio.data.spaceID ?? studio.systemLibraryID) == scope,
              studio.selected?.id == project?.id else { return }
        let key = Self.draftKey(scope, project)
        let tags = tagList(draft.tags ?? "")
        let started: Bool
        if let id = navigation.selectedTodoID {
            // Preserve any unrelated free-focus draft, including its tags.
            if studio.startTodo(id, seconds: seconds, countUp: draft.countUp == true, includeTitle: includeTitle) {
                navigation.selectedTodoID = nil
            }
            return
        }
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

struct ProjectRoom: View {
    @EnvironmentObject private var studio: Studio
    let project: Project
    @State private var detail: FocusSession?

    var body: some View {
        FormPanel(title: project.name) {
            CompanionScene(project: project, closeUp: false, openPhoto: { id in
                detail = studio.data.snapshot.sessions.first { $0.id == id }
            })
            .clipShape(RoundedRectangle(cornerRadius: GardenRadius.control))
            if let pinned = studio.photos(for: project).first(where: { $0.id == project.pinnedSessionID })
                ?? studio.photos(for: project).first {
                Button(tr("打开相框里的记录", "Open the framed session")) { detail = pinned }
            }
        }.sheet(item: $detail) { record in RecordForm(id: record.id) }
    }
}
#endif
