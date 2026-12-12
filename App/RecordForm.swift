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
    let id: String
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

    init(id: String, startEditing: Bool = false) {
        self.id = id
        _editing = State(initialValue: startEditing)
    }

    var body: some View {
        // Keep the underlying scroll views mounted so returning restores the same place.
        reader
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
                    RecordPhotoViewer(photo: openedPhoto, task: record?.task ?? "", backTitle: editing ? "返回补写" : "返回手记") { self.openedPhoto = nil }
                }
            }
    }

    private var reader: some View {
        FormPanel(title: "专注手记") {
            if let record {
                let project = studio.projects.first { $0.id == record.projectID }
                VStack(alignment: .leading, spacing: 7) {
                    Text(record.scene?.projectName ?? project?.name ?? "历史项目").font(.callout).foregroundStyle(Color.muted)
                    Text(record.task.isEmpty ? "自由专注" : record.task)
                        .font(.system(.title2, design: .serif).weight(.semibold))
                        .accessibilityIdentifier("journal.read.task")
                    Text("\(record.phase == .completed ? "已完成" : "提前收工") · 实际 \(investedText(record.invested)) · \(Date(timeIntervalSince1970: record.ended ?? record.started).formatted(date: .numeric,time: .shortened))")
                        .font(.caption).foregroundStyle(Color.muted)
                }
                Separator()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("本次进展").font(.headline)
                        Spacer()
                        Button("补写进展") { editing = true }.buttonStyle(.bordered)
                    }
                    Text(record.note.isEmpty ? "尚未写下本次进展。" : record.note).textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("下一步").font(.headline)
                    Text((record.nextStep ?? "").trimmed.isEmpty ? "尚未留下下一步。" : (record.nextStep ?? "")).textSelection(.enabled)
                }
                SaveStatusControl()
                Separator()
                Text("附件").font(.headline)
                attachment("场景相片", hash: record.scenePhoto, empty: record.phase == .early ? "提前收工，本场没有生成场景相片。" : "当时未保存场景相片。")
                attachment("成果截图", hash: record.attachment, empty: "本场尚未添加成果截图。")
                if !record.tags.isEmpty { Text(record.tags.map { "#" + $0 }.joined(separator: "  ")).font(.caption).foregroundStyle(Color.moss) }
                if let entries = record.entries, !entries.isEmpty {
                    DisclosureGroup("进展记录（\(entries.count)）") { entriesView(entries) }
                }
                if let project {
                    DisclosureGroup("相框与接续") {
                        VStack(alignment: .leading, spacing: 10) {
                            if record.phase == .completed {
                                Button(project.pinnedSessionID == id ? "取消置顶相框" : "设为工作室置顶相框") {
                                    message = studio.pinPhoto(record) ? "" : "相框设置未保存，请重试。"
                                }
                            }
                            Button(project.continuationSessionID == id ? "接续改为跟随最近一场" : "指定这场作为项目接续") {
                                message = studio.setContinuation(record, pinned: project.continuationSessionID != id) ? "" : "项目接续未保存，请重试。"
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                    }
                }
                if !message.isEmpty { Text(message).font(.caption).foregroundStyle(Color.terra) }
            } else { Text("当前资料库中没有这条已结束的手记。") }
        }
    }

    private func attachment(_ title: String, hash: String?, empty: String) -> some View {
        HStack(spacing: 11) {
            if let hash {
                MediaPhoto(hash: hash, small: true).frame(width: 72, height: 50).clipShape(RoundedRectangle(cornerRadius: 5))
                    .onTapGesture { openedPhoto = RecordPhoto(title: title, hash: hash) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout.weight(.medium))
                if hash == nil { Text(empty).font(.caption).foregroundStyle(Color.muted) }
            }
            Spacer()
            if let hash {
                Button("查看原图") { openedPhoto = RecordPhoto(title: title, hash: hash) }
                    .buttonStyle(.bordered).accessibilityLabel("查看" + title)
            }
        }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }

    private var editor: some View {
        FormPanel(title: "补写进展", onClose: { if !busy { endEditing() } }) {
            if let record {
                multiline("本次进展", "这次推进了什么？", $fields.note)
                multiline("下一步", "下次想从哪里继续？", $fields.nextStep)
                StudioField(label: "任务", prompt: "可后补", value: $fields.task)
                StudioField(label: "标签", prompt: "多个用逗号分开", value: $fields.tags)
                DisclosureGroup("追加进展记录", isExpanded: $historyOpen) {
                    VStack(alignment: .leading, spacing: 8) {
                        entriesView(record.entries ?? [])
                        ForEach(additions.indices, id: \.self) { index in
                            Text("待保存 · " + additions[index]).font(.callout)
                        }
                        multiline("追加进展", "补充一条独立记录", $progressText)
                        Button("加入待保存的进展") {
                            additions.append(progressText.trimmed)
                            progressText = ""
                        }.buttonStyle(.bordered).disabled(progressText.trimmed.isEmpty)
                    }.padding(.top, 5)
                }
                if let hash = fields.attachment { attachment("成果截图", hash: hash, empty: "") }
                HStack {
                    Button(fields.attachment == nil ? "添加成果截图" : "替换成果截图") { importing = true }
                    if fields.attachment != nil { Button("移除截图") { fields.attachment = nil } }
                }
                if let remoteConflict {
                    Text("另一端也修改了这些内容。当前草稿已保留，可以先对照再保存。").font(.callout).foregroundStyle(Color.terra)
                    Text([remoteConflict.task, remoteConflict.tags, remoteConflict.note, remoteConflict.nextStep].filter { !$0.isEmpty }.joined(separator: "\n"))
                        .font(.callout).textSelection(.enabled)
                    if let hash = remoteConflict.attachment { MediaPhoto(hash: hash, small: true) }
                    HStack {
                        Button("采用另一端") { base = remoteConflict; fields = remoteConflict; self.remoteConflict = nil }
                        Button("以当前草稿继续编辑") { base = remoteConflict; self.remoteConflict = nil }
                    }
                }
                if !message.isEmpty { Text(message).font(.callout).foregroundStyle(Color.terra) }
                HStack {
                    Button("取消补写") { endEditing() }.buttonStyle(.bordered).disabled(busy)
                    Button("保存手记") { save() }.buttonStyle(ActionStyle())
                        .disabled(busy || remoteConflict != nil || base == nil)
                }
            }
        }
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
        VStack(alignment: .leading, spacing: 9) {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(Date(timeIntervalSince1970: entry.created), format: .dateTime.month().day().hour().minute())
                        .font(.caption).foregroundStyle(Color.muted)
                    Text(entry.text).font(.callout).textSelection(.enabled)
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
    }

    private func multiline(_ title: String, _ prompt: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(Color.muted)
            TextField(prompt, text: value, axis: .vertical).lineLimit(2...8).textFieldStyle(.plain)
                .padding(10).background(Color.white, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.rule)).accessibilityLabel(title)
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
