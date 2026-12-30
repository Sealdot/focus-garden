#if os(macOS)
import SwiftUI

extension FocusOutcome {
    /// Completing one focus session does not check off its linked to-do.
    var linkedTitle: String { self == .done ? tr("本轮完成", "Round done") : title }
}

extension Studio {
    var defaultTime: Int { selected.flatMap { effectivePreset(for: $0).seconds } ?? personalPreset.seconds ?? 1500 }

    var repeatTime: Int? {
        guard let last = records.first, !last.stopwatch, last.duration > 60 else { return nil }
        return last.duration
    }

    func savePersonalTime(_ seconds: Int) -> Bool {
        let original = personalProject
        var preset = original?.preset ?? StudioPreset()
        preset.seconds = seconds
        return savePreferences(projectID: nil, name: "", cat: original?.cat ?? tr("栗子", "Chestnut"),
                               coat: original?.coat ?? .honey, preset: preset)
    }

    struct FocusChoice {
        let label: String
        let value: String
        var item: GardenTodo?

        static func todo(_ item: GardenTodo, label: String) -> FocusChoice {
            let text = item.nextStep.isEmpty ? item.title : item.title + " · " + item.nextStep
            return FocusChoice(label: label, value: text, item: item)
        }
    }

    /// A project pin takes precedence. Never turn a completed to-do back into plain journal text.
    var resumeChoice: FocusChoice? {
        guard let project = selected else { return nil }
        if let id = project.continuationSessionID,
           let pinned = data.snapshot.sessions.first(where: {
               $0.id == id && $0.projectID == project.id && !$0.active && $0.ended != nil
           }) {
            if let item = todo(forSession: id) {
                if item.projectID == project.id && item.completedAt == nil {
                    return .todo(item, label: tr("选回指定待办", "Select pinned to-do"))
                }
            } else {
                let step = pinned.nextStep?.trimmed ?? ""
                let text = step.isEmpty ? pinned.task.trimmed : step
                if !text.isEmpty { return FocusChoice(label: tr("填入指定进度", "Use pinned note"), value: text) }
            }
        }

        // Capturing or editing another task changes list order, but not the last credited round.
        let pending = todos.filter { $0.projectID == project.id && $0.completedAt == nil }
        let links = Set(pending.flatMap(\.sessionIDs))
        guard !links.isEmpty else { return nil }
        let credited = data.snapshot.sessions.lazy.filter {
            $0.projectID == project.id && !$0.active && $0.ended != nil && links.contains($0.id) && $0.invested > 0
        }
        guard let latest = credited.max(by: { ($0.ended ?? 0) < ($1.ended ?? 0) }),
              let item = pending.first(where: { $0.sessionIDs.contains(latest.id) }) else { return nil }
        return .todo(item, label: tr("选回上次待办", "Select last to-do"))
    }

    /// The three slots are suggestions, never an implicit association by title.
    var focusChoices: [FocusChoice] {
        var choices = resumeChoice.map { [$0] } ?? []
        for item in openTodos where !choices.contains(where: { $0.item?.id == item.id }) {
            choices.append(.todo(item, label: tr("待办", "To-do")))
            if choices.count == 3 { return choices }
        }
        guard let project = selected else { return choices }
        let history = records.filter { $0.projectID == project.id }
        let linked = Set(todos.flatMap(\.sessionIDs))
        func addText(_ text: String?, _ label: String) {
            guard choices.count < 3, let text = text?.trimmed, !text.isEmpty,
                  !choices.contains(where: { $0.item == nil && $0.value == text }) else { return }
            choices.append(FocusChoice(label: label, value: text))
        }
        for item in history where !linked.contains(item.id) && item.id != project.continuationSessionID {
            if choices.count == 3 { break }
            if item.id == history.first?.id {
                addText(item.nextStep, tr("下一步", "Next"))
            }
            addText(item.task, tr("最近做过", "Recent"))
        }
        return choices
    }

    func displayTitle(for session: FocusSession) -> String {
        session.task.isEmpty ? todo(forSession: session.id)?.title ?? "" : session.task
    }

    /// Local labels are for display only. Never copy them into an editor or sync payload.
    func recordLabel(_ record: FocusSession) -> String {
        let name = displayTitle(for: record)
        return name.isEmpty ? tr("自由专注", "Free focus") : name
    }

    var sharesFocusRecords: Bool { data.identity != nil || data.nearby != nil }
}

struct OutcomeButtons: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var studio: Studio
    let record: FocusSession
    var inDetail = false
    private enum Editor { case journal, todo }
    @State private var editor: Editor?
    @State private var next = ""
    @State private var error = false
    @FocusState private var writing: Bool
    private var linked: GardenTodo? { studio.todo(forSession: record.id) }

    private func edit(_ target: Editor) {
        next = (target == .todo ? linked?.nextStep : nil) ?? record.nextStep ?? ""
        editor = target
        error = false
        writing = true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            HStack(spacing: GardenSpace.label) {
                Text(linked != nil ? tr("本轮结果", "Result") : inDetail ? tr("进展", "Result") : tr("上轮", "Last")).foregroundStyle(GardenPalette(scheme).muted)
                    .help(record.task.isEmpty ? uiDuration(record.invested) : record.task)
                ForEach(FocusOutcome.allCases, id: \.self) { value in
                    Button {
                        error = !studio.changeSession(record.id) {
                            guard !$0.active else { return false }
                            $0.outcome = $0.outcome == value ? nil : value
                            return true
                        }
                    } label: {
                        Text(linked == nil ? value.title : value.linkedTitle).lineLimit(1).padding(.horizontal, GardenSpace.related).padding(.vertical, GardenSpace.label)
                            .foregroundStyle(record.outcome == value ? Color.white : Color.primary)
                            .background(record.outcome == value ? Color.moss : Color.secondary.opacity(0.1), in: Capsule())
                    }
                    .accessibilityIdentifier("outcome." + value.rawValue)
                    .accessibilityValue(record.outcome == value ? tr("已选择", "Selected") : "")
                }
                Spacer(minLength: 0)
                Button {
                    if editor == nil { edit(.journal) } else { editor = nil }
                } label: {
                    Label(tr("下一步", "Next"), systemImage: "pencil").labelStyle(.iconOnly)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }.help(tr("记下下一步", "Write the next step")).accessibilityIdentifier("outcome.next")
            }.font(.gardenMeta).buttonStyle(.plain)
            if let editor {
                GardenTextField(tr("下次从哪里继续？", "Next step"), text: $next)
                    .gardenField().focused($writing)
                    .onSubmit { save(editor) }.accessibilityIdentifier("outcome.text")
                HStack {
                    Button(tr("取消", "Cancel")) { self.editor = nil; error = false }
                    Spacer()
                    if editor == .journal {
                        Button(studio.sharesFocusRecords ? tr("保存到同步手记", "Save synced note") : tr("保存手记", "Save note")) {
                            save(.journal)
                        }.accessibilityIdentifier("outcome.save")
                    } else {
                        Text(tr("仅本机", "On this Mac")).foregroundStyle(GardenPalette(scheme).muted)
                        Button(linked == nil ? tr("留到下次", "Keep for later") : tr("更新待办", "Update to-do")) {
                            save(.todo)
                        }.disabled(linked == nil && record.task.trimmed.isEmpty && next.trimmed.isEmpty)
                            .accessibilityIdentifier("outcome.keep")
                    }
                }.font(.gardenDetail).buttonStyle(ActionStyle(secondary: true, compact: true))
            } else {
                HStack(spacing: GardenSpace.related) {
                    if let linked {
                        let done = linked.completedAt != nil
                        Label(linked.title, systemImage: done ? "checkmark.circle.fill" : "checklist")
                            .lineLimit(1).help(linked.title)
                        Spacer(minLength: 0)
                        if !done {
                            Button(tr("下一步", "Next")) { edit(.todo) }
                                .accessibilityIdentifier("outcome.step")
                        }
                        Button(done ? tr("重新打开", "Reopen") : tr("完成待办", "Complete to-do")) {
                            error = !studio.completeTodo(linked.id, done: !done)
                        }.accessibilityIdentifier("outcome.finishTodo")
                    } else {
                        Button { edit(.todo) } label: {
                            Label(tr("留到下次", "Keep for later"), systemImage: "checklist")
                        }.accessibilityIdentifier("outcome.step")
                    }
                }.font(.gardenDetail).buttonStyle(ActionStyle(secondary: true, compact: true)).controlSize(.small)
            }
            if error { Text(tr("未能保存，请重试", "Couldn't save. Try again.")).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning) }
        }
    }

    private func save(_ target: Editor) {
        switch target {
        case .todo:
            error = studio.keepTodo(sessionID: record.id, nextStep: next) == nil
        case .journal:
            error = !studio.changeSession(record.id) {
                guard !$0.active else { return false }
                $0.nextStep = next.trimmed.isEmpty ? nil : next.trimmed
                return true
            }
        }
        if !error { editor = nil }
    }
}

// Reuse the existing label or placeholder so confirming a save never shifts the card.
@MainActor private func clearConfirmation(_ saved: Binding<Bool>) async {
    guard saved.wrappedValue else { return }
    do { try await Task.sleep(for: .milliseconds(1600)) } catch { return }
    saved.wrappedValue = false
}

/// A key equivalent can arrive before an input method commits its selection.
/// Never force an editor to unmark partially composed text.
@MainActor enum FocusInput {
    // AppKit can detach the field editor and clear its marked range before
    // onSubmit runs. Keep the commit guarded for the rest of that event only.
    private static weak var marked: NSTextView?
    private static var committing = false

    static func changed(_ notification: Notification) {
        guard let editor = notification.object as? NSTextView else { return }
        if editor.hasMarkedText(), let window = editor.window, window === MenuPresentation.shared.window || window === NSApp?.keyWindow {
            marked = editor
        } else if editor === marked {
            marked = nil
            committing = true
            DispatchQueue.main.async { committing = false }
        }
    }

    static var composing: Bool {
        let responder = MenuPresentation.shared.window?.firstResponder
        // The waiting guide can prepare a message before AppKit has an application.
        if let editor = NSApp?.keyWindow?.firstResponder as? NSTextView, editor.hasMarkedText() { return true }
        return committing || marked?.hasMarkedText() == true || (responder as? NSTextView)?.hasMarkedText() == true
    }

    static func reset() {
        marked = nil
        committing = false
    }
}

struct RunningTask: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var studio: Studio
    let session: FocusSession
    @Binding var capture: String
    @Binding var titleDraft: String?
    @Binding var adding: Bool
    @State private var saved = false
    @State private var error = false
    @FocusState private var writing: Bool

    var body: some View {
        if adding || titleDraft != nil {
            HStack {
                if adding {
                    GardenTextField(tr("顺手记一件", "Quick to-do"), text: $capture)
                        .gardenField().focused($writing).onSubmit(save).accessibilityIdentifier("menu.captureText")
                } else {
                    // SwiftUI can read the outgoing field after Save or Cancel clears its draft.
                    let title = Binding(get: { titleDraft ?? "" }, set: { if titleDraft != nil { titleDraft = $0 } })
                    GardenTextField(tr("本轮任务", "Task"), text: title)
                        .gardenField().focused($writing).onSubmit(save).accessibilityIdentifier("menu.titleText")
                }
                Button(adding ? tr("记下", "Add") : tr("保存", "Save"), action: save)
                    .font(.gardenDetail.weight(.semibold)).fixedSize()
                    .foregroundStyle(GardenPalette(scheme).accent)
                    .disabled(adding && capture.trimmed.isEmpty).accessibilityIdentifier("menu.captureSave")
                Button(tr("取消", "Cancel")) {
                    if adding { capture = "" }
                    titleDraft = nil
                    adding = false
                    error = false
                }.accessibilityIdentifier("menu.captureCancel")
            }
            .frame(minHeight: GardenSurface.menu.controlHeight)
            if error { Text(tr("未能保存，请重试", "Couldn't save. Try again.")).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning) }
        } else {
            HStack {
                let label = studio.displayTitle(for: session)
                Button { titleDraft = session.task; writing = true } label: {
                    Label(label.isEmpty ? tr("补写本轮任务", "Add a task") : label, systemImage: "pencil")
                        .font(.gardenDetail.weight(.medium)).lineLimit(2)
                }.help(tr("编辑本轮标题", "Edit session title")).accessibilityIdentifier("menu.editTask")
                Spacer(minLength: 0)
                Button { saved = false; adding = true; writing = true } label: {
                    Label(saved ? tr("已记下", "Saved") : tr("记一件", "Add to-do"),
                          systemImage: saved ? "checkmark" : "plus")
                        .font(.gardenDetail.weight(.medium)).fixedSize()
                        .frame(minHeight: GardenSurface.menu.tapHeight).contentShape(Rectangle())
                }.foregroundStyle(GardenPalette(scheme).accent)
                    .accessibilityLabel(tr("记一件", "Add to-do"))
                    .task(id: saved) { await clearConfirmation($saved) }
                    .help(tr("记为待办，不打断本轮", "Save a to-do without interrupting this session"))
                    .accessibilityIdentifier("menu.capture")
            }
            .frame(minHeight: GardenSurface.menu.controlHeight)
            .onAppear { if !capture.isEmpty { adding = true } }
        }
        if let step = studio.todo(forSession: session.id)?.nextStep, !step.isEmpty {
            Text(step).lineLimit(2).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).muted).help(step)
        }
    }

    private func save() {
        guard !FocusInput.composing, studio.active?.id == session.id else { return }
        if adding {
            guard !capture.trimmed.isEmpty else { return }
            error = studio.addTodo(capture) == nil
            if !error { capture = ""; adding = false; saved = true }
        } else if let text = titleDraft {
            error = !studio.changeSession(session.id) { item in
                guard item.active else { return false }
                item.task = text.trimmed
                return true
            }
            if !error { titleDraft = nil }
        }
    }
}

/// One draft per popover. Navigating to another page must never submit it.
/// Changing the library/project invalidates the draft before it can be reused.
struct FocusDraft {
    var task = ""
    var seconds: Int?
    var countUp = false
    var todoID: String?
    var includeTitle = false
    var capture = ""
    var titleDraft: String?
    var capturing = false

    mutating func pick(_ item: GardenTodo?, text: String = "") {
        todoID = item?.id
        task = item == nil ? text : ""
        includeTitle = false
    }

    mutating func select(_ duration: Int?, up: Bool = false) {
        seconds = duration
        countUp = up
    }

    static func duration(_ input: String) -> Int? {
        guard let value = Int(input.trimmed), (1...1440).contains(value) else { return nil }
        return value * 60
    }

    static func label(_ seconds: Int) -> String {
        seconds % 60 == 0 ? "\(seconds / 60)" + tr(" 分钟", " min") : uiDuration(seconds)
    }
}

struct QuickFocus: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var studio: Studio
    @ObservedObject private var rest = CoffeeBreak.shared
    @ObservedObject private var language = AppLanguage.shared
    @Binding var draft: FocusDraft
    let scope: String
    var secondary: Bool
    let duration: () -> Void
    let todos: () -> Void
    @State private var error = ""
    @FocusState private var editing: Bool
    @State private var recent = false
    @State private var saved = false

    var body: some View {
        let normal = draft.seconds ?? studio.defaultTime
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            if let id = draft.todoID {
                if let item = studio.openTodos.first(where: { $0.id == id }) {
                    HStack {
                        VStack(alignment: .leading, spacing: GardenSpace.label) {
                            Text(tr("已选待办 · 尚未计时", "To-do selected · Timer not started"))
                                .font(.gardenMeta).foregroundStyle(GardenPalette(scheme).muted)
                                .accessibilityIdentifier("menu.todoSelected")
                            Label(item.title, systemImage: "checklist").lineLimit(1).help(item.title)
                            if !item.nextStep.isEmpty {
                                Text(tr("下一步 · ", "Next · ") + item.nextStep).font(.gardenMeta).lineLimit(2).help(item.nextStep)
                            }
                        }
                        Spacer(minLength: 0)
                        Button(action: todos) {
                            Text(tr("换一件", "Change"))
                                .frame(minHeight: GardenSurface.menu.tapHeight).contentShape(Rectangle())
                        }.font(.gardenDetail.weight(.medium)).foregroundStyle(GardenPalette(scheme).accent)
                            .fixedSize().accessibilityIdentifier("menu.changeTodo")
                        clear
                    }
                    Toggle(studio.sharesFocusRecords ? tr("标题也写入同步记录", "Include title in synced record")
                           : tr("标题也写入专注记录", "Use title in focus record"), isOn: $draft.includeTitle)
                        .font(.gardenDetail).toggleStyle(.checkbox).accessibilityIdentifier("menu.includeTitle")
                } else {
                    HStack {
                        Text(tr("这件待办已完成或移除", "To-do completed or removed")).font(.gardenMeta)
                        Spacer()
                        clear
                    }
                }
            } else {
                input
                if draft.task.isEmpty && recent {
                    let choices = studio.focusChoices
                    if !choices.isEmpty { suggestions(choices) }
                } else if !draft.task.isEmpty && studio.sharesFocusRecords {
                    Text(tr("开始后，标题会随专注记录同步。", "The title syncs when you start."))
                        .font(.gardenMeta).foregroundStyle(GardenPalette(scheme).muted)
                }
            }
            if !draft.capture.isEmpty {
                HStack {
                    Text(draft.capture).lineLimit(1)
                    Spacer()
                    Button(tr("存为待办", "Save to-do")) {
                        if studio.addTodo(draft.capture) != nil { draft.capture = "" }
                        else { error = tr("未能保存，请重试", "Couldn't save. Try again.") }
                    }
                    Button(tr("取消", "Cancel")) { draft.capture = "" }
                }.font(.gardenMeta)
            }
            HStack(spacing: GardenSpace.related) {
                Button(action: start) {
                    Text(startLabel(normal)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }.buttonStyle(ActionStyle(secondary: secondary)).accessibilityIdentifier("menu.start")
                Button(action: duration) {
                    Text(tr("改时长", "Duration"))
                }.buttonStyle(ActionStyle(secondary: true)).fixedSize().accessibilityIdentifier("menu.duration")
            }
            if !error.isEmpty { Text(error).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning) }
        }
    }

    private func startLabel(_ seconds: Int) -> String {
        if draft.countUp {
            return rest.isRunning ? tr("结束休息，开始正计时", "End break & start stopwatch")
                                  : tr("开始计时，手动结束", "Start stopwatch")
        }
        let action = rest.isRunning ? tr("结束休息，开始专注 ", "End break & focus for ") : tr("开始专注 ", "Focus for ")
        return action + FocusDraft.label(seconds)
    }

    private var clear: some View {
        Button {
            draft.pick(nil)
            recent = false
            error = ""
            saved = false
        } label: { Image(systemName: "xmark.circle.fill").frame(width: 28, height: 28).contentShape(Rectangle()) }
            .accessibilityLabel(tr("清空任务", "Clear task")).foregroundStyle(GardenPalette(scheme).muted)
            .accessibilityIdentifier("menu.clearTask")
    }

    private func toggleSuggestions() {
        guard draft.task.isEmpty, recent || !studio.focusChoices.isEmpty else { return }
        recent.toggle()
        saved = false
    }

    private func choose(_ choice: Studio.FocusChoice) {
        guard studio.active == nil, scope == studio.focusDraftScope else { return }
        draft.pick(choice.item, text: choice.value)
        error = ""
        editing = false
        recent = false
        saved = false
    }

    private func saveTodo() {
        guard studio.active == nil, scope == studio.focusDraftScope, draft.todoID == nil,
              !draft.task.trimmed.isEmpty else { return }
        guard !FocusInput.composing else { return }
        guard studio.addTodo(draft.task) != nil else {
            error = tr("未能保存，请重试", "Couldn't save. Try again.")
            return
        }
        draft.pick(nil)
        recent = false
        error = ""
        saved = true
    }

    private var input: some View {
        let prompt = saved ? tr("已记入待办", "To-do saved") : tr("这一轮做什么？（选填）", "What’s next? (optional)")
        return HStack(spacing: GardenSpace.related) {
            GardenTextField(prompt, text: $draft.task)
                .textFieldStyle(.plain).focused($editing)
                .accessibilityIdentifier("menu.task")
                .onSubmit {
                    if NSApp.currentEvent?.modifierFlags.contains(.command) == true { saveTodo() }
                    else { start() }
                }
                // Opening a popover may focus the field. Expand only on deliberate input.
                .simultaneousGesture(TapGesture().onEnded { toggleSuggestions() })
                .accessibilityAction(named: Text(recent ? tr("收起建议", "Hide suggestions") :
                    tr("显示最近任务", "Show recent tasks")), toggleSuggestions)
                .onChange(of: draft.task) { _, value in
                    if !value.isEmpty { saved = false; recent = false }
                }
            if !draft.task.isEmpty {
                Button(action: saveTodo) {
                    HStack(spacing: GardenSpace.label) {
                        Text(tr("只记下来", "Save only"))
                        Text("⌘↩").font(.gardenMeta).accessibilityHidden(true)
                    }.frame(minHeight: GardenSurface.menu.tapHeight).contentShape(Rectangle())
                }
                .font(.gardenDetail.weight(.medium)).fixedSize().foregroundStyle(GardenPalette(scheme).accent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(draft.task.trimmed.isEmpty)
                .help(tr("存为待办，不开始计时", "Save a to-do without starting the timer"))
                .accessibilityIdentifier("menu.saveTodo")
                clear
            } else if recent {
                Button(action: toggleSuggestions) {
                    Image(systemName: "chevron.up").font(.gardenDetail)
                        .frame(width: GardenSurface.menu.tapHeight, height: GardenSurface.menu.tapHeight)
                        .contentShape(Rectangle())
                }.accessibilityLabel(tr("收起建议", "Hide suggestions"))
                    .accessibilityIdentifier("menu.hideSuggestions")
            } else if let choice = studio.resumeChoice {
                Button { choose(choice) } label: {
                    Text(choice.label).frame(minHeight: GardenSurface.menu.tapHeight).contentShape(Rectangle())
                }.font(.gardenDetail.weight(.medium)).fixedSize().foregroundStyle(GardenPalette(scheme).accent)
                    .help(choice.value + tr(" · 确认后再开始计时", " · Start the timer separately"))
                    .accessibilityValue(choice.value)
                    .accessibilityHint(tr("仅选中，不开始计时", "Selects without starting the timer"))
                    .accessibilityIdentifier("menu.resumeTodo")
            }
        }
        .onDisappear { recent = false; saved = false }
        .task(id: saved) { await clearConfirmation($saved) }
        .gardenField(compound: true)
    }

    private func suggestions(_ choices: [Studio.FocusChoice]) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                Button {
                    choose(choice)
                } label: {
                    HStack {
                        Text(choice.label).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).muted).fixedSize()
                        Text(choice.value).lineLimit(1).truncationMode(.middle)
                    }.frame(maxWidth: .infinity, minHeight: GardenSurface.menu.tapHeight, alignment: .leading)
                        .contentShape(Rectangle())
                }.help(choice.value).accessibilityIdentifier(index == 0 ? "menu.continue" : "menu.recent.\(index)")
            }
        }.padding(.horizontal, GardenSpace.related)
    }

    private func start() {
        guard !FocusInput.composing, studio.active == nil, scope == studio.focusDraftScope else { return }
        let seconds = draft.seconds ?? studio.defaultTime
        let started: Bool
        if let id = draft.todoID {
            started = studio.startTodo(id, seconds: seconds, countUp: draft.countUp, includeTitle: draft.includeTitle)
        } else {
            started = studio.quickStart(seconds: seconds, task: draft.task, countUp: draft.countUp)
        }
        if started {
            draft.pick(nil)
            draft.select(nil)
            if rest.isRunning { rest.skip() }
        } else {
            error = tr("没有开始，任务已保留。请再试一次。", "Couldn't start. Your task was kept. Try again.")
        }
    }
}

extension Studio {
    var focusDraftScope: String {
        [systemLibraryID, data.identity?.key ?? "", data.spaceID ?? "", selected?.id ?? ""].joined(separator: "/")
    }
}

struct FocusDuration: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var studio: Studio
    @Binding var draft: FocusDraft
    var close: () -> Void
    @State private var minutes = ""
    @State private var invalid = false
    @State private var expanded = false

    var body: some View {
        let current = draft.seconds ?? studio.defaultTime
        let common = Array(Set([300, 1500, 3000, current])).sorted()
        let all = Set(FocusSession.presets + [60, current, studio.defaultTime])
        let other = all.subtracting(common).sorted()
        let extraColumns = other.contains { $0 >= 6000 } ? 2 : 4
        // A four-digit custom duration must fit without squeezing its neighbours.
        let columns = current >= 6000 ? 2 : common.count
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: GardenSpace.related), count: columns),
                  spacing: GardenSpace.related) {
            ForEach(common, id: \.self) { value in preset(value) }
        }
        if expanded {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: GardenSpace.related), count: extraColumns), spacing: GardenSpace.related) {
                ForEach(other, id: \.self) { value in preset(value) }
            }
        }
        Button { expanded.toggle() } label: {
            Label(expanded ? tr("收起", "Show less") : tr("其他时长", "Other durations"),
                  systemImage: expanded ? "chevron.up" : "chevron.down").frame(minHeight: 28)
        }.font(.gardenDetail).accessibilityIdentifier("menu.otherTimes")
        HStack {
            GardenTextField(tr("自定分钟数（1–1440）", "Minutes (1–1440)"), text: $minutes).gardenField()
                .accessibilityIdentifier("menu.minutes").onSubmit(apply)
            Button(tr("确定", "Apply"), action: apply).buttonStyle(ActionStyle(secondary: true, compact: true))
                .accessibilityIdentifier("menu.customStart")
        }
        if invalid {
            Text(tr("请填 1 到 1440 的整数。", "Enter a whole number from 1 to 1440."))
                .font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning)
        }
        if let last = studio.repeatTime, last != studio.defaultTime, !common.contains(last), !expanded || !other.contains(last) {
            Button(tr("和上次一样 · ", "Repeat · ") + FocusDraft.label(last)) { choose(last) }
                .accessibilityIdentifier("menu.repeat")
        }
        Button {
            draft.select(nil, up: true)
            close()
        } label: {
            Label(tr("正计时 · 最长 24 小时", "Stopwatch · 24 h max"), systemImage: "stopwatch")
        }.accessibilityIdentifier("menu.countUp")
    }

    private func preset(_ value: Int) -> some View {
        let selected = !draft.countUp && value == (draft.seconds ?? studio.defaultTime)
        return Button { choose(value) } label: {
            Text(FocusDraft.label(value)).lineLimit(2)
        }.buttonStyle(ActionStyle(secondary: !selected))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("menu.time.\(value)")
    }

    private func apply() {
        guard let seconds = FocusDraft.duration(minutes) else { invalid = true; return }
        choose(seconds)
    }

    private func choose(_ seconds: Int) {
        draft.select(seconds)
        close()
    }
}

extension Notification.Name {
    static let customFocus = Notification.Name("studio.shijing.customFocus")
}
#endif
