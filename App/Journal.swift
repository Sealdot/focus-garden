import SwiftUI

struct DurationForm: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var language = AppLanguage.shared
    @Binding var seconds: Int
    var saveDefault: ((Int) -> Bool)? = nil
    @State private var value = ""
    private var parsed: Int? {
        guard let n = Int(value.trimmed) else { return nil }
        #if os(macOS)
        return (1...1440).contains(n) ? n * 60 : nil
        #else
        return (1...86400).contains(n) ? n : nil
        #endif
    }
    var body: some View {
        FormPanel(title: tr("专注时长", "Focus duration")) {
            #if os(macOS)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                ForEach(FocusSession.presets, id: \.self) { n in
                    Button(uiDuration(n)) { value = String(n / 60) }.buttonStyle(.bordered)
                }
            }
            StudioField(label: tr("自定义分钟数（1–1440）", "Duration in minutes (1–1,440)"),
                        prompt: tr("输入分钟数", "Enter minutes"), value: $value)
            #else
            HStack {
                ForEach([30, 300, 1500, 3000], id: \.self) { n in
                    Button(uiDuration(n)) { value = String(n) }.buttonStyle(.bordered)
                }
            }
            StudioField(label: tr("自定义秒数（1–86400）", "Duration in seconds (1–86,400)"),
                        prompt: tr("输入秒数", "Enter seconds"), value: $value)
                .keyboardType(.numberPad)
            #endif
            Button(tr("使用这个时长", "Use this duration")) {
                if let n = parsed { seconds = n; dismiss() }
            }.buttonStyle(ActionStyle()).disabled(parsed == nil)
            if let saveDefault {
                Button(tr("设为项目默认并用于本次", "Use and set as project default")) {
                    if let n = parsed, saveDefault(n) { seconds = n; dismiss() }
                }.buttonStyle(.bordered).disabled(parsed == nil)
            }
        }.onAppear {
            #if os(macOS)
            value = seconds.isMultiple(of: 60) ? String(seconds / 60) : ""
            #else
            value = String(seconds)
            #endif
        }
    }
}

struct RecordRow: View {
    @ObservedObject private var language = AppLanguage.shared
    let record: FocusSession
    let project: String?
    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            #if os(macOS)
            Image(systemName: record.stopwatch ? "stopwatch" : record.phase == .completed ? "checkmark" : "stop.fill")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .foregroundStyle(record.stopwatch || record.phase == .completed ? Color.moss : Color.terra)
                .background(record.stopwatch || record.phase == .completed ? Color(hex: 0xE5ECD9) : Color(hex: 0xF4E5D9), in: Circle())
            #else
            Image(systemName: record.stopwatch ? "stopwatch" : record.phase == .completed ? "photo" : "bookmark")
                .frame(width: 36,height: 42)
                .foregroundStyle(record.stopwatch || record.phase == .completed ? Color.moss : Color.terra)
                .background(Color(hex: 0xE8EADD), in: RoundedRectangle(cornerRadius: 5))
            #endif
            VStack(alignment: .leading, spacing: 6) {
                Text(record.task.isEmpty ? tr("自由专注", "Free focus") : record.task).font(.headline)
                    #if os(macOS)
                    .lineLimit(2)
                    #endif
                if !record.note.isEmpty {
                    Text(record.note).font(.body)
                        #if os(macOS)
                        .lineLimit(2)
                        #endif
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let next = record.nextStep, !next.trimmed.isEmpty {
                    Text(tr("下一步  ", "Next  ") + next).font(.callout).foregroundStyle(Color.muted).lineLimit(2)
                }
                HStack {
                    Text(Date(timeIntervalSince1970: record.ended ?? record.started), format: .dateTime.month().day().hour().minute())
                        .fixedSize()
                    if let project { Text(project).lineLimit(1) }
                }.font(.caption).foregroundStyle(Color.muted)
                if !record.tags.isEmpty {
                    Text(record.tags.map { "#" + $0 }.joined(separator: "  ")).font(.caption).foregroundStyle(Color.moss)
                        #if os(macOS)
                        .lineLimit(1)
                        #endif
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 5) {
                Text(uiDuration(record.invested)).font(.callout.monospacedDigit())
                Text(record.stopwatch ? tr("正计时", "Count up") : record.phase == .completed ? tr("已完成", "Completed") : tr("提前结束", "Ended early"))
                    .font(.caption).foregroundStyle(Color.muted)
            }.fixedSize()
            #if os(macOS)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.muted).padding(.top, 10)
            #endif
        }.padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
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
    #if os(macOS)
    var focus: () -> Void
    @State private var filtering = false
    #endif

    private var projectRecords: [FocusSession] { studio.records.filter { filter.projectID.isEmpty || $0.projectID == filter.projectID } }
    private var filtered: [FocusSession] {
        let query = filter.query.trimmed
        return projectRecords.filter { record in
            let matches = query.isEmpty || [record.task, record.note, record.nextStep ?? "", record.tags.joined(separator: " ")]
                .contains { $0.localizedCaseInsensitiveContains(query) }
            return matches && (filter.task.isEmpty || record.task == filter.task) &&
                (filter.tag.isEmpty || record.tags.contains(filter.tag))
        }
    }
    var body: some View {
        let results = filtered
        let total = uiDuration(results.reduce(0) { $0 + $1.invested })
        VStack(alignment: .leading, spacing: 16) {
            #if os(macOS)
            if studio.records.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 32))
                        .foregroundStyle(Color.moss)
                    Text(tr("还没有专注记录", "No sessions yet")).font(.title2.weight(.medium))
                    explanation
                    Button(tr("去专注", "Go to Focus"), action: focus)
                        .buttonStyle(ActionStyle()).frame(width: 180).padding(.top, 6)
                        .accessibilityIdentifier("history.focus")
                }
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .padding(.horizontal, 40).padding(.top, 72)
            } else {
                HStack {
                    let count = results.count
                    let description = count == 1 ? "1 session" : "\(count) sessions"
                    Text(tr("\(count) 场专注 · \(total)", "\(description) · \(total)"))
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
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
                explanation
                if filtering { filterControls }
                Separator()
                if results.isEmpty {
                    Text(tr("没有匹配的记录。请调整或清除筛选。", "No matches. Change or clear the filters."))
                        .foregroundStyle(Color.muted)
                }
            }
            #else
            Heading(title: "专注记录")
            filterControls
            Separator()
            Text("\(results.count) 场专注  ·  共 \(total)")
                .font(.caption).foregroundStyle(Color.muted)
            #endif
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(results) { record in
                    VStack(alignment: .leading, spacing: 6) {
                        Button { edit(record.id) } label: {
                            RecordRow(record: record, project: studio.projects.first { $0.id == record.projectID }?.name)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("history.row." + record.id)
                        Separator()
                    }.id(record.id)
                }
            }.scrollTargetLayout()
            #if os(iOS)
            if results.isEmpty { Text(studio.records.isEmpty ? "收工后的每次进展，都会记在这里。" : "当前筛选下还没有记录。").foregroundStyle(Color.muted) }
            if results.isEmpty && filter != JournalFilter() { Button("清除筛选") { filter = JournalFilter() } }
            #endif
        }
    }

    #if os(macOS)
    private var explanation: some View {
        Text(tr("每次结束后会自动保存实际用时。点开记录，可以补写做了什么和下一步。",
                "Focus time is saved automatically. Open a session to add what you did and what comes next."))
            .foregroundStyle(Color.muted).font(.callout).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
    #endif

    @ViewBuilder private var filterControls: some View {
        TextField(tr("搜索任务、标签或进展", "Search tasks, tags or notes"), text: $filter.query)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel(tr("搜索记录", "Search history"))
        ViewThatFits(in: .horizontal) {
            HStack { filters }
            VStack(alignment: .leading) { filters }
        }
    }

    @ViewBuilder private var filters: some View {
        Menu {
            Button(tr("全部项目", "All projects")) { filter = JournalFilter() }
            ForEach(studio.projects) { p in Button(p.name) { filter = JournalFilter(projectID: p.id) } }
        } label: { Label(studio.projects.first { $0.id == filter.projectID }?.name ?? tr("全部项目", "All projects"), systemImage: "folder") }
        Menu {
            Button(tr("全部任务", "All tasks")) { filter.task = "" }
            ForEach(Set(projectRecords.map(\.task).filter { !$0.isEmpty }).sorted(), id: \.self) { t in Button(t) { filter.task = t } }
        } label: { Label(filter.task.isEmpty ? tr("全部任务", "All tasks") : filter.task, systemImage: "list.bullet") }
        Menu {
            Button(tr("全部标签", "All tags")) { filter.tag = "" }
            ForEach(Set(projectRecords.flatMap(\.tags)).sorted(), id: \.self) { t in Button(t) { filter.tag = t } }
        } label: { Label(filter.tag.isEmpty ? tr("全部标签", "All tags") : filter.tag, systemImage: "tag") }
    }
}
