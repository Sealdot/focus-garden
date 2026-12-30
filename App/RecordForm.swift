import SwiftUI
import UniformTypeIdentifiers

struct RecordFields: Codable, Equatable {
    var task = ""
    var tags = ""
    var note = ""
    var nextStep = ""
    var attachment: String?

    init() {}
    init(_ r: FocusSession) {
        task = r.task
        tags = r.tags.joined(separator: "，")
        note = r.note
        nextStep = r.nextStep ?? ""
        attachment = r.attachment
    }

    func merged(with remote: Self, since base: Self) -> Self? {
        var result = remote
        for key in [\Self.task, \.tags, \.note, \.nextStep] where self[keyPath: key] != base[keyPath: key] {
            guard remote[keyPath: key] == base[keyPath: key] || remote[keyPath: key] == self[keyPath: key] else { return nil }
            result[keyPath: key] = self[keyPath: key]
        }
        if attachment != base.attachment {
            guard remote.attachment == base.attachment || remote.attachment == attachment else { return nil }
            result.attachment = attachment
        }
        return result
    }
}

private struct RecordDraft: Codable {
    var base: RecordFields
    var edited: RecordFields
    var additions: [String]?
}

struct RecordForm: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject private var language = AppLanguage.shared
    @Environment(\.dismiss) private var dismiss
    let id: String
    private let closeOnSave: Bool
    @State private var confirmDiscard = false
    @State private var editing: Bool
    @State private var base: RecordFields?
    @State private var fields = RecordFields()
    @State private var remoteConflict: RecordFields?
    @State private var importing = false
    @State private var busy = false
    @State private var message = ""
    @State private var progressText = ""
    @State private var retainedAtOpen: String?
    @State private var additions: [String] = []
    @State private var historyOpen = false
    @State private var openedPhoto: RecordPhoto?
    private var key: String { "studio.draft.record.\(studio.data.spaceID ?? studio.systemLibraryID).\(id)" }
    private var record: FocusSession? { studio.data.snapshot.sessions.first { $0.id == id && !$0.active } }

    private var dirty: Bool {
        guard editing, let base else { return false }
        return fields != base || !additions.isEmpty || !progressText.isEmpty || retainedAtOpen != nil
    }

    private var hasDraft: Bool {
        DraftStorage.read(RecordDraft.self, key: key) != nil ||
        DraftStorage.read(String.self, key: key + ".progress") != nil || studio.unsavedProgressText(for: id) != nil
    }

    init(id: String, startEditing: Bool = false, closeOnSave: Bool = false) {
        self.id = id
        self.closeOnSave = closeOnSave
        _editing = State(initialValue: startEditing)
    }

    var body: some View {
        // Keep the underlying scroll views mounted so returning restores the same place.
        reader
            .environment(\.locale, language.locale)
            .opacity(editing || openedPhoto != nil ? 0 : 1)
            .accessibilityHidden(editing || openedPhoto != nil)
            .allowsHitTesting(!editing && openedPhoto == nil)
            .overlay {
                if editing {
                    editor.opacity(openedPhoto == nil ? 1 : 0)
                        .accessibilityHidden(openedPhoto != nil).allowsHitTesting(openedPhoto == nil)
                }
            }
            .overlay {
                if let openedPhoto {
                    RecordPhotoViewer(photo: openedPhoto, task: record?.task ?? "", backTitle: editing ? tr("返回编辑", "Back to editor") : tr("返回记录", "Back to record"),
                                      session: record) { self.openedPhoto = nil }
                }
            }
            .interactiveDismissDisabled(dirty || busy)
            .alert(tr("放弃未保存的修改？", "Discard unsaved changes?"), isPresented: $confirmDiscard) {
                Button(tr("继续编辑", "Keep editing"), role: .cancel) {}
                Button(tr("放弃修改", "Discard changes"), role: .destructive) { endEditing() }
            } message: {
                Text(tr("本次专注时间已保存，放弃后无法恢复这些修改。", "Your focus time is saved. Discarded changes cannot be recovered."))
            }
    }

    private func requestClose() {
        guard !busy else { return }
        if dirty { confirmDiscard = true } else { endEditing() }
    }

    private var reader: some View {
        FormPanel(title: tr("记录详情", "Session details")) {
            if let record {
                let project = studio.projects.first { $0.id == record.projectID }
                VStack(alignment: .leading, spacing: GardenSpace.related) {
                    Text(record.scene?.projectName ?? project?.name ?? tr("历史项目", "Past project")).font(.gardenDetail).foregroundStyle(Color.muted)
                    #if os(macOS)
                    Text(studio.recordLabel(record)).font(.gardenQuestion)
                        .accessibilityIdentifier("journal.read.task")
                    if record.task.isEmpty, studio.todo(forSession: record.id) != nil {
                        Text(tr("标题来自本机待办，未写入原记录。", "Title from a local to-do, separate from the saved record."))
                            .font(.gardenDetail).foregroundStyle(Color.muted)
                    }
                    #else
                    Text(record.task.isEmpty ? tr("自由专注", "Free focus") : record.task).font(.gardenQuestion)
                        .accessibilityIdentifier("journal.read.task")
                    #endif
                    let phase = record.stopwatch ? tr("正计时", "Count up") : record.phase == .completed ? tr("已完成", "Completed") : tr("提前结束", "Ended early")
                    let ended = Date(timeIntervalSince1970: record.ended ?? record.started)
                    Text(phase + " · " + uiDuration(record.invested) + " · " +
                         ended.formatted(.dateTime.year().month().day().hour().minute().locale(language.locale)))
                        .font(.gardenMeta).foregroundStyle(Color.muted)
                }
                if !editing && hasDraft {
                    Button(tr("有未保存草稿 · 继续编辑", "Unsaved draft · Continue editing")) { editing = true }
                        .buttonStyle(ActionStyle(secondary: true, compact: true)).accessibilityIdentifier("record.restoreDraft")
                }
                Separator()
                #if os(macOS)
                HStack {
                    Text(tr("本轮笔记", "Notes")).font(.gardenSection)
                    Spacer()
                    Button(tr("补写进展", "Edit record")) { editing = true }.buttonStyle(ActionStyle(secondary: true, compact: true))
                }
                if !record.note.trimmed.isEmpty { Text(verbatim: record.note).textSelection(.enabled) }
                if let next = record.nextStep, !next.trimmed.isEmpty {
                    VStack(alignment: .leading, spacing: GardenSpace.related) {
                        Text(tr("下一步", "Next step")).font(.gardenSection)
                        Text(verbatim: next).textSelection(.enabled)
                    }
                }
                #else
                VStack(alignment: .leading, spacing: GardenSpace.related) {
                    HStack {
                        Text(tr("做了什么", "What you did")).font(.gardenSection)
                        Spacer()
                        Button(tr("补写进展", "Edit record")) { editing = true }.buttonStyle(ActionStyle(secondary: true, compact: true))
                    }
                    Text(record.note.isEmpty ? tr("可选，随时补写。", "Optional. Add a note anytime.") : record.note).textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: GardenSpace.related) {
                    Text(tr("下一步", "Next step")).font(.gardenSection)
                    Text((record.nextStep ?? "").trimmed.isEmpty ? tr("可选，留空也能继续专注。", "Optional. Add a reminder for next time.") : (record.nextStep ?? "")).textSelection(.enabled)
                }
                #endif
                if studio.saveStatus.kind != .unpaired { SaveStatusControl() }
                Separator()
                #if os(macOS)
                OutcomeButtons(record: record, inDetail: true).id(record.id)
                #else
                if let outcome = record.outcome {
                    Label(outcome.title, systemImage: "flag").font(.gardenDetail)
                }
                #endif
                if let exclusions = record.exclusions {
                    let seconds = Int(exclusions.reduce(0) { $0 + (($1.end ?? $1.start) - $1.start) })
                    Text(tr("已扣除离开时间 ", "Time away excluded · ") + uiDuration(seconds)).font(.gardenMeta)
                }
                if let photo = record.scenePhoto { attachment(scene: true, hash: photo) }
                else if record.phase == .early && !record.stopwatch {
                    Text(tr("提前结束只记录实际投入，不生成相片。", "Early finishes keep your time without a photo."))
                        .font(.gardenMeta).foregroundStyle(Color.muted)
                }
                if let hash = record.attachment { attachment(scene: false, hash: hash) }
                if !record.tags.isEmpty { Text(record.tags.map { "#" + $0 }.joined(separator: "  ")).font(.gardenMeta).foregroundStyle(Color.moss) }
                if let entries = record.entries, !entries.isEmpty {
                    DisclosureGroup(tr("进展记录（\(entries.count)）", "Updates (\(entries.count))")) { entriesView(entries) }
                }
                if let project {
                    DisclosureGroup(tr("相框与接续", "Frame and resume options")) {
                        VStack(alignment: .leading, spacing: GardenSpace.group) {
                            if record.phase == .completed {
                                Button(project.pinnedSessionID == id ? tr("取消置顶相框", "Unpin photo") : tr("设为工作室置顶相框", "Pin photo in studio")) {
                                    message = studio.pinPhoto(record) ? "" : "相框设置未保存，请重试。"
                                }
                            }
                            Button(project.continuationSessionID == id ? tr("接续改为跟随最近一场", "Resume from latest session") : tr("设为下次接续起点", "Resume here next time")) {
                                message = studio.setContinuation(record, pinned: project.continuationSessionID != id) ? "" : "项目接续未保存，请重试。"
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, GardenSpace.related)
                    }
                }
                if !message.isEmpty { Text(uiMessage(message)).font(.gardenMeta).foregroundStyle(Color.terra) }
            } else { Text(tr("当前资料库中没有这条专注记录。", "Record unavailable in this library.")) }
        }
    }

    private func attachment(scene: Bool, hash: String) -> some View {
        let photo = RecordPhoto(scene: scene, hash: hash)
        return HStack(spacing: GardenSpace.group) {
            MediaPhoto(hash: hash, small: true).frame(width: 72, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: GardenRadius.small))
                .onTapGesture { openedPhoto = photo }
            Text(photo.title).font(.gardenDetail.weight(.medium))
            Spacer()
            Button(tr("查看原图", "View")) { openedPhoto = photo }
                .buttonStyle(ActionStyle(secondary: true, compact: true)).accessibilityLabel(tr("查看", "View ") + photo.title)
        }.padding(GardenSpace.related).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: GardenRadius.small))
    }

    private var editor: some View {
        FormPanel(title: tr("编辑记录", "Edit record"), onClose: requestClose) {
            if let record {
                multiline(tr("做了什么（可选）", "What you did (optional)"), tr("写下本次进展", "Add a brief note"), $fields.note)
                multiline(tr("下一步（可选）", "Next step (optional)"), tr("下次从哪里继续？", "Where will you pick up?"), $fields.nextStep)
                StudioField(label: tr("任务", "Task"), prompt: tr("可后补", "Optional"), value: $fields.task)
                StudioField(label: tr("标签", "Tags"), prompt: tr("多个用逗号分开", "Separate tags with commas"), value: $fields.tags)
                DisclosureGroup(tr("追加进展记录", "More updates"), isExpanded: $historyOpen) {
                    VStack(alignment: .leading, spacing: GardenSpace.related) {
                        entriesView(record.entries ?? [])
                        ForEach(additions.indices, id: \.self) { index in
                            Text(tr("待保存 · ", "Draft · ") + additions[index]).font(.gardenDetail)
                        }
                        multiline(tr("追加进展", "Add an update"), tr("补充一条独立记录", "Write a separate update"), $progressText)
                        Button(tr("加入待保存的进展", "Add to draft")) {
                            additions.append(progressText.trimmed)
                            progressText = ""
                        }.buttonStyle(ActionStyle(secondary: true, compact: true)).disabled(progressText.trimmed.isEmpty)
                    }.padding(.top, GardenSpace.label)
                }
                if let hash = fields.attachment { attachment(scene: false, hash: hash) }
                HStack {
                    Button(fields.attachment == nil ? tr("添加成果截图", "Add screenshot") : tr("替换成果截图", "Replace screenshot")) { importing = true }
                    if fields.attachment != nil { Button(tr("移除截图", "Remove")) { fields.attachment = nil } }
                }
                if let remoteConflict {
                    Text(tr("另一端也修改了这些内容。当前草稿已保留，可以先对照再保存。", "Another device edited this record. Compare its changes with your draft before saving.")).font(.gardenDetail).foregroundStyle(Color.terra)
                    Text([remoteConflict.task, remoteConflict.tags, remoteConflict.note, remoteConflict.nextStep].filter { !$0.isEmpty }.joined(separator: "\n"))
                        .font(.gardenDetail).textSelection(.enabled)
                    if let hash = remoteConflict.attachment { MediaPhoto(hash: hash, small: true) }
                    HStack {
                        Button(tr("采用另一端", "Use other version")) { base = remoteConflict; fields = remoteConflict; self.remoteConflict = nil }
                        Button(tr("以当前草稿继续编辑", "Keep editing my draft")) { base = remoteConflict; self.remoteConflict = nil }
                    }
                }
                if !message.isEmpty { Text(uiMessage(message)).font(.gardenDetail).foregroundStyle(Color.terra) }
                HStack {
                    #if os(macOS)
                    Button(tr("取消", "Cancel"), action: requestClose).buttonStyle(ActionStyle(secondary: true)).disabled(busy)
                    #endif
                    Button(tr("保存本次修改", "Save changes")) { save() }.buttonStyle(ActionStyle())
                        .disabled(busy || remoteConflict != nil || base == nil).accessibilityIdentifier("record.save")
                }
            }
        }
        .environment(\.locale, language.locale)
        .onAppear { loadDraft() }
        .onChange(of: fields) { _, _ in persistFields() }
        .onChange(of: base) { _, _ in persistFields() }
        .onChange(of: additions) { _, _ in persistFields() }
        .onChange(of: progressText) { _, text in
            guard editing else { return }
            if text.isEmpty { DraftStorage.remove(key + ".progress") }
            else { DraftStorage.write(text, key: key + ".progress") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            do {
                let url = try result.get()
                busy = true
                message = "正在读取截图…"
                let library = studio.systemLibraryID
                Task {
                    defer { busy = false }
                    do {
                        let data = try await Task.detached { try PhotoFile.readOriginal(url) }.value
                        guard library == studio.systemLibraryID else { message = "资料库已切换，原草稿仍保留。"; return }
                        fields.attachment = try studio.storeFile(data)
                        message = ""
                    } catch { message = error.localizedDescription }
                }
            } catch { message = error.localizedDescription }
        }
    }

    private func entriesView(_ entries: [ProgressEntry]) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    Text(Date(timeIntervalSince1970: entry.created), format: .dateTime.month().day().hour().minute())
                        .font(.gardenMeta).foregroundStyle(Color.muted)
                    Text(entry.text).font(.gardenDetail).textSelection(.enabled)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadDraft() {
        guard base == nil, let record else { return }
        let draft = DraftStorage.read(RecordDraft.self, key: key)
        base = draft?.base ?? RecordFields(record)
        fields = draft?.edited ?? RecordFields(record)
        additions = draft?.additions ?? []
        progressText = DraftStorage.read(String.self, key: key + ".progress") ?? ""
        retainedAtOpen = studio.unsavedProgressText(for: id)
        if progressText.isEmpty, let unsaved = retainedAtOpen, studio.unsavedProgressIsAddition(for: id), !additions.contains(unsaved) {
            progressText = unsaved
        }
        historyOpen = !progressText.isEmpty || !additions.isEmpty
        message = ""
    }

    private func persistFields() {
        guard editing, let base else { return }
        if base == fields && additions.isEmpty { DraftStorage.remove(key) }
        else { DraftStorage.write(RecordDraft(base: base, edited: fields, additions: additions), key: key) }
    }

    private func endEditing() {
        editing = false
        if let retainedAtOpen { studio.clearUnsavedProgress(id, text: retainedAtOpen) }
        retainedAtOpen = nil
        base = nil
        additions = []
        progressText = ""
        remoteConflict = nil
        message = ""
        DraftStorage.remove(key)
        DraftStorage.remove(key + ".progress")
        if closeOnSave { dismiss() }
    }

    private func multiline(_ title: String, _ prompt: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            Text(title).font(.gardenMeta.weight(.medium)).foregroundStyle(Color.muted)
                .accessibilityHidden(true)
            GardenTextField(prompt, text: value, axis: .vertical).lineLimit(2...8).gardenField().accessibilityLabel(title)
        }
    }
    private func save() {
        guard let record, let base else { return }
        let pending = additions + (progressText.trimmed.isEmpty ? [] : [progressText.trimmed])
        let latest = RecordFields(record)
        var proposed = fields
        if let last = pending.last, proposed.note == base.note { proposed.note = last }
        guard let merged = proposed.merged(with: latest, since: base) else { remoteConflict = latest; return }
        if (merged == latest && pending.isEmpty) || studio.saveRecordFields(merged, for: id, appending: pending) {
            endEditing()
        } else {
            if let failed = pending.last ?? (fields.note != base.note ? fields.note : nil) {
                retainedAtOpen = failed
                studio.retainUnsavedProgress(id, text: failed, isAddition: !pending.isEmpty)
            }
            message = "本机未能保存，输入仍在这里。请检查空间或复制后重试。"
        }
    }
}

@MainActor extension Studio {
    func saveRecordFields(_ fields: RecordFields, for id: String) -> Bool {
        saveRecordFields(fields, for: id, appending: [])
    }

    func saveRecordFields(_ fields: RecordFields, for id: String, appending additions: [String]) -> Bool {
        changeSession(id) { session in
            guard !session.active else { return false }
            let oldNote = session.note
            session.task = fields.task.trimmed
            session.tags = tagList(fields.tags)
            session.note = fields.note.trimmed
            session.nextStep = fields.nextStep.trimmed.isEmpty ? nil : fields.nextStep.trimmed
            session.attachment = fields.attachment
            if !additions.isEmpty {
                var texts = additions
                if !session.note.isEmpty, session.note != oldNote, session.note != texts.last { texts.append(session.note) }
                session.entries = (session.entries ?? []) + texts.map { ProgressEntry(text: $0, created: now) }
            }
            return true
        }
    }
}
