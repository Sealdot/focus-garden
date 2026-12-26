#if os(macOS)
import SwiftUI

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
    }

    /// The three slots are suggestions, never an implicit association by title.
    var focusChoices: [FocusChoice] {
        let pending = openTodos
        let history = records.filter { $0.projectID == selected?.id }
        let linked = Set(todos.flatMap(\.sessionIDs))
        var choices: [FocusChoice] = []
        func addText(_ text: String?, _ label: String) {
            guard choices.count < 3, let text = text?.trimmed, !text.isEmpty,
                  !choices.contains(where: { $0.item == nil && $0.value == text }) else { return }
            choices.append(FocusChoice(label: label, value: text))
        }
        func addTodo(_ item: GardenTodo, _ label: String) {
            guard !choices.contains(where: { $0.item?.id == item.id }) else { return }
            let text = item.nextStep.isEmpty ? item.title : item.title + " · " + item.nextStep
            choices.append(FocusChoice(label: label, value: text, item: item))
        }
        if let pinned = history.first(where: { $0.id == selected?.continuationSessionID }) {
            let label = tr("指定接续", "Pinned")
            if let item = pending.first(where: { $0.sessionIDs.contains(pinned.id) }) {
                addTodo(item, label)
            } else if !linked.contains(pinned.id) {
                addText((pinned.nextStep ?? "").trimmed.isEmpty ? pinned.task : pinned.nextStep, label)
            }
        }
        for item in pending {
            if choices.count == 3 { break }
            addTodo(item, tr("待办", "To-do"))
        }
        for item in history where !linked.contains(item.id) && item.id != selected?.continuationSessionID {
            if choices.count == 3 { break }
            if item.id == history.first?.id {
                addText(item.nextStep, tr("下一步", "Next"))
            }
            addText(item.task, tr("最近做过", "Recent"))
        }
        return choices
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
                Text(inDetail ? tr("进展", "Result") : tr("上轮", "Last")).foregroundStyle(.secondary)
                    .help(record.task.isEmpty ? uiDuration(record.invested) : record.task)
                ForEach(FocusOutcome.allCases, id: \.self) { value in
                    Button {
                        error = !studio.changeSession(record.id) {
                            guard !$0.active else { return false }
                            $0.outcome = $0.outcome == value ? nil : value
                            return true
                        }
                    } label: {
                        Text(linked != nil && value == .done ? tr("本轮完成", "Round done") : value.title).lineLimit(1).padding(.horizontal, GardenSpace.related).padding(.vertical, GardenSpace.label)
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
                        Text(tr("仅本机", "On this Mac")).foregroundStyle(.secondary)
                        Button(linked == nil ? tr("留到下次", "Keep for later") : tr("更新待办", "Update to-do")) {
                            save(.todo)
                        }.disabled(linked == nil && record.task.trimmed.isEmpty && next.trimmed.isEmpty)
                            .accessibilityIdentifier("outcome.keep")
                    }
                }.font(.gardenMeta).buttonStyle(ActionStyle(secondary: true, compact: true))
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
                        Button(done ? tr("重新打开", "Reopen") : tr("这件做完了", "Finish to-do")) {
                            error = !studio.completeTodo(linked.id, done: !done)
                        }.accessibilityIdentifier("outcome.finishTodo")
                    } else {
                        Button { edit(.todo) } label: {
                            Label(tr("留到下次", "Keep for later"), systemImage: "checklist")
                        }.accessibilityIdentifier("outcome.step")
                    }
                }.font(.gardenMeta).buttonStyle(ActionStyle(secondary: true, compact: true)).controlSize(.small)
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

struct RunningTask: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var studio: Studio
    let session: FocusSession
    @Binding var capture: String
    @State private var editing = false
    @State private var text = ""
    @State private var adding = false
    @State private var error = false
    @FocusState private var writing: Bool

    var body: some View {
        if adding || editing {
            HStack {
                if adding {
                    GardenTextField(tr("顺手记一件", "Quick to-do"), text: $capture)
                        .gardenField().focused($writing).onSubmit(save).accessibilityIdentifier("menu.captureText")
                } else {
                    GardenTextField(tr("本轮任务", "Task"), text: $text)
                        .gardenField().focused($writing).onSubmit(save)
                }
                Button(tr("保存", "Save"), action: save)
                    .disabled(adding && capture.trimmed.isEmpty).accessibilityIdentifier("menu.captureSave")
                Button(tr("取消", "Cancel")) {
                    if adding { capture = "" }
                    editing = false
                    adding = false
                    error = false
                }
            }
            if error { Text(tr("未能保存，请重试", "Couldn't save. Try again.")).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning) }
        } else {
            HStack {
                let item = studio.todo(forSession: session.id)
                let label = session.task.isEmpty ? item?.title ?? tr("补写本轮任务", "Add a task") : session.task
                Button { text = session.task; editing = true; writing = true } label: {
                    Label(label, systemImage: "pencil")
                        .font(.gardenDetail.weight(.medium)).lineLimit(2)
                }.help(tr("编辑本轮标题", "Edit session title")).accessibilityIdentifier("menu.editTask")
                Spacer(minLength: 0)
                Button { adding = true; writing = true } label: {
                    Label(tr("顺手记一件", "Quick to-do"), systemImage: "plus.circle")
                        .labelStyle(.iconOnly).frame(width: 28, height: 28).contentShape(Rectangle())
                }.help(tr("顺手记一件", "Quick to-do")).accessibilityIdentifier("menu.capture")
            }
            if let step = studio.todo(forSession: session.id)?.nextStep, !step.isEmpty {
                Text(step).lineLimit(2).font(.gardenMeta).foregroundStyle(.secondary).help(step)
            }
        }
    }

    private func save() {
        if adding {
            error = studio.addTodo(capture) == nil
            if !error { capture = ""; adding = false }
        } else {
            error = !studio.changeSession(session.id) { item in
                guard item.active else { return false }
                item.task = text.trimmed
                return true
            }
            if !error { editing = false }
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
                            Label(item.title, systemImage: "checklist").lineLimit(1).help(item.title)
                            if !item.nextStep.isEmpty {
                                Text(item.nextStep).font(.gardenMeta).lineLimit(2).help(item.nextStep)
                            }
                        }
                        Spacer(minLength: 0)
                        clear
                    }
                    Toggle(studio.sharesFocusRecords ? tr("标题也写入同步记录", "Include title in synced record")
                           : tr("标题也写入专注记录", "Use title in focus record"), isOn: $draft.includeTitle)
                        .font(.gardenMeta).toggleStyle(.checkbox).accessibilityIdentifier("menu.includeTitle")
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
                    suggestions
                } else if !draft.task.isEmpty && studio.sharesFocusRecords {
                    Text(tr("开始后，标题会随专注记录同步。", "The title syncs when you start."))
                        .font(.gardenMeta).foregroundStyle(.secondary)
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
                    Text(draft.countUp ? tr("开始计时，手动结束", "Start stopwatch") :
                         tr("开始专注 ", "Focus for ") + FocusDraft.label(normal))
                        .lineLimit(2)
                }.buttonStyle(ActionStyle(secondary: secondary)).accessibilityIdentifier("menu.start")
                Button(action: duration) {
                    Text(tr("改时长", "Duration"))
                }.buttonStyle(ActionStyle(secondary: true)).fixedSize().accessibilityIdentifier("menu.duration")
            }
            if !error.isEmpty { Text(error).font(.gardenMeta).foregroundStyle(GardenPalette(scheme).warning) }
        }
    }

    private var clear: some View {
        Button {
            draft.pick(nil)
            error = ""
            saved = false
        } label: { Image(systemName: "xmark.circle.fill").frame(width: 28, height: 28) }
            .accessibilityLabel(tr("清空任务", "Clear task")).foregroundStyle(.secondary)
            .accessibilityIdentifier("menu.clearTask")
    }

    private var input: some View {
        HStack(spacing: GardenSpace.related) {
            GardenTextField(saved ? tr("已记入我的待办", "Saved to My to-dos") :
                        tr("这一轮做什么？（选填）", "What will you focus on? (optional)"), text: $draft.task)
                .textFieldStyle(.plain).focused($editing)
                .accessibilityIdentifier("menu.task").onSubmit(start)
                // Opening a popover may focus the field. Expand only on deliberate input.
                .simultaneousGesture(TapGesture().onEnded {
                    if draft.task.isEmpty { recent = true; saved = false }
                })
                .onChange(of: draft.task) { _, value in if !value.isEmpty { saved = false } }
            if !draft.task.isEmpty {
                Button(tr("只记下来", "Save to-do")) {
                    guard scope == studio.focusDraftScope else { return }
                    if studio.addTodo(draft.task) != nil {
                        draft.pick(nil)
                        editing = false
                        recent = false
                        error = ""
                        saved = true
                    } else { error = tr("未能保存，请重试", "Couldn't save. Try again.") }
                }.font(.gardenMeta.weight(.medium)).fixedSize().disabled(draft.task.trimmed.isEmpty)
                    .accessibilityIdentifier("menu.saveTodo")
                clear
            } else {
                Button { recent.toggle(); editing = false; saved = false } label: {
                    Image(systemName: "checklist").frame(width: 28, height: 28)
                }.foregroundStyle(.secondary).help(tr("待办与最近任务", "To-dos & recent tasks"))
                    .accessibilityLabel(tr("待办与最近任务", "To-dos & recent tasks"))
                    .accessibilityIdentifier("menu.recent")
            }
        }
        .onDisappear { recent = false }
        .gardenField(compound: true)
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            ForEach(Array(studio.focusChoices.enumerated()), id: \.offset) { index, choice in
                Button {
                    draft.pick(choice.item, text: choice.value)
                    error = ""
                    editing = false
                    recent = false
                } label: {
                    HStack {
                        Text(choice.label).font(.gardenMeta).foregroundStyle(.secondary).fixedSize()
                        Text(choice.value).lineLimit(1).truncationMode(.middle)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.help(choice.value).accessibilityIdentifier(index == 0 ? "menu.continue" : "menu.recent.\(index)")
            }
            Button(action: todos) {
                Label(tr("我的待办", "My to-dos"), systemImage: "chevron.right")
                    .font(.gardenMeta.weight(.medium))
            }.accessibilityIdentifier("menu.allTodos")
        }.padding(.horizontal, GardenSpace.related)
    }

    private func start() {
        guard studio.active == nil, scope == studio.focusDraftScope else { return }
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
            if CoffeeBreak.shared.isRunning { CoffeeBreak.shared.skip() }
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
