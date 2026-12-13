import SwiftUI
import UniformTypeIdentifiers

struct SaveStatusButton: View {
    @ObservedObject var language = AppLanguage.shared
    @EnvironmentObject private var studio: Studio
    var action: () -> Void

    var body: some View {
        let status = studio.saveStatus
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Label(status.uiTitle, systemImage: status.icon).font(.caption.weight(.medium))
                if !studio.data.pending.isEmpty {
                    Text(uiQueue(studio.data.pending.count)).font(.caption2)
                }
            }.multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 7)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle([SaveStatusKind.writeFailed, .conflict].contains(status.kind) ? Color.terra : Color.moss)
        .accessibilityLabel(status.uiTitle)
        .accessibilityValue(studio.data.pending.isEmpty ? "" : uiQueue(studio.data.pending.count))
        .accessibilityHint(tr("查看保存状态及处理方式", "Check save status and recovery options"))
        .environment(\.locale, language.locale)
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
    @ObservedObject var language = AppLanguage.shared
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
                Button { retryRecord = nil } label: { Label(tr("返回同步与资料库", "Back to sync and library"), systemImage: "chevron.left") }
                    .buttonStyle(.plain).padding(.horizontal, 24).frame(minHeight: 44)
                RecordForm(id: draft.id, startEditing: true)
            }.background(Color.paper)
        } else {
            settings
        }
    }

    private var settings: some View {
        FormPanel(title: tr("同步与资料库", "Sync and library")) {
            let status = studio.saveStatus
            VStack(alignment: .leading, spacing: 6) {
                Label(status.uiTitle, systemImage: status.icon).font(.headline)
                Text(status.uiDetail).font(.callout).foregroundStyle(Color.muted)
            }
            if status.kind == .writeFailed {
                if let error = studio.storageError { Text(uiMessage(error)).font(.caption).textSelection(.enabled) }
                ForEach(studio.retainedProgress) { draft in
                    Text(tr("未保存的进展", "Unsaved update")).font(.caption)
                    Text(draft.text).textSelection(.enabled)
                    if studio.records.contains(where: { $0.id == draft.id }) {
                        Button(tr("打开记录重试", "Reopen record to retry")) { retryRecord = draft }
                    }
                }
                Button(tr("返回原输入", "Return to editor")) { dismiss() }
                if studio.storageError != nil {
                    Button(tr("从已核验的 studio.json 恢复", "Restore verified studio.json")) { restoreFile = true }
                }
            }
            if !studio.openIssues.isEmpty {
                ForEach(studio.openIssues) { issue in
                    Button(tr("处理冲突 · ", "Resolve · ") + (issue.latest?.session?.task ?? issue.latest?.project?.name ?? tr("本机输入", "Local edits"))) {
                        chosen = issue
                    }
                }
            }
            if studio.data.identity != nil {
                Button(tr("立即重试同步", "Retry sync now")) { studio.retry() }.accessibilityIdentifier("sync-retry")
            }
            StudioField(label: tr("服务地址", "Server URL"), prompt: tr("https://… 或本机地址", "HTTPS or local URL"), value: $address)
            SecureField(tr("一次性配对码", "One-time pairing code"), text: $code).textFieldStyle(.roundedBorder)
            Toggle(tr("接入本机资料或已迁移的同一资料库", "Use local data or its migrated library"), isOn: $attachCurrent)
            Text(tr("打开不同资料库时关闭此项。原工作区可随时切回。", "Turn this off to open a different library. You can switch back anytime.")).font(.caption)
            Button(busy ? tr("正在核对资料库…", "Checking library…") : tr("配对并使用此资料库", "Pair and open library")) {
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
            if let warning = studio.clockWarning { Text(uiMessage(warning)).font(.caption) }
            if let date = studio.data.lastSyncedAt { Text(tr("最近确认 ", "Last confirmed ") + Date(timeIntervalSince1970: date).formatted(.dateTime.year().month().day().hour().minute().locale(language.locale))).font(.caption) }
            if !message.isEmpty { Text(uiMessage(message)).font(.callout).textSelection(.enabled) }
            ForEach(studio.archivedStates(), id: \.spaceID) { archived in
                Button(tr("切回 ", "Switch to ") + (archived.identity?.libraryID ?? tr("本机资料", "Local library")) + tr(" · \(archived.snapshot.sessions.count) 场", archived.snapshot.sessions.count == 1 ? " · 1 session" : " · \(archived.snapshot.sessions.count) sessions")) {
                    do { try studio.openArchive(archived); address = studio.data.endpoint }
                    catch { message = error.localizedDescription }
                }
            }
            let issues = (studio.data.issues ?? []).filter { $0.resolved != nil }
            if !issues.isEmpty {
                Toggle(tr("显示已归档的原始输入", "Show archived edits"), isOn: $displayHistory)
                ForEach(displayHistory ? issues : []) { issue in
                    Button { chosen = issue } label: {
                        VStack(alignment: .leading) {
                            Text(issue.latest?.session?.task ?? issue.latest?.project?.name ?? tr("保存的操作", "Saved change"))
                            Text((issue.decision.map(uiDecision) ?? tr("需要处理", "Review needed")) + " · " + uiMessage(issue.reason)).font(.caption)
                        }
                    }
                }
            }
        }.environment(\.locale, language.locale).sheet(item: $chosen) { IssueForm(issue: $0) }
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
    @ObservedObject var language = AppLanguage.shared
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) var dismiss
    let issue: SyncIssue
    @State private var note = ""
    @State private var loaded = false
    var body: some View {
        FormPanel(title: tr("恢复本机输入", "Review local edits")) {
            Text(uiMessage(issue.reason)).font(.caption)
            if let s = issue.remoteSession {
                Text(tr("远端任务 · ", "Remote task · ") + s.task)
                Text(tr("远端进展 · ", "Remote update · ") + s.note).textSelection(.enabled)
            }
            if let remote = issue.remoteProject {
                Text(tr("另一端项目 v\(remote.version) · ", "Remote project v\(remote.version) · ") + remote.name).font(.headline)
                if let local = issue.latest?.project {
                    ForEach(PreferenceField.allCases, id: \.self) { field in
                        if field.value(in: local) != field.value(in: remote) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(field.uiTitle).font(.subheadline.bold())
                                if let original = issue.operations.first?.baseProject {
                                    Text(tr("编辑前 · ", "Original · ") + field.uiDisplay(field.value(in: original)))
                                }
                                Text(tr("本机 · ", "This device · ") + field.uiDisplay(field.value(in: local)))
                                Text(tr("另一端 · ", "Other device · ") + field.uiDisplay(field.value(in: remote)))
                            }.font(.callout).textSelection(.enabled)
                        }
                    }
                }
                if let decision = issue.decision { Text(uiDecision(decision)).font(.callout.weight(.medium)) }
            }
            ForEach(issue.operations, id: \.id) { op in
                DisclosureGroup(tr("本机 v\(op.project?.version ?? op.session?.version ?? 0) · ", "Local v\(op.project?.version ?? op.session?.version ?? 0) · ") + (op.session?.note ?? op.project?.name ?? "")) {
                    if let raw = try? JSONEncoder().encode(op) {
                        Text(String(decoding: raw, as: UTF8.self)).font(.caption).textSelection(.enabled)
                    }
                }
            }
            if issue.resolved == nil {
                if issue.remoteProject != nil || issue.remoteSession != nil {
                    if issue.remoteSession != nil {
                        StudioField(label: tr("准备提交的进展", "Update to submit"), prompt: tr("可合并两端文字", "Combine both versions"), value: $note)
                    }
                    Button(tr("采用本机内容并提交", "Submit local version")) {
                        if studio.resolveIssue(issue.id, keepLocal:true, note:issue.remoteSession == nil ? nil : note) { dismiss() }
                    }.buttonStyle(ActionStyle())
                }
                Button(tr("保留为独立历史，不重复计时", "Archive separately without adding time")) {
                    if studio.resolveIssue(issue.id, keepLocal:false) { dismiss() }
                }
            }
        }.environment(\.locale, language.locale)
        .onAppear {
            guard !loaded else { return }
            note = issue.latest?.session?.note ?? ""
            loaded = true
        }
    }
}
