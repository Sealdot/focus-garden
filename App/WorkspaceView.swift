import SwiftUI

enum WorkspacePanel: Identifiable {
    case newProject, sync, settings(Project), album(String), edit(String), finish(String)
    #if os(macOS)
    case room(Project)
    #else
    case task(FocusSession)
    case photo(FocusSession)
    #endif
    var id: String {
        switch self {
        #if os(macOS)
        case .room(let project): return "room-" + project.id
        #else
        case .task(let session): return "task-" + session.id
        case .photo(let session): return "photo-" + session.id
        #endif
        case .newProject: return "project"
        case .sync: return "sync"
        case .settings(let project): return "settings-" + project.id
        case .album(let id): return "album-" + id
        case .edit(let id): return "edit-" + id
        case .finish(let id): return "finish-" + id
        }
    }
}

@MainActor final class WorkspaceNavigation: ObservableObject {
    @Published var panel: WorkspacePanel?
    #if os(macOS)
    enum Destination: String, CaseIterable {
        case home, todos, history, paws

        var title: String {
            switch self {
            case .home: return tr("专注", "Focus")
            case .todos: return tr("待办", "To-dos")
            case .history: return tr("专注记录", "History")
            case .paws: return tr("爪印日历", "Paw calendar")
            }
        }
    }

    @Published var destination = Destination.home
    @Published var selectedTodoID: String?
    @Published var importedText: String?
    var showingHistory: Bool { destination == .history }
    var showingPaws: Bool { destination == .paws }

    func choose(_ todo: GardenTodo?, text: String? = nil) {
        selectedTodoID = todo?.id
        importedText = text
        destination = .home
    }
    #else
    @Published var showingHistory = false
    #endif

    func libraryChanged(paired: Bool) {
        if paired, case .sync? = panel { return }
        panel = nil
    }
}

#if os(iOS)
struct CompletionRowBounds: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

struct FinishConfirmationVisible: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct WorkspaceView: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var journal = false
    @State private var filter = JournalFilter()
    @State private var journalPosition: String?
    @State private var expandedNextID: String?
    @StateObject var navigation = WorkspaceNavigation()
    @State private var coat = Coat.honey
    @AppStorage("studio.workspace.roomCollapsed") private var roomCollapsed = false

    @State private var wrapUpID: String?
    @State private var visibleNote = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Separator()
            if journal {
                GeometryReader { viewport in
                    ScrollView {
                        Journal(filter: $filter, edit: { navigation.panel = .edit($0) },
                                focus: { journal = false }, completedID: completion?.id,
                                openPhoto: { navigation.panel = .photo($0) },
                                addNote: { id in
                                    if id == wrapUpID { wrapUpID = nil }
                                    navigation.panel = .finish(id)
                                })
                            .padding(GardenSpace.section)
                    }
                    .coordinateSpace(name: "journal.viewport")
                    .scrollPosition(id: $journalPosition)
                    .scrollDismissesKeyboard(.interactively)
                    .onPreferenceChange(CompletionRowBounds.self) { bounds in
                        visibleNote = bounds.map { $0.minY >= 0 && $0.maxY <= viewport.size.height } ?? false
                    }
                }
                .onDisappear { visibleNote = false }
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: studio.active == nil ? 16 : 8) {
                            if let project = studio.selected {
                                projectHeading(project)
                                controlCard
                                if studio.active == nil && typeSize.isAccessibilitySize { todayProgress }
                                if !roomCollapsed && studio.active == nil && completion == nil { latest(project) }
                                if roomCollapsed {
                                    compactProject(project)
                                } else {
                                    roomCard
                                    photoShelf(project).padding(.top, studio.active == nil ? 0 : 16)
                                }
                            } else {
                                welcome
                                roomCard
                            }
                        }
                        .frame(maxWidth: 600, alignment: .leading)
                        .padding(.horizontal, GardenSurface.phone.pageInset)
                        .padding(.vertical, studio.active == nil ? 16 : 8)
                        .frame(maxWidth: .infinity)
                        .id("focus.top")
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onPreferenceChange(FinishConfirmationVisible.self) { visible in
                        guard typeSize.isAccessibilitySize, studio.active != nil else { return }
                        // Include the remaining time when the stacked choices scroll into view.
                        reader.scrollTo(visible ? "phone.clock.top" : "focus.top", anchor: .top)
                    }
                    .onChange(of: studio.active?.id) { _, _ in reader.scrollTo("focus.top", anchor: .top) }
                    .onChange(of: wrapUpID) { old, new in
                        // At large sizes “Later” is below the fold. Restore the project and album.
                        if old != nil && new == nil && studio.active == nil && navigation.panel == nil {
                            reader.scrollTo("focus.top", anchor: .top)
                        }
                    }
                    .onChange(of: studio.selected?.id) { _, _ in reader.scrollTo("focus.top", anchor: .top) }
                }
            }
            if let completion, journal ? !visibleNote : completion.projectID != studio.selected?.id {
                Button {
                    wrapUpID = nil
                    navigation.panel = .finish(completion.id)
                } label: {
                    Label("已完成 " + uiDuration(completion.invested) + " · 写一句进展", systemImage: "checkmark.circle.fill")
                }.buttonStyle(ActionStyle(secondary: true)).padding(.horizontal, GardenSurface.phone.pageInset).padding(.vertical, GardenSpace.related)
                    .accessibilityIdentifier("phone.addNote")
            }
            Divider()
            navigationTabs
        }
        .background(Color.paper)
        .foregroundStyle(Color.ink).preferredColorScheme(.light).tint(.moss)
        .onAppear { studio.activate() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .inactive { studio.setVisible(phase == .active) }
            if phase == .active { studio.settleDueSessions() }
        }
        .onChange(of: studio.response?.session, initial: true) { _, id in
            guard let id, studio.records.contains(where: { $0.id == id && $0.phase == .completed }) else { return }
            wrapUpID = id
        }
        .onChange(of: studio.active?.id) { _, id in if id != nil { wrapUpID = nil } }
        .onChange(of: studio.systemLibraryID) { _, _ in
            // Pairing opens another library. Leave the result visible, but never
            // carry a record editor, history filter or completion across libraries.
            navigation.libraryChanged(paired: studio.data.nearby != nil)
            filter = JournalFilter()
            journalPosition = nil
            wrapUpID = nil
            journal = false
        }
        .studioSystemRoutes(studio) { id in journal = (id != nil); navigation.panel = id.map { .edit($0) } }
        .sheet(item: $navigation.panel) { item in
            switch item {
            case .sync: SyncSettings(address: studio.data.endpoint)
            case .settings(let p): ProjectSettings(project: p)
            case .newProject: FormPanel(title: "新建项目") { ProjectForm(coat: $coat) { navigation.panel = nil } }
            case .album(let id): AlbumView(projectID: id)
            case .task(let session): PhoneTaskEditor(session: session)
            case .photo(let session):
                if let hash = session.scenePhoto {
                    RecordPhotoViewer(photo: RecordPhoto(scene: true, hash: hash),
                                      task: session.task, backTitle: "返回专注", session: session) { navigation.panel = nil }
                }
            case .edit(let id): RecordForm(id: id)
            case .finish(let id): RecordForm(id: id, startEditing: true, closeOnSave: true)
            }
        }
        .alert("时景", isPresented: Binding(get: { studio.presentedNotice != nil }, set: { if !$0 { studio.notice = nil } })) {
            Button("知道了") { studio.notice = nil }
        } message: { Text(studio.presentedNotice ?? "") }
    }

    private var completion: FocusSession? {
        guard let id = wrapUpID else { return nil }
        return studio.data.snapshot.sessions.first { $0.id == id && $0.phase == .completed }
    }

    private var header: some View {
        HStack(spacing: GardenSpace.label) {
            Brand().fixedSize()
            Spacer(minLength: 0)
            SaveStatusButton(compact: typeSize.isAccessibilitySize || !studio.projects.isEmpty) {
                navigation.panel = .sync
            }
            if let project = studio.selected, !journal {
                Button { navigation.panel = .settings(project) } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("项目设置")
                .accessibilityIdentifier("phone.settings")
            }
        }.padding(.horizontal, GardenSpace.group).padding(.vertical, GardenSpace.label)
    }

    private var navigationTabs: some View {
        HStack(spacing: GardenSpace.related) {
            ForEach([false, true], id: \.self) { history in
                Button { journal = history } label: {
                    Label(history ? "专注记录" : "专注", systemImage: history ? "book" : "timer")
                        .font(.gardenDetail.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(journal == history ? Color.white : Color.muted)
                        .background(journal == history ? Color.moss : Color.clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(PhoneTabStyle())
                .accessibilityIdentifier(history ? "phone.history" : "phone.focus")
                .accessibilityAddTraits(journal == history ? .isSelected : [])
            }
        }.padding(.horizontal, GardenSurface.phone.pageInset).padding(.vertical, GardenSpace.related)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            Text("先专注一会儿").font(.gardenTitle)
            if !typeSize.isAccessibilitySize { welcomeDetail }
            Button {
                if !studio.quickStart() {
                    studio.notice = studio.storageError == nil ? "暂时无法开始，请稍后再试。" : "未能保存本次专注，请检查存储空间后重试。"
                }
            } label: {
                let title = typeSize.isAccessibilitySize ? "开始 25 分钟" : "直接开始 25 分钟"
                ViewThatFits(in: .horizontal) {
                    Label(title, systemImage: "play.fill").fixedSize()
                    Text(title).fixedSize()
                    VStack(spacing: 2) {
                        Text("开始")
                        Text("25 分钟").lineLimit(1).minimumScaleFactor(0.85)
                    }
                }.accessibilityLabel(title)
            }.buttonStyle(ActionStyle()).accessibilityIdentifier("phone.quickStart")
            Button { navigation.panel = .newProject } label: {
                Label("新建项目", systemImage: "folder.badge.plus")
            }.buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("phone.newProject")
            if typeSize.isAccessibilitySize { welcomeDetail }
        }
    }

    private var welcomeDetail: some View {
        Text("第一场会记在「日常」里，项目名和猫咪都可以稍后再改。")
            .font(.gardenDetail).foregroundStyle(Color.muted)
    }

    private func projectHeading(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.label)) : AnyLayout(HStackLayout(spacing: GardenSpace.related))
            layout {
                Menu {
                    ForEach(studio.projects) { p in
                        Button { studio.select(p.id) } label: {
                            if project.id == p.id { Label(p.name, systemImage: "checkmark") }
                            else { Text(p.name) }
                        }
                    }
                    Divider()
                    Button("新建项目") { navigation.panel = .newProject }
                } label: {
                    HStack {
                        Text(project.name).font(.gardenTitle)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.down").font(.gardenDetail.weight(.semibold)).foregroundStyle(Color.moss)
                    }.frame(minHeight: 44)
                }.accessibilityLabel("切换项目，当前为" + project.name)
                    .accessibilityIdentifier("phone.projectPicker")
                if studio.active == nil && studio.data.snapshot.rewards.contains(where: { $0.projectID == project.id }) {
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Button { navigation.panel = .album(project.id) } label: {
                        Label("项目相册", systemImage: "photo.on.rectangle")
                            .font(.gardenDetail.weight(.medium)).frame(minHeight: 44)
                    }.fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                        .accessibilityIdentifier("phone.projectAlbum")
                }
            }
            if studio.active == nil && !typeSize.isAccessibilitySize { todayProgress }
            if let info = studio.systemEntries.focusStatus(in: studio) {
                Text(info).font(.gardenMeta).foregroundStyle(Color.muted)
            }
        }
    }

    private var todayProgress: some View {
        let date = Date(timeIntervalSince1970: studio.now)
        let midnight = Calendar.current.startOfDay(for: date).timeIntervalSince1970
        let recent = studio.data.snapshot.sessions.filter { ($0.ended ?? 0) > midnight }
        let today = PawBook(recent, at: date).current
        let reward = today.prints > 0 ? today.countText :
            (today.seconds == 0 ? "每 25 分钟一枚爪印" : "距首枚爪印还差 " + uiDuration(today.remaining))
        return Label("今日 " + today.duration + " · " + reward, systemImage: "pawprint.fill")
            .font(.gardenDetail).foregroundStyle(Color.muted)
    }

    private func wrapUp(_ record: FocusSession) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            if typeSize.isAccessibilitySize {
                let duration = uiDuration(record.invested)
                ViewThatFits(in: .horizontal) {
                    Text("已完成 " + duration).fixedSize()
                    Text("已完成\n" + duration).fixedSize(horizontal: false, vertical: true)
                }
                .font(.gardenSection).foregroundStyle(Color.moss)
                .accessibilityIdentifier("phone.completed")
                if let hash = record.scenePhoto {
                    Button { navigation.panel = .photo(record) } label: {
                        HStack(spacing: GardenSpace.group) {
                            PhoneSceneThumbnail(hash: hash).frame(width: 80, height: 50)
                                .clipShape(RoundedRectangle(cornerRadius: GardenRadius.small))
                            Text("已存入\n项目相册").font(.gardenDetail).foregroundStyle(Color.muted)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("查看本次房间相片")
                        .accessibilityValue("已存入项目相册").accessibilityIdentifier("phone.photo")
                } else {
                    Text("本次专注已保存。").font(.gardenDetail).foregroundStyle(Color.muted)
                }
            } else {
                HStack(spacing: GardenSpace.group) {
                    VStack(alignment: .leading, spacing: GardenSpace.label) {
                        Label("已完成 · " + uiDuration(record.invested), systemImage: "checkmark.circle.fill")
                            .font(.gardenSection).foregroundStyle(Color.moss)
                            .accessibilityIdentifier("phone.completed")
                        Text(record.scenePhoto == nil ? "本次专注已保存。" : "房间相片已存入项目相册")
                            .font(.gardenDetail).foregroundStyle(Color.muted)
                    }
                    if let hash = record.scenePhoto {
                        Spacer(minLength: 0)
                        Button { navigation.panel = .photo(record) } label: {
                            PhoneSceneThumbnail(hash: hash).frame(width: 88, height: 54)
                                .clipShape(RoundedRectangle(cornerRadius: GardenRadius.small))
                        }.buttonStyle(.plain).accessibilityLabel("查看本次房间相片")
                            .accessibilityIdentifier("phone.photo")
                    }
                }
            }
            Button {
                wrapUpID = nil
                navigation.panel = .finish(record.id)
            } label: {
                ViewThatFits(in: .horizontal) {
                    Label("写一句进展", systemImage: "pencil").fixedSize()
                    Text("写一句进展")
                }
            }.buttonStyle(ActionStyle()).accessibilityIdentifier("phone.addNote")
            Button { wrapUpID = nil } label: {
                Text("稍后再写")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
    }

    private func latest(_ project: Project) -> some View {
        let last = studio.records.first { $0.projectID == project.id }
        let source = studio.continuation(for: project)
        return VStack(alignment: .leading, spacing: GardenSpace.label) {
            if let last, !last.note.trimmed.isEmpty {
                Button { navigation.panel = .edit(last.id) } label: {
                    Text("上次做到  ").font(.gardenMeta.weight(.semibold)).foregroundStyle(Color.muted) +
                    Text(last.note).font(.gardenDetail)
                }.buttonStyle(.plain).lineLimit(3)
            }
            if let source, let next = source.nextStep, !next.trimmed.isEmpty {
                Button { navigation.panel = .edit(source.id) } label: {
                    Text("下一步  ").font(.gardenMeta.weight(.semibold)).foregroundStyle(Color.muted) +
                    Text(next).font(.gardenDetail)
                }.buttonStyle(.plain)
                    .lineLimit(expandedNextID == source.id ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                if (source.nextStep?.count ?? 0) > 64 {
                    Button(expandedNextID == source.id ? "收起完整下一步" : "展开完整下一步") {
                        expandedNextID = expandedNextID == source.id ? nil : source.id
                    }.buttonStyle(.plain).font(.gardenMeta).foregroundStyle(Color.moss)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func compactProject(_ project: Project) -> some View {
        let recent = studio.photos(for: project).first
        return VStack(alignment: .leading, spacing: GardenSpace.section) {
            HStack(spacing: GardenSpace.group) {
                CompanionScene(project: project, closeUp: true)
                    .frame(width: 108).clipShape(RoundedRectangle(cornerRadius: GardenRadius.small))
                Text(project.cat).font(.gardenSection)
                Spacer(minLength: 0)
                Button { roomCollapsed = false } label: {
                    Image(systemName: "chevron.down").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("展开房间").accessibilityIdentifier("room.expand")
            }
            if studio.active == nil && completion == nil { latest(project) }
            Separator()
            Button {
                if let recent, recent.scenePhoto != nil { navigation.panel = .photo(recent) }
                else if let recent { navigation.panel = .edit(recent.id) }
                else { navigation.panel = .album(project.id) }
            } label: {
                HStack(spacing: GardenSpace.group) {
                    if let hash = recent?.scenePhoto {
                        PhoneSceneThumbnail(hash: hash).frame(width: 72, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: GardenRadius.small))
                    } else {
                        Image(systemName: "photo.on.rectangle").foregroundStyle(Color.muted)
                    }
                    VStack(alignment: .leading, spacing: GardenSpace.label) {
                        Text("最近相片").font(.gardenDetail.weight(.semibold))
                        Text(recent.map { $0.task.isEmpty ? "自由专注" : $0.task } ?? "暂无相片，查看相册")
                            .font(.gardenMeta).foregroundStyle(Color.muted).lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(Color.muted)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("最近相片")
        }.padding(GardenSpace.section).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.gardenSoft, in: RoundedRectangle(cornerRadius: GardenRadius.card))
    }

    private var roomCard: some View {
        VStack(spacing: 0) {
            CompanionScene(project: studio.selected, fallbackCoat: coat, closeUp: false, openPhoto: { navigation.panel = .edit($0) })
                .overlay(alignment: .topTrailing) {
                    if studio.selected != nil {
                        Button { roomCollapsed = true } label: {
                            Image(systemName: "chevron.up").font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color.ink).frame(width: 44, height: 44)
                                .background(Color.paper.opacity(0.95), in: Circle())
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("收起房间").accessibilityIdentifier("room.collapse")
                    }
                }
        }.background(Color.gardenSoft).clipShape(RoundedRectangle(cornerRadius: GardenRadius.card))
    }

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            if let project = studio.selected {
                if let session = studio.active {
                    if session.projectID == project.id {
                        LiveControls(session: session, editTask: { navigation.panel = .task(session) }) { id in
                            if studio.records.first(where: { $0.id == id })?.phase == .early {
                                navigation.panel = .finish(id)
                            }
                        }.id(session.id)
                    } else {
                        Heading(title: "另一项目正在专注")
                        Button("回到进行中的专注") { studio.select(session.projectID) }.buttonStyle(ActionStyle())
                    }
                } else if let record = completion, record.projectID == project.id {
                    wrapUp(record)
                } else {
                    StartCard(project: project)
                        .id(studio.systemLibraryID + "/" + project.id)
                }
            }
        }.padding(.horizontal, GardenSurface.phone.pageInset)
            .padding(.vertical, studio.active != nil ? 10 : completion?.projectID == studio.selected?.id ? 12 : 16)
            .background(Color.gardenCard, in: RoundedRectangle(cornerRadius: GardenRadius.card))
            .overlay(RoundedRectangle(cornerRadius: GardenRadius.card).stroke(Color.rule))
    }

    private func photoShelf(_ project: Project) -> some View {
        let photos = studio.photos(for: project)
        let pinned = photos.first { $0.id == project.pinnedSessionID }
        let shelf = Array(([pinned].compactMap { $0 } + photos.filter { $0.id != pinned?.id }).prefix(3))
        return VStack(alignment: .leading, spacing: GardenSpace.related) {
            let header = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            header {
                Heading(title: "房间相片")
                if !typeSize.isAccessibilitySize { Spacer() }
                Button { navigation.panel = .album(project.id) } label: {
                    Label("项目相册（\(photos.count)）", systemImage: "photo.on.rectangle.angled")
                        .font(.gardenDetail.weight(.medium)).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("phone.album")
            }
            if shelf.isEmpty {
                Text("完成一场达到目标时长的专注，留住开工时的场景。").font(.gardenDetail).foregroundStyle(Color.muted)
            } else {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.group)) : AnyLayout(HStackLayout(alignment: .top, spacing: GardenSpace.group))
                layout {
                    ForEach(shelf) { item in
                        VStack(alignment: .leading, spacing: GardenSpace.label) {
                            if let hash = item.scenePhoto {
                                Button { navigation.panel = .photo(item) } label: {
                                    PhoneSceneThumbnail(hash: hash).frame(minHeight: 44, maxHeight: 84)
                                }.buttonStyle(.plain).accessibilityLabel("打开房间相片")
                            } else {
                                Image(systemName: "book.closed").frame(height: 50).accessibilityLabel("旧版记录")
                            }
                            Button { navigation.panel = .edit(item.id) } label: {
                                Text(item.note.isEmpty ? (item.task.isEmpty ? "自由专注" : item.task) : item.note)
                                    .font(.gardenMeta).lineLimit(2)
                            }.buttonStyle(.plain).accessibilityLabel("打开记录，" + (item.task.isEmpty ? "自由专注" : item.task))
                            Text(Date(timeIntervalSince1970: item.ended ?? item.started), format: .dateTime.month().day())
                                .font(.gardenMeta).foregroundStyle(Color.muted)
                        }.padding(GardenSpace.related).frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 175, alignment: .leading).background(Color.white, in: RoundedRectangle(cornerRadius: GardenRadius.small))
                    }
                }
            }
        }.padding(.top, GardenSpace.label)
    }
}

private struct PhoneTabStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.76 : 1)
    }
}

private struct PhoneTaskEditor: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    let session: FocusSession
    @State private var text: String
    @State private var message = ""

    init(session: FocusSession) {
        self.session = session
        _text = State(initialValue: session.task)
    }

    var body: some View {
        FormPanel(title: session.task.isEmpty ? "添加任务" : "编辑任务") {
            StudioField(label: "本次任务", prompt: "这次想推进什么？", value: $text, axis: .vertical)
                .focused($focused)
            if !message.isEmpty { Text(message).font(.gardenDetail).foregroundStyle(Color.terra) }
            Button("保存任务") {
                if text.trimmed == session.task { dismiss(); return }
                guard studio.data.snapshot.sessions.first(where: { $0.id == session.id })?.task == session.task else {
                    message = "任务已在另一端更新，请复制输入后重新打开。"
                    return
                }
                if studio.changeSession(session.id, { item in
                    guard item.task == session.task else { return false }
                    item.task = text.trimmed
                    return true
                }) { dismiss() }
                else { message = "未能保存，输入仍在这里，请重试。" }
            }.buttonStyle(ActionStyle()).accessibilityIdentifier("phone.saveTask")
        }
        .onAppear { focused = true }
    }
}

private struct StartCard: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dynamicTypeSize) private var typeSize
    let project: Project
    @State private var draft = StartDraft()
    @State private var loaded = false
    @State private var showDuration = false
    @State private var showTags = false
    @State private var showFullTask = false
    private var key: String { "studio.draft.start.\(studio.data.spaceID ?? studio.systemLibraryID).\(project.id)" }
    private var source: FocusSession? { studio.continuation(for: project) }
    private var suggested: String {
        if let next = source?.nextStep, !next.trimmed.isEmpty { return next }
        return source?.task ?? ""
    }
    private var seconds: Int { draft.seconds ?? studio.effectivePreset(for: project).seconds ?? 1500 }
    private func start(countUp: Bool) {
        if studio.start(projectID: project.id, task: draft.task ?? suggested, tags: tagList(draft.tags ?? ""), duration: seconds, countUp: countUp) {
            DraftStorage.remove(key)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            let stacked = typeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.related)) : AnyLayout(HStackLayout())
            layout {
                Heading(title: "本次专注")
                if !stacked { Spacer() }
                Button { showDuration = true } label: {
                    Label {
                        Text(verbatim: clockText(seconds)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                    } icon: {
                        Image(systemName: "timer")
                    }
                }
                .buttonStyle(ActionStyle(secondary: true, compact: true))
                .accessibilityIdentifier("phone.duration")
                .accessibilityLabel("调整本次时长")
                .accessibilityValue(Text(verbatim: clockText(seconds)))
            }
            HStack(alignment: .bottom, spacing: GardenSpace.label) {
                StudioField(label: "任务（选填）", prompt: "这次想推进什么？",
                            value: Binding(get: { draft.task ?? suggested }, set: { draft.task = $0 }), axis: .vertical)
                if !(draft.task ?? suggested).isEmpty {
                    Button { draft.task = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("清空任务")
                }
            }
            if (draft.task ?? suggested).count > 64 {
                DisclosureGroup("完整任务", isExpanded: $showFullTask) {
                    Text(draft.task ?? suggested).frame(maxWidth: .infinity, alignment: .leading)
                }.font(.gardenDetail)
            }
            if showTags || !(draft.tags ?? "").isEmpty {
                StudioField(label: "标签", prompt: "选填，多个用逗号分开",
                            value: Binding(get: { draft.tags ?? "" }, set: { draft.tags = $0 }))
            }
            Button {
                start(countUp: false)
            } label: { Label(source == nil ? "开始专注" : "接着专注", systemImage: "play.fill") }.buttonStyle(ActionStyle()).accessibilityIdentifier("phone.start")
            let options = stacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            options {
                if !showTags && (draft.tags ?? "").isEmpty {
                    Button { showTags = true } label: {
                        Label("添加标签", systemImage: "tag").frame(minHeight: 44)
                    }
                    if !stacked { Spacer() }
                }
                Button { start(countUp: true) } label: {
                    Label("正计时", systemImage: "stopwatch").frame(minHeight: 44)
                }.accessibilityHint("从零开始，最长 24 小时").accessibilityIdentifier("phone.countUp")
            }.font(.gardenDetail)
        }
        .onAppear { draft = DraftStorage.read(StartDraft.self, key: key) ?? StartDraft(); loaded = true }
        .onChange(of: draft) { _, next in if loaded { DraftStorage.write(next, key: key) } }
        .sheet(isPresented: $showDuration) {
            DurationForm(seconds: Binding(get: { seconds }, set: { draft.seconds = $0 }),
                         saveDefault: { n in
                             studio.updateProject(project.id) {
                                 var preset = $0.preset ?? StudioPreset()
                                 preset.seconds = n
                                 $0.preset = preset
                             }
                         })
        }
    }
}

struct LiveControls: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var digitSize = 50
    let session: FocusSession
    var editTask: () -> Void
    var finish: (String) -> Void
    @State private var showFullTask = false
    @State private var confirming = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = studio.now
            let remaining = session.remaining(at: now)
            let shown = session.displaySeconds(at: now)
            let mode = session.stopwatch ? "正计时" : "倒计时"
            let state = session.phase == .paused ? "已暂停" : "专注中"
            VStack(alignment: .leading, spacing: GardenSpace.related) {
                let status = remaining == 0 ? "已到时，等待保存" : mode + " · " + state
                ViewThatFits(in: .horizontal) {
                    Text(status).fixedSize()
                    Text(remaining == 0 ? status : mode + "\n" + state)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.gardenDetail.weight(.semibold)).foregroundStyle(Color.moss)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(status)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("phone.mode")
                Text(verbatim: clockText(shown))
                    .font(.system(size: digitSize, weight: .medium, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.35)
                    .accessibilityLabel((session.stopwatch ? "已专注 " : "剩余 ") + uiDuration(shown))
                    .accessibilityIdentifier("phone.clock")
                    .id("phone.clock.top")
                // Keep the numerical clock. Reclaim the progress row during large-text
                // confirmation so the destructive choice clears the original tap target.
                if !session.stopwatch && !(confirming && typeSize.isAccessibilitySize) {
                    ProgressView(value: Double(session.duration - remaining), total: Double(max(1, session.duration)))
                        .tint(Color.moss).accessibilityLabel("本次专注进度")
                }
                FocusActions(session: session, scope: "phone", confirming: $confirming, didFinish: finish)
                if !confirming {
                    Button(action: editTask) {
                        Label(session.task.isEmpty ? "添加任务" : session.task, systemImage: "pencil")
                            .font(.gardenDetail.weight(.medium)).multilineTextAlignment(.leading)
                            .lineLimit(showFullTask ? nil : 3).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.accessibilityIdentifier("phone.editTask")
                        .accessibilityHint("修改本次任务，计时状态保持不变")
                        .padding(.top, typeSize.isAccessibilitySize ? 10 : 0)
                    if session.task.count > 40 {
                        Button(showFullTask ? "收起完整任务" : "展开完整任务") { showFullTask.toggle() }
                            .font(.gardenDetail).frame(minHeight: 44)
                    }
                    if !session.tags.isEmpty {
                        Text(session.tags.map { "#" + $0 }.joined(separator: "  ")).font(.gardenMeta).foregroundStyle(Color.muted)
                    }
                }
            }
        }
    }
}
#endif
