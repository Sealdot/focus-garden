import SwiftUI

struct DurationForm: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var language = AppLanguage.shared
    @Binding var seconds: Int
    var saveDefault: ((Int) -> Bool)? = nil
    @State private var value = ""
    @FocusState private var editing: Bool

    #if os(iOS)
    @State private var makeDefault = false
    @State private var failed = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private func durationLabel(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) 秒" }
        return "\(seconds / 60) 分钟" + (seconds % 60 == 0 ? "" : " \(seconds % 60) 秒")
    }

    private var phonePicker: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            let columns = typeSize.isAccessibilitySize ? [GridItem(.adaptive(minimum: 125))] :
                Array(repeating: GridItem(.flexible()), count: 3)
            LazyVGrid(columns: columns, spacing: GardenSpace.related) {
                ForEach([5, 10, 15, 20, 25, 30, 45, 50, 60], id: \.self) { minutes in
                    let chosen = parsed == minutes * 60
                    Button {
                        value = String(minutes)
                        editing = false
                    } label: {
                        HStack(spacing: GardenSpace.label) {
                            if chosen { Image(systemName: "checkmark").font(.gardenMeta.weight(.semibold)) }
                            Text("\(minutes) 分").font(.gardenBody.weight(.medium))
                        }
                        .foregroundStyle(chosen ? Color.white : Color.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(chosen ? Color.moss : Color.gardenSoft, in: Capsule())
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("\(minutes) 分钟")
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                        .accessibilityIdentifier("duration.preset.\(minutes)")
                }
            }
            StudioField(label: "自定义时长", prompt: "分钟或分:秒", value: $value)
                .focused($editing).keyboardType(.numbersAndPunctuation)
                .submitLabel(.done).onSubmit { editing = false }
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                Text(parsed.map { "本次 " + durationLabel($0) } ?? "请输入 1 秒至 1440 分钟的时长")
                    .font(.gardenDetail.weight(.semibold)).foregroundStyle(parsed == nil ? Color.terra : Color.moss)
                    .accessibilityIdentifier("duration.preview")
                Text("数字按分钟计算，例如 3 是 3 分钟，0:03 是 3 秒。")
                    .font(.gardenDetail).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            if saveDefault != nil {
                Toggle("同时设为项目默认时长", isOn: $makeDefault)
                    .font(.gardenDetail).tint(Color.moss).frame(minHeight: 44)
                    .accessibilityIdentifier("duration.default")
            }
            if failed { Text("未能更改项目默认时长，请重试。").foregroundStyle(Color.terra) }
            Button(parsed.map { "使用 " + durationLabel($0) } ?? "使用这个时长") {
                guard let n = parsed else { return }
                if makeDefault && saveDefault?(n) != true { failed = true; return }
                seconds = n
                dismiss()
            }.buttonStyle(ActionStyle()).disabled(parsed == nil)
                .accessibilityIdentifier("duration.apply")
        }.onChange(of: value) { _, _ in failed = false }
    }
    #endif

    private var parsed: Int? { PreferenceDraft.durationSeconds(value).flatMap(Int.init) }

    var body: some View {
        FormPanel(title: tr("专注时长", "Focus duration")) {
            #if os(iOS)
            phonePicker
            #else
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: GardenSpace.related) {
                ForEach(FocusSession.presets, id: \.self) { n in
                    Button { value = String(n / 60); editing = false } label: {
                        Text(uiDuration(n)).frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(ActionStyle(secondary: parsed != n, compact: true))
                    .accessibilityAddTraits(parsed == n ? .isSelected : [])
                }
            }
            StudioField(label: tr("自定义时长（分钟）", "Duration (minutes)"),
                        prompt: tr("例如 40 或 1:30", "40 or 1:30"), value: $value)
                .focused($editing)
            Text(parsed == nil
                 ? tr("请输入 1 秒至 1440 分钟，可填 17 或 1:30。", "Enter 1 second to 1,440 minutes, such as 17 or 1:30.")
                 : tr("输入 40 表示 40 分钟，1:30 表示 1 分 30 秒。", "40 means 40 minutes. 1:30 means 1 minute 30 seconds."))
                .font(.gardenMeta).foregroundStyle(parsed == nil ? Color.terra : Color.muted)
            Button(tr("使用这个时长", "Use this duration")) {
                if let n = parsed { seconds = n; dismiss() }
            }.buttonStyle(ActionStyle()).disabled(parsed == nil).accessibilityIdentifier("duration.apply")
            if let saveDefault {
                Button(tr("设为项目默认并用于本次", "Use and set as project default")) {
                    if let n = parsed, saveDefault(n) { seconds = n; dismiss() }
                }.buttonStyle(ActionStyle(secondary: true, compact: true)).disabled(parsed == nil)
            }
            #endif
        }.onAppear { value = PreferenceDraft.durationText(for: seconds) }
    }
}

struct RecordRow: View {
    #if os(macOS)
    @EnvironmentObject private var studio: Studio
    #endif
    @ObservedObject private var language = AppLanguage.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    let record: FocusSession
    let project: String?
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.related)) : AnyLayout(HStackLayout(alignment: .top, spacing: GardenSpace.group))
        layout {
            #if os(macOS)
            Image(systemName: record.stopwatch ? "stopwatch" : record.phase == .completed ? "checkmark" : "stop.fill")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .foregroundStyle(record.stopwatch || record.phase == .completed ? Color.moss : Color.terra)
                .background(record.stopwatch || record.phase == .completed ? Color.gardenDone : Color.gardenEarly, in: Circle())
            #else
            if record.scenePhoto == nil {
                Image(systemName: record.stopwatch ? "stopwatch" : record.phase == .completed ? "checkmark" : "bookmark")
                    .frame(width: 64, height: 39)
                    .foregroundStyle(record.stopwatch || record.phase == .completed ? Color.moss : Color.terra)
                    .background(Color.gardenSoft, in: RoundedRectangle(cornerRadius: GardenRadius.small))
            }
            #endif
            VStack(alignment: .leading, spacing: GardenSpace.related) {
                #if os(macOS)
                Text(studio.recordLabel(record)).font(.gardenSection).lineLimit(2)
                #else
                Text(record.task.isEmpty ? tr("自由专注", "Free focus") : record.task).font(.gardenSection).lineLimit(2)
                #endif
                if !record.note.isEmpty {
                    Text(record.note).font(.gardenBody)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let next = record.nextStep, !next.trimmed.isEmpty {
                    Text(tr("下一步  ", "Next  ") + next).font(.gardenDetail).foregroundStyle(Color.muted).lineLimit(2)
                }
                HStack {
                    Text(Date(timeIntervalSince1970: record.ended ?? record.started), format: .dateTime.month().day().hour().minute())
                        .fixedSize()
                    if let project { Text(project).lineLimit(1) }
                }.font(.gardenMeta).foregroundStyle(Color.muted)
                if !record.tags.isEmpty {
                    Text(record.tags.map { "#" + $0 }.joined(separator: "  ")).font(.gardenMeta).foregroundStyle(Color.moss)
                        #if os(macOS)
                        .lineLimit(1)
                        #endif
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: GardenSpace.label) {
                Text(uiDuration(record.invested)).font(.gardenDetail.monospacedDigit())
                Text(record.stopwatch ? tr("正计时", "Count up") : record.phase == .completed ? tr("已完成", "Completed") : tr("提前结束", "Ended early"))
                    .font(.gardenMeta).foregroundStyle(Color.muted)
            }.fixedSize()
            #if os(macOS)
            Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(Color.muted).padding(.top, GardenSpace.group)
            #endif
        }.padding(.vertical, GardenSpace.label).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

struct JournalFilter: Equatable {
    var projectID = ""
    var task = ""
    var tag = ""
    var query = ""
}

struct Journal: View {
    @EnvironmentObject var studio: Studio
    @ObservedObject private var language = AppLanguage.shared
    @Binding var filter: JournalFilter
    var edit: (String) -> Void
    var focus: () -> Void
    #if os(macOS)
    @State private var filtering = false
    #else
    @Environment(\.dynamicTypeSize) private var typeSize
    var completedID: String?
    var openPhoto: (FocusSession) -> Void
    var addNote: (String) -> Void
    #endif

    private var projectRecords: [FocusSession] { studio.records.filter { filter.projectID.isEmpty || $0.projectID == filter.projectID } }
    private func taskName(_ record: FocusSession) -> String {
        #if os(macOS)
        studio.displayTitle(for: record)
        #else
        record.task
        #endif
    }

    private var filtered: [FocusSession] {
        let query = filter.query.trimmed
        return projectRecords.filter { record in
            let matches = query.isEmpty || [taskName(record), record.note, record.nextStep ?? "", record.tags.joined(separator: " ")]
                .contains { $0.localizedCaseInsensitiveContains(query) }
            return matches && (filter.task.isEmpty || taskName(record) == filter.task) &&
                (filter.tag.isEmpty || record.tags.contains(filter.tag))
        }
    }
    var body: some View {
        let results = filtered
        let total = uiDuration(results.reduce(0) { $0 + $1.invested })
        VStack(alignment: .leading, spacing: GardenSpace.section) {
            #if os(macOS)
            if studio.records.isEmpty {
                VStack(spacing: GardenSpace.group) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 32))
                        .foregroundStyle(Color.moss)
                    Text(tr("还没有专注记录", "No sessions yet")).font(.gardenTitle)
                    explanation
                    Button(tr("去专注", "Go to Focus"), action: focus)
                        .buttonStyle(ActionStyle()).frame(width: 180).padding(.top, GardenSpace.related)
                        .accessibilityIdentifier("history.focus")
                }
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .padding(.horizontal, 40).padding(.top, 72)
            } else {
                HStack {
                    let count = results.count
                    let description = count == 1 ? "1 session" : "\(count) sessions"
                    Text(tr("\(count) 场专注 · \(total)", "\(description) · \(total)"))
                        .font(.gardenTitle)
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Spacer()
                    if filter != JournalFilter() {
                        Button(tr("清除", "Clear")) { filter = JournalFilter() }
                            .buttonStyle(.plain).foregroundStyle(Color.moss)
                    }
                    Button { filtering.toggle() } label: {
                        Label(filtering ? tr("收起", "Hide filters") : tr("筛选", "Filter"),
                              systemImage: filter == JournalFilter() ? "line.3.horizontal.decrease.circle" :
                                "line.3.horizontal.decrease.circle.fill")
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.moss)
                    .accessibilityIdentifier("history.filter")
                }
                if filtering { filterControls }
                Separator()
                if results.isEmpty {
                    Text(tr("没有匹配的记录。请调整或清除筛选。", "No matches. Change or clear the filters."))
                        .foregroundStyle(Color.muted)
                }
            }
            #else
            Heading(title: "专注记录")
            if studio.records.isEmpty {
                Text("每次结束都会自动保存实际用时，之后还可以补写进展。").foregroundStyle(Color.muted)
                Button(studio.active == nil ? "去专注" : "回到本次专注", action: focus)
                    .buttonStyle(ActionStyle()).accessibilityIdentifier("history.focus")
            } else {
                filterControls
                Separator()
                Text("\(results.count) 场专注  ·  共 \(total)")
                    .font(.gardenMeta).foregroundStyle(Color.muted)
            }
            #endif
            LazyVStack(alignment: .leading, spacing: GardenSpace.group) {
                ForEach(results) { record in
                    VStack(alignment: .leading, spacing: GardenSpace.related) {
                        #if os(iOS)
                        if let hash = record.scenePhoto {
                            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.related)) : AnyLayout(HStackLayout(alignment: .top, spacing: GardenSpace.group))
                            layout {
                                Button { openPhoto(record) } label: {
                                    PhoneSceneThumbnail(hash: hash).frame(width: 64, height: 39)
                                        .clipShape(RoundedRectangle(cornerRadius: GardenRadius.small))
                                        .frame(minHeight: 44).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .accessibilityLabel("查看房间相片，" + (record.task.isEmpty ? "自由专注" : record.task) + "，" + uiDuration(record.invested))
                                    .accessibilityIdentifier("history.photo." + record.id)
                                recordLink(record)
                            }
                        } else {
                            recordLink(record)
                        }
                        #else
                        recordLink(record)
                        #endif
                        #if os(iOS)
                        if record.id == completedID || (record.id == studio.records.first?.id && record.note.trimmed.isEmpty) {
                            let fresh = record.id == completedID
                            Button { addNote(record.id) } label: {
                                Label(fresh ? "写一句进展" : "补写进展", systemImage: "pencil")
                                    .font(.gardenDetail.weight(.medium)).foregroundStyle(Color.moss)
                                    .frame(minHeight: 44).padding(.horizontal, GardenSpace.group)
                                    .background(Color.gardenSoft, in: RoundedRectangle(cornerRadius: GardenRadius.control))
                            }.buttonStyle(.plain)
                                .accessibilityIdentifier(fresh ? "history.addNote" : "history.editNote")
                                .background {
                                    if fresh {
                                        GeometryReader { geo in
                                            Color.clear.preference(key: CompletionRowBounds.self,
                                                value: geo.frame(in: .named("journal.viewport")))
                                        }
                                    }
                                }
                        }
                        #endif
                        Separator()
                    }.id(record.id)
                }
            }.scrollTargetLayout()
            #if os(iOS)
            if !studio.records.isEmpty && results.isEmpty { Text("当前筛选下还没有记录。").foregroundStyle(Color.muted) }
            if results.isEmpty && filter != JournalFilter() { Button("清除筛选") { filter = JournalFilter() } }
            #endif
        }
    }

    private func recordLink(_ record: FocusSession) -> some View {
        Button { edit(record.id) } label: {
            RecordRow(record: record, project: studio.projects.first { $0.id == record.projectID }?.name)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("history.row." + record.id)
    }

    #if os(macOS)
    private var explanation: some View {
        Text(tr("结束专注后，实际用时会自动保存在这里。",
                "Your focus time is saved here after each session."))
            .foregroundStyle(Color.muted).font(.gardenDetail).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
    #endif

    @ViewBuilder private var filterControls: some View {
        GardenTextField(tr("搜索任务、标签或进展", "Search tasks, tags or notes"), text: $filter.query)
            .gardenField()
            .accessibilityLabel(tr("搜索记录", "Search history"))
        ViewThatFits(in: .horizontal) {
            HStack { filters }
            VStack(alignment: .leading) { filters }
        }
    }

    @ViewBuilder private var filters: some View {
        Menu {
            Button(tr("全部项目", "All projects")) { filter = JournalFilter(query: filter.query) }
            ForEach(studio.projects) { p in Button(p.name) { filter = JournalFilter(projectID: p.id, query: filter.query) } }
        } label: { Label(studio.projects.first { $0.id == filter.projectID }?.name ?? tr("全部项目", "All projects"), systemImage: "folder") }
        Menu {
            Button(tr("全部任务", "All tasks")) { filter.task = "" }
            ForEach(Set(projectRecords.map { taskName($0) }.filter { !$0.isEmpty }).sorted(), id: \.self) { t in Button(t) { filter.task = t } }
        } label: { Label(filter.task.isEmpty ? tr("全部任务", "All tasks") : filter.task, systemImage: "list.bullet") }
        Menu {
            Button(tr("全部标签", "All tags")) { filter.tag = "" }
            ForEach(Set(projectRecords.flatMap(\.tags)).sorted(), id: \.self) { t in Button(t) { filter.tag = t } }
        } label: { Label(filter.tag.isEmpty ? tr("全部标签", "All tags") : filter.tag, systemImage: "tag") }
    }
}
