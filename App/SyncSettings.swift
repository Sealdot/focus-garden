import SwiftUI
import UniformTypeIdentifiers

struct SaveStatusButton: View {
    @EnvironmentObject private var studio: Studio
    var action: () -> Void

    var body: some View {
        let status = studio.saveStatus
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Label(status.title, systemImage: status.icon).font(.caption.weight(.medium))
                if !studio.data.pending.isEmpty {
                    Text("待同步的更改 \(studio.data.pending.count) 项").font(.caption2)
                }
            }.multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 7)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle([SaveStatusKind.writeFailed, .conflict].contains(status.kind) ? Color.terra : Color.moss)
        .accessibilityLabel(status.title)
        .accessibilityValue(studio.data.pending.isEmpty ? "" : "待同步的更改 \(studio.data.pending.count) 项")
        .accessibilityHint("查看保存状态及处理方式")
        .accessibilityIdentifier("save-status")
    }
}

struct SaveStatusControl: View {
    @EnvironmentObject private var studio: Studio
    @State private var details = false

    var body: some View {
        SaveStatusButton { details = true }
            .sheet(isPresented: $details) { SyncSettings(address: studio.data.endpoint) }
    }
}

struct SyncSettings: View {
    @EnvironmentObject var studio: Studio
    @State var address: String
    @State private var code = ""
    @State private var attachCurrent = true
    @State private var busy = false
    @State private var message = ""
    @State private var displayHistory = false
    @State private var chosen: SyncIssue?
    @State private var restoreFile = false
    @State private var retryRecord: UnsavedProgress?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let draft = retryRecord {
            VStack(alignment: .leading, spacing: 0) {
                Button { retryRecord = nil } label: { Label("返回同步与资料库", systemImage: "chevron.left") }
                    .buttonStyle(.plain).padding(.horizontal, 24).frame(minHeight: 44)
                RecordForm(id: draft.id, startEditing: true)
            }.background(Color.paper)
        } else {
            settings
        }
    }

    private var settings: some View {
        FormPanel(title: "同步与资料库") {
            let status = studio.saveStatus
            VStack(alignment: .leading, spacing: 6) {
                Label(status.title, systemImage: status.icon).font(.headline)
                Text(status.detail).font(.callout).foregroundStyle(Color.muted)
            }
            if status.kind == .writeFailed {
                if let error = studio.storageError { Text(error).font(.caption).textSelection(.enabled) }
                ForEach(studio.retainedProgress) { draft in
                    Text("未保存的进展").font(.caption)
                    Text(draft.text).textSelection(.enabled)
                    if studio.records.contains(where: { $0.id == draft.id }) {
                        Button("打开对应手记重试") { retryRecord = draft }
                    }
                }
                Button("返回原输入") { dismiss() }
                if studio.storageError != nil {
                    Button("从已核验的 studio.json 恢复") { restoreFile = true }
                }
            }
            if !studio.openIssues.isEmpty {
                ForEach(studio.openIssues) { issue in
                    Button("处理冲突 · " + (issue.latest?.session?.task ?? issue.latest?.project?.name ?? "本机输入")) {
                        chosen = issue
                    }
                }
            }
            if studio.data.identity != nil {
                Button("立即重试同步") { studio.retry() }.accessibilityIdentifier("sync-retry")
            }
            StudioField(label: "服务地址", prompt: "https://… 或本机地址", value: $address)
            SecureField("一次性配对码", text: $code).textFieldStyle(.roundedBorder)
            Toggle("接入本机资料或已迁移的同一资料库", isOn: $attachCurrent)
            Text("打开不同资料库时关闭此项。原工作区可随时切回。").font(.caption)
            Button(busy ? "正在核对资料库…" : "配对并使用此资料库") {
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        try await studio.pair(address: address, code: code, attachCurrent: attachCurrent)
                        code = ""; message = "已打开配对资料库"
                    } catch { message = error.localizedDescription }
                }
            }.buttonStyle(ActionStyle()).disabled(code.trimmed.isEmpty || busy)
            if let id = studio.data.identity { Text("\(id.environment) · \(id.accountID) · \(id.libraryID)").font(.caption).textSelection(.enabled) }
            if let warning = studio.clockWarning { Text(warning).font(.caption) }
            if let date = studio.data.lastSyncedAt { Text("最近确认 " + Date(timeIntervalSince1970: date).formatted()).font(.caption) }
            if !message.isEmpty { Text(message).font(.callout).textSelection(.enabled) }
            ForEach(studio.archivedStates(), id: \.spaceID) { archived in
                Button("切回 " + (archived.identity?.libraryID ?? "本机资料") + " · \(archived.snapshot.sessions.count) 场") {
                    do { try studio.openArchive(archived); address = studio.data.endpoint }
                    catch { message = error.localizedDescription }
                }
            }
            let issues = (studio.data.issues ?? []).filter { $0.resolved != nil }
            if !issues.isEmpty {
                Toggle("显示已归档的原始输入", isOn: $displayHistory)
                ForEach(displayHistory ? issues : []) { issue in
                    Button { chosen = issue } label: {
                        VStack(alignment: .leading) {
                            Text(issue.latest?.session?.task ?? issue.latest?.project?.name ?? "保存的操作")
                            Text((issue.decision ?? "需要处理") + " · " + issue.reason).font(.caption)
                        }
                    }
                }
            }
        }.sheet(item: $chosen) { IssueForm(issue: $0) }
         .fileImporter(isPresented: $restoreFile, allowedContentTypes: [.json]) { result in
             do {
                 let url = try result.get()
                 let leased = url.startAccessingSecurityScopedResource()
                 defer { if leased { url.stopAccessingSecurityScopedResource() } }
                 try studio.recoverLocalState(from: url)
                 message = "已恢复，原文件已保留。"
             } catch { message = error.localizedDescription }
         }
    }
}

private struct IssueForm: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) var dismiss
    let issue: SyncIssue
    @State private var note = ""
    var body: some View {
        FormPanel(title: "恢复本机输入") {
            Text(issue.reason).font(.caption)
            if let s = issue.remoteSession {
                Text("远端任务 · " + s.task)
                Text("远端进展 · " + s.note).textSelection(.enabled)
            }
            if let remote = issue.remoteProject {
                Text("另一端项目 v\(remote.version) · " + remote.name).font(.headline)
                if let local = issue.latest?.project {
                    ForEach(PreferenceField.allCases, id: \.self) { field in
                        if field.value(in: local) != field.value(in: remote) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(field.title).font(.subheadline.bold())
                                if let original = issue.operations.first?.baseProject {
                                    Text("编辑前 · " + field.display(field.value(in: original)))
                                }
                                Text("本机 · " + field.display(field.value(in: local)))
                                Text("另一端 · " + field.display(field.value(in: remote)))
                            }.font(.callout).textSelection(.enabled)
                        }
                    }
                }
                if let decision = issue.decision { Text(decision).font(.callout.weight(.medium)) }
            }
            ForEach(issue.operations, id: \.id) { op in
                DisclosureGroup("本机 v\(op.project?.version ?? op.session?.version ?? 0) · " + (op.session?.note ?? op.project?.name ?? "")) {
                    if let raw = try? JSONEncoder().encode(op) {
                        Text(String(decoding: raw, as: UTF8.self)).font(.caption).textSelection(.enabled)
                    }
                }
            }
            if issue.resolved == nil {
                if issue.remoteProject != nil || issue.remoteSession != nil {
                    if issue.remoteSession != nil {
                        StudioField(label: "准备提交的进展", prompt: "可合并两端文字", value: $note)
                    }
                    Button("采用本机内容并提交") {
                        if studio.resolveIssue(issue.id, keepLocal:true, note:issue.remoteSession == nil ? nil : note) { dismiss() }
                    }.buttonStyle(ActionStyle())
                }
                Button("保留为独立历史，不重复计时") {
                    if studio.resolveIssue(issue.id, keepLocal:false) { dismiss() }
                }
            }
        }.onAppear { note = issue.latest?.session?.note ?? "" }
    }
}
