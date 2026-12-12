import SwiftUI

struct DurationForm: View {
    @Environment(\.dismiss) var dismiss
    @Binding var seconds: Int
    var saveDefault: ((Int) -> Bool)? = nil
    @State private var value = ""
    var body: some View {
        FormPanel(title: "专注时长") {
            HStack {
                ForEach([("30 秒",30),("5 分",300),("25 分",1500),("50 分",3000)], id: \.1) { option in
                    Button(option.0) { value = String(option.1) }.buttonStyle(.bordered)
                }
            }
            StudioField(label: "自定义秒数（1–86400）", prompt: "输入秒数", value: $value)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Button("使用这个时长") {
                if let n = Int(value), (1...86400).contains(n) { seconds = n; dismiss() }
            }.buttonStyle(ActionStyle()).disabled(!(1...86400).contains(Int(value) ?? 0))
            if let saveDefault {
                Button("设为项目默认并用于本次") {
                    if let n = Int(value), (1...86400).contains(n), saveDefault(n) { seconds = n; dismiss() }
                }.buttonStyle(.bordered).disabled(!(1...86400).contains(Int(value) ?? 0))
            }
        }.onAppear { value = String(seconds) }
    }
}
struct RecordRow: View {
    let record: FocusSession
    let project: String?
    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: record.phase == .completed ? "photo" : "bookmark")
                .frame(width: 36,height: 42)
                .foregroundStyle(record.phase == .completed ? Color.moss : Color.terra)
                .background(Color(hex: 0xE8EADD), in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 6) {
                Text(record.task.isEmpty ? "自由专注" : record.task).font(.headline)
                if !record.note.isEmpty { Text(record.note).font(.body).fixedSize(horizontal: false, vertical: true) }
                if let next = record.nextStep, !next.trimmed.isEmpty {
                    Text("下一步  " + next).font(.callout).foregroundStyle(Color.muted).lineLimit(2)
                }
                HStack {
                    Text(Date(timeIntervalSince1970: record.ended ?? record.started), format: .dateTime.month().day().hour().minute())
                    if let project { Text(project) }
                }.font(.caption).foregroundStyle(Color.muted)
                if !record.tags.isEmpty {
                    Text(record.tags.map { "#" + $0 }.joined(separator: "  ")).font(.caption).foregroundStyle(Color.moss)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 5) {
                Text(investedText(record.invested)).font(.callout.monospacedDigit())
                Text(record.phase == .completed ? "已完成" : "提前结束").font(.caption).foregroundStyle(Color.muted)
            }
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
    @Binding var filter: JournalFilter
    var edit: (String) -> Void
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
        VStack(alignment: .leading, spacing: 16) {
            Heading(title: "专注手记")
            TextField("搜索任务、标签或进展", text: $filter.query).textFieldStyle(.roundedBorder)
                .accessibilityLabel("搜索手记")
            ViewThatFits(in: .horizontal) {
                HStack { filters }
                VStack(alignment: .leading) { filters }
            }
            Separator()
            Text("\(filtered.count) 场专注  ·  共 \(investedText(filtered.reduce(0) { $0 + $1.invested }))")
                .font(.caption).foregroundStyle(Color.muted)
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(filtered) { record in
                    VStack(alignment: .leading, spacing: 6) {
                        Button { edit(record.id) } label: {
                            RecordRow(record: record, project: studio.projects.first { $0.id == record.projectID }?.name)
                        }.buttonStyle(.plain)
                        Separator()
                    }.id(record.id)
                }
            }.scrollTargetLayout()
            if filtered.isEmpty { Text(studio.records.isEmpty ? "收工后的每次进展，都会记在这里。" : "当前筛选下还没有手记。").foregroundStyle(Color.muted) }
            if filtered.isEmpty && filter != JournalFilter() { Button("清除筛选") { filter = JournalFilter() } }
        }
    }
    @ViewBuilder private var filters: some View {
        Menu {
            Button("全部项目") { filter = JournalFilter() }
            ForEach(studio.projects) { p in Button(p.name) { filter = JournalFilter(projectID: p.id) } }
        } label: { Label(studio.projects.first { $0.id == filter.projectID }?.name ?? "全部项目", systemImage: "folder") }
        Menu {
            Button("全部任务") { filter.task = "" }
            ForEach(Set(projectRecords.map(\.task).filter { !$0.isEmpty }).sorted(), id: \.self) { t in Button(t) { filter.task = t } }
        } label: { Label(filter.task.isEmpty ? "全部任务" : filter.task, systemImage: "list.bullet") }
        Menu {
            Button("全部标签") { filter.tag = "" }
            ForEach(Set(projectRecords.flatMap(\.tags)).sorted(), id: \.self) { t in Button(t) { filter.tag = t } }
        } label: { Label(filter.tag.isEmpty ? "全部标签" : filter.tag, systemImage: "tag") }
    }
}
