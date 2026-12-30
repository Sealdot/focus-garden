import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
/// Keep the visible header, accessibility label and the first line of the sheet in sync.
@MainActor private struct PhoneSavePresentation {
    let status: SaveStatus
    let pairedMac: Bool
    let online: Bool
    let connectedMac: Bool
    let sessionSaved: Bool
    var localSave: String { sessionSaved ? "本次专注已存本机" : status.uiTitle }

    init(_ studio: Studio) {
        #if ACCEPTANCE && targetEnvironment(simulator)
        let sample = AcceptanceBridge.headerPreview
        #else
        let sample: SaveStatus? = nil
        #endif
        // A failed local write must always take precedence over a connection warning.
        let actual = studio.saveStatus
        status = actual.kind == .writeFailed ? actual : sample ?? actual
        pairedMac = studio.data.nearby != nil || sample != nil
        online = sample.map { $0.kind == .synced } ?? (studio.nearbyPhase == .online)
        connectedMac = pairedMac && status.kind == .synced && (sample != nil || studio.confirmedAt != nil)
        sessionSaved = status.kind == .offline && studio.hasSavedLocally && studio.active != nil
    }

    var warning: Bool { [.writeFailed, .conflict, .needsAttention, .offline].contains(status.kind) }
    var header: String {
        switch status.kind {
        case .unpaired: return "连接 Mac"
        case .offline: return pairedMac ? "未连上 Mac" : "未连上服务器"
        case .synced where connectedMac: return "已连接 Mac"
        case .writeFailed: return "未保存"
        case .needsAttention, .conflict: return "需处理"
        default: return status.uiTitle
        }
    }
    var value: String {
        switch status.kind {
        case .unpaired: return "未连接 Mac，" + status.uiTitle
        case .offline: return localSave
        case .synced: return pairedMac ? "" : "已连接"
        default: return status.uiTitle
        }
    }
    var symbol: String {
        if warning { return "exclamationmark.triangle.fill" }
        if connectedMac || status.kind == .unpaired { return "laptopcomputer" }
        return status.kind == .pending ? "arrow.triangle.2.circlepath" : status.icon
    }
}
#endif

struct SaveStatusButton: View {
    @ObservedObject var language = AppLanguage.shared
    @EnvironmentObject private var studio: Studio
    var compact = false
    var action: () -> Void

    var body: some View {
        #if os(iOS)
        let phone = PhoneSavePresentation(studio)
        let status = phone.status
        #else
        let status = studio.saveStatus
        #endif
        let localOnly = status.kind == .unpaired
        let showQueue = !studio.data.pending.isEmpty && (studio.data.identity != nil || (studio.data.nearby != nil && !studio.nearby.host))
        #if os(macOS)
        let label = localOnly ? tr("连接手机", "Connect iPhone") : status.uiTitle
        #else
        let label = phone.header
        let value = [phone.value, showQueue ? uiQueue(studio.data.pending.count) : ""]
            .filter { !$0.isEmpty && $0 != label }.joined(separator: "，")
        #endif
        Button(action: action) {
            #if os(iOS)
            HStack(spacing: GardenSpace.label) {
                Image(systemName: phone.symbol)
                    .font(.system(size: 18, weight: .medium))
                    .overlay(alignment: .topTrailing) {
                        if phone.connectedMac {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.moss)
                                .background(Color.paper, in: Circle())
                                .offset(x: 5, y: -5)
                        }
                    }
                if phone.warning || (!compact && localOnly) {
                    Text(label).font(.gardenMeta.weight(phone.warning ? .bold : .medium))
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
            }
            .lineLimit(1).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            #else
            VStack(alignment: .leading, spacing: 1) {
                Label(label, systemImage: localOnly ? "laptopcomputer" : status.icon).font(.gardenMeta.weight(.medium))
                if localOnly && studio.hasLocalWork {
                    Text(status.uiTitle).font(.gardenMeta)
                } else if showQueue {
                    Text(uiQueue(studio.data.pending.count)).font(.gardenMeta)
                }
            }.multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, GardenSpace.related)
                .frame(minHeight: 44)
            #endif
        }
        .buttonStyle(.plain)
        .foregroundStyle([SaveStatusKind.writeFailed, .conflict, .needsAttention, .offline].contains(status.kind) ? Color.terra : Color.moss)
        .accessibilityLabel(label)
        #if os(iOS)
        .accessibilityValue(value)
        #else
        .accessibilityValue(showQueue ? uiQueue(studio.data.pending.count) : status.uiTitle)
        #endif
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
    @State var showManual = false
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
                    .buttonStyle(.plain).padding(.horizontal, GardenSurface.standard.pageInset).frame(minHeight: 44)
                RecordForm(id: draft.id, startEditing: true)
            }.background(Color.paper)
        } else {
            settings
        }
    }

    private var manualConnection: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            StudioField(label: tr("服务地址", "Server URL"), prompt: tr("https://… 或本机地址", "HTTPS or local URL"), value: $address)
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                let label = tr("一次性配对码", "One-time pairing code")
                Text(label).font(.gardenMeta.weight(.medium)).foregroundStyle(Color.muted).accessibilityHidden(true)
                SecureField(label, text: $code, prompt: Text(tr("输入配对码", "Enter code")).foregroundColor(.muted))
                    .gardenField()
            }
            Toggle(tr("接入本机资料或已迁移的同一资料库", "Use local data or its migrated library"), isOn: $attachCurrent)
            Text(tr("打开不同资料库时关闭此项。原工作区可随时切回。", "Turn this off to open a different library. You can switch back anytime.")).font(.gardenMeta)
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
        }.padding(.top, GardenSpace.group)
    }

    private var settings: some View {
        FormPanel(title: tr("同步与资料库", "Sync and library")) {
            #if os(iOS)
            let phone = PhoneSavePresentation(studio)
            let status = phone.status
            let paired = phone.pairedMac
            let online = phone.online
            #else
            let status = studio.saveStatus
            let paired = studio.data.nearby != nil
            let online = studio.nearbyPhase == .online
            #endif
            VStack(alignment: .leading, spacing: GardenSpace.related) {
                #if os(iOS)
                if status.kind == .offline {
                    Label {
                        ViewThatFits(in: .horizontal) {
                            Text(phone.localSave).fixedSize()
                            Text(phone.sessionSaved ? "本次专注\n已存本机" : phone.localSave)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: "iphone")
                    }.font(.gardenSection).accessibilityLabel(phone.localSave)
                        .accessibilityIdentifier("sync.localSave")
                    Text(phone.header + "，恢复连接后会继续同步。")
                        .font(.gardenDetail).foregroundStyle(Color.muted)
                        .accessibilityIdentifier("sync.offline")
                } else {
                    Label(phone.connectedMac ? phone.header : status.uiTitle, systemImage: status.icon).font(.gardenSection)
                    Text(status.kind == .unpaired ? "连接后可在另一台设备继续。" : status.uiDetail)
                        .font(.gardenDetail).foregroundStyle(Color.muted)
                }
                #else
                Label(status.uiTitle, systemImage: status.icon).font(.gardenSection)
                Text(status.uiDetail).font(.gardenDetail).foregroundStyle(Color.muted)
                #endif
            }
            if status.kind == .writeFailed {
                if let error = studio.storageError { Text(uiMessage(error)).font(.gardenMeta).textSelection(.enabled) }
                ForEach(studio.retainedProgress) { draft in
                    Text(tr("未保存的进展", "Unsaved update")).font(.gardenMeta)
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
            if studio.data.identity == nil && studio.storageReady && studio.storageError == nil {
                NearbyPanel(connected: paired, live: online).disabled(busy)
            }
            if !paired {
                DisclosureGroup(tr("高级设置 · 手动连接服务器", "Advanced · Connect to a server"), isExpanded: $showManual) {
                    manualConnection
                }
            }
            if let id = studio.data.identity { Text("\(id.environment) · \(id.accountID) · \(id.libraryID)").font(.gardenMeta).textSelection(.enabled) }
            if let warning = studio.clockWarning { Text(uiMessage(warning)).font(.gardenMeta) }
            if let date = studio.data.lastSyncedAt { Text(tr("最近确认 ", "Last confirmed ") + Date(timeIntervalSince1970: date).formatted(.dateTime.year().month().day().hour().minute().locale(language.locale))).font(.gardenMeta) }
            if !message.isEmpty { Text(uiMessage(message)).font(.gardenDetail).textSelection(.enabled) }
            ForEach(studio.data.nearby == nil ? studio.archivedStates() : [], id: \.spaceID) { archived in
                let original = archived.spaceID != nil && archived.spaceID == studio.data.priorPhoneSpaceID
                let name = original ? tr("本机资料（配对前）", "Local library before pairing")
                    : (archived.identity?.libraryID ?? (archived.nearbyLibrary == nil ? tr("本机资料", "Local library") : tr("Mac 资料库", "Mac library")))
                Button(tr("切回 ", "Switch to ") + name + tr(" · \(archived.snapshot.sessions.count) 场", archived.snapshot.sessions.count == 1 ? " · 1 session" : " · \(archived.snapshot.sessions.count) sessions")) {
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
                            Text((issue.decision.map(uiDecision) ?? tr("需要处理", "Review needed")) + " · " + uiMessage(issue.reason)).font(.gardenMeta)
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

extension SyncIssue {
    // Show the same three-way merge that resolveIssue will use. A remote-only
    // edit must survive a conflict in an unrelated field.
    var proposedNote: String {
        rebased(project: remoteProject, session: remoteSession, preferLocal: true)?.session?.note
            ?? latest?.session?.note ?? ""
    }
}

struct IssueForm: View {
    @ObservedObject var language = AppLanguage.shared
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) var dismiss
    let issue: SyncIssue
    @State private var note = ""
    @State private var loaded = false
    @State private var failed = false

    @ViewBuilder private func compare(_ title: String, _ local: String?, _ remote: String?) -> some View {
        if local != remote {
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                Text(title).font(.gardenDetail.weight(.semibold))
                Text(tr("本机 · ", "This device · ") + display(local))
                Text(tr("另一端 · ", "Other device · ") + display(remote))
            }.font(.gardenDetail).textSelection(.enabled)
        }
    }

    private func display(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return tr("未填写", "Empty") }
        return value
    }

    private func resolve(keepLocal: Bool) {
        let edited = issue.remoteSession != nil && note != issue.proposedNote ? note : nil
        if studio.resolveIssue(issue.id, keepLocal: keepLocal, note: edited) {
            dismiss()
        } else { failed = true }
    }

    var body: some View {
        FormPanel(title: tr("恢复本机输入", "Review local edits")) {
            Text(uiMessage(issue.reason)).font(.gardenMeta)
            if let remote = issue.remoteSession {
                if let local = issue.latest?.session {
                    Text(tr("两端的记录", "Compare records")).font(.gardenSection)
                    compare(tr("任务", "Task"), local.task, remote.task)
                    compare(tr("标签", "Tags"), local.tags.joined(separator: " · "), remote.tags.joined(separator: " · "))
                    compare(tr("本轮结果", "Result"), local.outcome?.title, remote.outcome?.title)
                    compare(tr("下一步", "Next step"), local.nextStep, remote.nextStep)
                    compare(tr("进展", "Progress"), local.note, remote.note)
                    if local.note == remote.note {
                        Text(tr("两端进展一致 · ", "Same update · ") + display(remote.note)).textSelection(.enabled)
                    }
                } else {
                    Text(tr("另一端任务 · ", "Other task · ") + remote.task)
                    Text(tr("另一端进展 · ", "Other update · ") + remote.note).textSelection(.enabled)
                }
            }
            if let remote = issue.remoteProject {
                Text(tr("另一端项目 v\(remote.version) · ", "Remote project v\(remote.version) · ") + remote.name).font(.gardenSection)
                if let local = issue.latest?.project {
                    ForEach(PreferenceField.allCases, id: \.self) { field in
                        if field.value(in: local) != field.value(in: remote) {
                            VStack(alignment: .leading, spacing: GardenSpace.label) {
                                Text(field.uiTitle).font(.gardenDetail.weight(.semibold))
                                if let original = issue.operations.first?.baseProject {
                                    Text(tr("编辑前 · ", "Original · ") + field.uiDisplay(field.value(in: original)))
                                }
                                Text(tr("本机 · ", "This device · ") + field.uiDisplay(field.value(in: local)))
                                Text(tr("另一端 · ", "Other device · ") + field.uiDisplay(field.value(in: remote)))
                            }.font(.gardenDetail).textSelection(.enabled)
                        }
                    }
                }
                if let decision = issue.decision { Text(uiDecision(decision)).font(.gardenDetail.weight(.medium)) }
            }
            if issue.resolved == nil {
                if issue.remoteProject != nil || issue.remoteSession != nil {
                    if issue.remoteSession != nil {
                        StudioField(label: tr("合并后的进展", "Merged update"), prompt: tr("可合并两端文字", "Combine both versions"), value: $note)
                        Text(tr("提交上面编辑的进展。其他冲突字段采用本机内容，计时以另一端为准。",
                                "Submit the update above. Other conflicting fields use local edits. Timing stays with the other device."))
                            .font(.gardenDetail).foregroundStyle(Color.muted)
                    }
                    Button(issue.remoteSession != nil ? tr("提交合并后的记录", "Submit merged record") :
                            tr("采用本机修改并提交", "Submit local changes")) { resolve(keepLocal: true) }
                        .buttonStyle(ActionStyle()).accessibilityIdentifier("sync.merge")
                }
                Button(tr("本机输入另存为历史，不重复计时", "Archive local edits without adding time")) {
                    resolve(keepLocal: false)
                }.buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("sync.archive")
                if failed {
                    Text(tr("未能保存，输入仍在这里。请重新核对记录或空间。", "Couldn’t save. Your edits are still here. Check the record or storage."))
                        .foregroundStyle(Color.terra).font(.gardenDetail)
                }
                Text(tr("直接关闭会保留待处理状态。", "Closing leaves the conflict unresolved."))
                    .font(.gardenMeta).foregroundStyle(Color.muted)
            }
            DisclosureGroup(tr("查看原始输入", "View original edits")) {
                ForEach(issue.operations, id: \.id) { op in
                    if let raw = try? JSONEncoder().encode(op) {
                        Text(String(decoding: raw, as: UTF8.self)).font(.gardenMeta).textSelection(.enabled)
                    }
                }
            }
        }.environment(\.locale, language.locale)
        .onAppear {
            guard !loaded else { return }
            note = issue.proposedNote
            loaded = true
        }
    }
}
