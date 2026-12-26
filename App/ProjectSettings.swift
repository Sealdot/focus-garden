import SwiftUI

enum PreferenceSaveResult: Equatable { case saved, conflicts, failed }

struct PreferenceConflict: Codable, Equatable {
    var field: PreferenceField
    var original: String?
    var local: String?
    var remote: String?
    var remoteVersion: Int
    var choice: PreferenceChoice?
}

private struct PreferenceReview: Codable, Equatable {
    var id = UUID().uuidString
    var local: Project
    var remote: Project
    var fields: [PreferenceConflict]
}

struct PreferenceDraft: Codable, Equatable {
    var name: String
    var cat: String
    var coat: Coat
    var preset: StudioPreset
    // The existing storage/bridge field remains seconds, including for drafts from older builds.
    var seconds: String {
        didSet {
            typedDuration = nil
            preset.seconds = Int(seconds.trimmed)
        }
    }
    var base: Project?
    // Optional additions keep persisted pre-2.1 editor drafts readable.
    private var reviews: [PreferenceReview]?
    private var scopeKey: String?
    private var typedDuration: String?

    var conflicts: [PreferenceConflict] { reviews?.last?.fields ?? [] }

    var durationText: String {
        get {
            if let typedDuration { return typedDuration }
            guard let n = Int(seconds), (1...86400).contains(n) else { return seconds }
            return Self.durationText(for: n)
        }
        set {
            if let parsed = Self.durationSeconds(newValue) {
                seconds = parsed
                if newValue == durationText { return }
            }
            // Preserve partial input such as "1:" while the keyboard is open or the draft is reopened.
            typedDuration = newValue
        }
    }

    var durationIsValid: Bool {
        if let typedDuration { return Self.durationSeconds(typedDuration) != nil }
        return seconds.trimmed.isEmpty || (1...86400).contains(Int(seconds.trimmed) ?? 0)
    }

    static func durationText(for n: Int) -> String {
        n % 60 == 0 ? String(n / 60) : String(format: "%d:%02d", n / 60, n % 60)
    }

    static func durationSeconds(_ entry: String) -> String? {
        let text = entry.trimmed.replacingOccurrences(of: "：", with: ":")
        if text.isEmpty { return "" }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let minutes = Int(parts[0]), (0...1440).contains(minutes) else { return nil }
        var total = minutes * 60
        if parts.count == 2 {
            guard parts[1].count == 2, let remainder = Int(parts[1]), remainder < 60 else { return nil }
            total += remainder
        }
        return (1...86400).contains(total) ? String(total) : nil
    }

    init(_ entry: Project?) {
        name = entry?.name ?? ""
        cat = entry?.cat ?? "栗子"
        coat = entry?.coat ?? .honey
        preset = entry?.preset ?? StudioPreset()
        seconds = preset.seconds.map(String.init) ?? ""
        base = entry
    }

    @MainActor static func storageKey(in studio: Studio, projectID: String?) -> String {
        "studio.draft.settings.\(studio.data.spaceID ?? studio.systemLibraryID).\(projectID ?? Studio.personalID)"
    }

    @MainActor static func restore(in studio: Studio, projectID: String?) -> Self {
        let key = storageKey(in: studio, projectID: projectID)
        if var stored = DraftStorage.read(Self.self, key: key) {
            stored.scopeKey = key
            return stored
        }
        let id = projectID ?? Studio.personalID
        var draft = Self(studio.data.snapshot.projects.first { $0.id == id })
        draft.scopeKey = key
        return draft
    }

    @MainActor func persist(in studio: Studio, projectID: String?) {
        let key = Self.storageKey(in: studio, projectID: projectID)
        guard scopeKey == nil || scopeKey == key else { return }
        var edited = self
        edited.scopeKey = nil
        if edited == Self(base) { DraftStorage.remove(key) }
        else { DraftStorage.write(self, key: key) }
    }

    mutating func choose(_ choice: PreferenceChoice, for field: PreferenceField) {
        guard let last = reviews?.indices.last,
              let index = reviews?[last].fields.firstIndex(where: { $0.field == field }) else { return }
        reviews?[last].fields[index].choice = choice
        if let scopeKey { DraftStorage.write(self, key: scopeKey) }
    }

    private func editedProject(from initial: Project, personal: Bool) -> Project? {
        guard durationIsValid else { return nil }
        var local = initial
        if !personal { local.name = name.trimmed }
        local.cat = cat.trimmed
        local.coat = coat
        var values = preset
        let raw = seconds.trimmed
        let originalSeconds = initial.preset?.seconds
        // The text field also represents an explicit reset to inherited duration.
        if raw != (originalSeconds.map(String.init) ?? "") || values.seconds == originalSeconds {
            if !raw.isEmpty && Int(raw) == nil { return nil }
            values.seconds = Int(raw)
        }
        if let n = values.seconds, !(1...86400).contains(n) { return nil }
        guard !local.cat.isEmpty, !local.name.isEmpty else { return nil }
        local.preset = values == StudioPreset() ? nil : values
        return local
    }

    func hasUnsavedChanges(personal: Bool) -> Bool {
        let initial = base ?? Project(name: "个人默认", cat: "栗子", coat: .honey)
        guard let edited = editedProject(from: initial, personal: personal) else { return true }
        return !conflicts.isEmpty || PreferenceField.allCases.contains { $0.value(in: edited) != $0.value(in: initial) }
    }

    @MainActor mutating func save(in studio: Studio, projectID: String?) -> PreferenceSaveResult {
        let key = Self.storageKey(in: studio, projectID: projectID)
        let id = projectID ?? Studio.personalID
        let current = studio.data.snapshot.projects.first { $0.id == id }
        guard base?.id == nil || base?.id == id, scopeKey == nil || scopeKey == key,
              (current != nil || (id == Studio.personalID && base == nil)) else { return .failed }
        let initial = base ?? Project(id: id, version: 0, name: "个人默认", cat: "栗子", coat: .honey)
        let remote = current ?? initial
        guard let local = editedProject(from: initial, personal: id == Studio.personalID) else {
            persist(in: studio, projectID: projectID)
            return .failed
        }
        var result = remote
        var fields: [PreferenceConflict] = []
        for field in PreferenceField.allCases {
            let previous = conflicts.first { $0.field == field }
            let automatic = field.automaticChoice(base: initial, local: local, remote: remote)
            // An earlier disputed field cannot become an implicit local overwrite when
            // another device restores its original value before the user's confirmation.
            let previouslyDisputed = previous != nil && automatic == .local
            if let automatic, !previouslyDisputed {
                if automatic == .local { field.copy(from: local, into: &result) }
                continue
            }
            var conflict = PreferenceConflict(field: field, original: field.value(in: initial), local: field.value(in: local),
                                              remote: field.value(in: remote), remoteVersion: remote.version)
            if let previous, previous.remote == conflict.remote && previous.local == conflict.local {
                conflict.choice = previous.choice
            }
            if conflict.choice == .local { field.copy(from: local, into: &result) }
            fields.append(conflict)
        }
        if !fields.isEmpty {
            scopeKey = key
            var seen = reviews ?? []
            if let last = seen.indices.last, seen[last].remote == remote && seen[last].local == local {
                seen[last].fields = fields
            } else {
                seen.append(PreferenceReview(local: local, remote: remote, fields: fields))
            }
            reviews = seen
            if fields.contains(where: { $0.choice == nil }) {
                persist(in: studio, projectID: projectID)
                return .conflicts
            }
        }
        let history = (reviews ?? []).map { review in
            let summary = review.fields.map { item in
                let chosen = item.choice.map { $0 == .local ? "本机" : "另一端" } ?? "已被后续编辑替代"
                return item.field.title + " · " + chosen
            }.joined(separator: "；")
            return SyncIssue(id: review.id, key: id, reason: "设置编辑期间两端修改了同一项", created: studio.now,
                             operations: [Change(project: review.local, baseProject: base)], remoteProject: review.remote,
                             resolved: studio.now, decision: summary)
        }
        guard studio.savePreferenceProject(result, replacing: current, archiving: history) else {
            persist(in: studio, projectID: projectID)
            return .failed
        }
        self = Self(studio.data.snapshot.projects.first { $0.id == id })
        DraftStorage.remove(key)
        return .saved
    }
}

struct ProjectSettings: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var language = AppLanguage.shared
    @Environment(\.dismiss) private var dismiss
    let project: Project
    @State private var personal = false
    @State private var draft = PreferenceDraft(nil)
    @State private var loaded = false
    @State private var message = ""
    @AppStorage("studio.audio.level") private var level = 0.35

    private var inherited: StudioPreset { personal ? .standard : studio.personalPreset }
    private var applied: StudioPreset { inherited.overlay(draft.preset) }
    private var projectID: String? { personal ? nil : project.id }
    private var inheritance: String { personal ? tr("系统默认", "System") : tr("跟随个人", "Default") }

    @State private var appearanceExpanded = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var dirty: Bool { draft.hasUnsavedChanges(personal: personal) }
    private var valid: Bool { !draft.cat.trimmed.isEmpty && (personal || !draft.name.trimmed.isEmpty) && draft.durationIsValid }
    private var scopeText: String { personal ? tr("个人默认", "My defaults") : tr("项目 · ", "Project · ") + project.name }
    private var combination: String {
        [draft.cat.trimmed.isEmpty ? tr("伙伴未命名", "Unnamed cat") : draft.cat, uiCoat(draft.coat),
         (applied.theme ?? .daylight).uiTitle].joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("项目设置", "Project settings")).font(.gardenTitle)
                Spacer()
                Button {
                    draft.persist(in: studio, projectID: projectID)
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3)
                        .frame(minWidth: GardenSurface.standard.tapHeight, minHeight: GardenSurface.standard.tapHeight).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(tr("关闭", "Close"))
            }
            .padding(.horizontal, GardenSurface.standard.pageInset)
            .padding(.top, GardenSpace.group)
            .padding(.bottom, GardenSpace.related)
            Separator()
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: GardenSpace.section) {
                        // Let large scope labels and explanations scroll with the form.
                        VStack(alignment: .leading, spacing: GardenSpace.related) {
                            let scopes = typeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.related))
                                : AnyLayout(HStackLayout(spacing: GardenSpace.related))
                            scopes {
                                scopeButton(false, title: tr("这个项目", "This project"))
                                scopeButton(true, title: tr("个人默认", "My defaults"))
                            }
                            Text(personal ? tr("用于新项目和沿用默认值的设置。", "Applies to new projects and inherited settings.") :
                                tr("\(scopeText) · 下次专注生效", "\(scopeText) · Applies to future sessions."))
                                .font(.gardenMeta).foregroundStyle(Color.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(tr("专注习惯", "Focus preferences")).font(.gardenSection)
                        durationControl
                        policy(tr("收工音效", "End sound"), $draft.preset.sound, inherited: inherited.sound ?? false)
                        if applied.sound == true {
                            HStack {
                                Text(tr("本机音量", "Volume")).font(.gardenMeta)
                                Slider(value: $level, in: 0...1).accessibilityLabel(tr("本机收工音量", "End sound volume on this device"))
                            }
                        }
                        policy(tr("动态效果", "Motion"), $draft.preset.motion, inherited: inherited.motion ?? true)
                        Separator()
                        Button {
                            appearanceExpanded.toggle()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: GardenSpace.label) {
                                    Text(tr("伙伴与房间", "Cat and room")).font(.gardenSection)
                                    Text(combination).font(.gardenDetail).foregroundStyle(Color.muted)
                                }
                                Spacer()
                                Image(systemName: appearanceExpanded ? "chevron.up" : "chevron.down")
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(appearanceExpanded ? tr("收起伙伴与房间", "Hide cat and room settings") : tr("展开伙伴与房间", "Show cat and room settings"))
                            .accessibilityValue(combination)
                        if appearanceExpanded { appearance }
                        Separator()
                        secondaryActions
                        if !draft.conflicts.isEmpty {
                            Text(tr("核对两端修改", "Review both versions")).font(.gardenSection).id("settings.conflicts")
                            ForEach(draft.conflicts, id: \.field) { conflict in
                                VStack(alignment: .leading, spacing: GardenSpace.related) {
                                    Text(conflict.field.uiTitle).font(.gardenSection)
                                    Text(tr("编辑前 · ", "Original · ") + conflict.field.uiDisplay(conflict.original)).font(.gardenMeta).foregroundStyle(Color.muted)
                                    Text(tr("本机 · ", "This device · ") + conflict.field.uiDisplay(conflict.local)).textSelection(.enabled)
                                    Text(tr("另一端 v\(conflict.remoteVersion) · ", "Other device v\(conflict.remoteVersion) · ") + conflict.field.uiDisplay(conflict.remote)).textSelection(.enabled)
                                    HStack {
                                        choiceButton(.local, label: tr("采用本机", "Use local"), conflict: conflict)
                                        choiceButton(.remote, label: tr("采用另一端", "Use other version"), conflict: conflict)
                                    }
                                }
                            }
                        }
                    }.padding(GardenSurface.standard.pageInset).frame(maxWidth: .infinity, alignment: .leading)
                }.onChange(of: message) { _, _ in
                    if !draft.conflicts.isEmpty { reader.scrollTo("settings.conflicts", anchor: .top) }
                }
            }
            Separator()
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                if !message.isEmpty {
                    Text(uiMessage(message)).font(.gardenMeta).foregroundStyle(Color.terra)
                }
                if typeSize.isAccessibilitySize {
                    saveButton
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack { status; Spacer(minLength: GardenSpace.section); saveButton.fixedSize(horizontal: true, vertical: false) }
                        VStack(alignment: .leading, spacing: GardenSpace.label) { status; saveButton }
                    }
                }
            }.padding(.horizontal, GardenSurface.standard.pageInset).padding(.vertical, GardenSpace.related)
        }
        .background(Color.paper).foregroundStyle(Color.ink)
        #if os(macOS)
        .frame(minWidth: 365, idealWidth: 480, maxWidth: 610, minHeight: 420, idealHeight: 620, maxHeight: 810)
        #else
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        #endif
        .environment(\.locale, language.locale)
        .onAppear { if !loaded { load() } }
        .onChange(of: draft) { _, new in
            guard loaded else { return }
            new.persist(in: studio, projectID: projectID)
        }
    }

    private func scopeButton(_ value: Bool, title: String) -> some View {
        let selected = value == personal
        return Button {
            guard !selected else { return }
            draft.persist(in: studio, projectID: projectID)
            personal = value
            load()
        } label: {
            Text(title).font(.gardenLink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, GardenSpace.group).padding(.vertical, GardenSpace.related)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: GardenSurface.standard.controlHeight)
                .foregroundStyle(selected ? Color.white : Color.ink)
                .background(selected ? Color.moss : Color.white, in: Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var appearance: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            if !personal { StudioField(label: tr("项目名", "Project name"), prompt: tr("输入项目名", "Name this project"), value: $draft.name) }
            StudioField(label: tr("伙伴名字", "Cat name"), prompt: tr("伙伴名字", "Cat name"), value: $draft.cat)
            Text(tr("伙伴花色", "Coat")).font(.gardenMeta.weight(.medium))
            optionGrid {
                ForEach(Coat.allCases) { item in
                    optionButton(uiCoat(item), selected: draft.coat == item) { draft.coat = item }
                }
            }
            Text(tr("场景主题", "Room")).font(.gardenMeta.weight(.medium))
            optionGrid {
                optionButton(inheritance + " · " + (inherited.theme ?? .daylight).uiTitle, selected: draft.preset.theme == nil) {
                    draft.preset.theme = nil
                }
                ForEach(RoomTheme.allCases) { theme in
                    optionButton(theme.uiTitle, selected: draft.preset.theme == theme) { draft.preset.theme = theme }
                }
            }
            StudioArt(coat: draft.coat, theme: applied.theme ?? .daylight, motion: applied.motion ?? true)
                .frame(maxHeight: 165)
                .clipShape(RoundedRectangle(cornerRadius: GardenRadius.control))
                .accessibilityLabel(tr("外观预览 · ", "Preview · ") + combination)
        }
    }

    private func optionGrid<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 145 : (uiEnglish ? 115 : 86)), spacing: GardenSpace.related)],
                  alignment: .leading, spacing: GardenSpace.related) { content() }
    }

    private func optionButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: GardenSurface.standard.tapHeight).padding(.horizontal, GardenSpace.label)
                .background(selected ? Color.moss : Color.white, in: RoundedRectangle(cornerRadius: GardenRadius.small))
                .foregroundStyle(selected ? Color.white : Color.ink)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var secondaryActions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            #if os(macOS)
            let canCopy = !personal && studio.projects.count > 1
            #else
            let canCopy = !personal
            #endif
            if canCopy {
                Menu(tr("复制其他项目预设", "Copy project settings")) {
                    ForEach(studio.projects.filter { $0.id != project.id }) { other in
                        Button(other.name) {
                            draft.preset = studio.effectivePreset(for: other)
                            draft.seconds = String(draft.preset.seconds ?? 1500)
                            draft.cat = other.cat
                            draft.coat = other.coat
                        }
                    }
                }.disabled(studio.projects.count < 2)
                    .frame(minHeight: GardenSurface.standard.tapHeight)
            }
            Button(tr("恢复默认值", "Reset defaults")) {
                draft.preset = StudioPreset()
                draft.seconds = ""
                draft.cat = personal ? "栗子" : (studio.personalProject?.cat ?? "栗子")
                draft.coat = personal ? .honey : (studio.personalProject?.coat ?? .honey)
            }
            .frame(minHeight: GardenSurface.standard.tapHeight)
        }.font(.gardenDetail)
    }

    private var status: some View {
        Text(dirty ? tr("有未保存更改", "Unsaved changes") : tr("无未保存更改", "No changes"))
            .font(.gardenDetail).foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var saveButton: some View {
        let title = personal ? tr("保存为个人默认", "Save my defaults") : tr("保存到本项目", "Save to project")
        return Button(typeSize.isAccessibilitySize ? tr("保存", "Save") : title) { save() }
            .buttonStyle(ActionStyle())
            .disabled(!loaded || !dirty || !valid)
            .accessibilityLabel(title)
            .accessibilityIdentifier("project.save")
    }
    private var durationControl: some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            let controls = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.related))
                : AnyLayout(HStackLayout(alignment: .bottom, spacing: GardenSpace.related))
            controls {
                StudioField(label: tr("默认时长（分钟）", "Focus length (minutes)"), prompt: (typeSize.isAccessibilitySize ? "" : inheritance + " · ") + uiDuration(inherited.seconds ?? 1500),
                            value: $draft.durationText)
                    #if os(iOS)
                    .keyboardType(.numbersAndPunctuation)
                    #endif
                Menu(tr("时长预设", "Presets")) {
                    Button(inheritance + " · " + uiDuration(inherited.seconds ?? 1500)) { draft.seconds = "" }
                    ForEach(FocusSession.presets, id: \.self) { n in
                        Button(uiDuration(n)) { draft.seconds = String(n) }
                    }
                }.fixedSize().frame(minHeight: GardenSurface.standard.controlHeight)
            }
            Text(draft.durationIsValid ? tr("留空沿用默认；精确到秒可填 1:30。", "Leave blank for the default. Use 1:30 for 90 seconds.") : tr("请输入 1 秒至 1440 分钟，可填 17 或 1:30。", "Enter 1 second to 1,440 minutes, such as 17 or 1:30."))
                .font(.gardenMeta).foregroundStyle(draft.durationIsValid ? Color.muted : Color.terra)
        }
    }

    private func policy(_ label: String, _ binding: Binding<Bool?>, inherited: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.label))
            : AnyLayout(HStackLayout(spacing: GardenSpace.related))
        return layout {
            Text(label)
            if !typeSize.isAccessibilitySize { Spacer() }
            Picker(label, selection: binding) {
                Text(inheritance + (inherited ? tr(" · 开启", " · On") : tr(" · 关闭", " · Off"))).tag(nil as Bool?)
                Text(tr("开启", "On")).tag(Optional(true))
                Text(tr("关闭", "Off")).tag(Optional(false))
            }.labelsHidden().pickerStyle(.menu).accessibilityLabel(label)
        }
    }
    private func choiceButton(_ choice: PreferenceChoice, label: String, conflict: PreferenceConflict) -> some View {
        Button {
            draft.choose(choice, for: conflict.field)
        } label: {
            Label(label, systemImage: conflict.choice == choice ? "checkmark.circle.fill" : "circle")
        }.buttonStyle(ActionStyle(secondary: true, compact: true))
    }
    private func load() {
        draft = PreferenceDraft.restore(in: studio, projectID: projectID)
        loaded = true
        message = draft.conflicts.isEmpty ? "" : "请核对两端的值，逐项选择后保存。"
    }
    private func save() {
        switch draft.save(in: studio, projectID: projectID) {
        case .saved: dismiss()
        case .conflicts: message = "两端修改了同一项。请核对上方的值并逐项选择，草稿已保留。"
        case .failed: message = "本机未能保存，预览和输入已保留，可重试。"
        }
    }
}

struct StartDraft: Codable, Equatable {
    var task: String?
    var tags: String?
    var seconds: Int?
    var countUp: Bool?
}

/// Drafts and window choices belong to the device. Content keys also include the current library.
enum DraftStorage {
    static func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let bytes = LibraryProfile.defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: bytes)
    }
    static func write<T: Encodable>(_ value: T, key: String) {
        if let bytes = try? JSONEncoder().encode(value) { LibraryProfile.defaults.set(bytes, forKey: key) }
    }
    static func remove(_ key: String) { LibraryProfile.defaults.removeObject(forKey: key) }
}
