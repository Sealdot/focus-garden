import SwiftUI

enum WorkspacePanel: Identifiable {
    case newProject, sync, settings(Project), album(String), edit(String), finish(String)
    #if os(macOS)
    case room(Project)
    #endif
    var id: String {
        switch self {
        #if os(macOS)
        case .room(let project): return "room-" + project.id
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
    @Published var showingHistory = false
    #if os(macOS)
    @Published var showingPaws = false
    #endif
}

#if os(iOS)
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

    var body: some View {
        GeometryReader { geometry in
            #if os(iOS)
            let stacked = typeSize.isAccessibilitySize
            #else
            let stacked = false
            #endif
            let wide = geometry.size.width >= 720 && !stacked
            VStack(spacing: 0) {
                if !stacked {
                    header(wide: wide)
                    Separator()
                }
                if journal {
                    ScrollView {
                        if stacked { accessibleHeader }
                        Journal(filter: $filter) { navigation.panel = .edit($0) }
                            .padding(wide ? 24 : 16).frame(maxWidth: 1160).frame(maxWidth: .infinity)
                    }.scrollPosition(id: $journalPosition).scrollDismissesKeyboard(.interactively)
                } else {
                    ScrollView {
                        if stacked { accessibleHeader }
                        VStack(alignment: .leading, spacing: wide ? 20 : 14) {
                            projectHeading(stacked: stacked)
                            if roomCollapsed, let project = studio.selected {
                                if wide {
                                    HStack(alignment: .top, spacing: 22) {
                                        compactProject(project).frame(maxWidth: .infinity)
                                        controlCard.frame(width: min(420, geometry.size.width * 0.43))
                                    }
                                } else {
                                    compactProject(project)
                                    controlCard
                                }
                            } else {
                                if let project = studio.selected { latest(project) }
                                if wide {
                                    HStack(alignment: .top, spacing: 22) {
                                        roomCard.frame(maxWidth: .infinity)
                                        controlCard.frame(width: min(330, geometry.size.width * 0.35))
                                    }
                                } else if studio.selected == nil {
                                    roomCard
                                    controlCard
                                } else {
                                    controlCard
                                    roomCard
                                }
                                if let project = studio.selected { photoShelf(project) }
                            }
                        }.padding(wide ? 24 : 16).frame(maxWidth: 1160).frame(maxWidth: .infinity)
                    }.scrollDismissesKeyboard(.interactively)
                }
            }.background(Color.paper)
        }
        .foregroundStyle(Color.ink).preferredColorScheme(.light)
        .onAppear { studio.activate() }
        .onChange(of: scenePhase) { _, phase in studio.setVisible(phase == .active) }
        .onChange(of: studio.systemLibraryID) { _, _ in navigation.panel = nil; filter = JournalFilter(); journal = false }
        .studioSystemRoutes(studio) { id in journal = (id != nil); navigation.panel = id.map { .edit($0) } }
        .sheet(item: $navigation.panel) { item in
            switch item {
            case .sync: SyncSettings(address: studio.data.endpoint)
            case .settings(let p): ProjectSettings(project: p)
            case .newProject: FormPanel(title: "新建项目") { ProjectForm(coat: $coat) { navigation.panel = nil } }
            case .album(let id): AlbumView(projectID: id)
            case .edit(let id): RecordForm(id: id)
            case .finish(let id): RecordForm(id: id, startEditing: true)
            }
        }
        .alert("工作室提醒", isPresented: Binding(get: { studio.presentedNotice != nil }, set: { if !$0 { studio.notice = nil } })) {
            Button("知道了") { studio.notice = nil }
        } message: { Text(studio.presentedNotice ?? "") }
    }

    private func header(wide: Bool) -> some View {
        HStack(spacing: wide ? 20 : 8) {
            Brand()
            Spacer(minLength: 3)
            navigationTabs(wide: wide)
            SaveStatusButton { navigation.panel = .sync }
            settingsButton
        }.padding(.horizontal, wide ? 26 : 12).padding(.vertical, wide ? 7 : 2)
    }

    private var accessibleHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Brand()
                Spacer()
                settingsButton
            }
            navigationTabs(wide: false, scalable: true)
            SaveStatusButton { navigation.panel = .sync }
            Separator()
        }.padding(.horizontal, 16)
    }

    private func navigationTabs(wide: Bool, scalable: Bool = false) -> some View {
        HStack(spacing: 2) {
            ForEach([false,true], id: \.self) { isJournal in
                Button { journal = isJournal } label: {
                    Text(isJournal ? "专注记录" : "工作室")
                        .font(scalable ? .body.weight(.medium) : .system(size: 13, weight: .medium))
                        .padding(.horizontal, wide ? 14 : 8).padding(.vertical, 8)
                        .foregroundStyle(journal == isJournal ? Color.white : Color.muted)
                        .background(journal == isJournal ? Color.moss : Color.clear, in: Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(journal == isJournal ? .isSelected : [])
            }
        }.padding(3).background(Color(hex: 0xE8EBE1), in: Capsule())
    }

    @ViewBuilder private var settingsButton: some View {
        if let project = studio.selected {
            Button { navigation.panel = .settings(project) } label: { Image(systemName: "slider.horizontal.3").frame(minWidth: 26, minHeight: 44) }
                .buttonStyle(.plain).accessibilityLabel("工作室设置")
        }
    }

    private func projectHeading(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(studio.selected == nil ? "初次见面" : "项目工作室").font(.caption.weight(.semibold)).foregroundStyle(Color.muted)
                Text(studio.selected?.name ?? "安顿你的工作室").font(.system(size: 29, weight: .semibold, design: .serif))
                if let info = studio.systemEntries.focusStatus(in: studio) {
                    Text(info).font(.caption).foregroundStyle(Color.muted)
                }
            }
            if !stacked { Spacer() }
            if studio.selected != nil {
                Button {
                    roomCollapsed.toggle()
                } label: {
                    Label(roomCollapsed ? "展开房间" : "收起房间",
                          systemImage: roomCollapsed ? "chevron.down" : "chevron.up")
                }.buttonStyle(.bordered).fixedSize(horizontal: !stacked, vertical: true)
                Menu {
                    ForEach(studio.projects) { p in Button(p.name) { studio.select(p.id) } }
                    Divider()
                    Button("新建项目") { navigation.panel = .newProject }
                } label: { Label("切换项目", systemImage: "folder") }.fixedSize(horizontal: !stacked, vertical: true)
            }
        }
    }

    private func latest(_ project: Project) -> some View {
        let last = studio.records.first { $0.projectID == project.id }
        let source = studio.continuation(for: project)
        return VStack(alignment: .leading, spacing: 5) {
            if let last {
                Button { navigation.panel = .edit(last.id) } label: {
                    Text("上次做到  ").font(.caption.weight(.semibold)).foregroundStyle(Color.muted) +
                    Text(last.note.isEmpty ? (last.task.isEmpty ? "自由专注" : last.task) : last.note).font(.callout)
                }.buttonStyle(.plain).lineLimit(3)
            } else { Text("收工后，这里会留下本次进展。").font(.caption).foregroundStyle(Color.muted) }
            if let source {
                Button { navigation.panel = .edit(source.id) } label: {
                    Text("下一步  ").font(.caption.weight(.semibold)).foregroundStyle(Color.muted) +
                    Text((source.nextStep?.isEmpty == false ? source.nextStep : nil) ?? "去记录补写").font(.callout)
                }.buttonStyle(.plain)
                    .lineLimit(expandedNextID == source.id ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                if (source.nextStep?.count ?? 0) > 64 {
                    Button(expandedNextID == source.id ? "收起完整下一步" : "展开完整下一步") {
                        expandedNextID = expandedNextID == source.id ? nil : source.id
                    }.buttonStyle(.plain).font(.caption).foregroundStyle(Color.moss)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func compactProject(_ project: Project) -> some View {
        let recent = studio.photos(for: project).first
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                CompanionScene(project: project, closeUp: true)
                    .frame(width: 108).clipShape(RoundedRectangle(cornerRadius: 8))
                Text(project.cat).font(.headline)
            }
            latest(project)
            Separator()
            Button {
                if let recent { navigation.panel = .edit(recent.id) }
                else { navigation.panel = .album(project.id) }
            } label: {
                HStack(spacing: 12) {
                    if let hash = recent?.scenePhoto {
                        MediaPhoto(hash: hash, small: true).frame(width: 72, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    } else {
                        Image(systemName: "photo.on.rectangle").foregroundStyle(Color.muted)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("最近相片").font(.subheadline.weight(.semibold))
                        Text(recent.map { $0.task.isEmpty ? "自由专注" : $0.task } ?? "暂无相片，查看相册")
                            .font(.caption).foregroundStyle(Color.muted).lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.muted)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("最近相片")
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0xECEEE2), in: RoundedRectangle(cornerRadius: 12))
    }

    private var roomCard: some View {
        VStack(spacing: 0) {
            CompanionScene(project: studio.selected, fallbackCoat: coat, closeUp: false, openPhoto: { navigation.panel = .edit($0) })
            if let p = studio.selected {
                HStack {
                    Text(p.cat).font(.headline)
                    Spacer()
                    Button { navigation.panel = .album(p.id) } label: {
                        Label("\(studio.photos(for: p).count) 张相片", systemImage: "photo.on.rectangle.angled")
                    }.font(.caption).buttonStyle(.plain).frame(minHeight: 40)
                }.padding(.horizontal, 14)
            }
        }.background(Color(hex: 0xECEEE2)).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let project = studio.selected {
                if let session = studio.active {
                    if session.projectID == project.id {
                        LiveControls(session: session) {
                            if studio.finish(session.id) { navigation.panel = .finish(session.id) }
                        }
                    } else {
                        Heading(title: "另一项目正在专注")
                        Button("回到进行中的专注") { studio.select(session.projectID) }.buttonStyle(ActionStyle())
                    }
                } else {
                    StartCard(project: project)
                        .id(studio.systemLibraryID + "/" + project.id)
                }
                #if os(macOS)
                Button { DesktopCompanion.shared.revealPet() } label: {
                    Label("显示桌面伙伴", systemImage: "pawprint").font(.callout)
                }.buttonStyle(.plain).foregroundStyle(Color.muted)
                #endif
            } else { Heading(title: "新建项目"); ProjectForm(coat: $coat) {} }
        }.padding(16).background(Color(hex: 0xFDFCF7), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.rule))
    }

    private func photoShelf(_ project: Project) -> some View {
        let photos = studio.photos(for: project)
        let pinned = photos.first { $0.id == project.pinnedSessionID }
        let shelf = Array(([pinned].compactMap { $0 } + photos.filter { $0.id != pinned?.id }).prefix(3))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Heading(title: "相框")
                Spacer()
                Button("查看相册（\(photos.count)）") { navigation.panel = .album(project.id) }.buttonStyle(.plain)
            }
            if shelf.isEmpty {
                Text("完成一场达到目标时长的专注，留住开工时的场景。").font(.callout).foregroundStyle(Color.muted)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(shelf) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            if let hash = item.scenePhoto {
                                MediaPhoto(hash: hash, small: true).frame(maxHeight: 84)
                                    .onTapGesture { navigation.panel = .edit(item.id) }
                            } else {
                                Image(systemName: "book.closed").frame(height: 50).accessibilityLabel("旧版记录")
                            }
                            Button { navigation.panel = .edit(item.id) } label: {
                                Text(item.note.isEmpty ? (item.task.isEmpty ? "自由专注" : item.task) : item.note)
                                    .font(.caption).lineLimit(2)
                            }.buttonStyle(.plain).accessibilityLabel("打开记录，" + item.task)
                            Text(Date(timeIntervalSince1970: item.ended ?? item.started), format: .dateTime.month().day())
                                .font(.caption2).foregroundStyle(Color.muted)
                        }.padding(7).frame(maxWidth: 175, alignment: .leading).background(Color.white, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }.padding(.top, 3)
    }
}

private struct StartCard: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dynamicTypeSize) private var typeSize
    let project: Project
    @State private var draft = StartDraft()
    @State private var loaded = false
    @State private var showDuration = false
    @State private var showFullTask = false
    private var key: String { "studio.draft.start.\(studio.data.spaceID ?? studio.systemLibraryID).\(project.id)" }
    private var source: FocusSession? { studio.continuation(for: project) }
    private var suggested: String {
        if let next = source?.nextStep, !next.trimmed.isEmpty { return next }
        return source?.task ?? ""
    }
    private var seconds: Int { draft.seconds ?? studio.effectivePreset(for: project).seconds ?? 1500 }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if os(iOS)
            let stacked = typeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
            #else
            let layout = HStackLayout()
            #endif
            layout {
                Heading(title: "本次专注")
                #if os(iOS)
                if !stacked { Spacer() }
                #else
                Spacer()
                #endif
                Button { showDuration = true } label: {
                    Label {
                        Text(verbatim: clockText(seconds)).monospacedDigit().fixedSize(horizontal: true, vertical: true)
                    } icon: {
                        Image(systemName: "timer")
                    }
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("调整本次时长")
                .accessibilityValue(Text(verbatim: clockText(seconds)))
            }
            StudioField(label: "任务", prompt: "这次想推进什么？", value: Binding(get: { draft.task ?? suggested }, set: { draft.task = $0 }), axis: .vertical)
            if (draft.task ?? suggested).count > 64 {
                DisclosureGroup("完整任务", isExpanded: $showFullTask) {
                    Text(draft.task ?? suggested).frame(maxWidth: .infinity, alignment: .leading)
                }.font(.callout)
            }
            StudioField(label: "标签", prompt: "选填，多个用逗号分开", value: Binding(get: { draft.tags ?? "" }, set: { draft.tags = $0 }))
            Button {
                if studio.start(projectID: project.id, task: draft.task ?? suggested, tags: tagList(draft.tags ?? ""), duration: seconds) {
                    DraftStorage.remove(key)
                }
            } label: { Label(source == nil ? "开始专注" : "接着专注", systemImage: "play.fill") }.buttonStyle(ActionStyle())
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
    let session: FocusSession
    var finish: () -> Void
    @State private var showFullTask = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let remaining = session.remaining(at: studio.now)
            VStack(alignment: .leading, spacing: 12) {
                Text(remaining == 0 ? "已到时，准备收工" : session.phase == .paused ? "已暂停" : "专注中")
                    .font(.callout.bold()).foregroundStyle(Color.moss)
                Text(verbatim: clockText(remaining))
                    .font(.system(size: 47, weight: .medium, design: .rounded)).monospacedDigit()
                    .fixedSize(horizontal: true, vertical: true)
                ProgressView(value: Double(session.duration - remaining), total: Double(session.duration)).tint(Color.moss)
                Text(session.task.isEmpty ? "自由专注" : session.task).font(.headline)
                    .lineLimit(session.task.count > 64 && !showFullTask ? 3 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                if session.task.count > 64 {
                    Button(showFullTask ? "收起完整任务" : "展开完整任务") { showFullTask.toggle() }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(Color.moss)
                }
                if !session.tags.isEmpty { Text(session.tags.map { "#" + $0 }.joined(separator: "  ")).font(.caption).foregroundStyle(Color.muted) }
                HStack {
                    if remaining > 0 {
                        Button(session.phase == .paused ? "继续" : "暂停") {
                            if session.phase == .paused { studio.resume(session.id) } else { studio.pause(session.id) }
                        }.buttonStyle(ActionStyle())
                    }
                    Button("收工", action: finish).buttonStyle(ActionStyle(secondary: remaining > 0))
                }
            }
        }
    }
}
#endif
