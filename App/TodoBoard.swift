#if os(macOS)
import SwiftUI

/// Each candidate is a single line. Use its position as identity so two equal
/// titles stay distinct. Nothing outside the selected line goes into a draft.
enum TodoImport {
    struct Line: Identifiable, Equatable {
        let id: Int
        let title: String
    }

    static func lines(in text: String) -> [Line] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .enumerated().compactMap { index, raw in
                var title = String(raw).trimmed
                let number = title.prefix(while: \.isNumber)
                if let first = title.first, "-+*•".contains(first), title.dropFirst().first?.isWhitespace != false {
                    title = String(title.dropFirst()).trimmed
                } else if !number.isEmpty, let marker = title.dropFirst(number.count).first,
                          ".)、".contains(marker), marker == "、" || title.dropFirst(number.count + 1).first?.isWhitespace != false {
                    title = String(title.dropFirst(number.count + 1)).trimmed
                }
                if title.hasPrefix("[x]") || title.hasPrefix("[X]") || title.hasPrefix("[✓]") ||
                    title.hasPrefix("☑") || title.hasPrefix("✅") || title.hasPrefix("✓") ||
                    (title.hasPrefix("~~") && title.hasSuffix("~~")) { return nil }
                if title.hasPrefix("[ ]") {
                    title = String(title.dropFirst(3)).trimmed
                } else if title.hasPrefix("☐") || title.hasPrefix("□") {
                    title = String(title.dropFirst()).trimmed
                }
                return title.isEmpty ? nil : Line(id: index, title: title)
            }
    }
}

struct TodoBoard: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.colorScheme) private var scheme
    let pick: (GardenTodo) -> Void
    let useText: (String) -> Void
    let back: () -> Void

    private enum Page: Hashable {
        case list, add, detail(String), edit(String), remove(String), paste, choose, review

        var title: String {
            switch self {
            case .list: return PawPage.todos.title
            case .add: return tr("新建待办", "New to-do")
            case .detail: return tr("待办详情", "To-do details")
            case .edit: return tr("编辑待办", "Edit to-do")
            case .remove: return tr("删除待办？", "Delete to-do?")
            case .paste: return tr("粘贴文本", "Paste text")
            case .choose: return tr("选择一条", "Choose a line")
            case .review: return tr("确认内容", "Review text")
            }
        }
    }

    @State private var page = Page.list
    @State private var showDone = false
    @State private var showOthers = false
    @State private var undo: GardenTodo?
    @State private var failed = false
    @State private var title = ""
    @State private var step = ""
    @State private var pasted = ""
    @State private var preview = [TodoImport.Line]()
    @State private var noLines = false
    @FocusState private var writing: Bool

    private var tint: Color { GardenPalette(scheme).accent }
    private var muted: Color { GardenPalette(scheme).muted }
    private var warning: Color { GardenPalette(scheme).warning }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            PawHeader(title: page.title, identifier: "todo.back", back: goBack) {
                switch page {
                case .list:
                    Button { go(.paste) } label: {
                        Label(tr("粘贴", "Paste"), systemImage: "doc.on.clipboard")
                    }.accessibilityIdentifier("todo.import")
                    Button { edit(nil) } label: {
                        Label(tr("新建", "New"), systemImage: "plus")
                    }.accessibilityIdentifier("todo.new")
                case .detail(let id):
                    if let item = todo(id) {
                        Button(tr("编辑", "Edit")) { edit(item) }.accessibilityIdentifier("todo.edit")
                        Button { go(.remove(id)) } label: {
                            Image(systemName: "trash").frame(width: 28, height: 28)
                        }.accessibilityLabel(tr("删除待办", "Delete to-do")).accessibilityIdentifier("todo.delete")
                    }
                default: EmptyView()
                }
            }
            if let active = studio.active {
                HStack(spacing: GardenSpace.related) {
                    let label = active.phase == .paused ? tr("已暂停", "Paused") : tr("专注中", "Focusing")
                    let title = studio.displayTitle(for: active)
                    Text(title.isEmpty ? label : label + " · " + title).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(studio.menuClockCaption).monospacedDigit().fixedSize()
                }.font(.gardenDetail.weight(.medium)).foregroundStyle(tint)
                    .accessibilityElement(children: .combine).accessibilityIdentifier("todo.timer")
            }
            if failed {
                Text(tr("未能保存更改，请重试。", "Couldn’t save changes. Try again."))
                    .font(.gardenDetail).foregroundStyle(warning)
            } else if let undo {
                HStack {
                    Text((undo.completedAt == nil ? tr("已完成 · ", "Completed · ") : tr("已重新打开 · ", "Reopened · ")) + undo.title)
                        .lineLimit(1).foregroundStyle(muted)
                    Spacer(minLength: 4)
                    Button(tr("撤销", "Undo")) {
                        if studio.completeTodo(undo.id, done: undo.completedAt != nil) {
                            self.undo = nil
                        } else { failed = true }
                    }.foregroundStyle(tint).fixedSize().accessibilityIdentifier("todo.undo")
                }.font(.gardenDetail)
            }
            PawList(limit: failed || undo != nil ? 352 : 388) {
                switch page {
                case .list: list
                case .detail(let id):
                    if let item = todo(id) { detail(item) } else { unavailable }
                case .add: editor(nil)
                case .edit(let id): editor(id)
                case .remove(let id):
                    if let item = todo(id) { confirmRemoval(item) } else { unavailable }
                case .paste: paste
                case .choose: chooser
                case .review: review
                }
            }.id(page)
        }
        .onReceive(NotificationCenter.default.publisher(for: .todoBack)) { _ in goBack() }
    }

    private var unavailable: some View {
        Text(tr("找不到这条待办。", "This to-do is no longer available.")).foregroundStyle(muted)
    }

    private func todo(_ id: String) -> GardenTodo? {
        studio.todos.first { $0.id == id }
    }

    private func go(_ target: Page) {
        failed = false
        undo = nil
        if target == .list {
            pasted = ""
            preview = []
            noLines = false
            title = ""
            step = ""
        }
        page = target
    }

    private func goBack() {
        switch page {
        case .list: back()
        case .edit(let id), .remove(let id): go(.detail(id))
        case .review: go(preview.count > 1 ? .choose : .paste)
        case .choose: go(.paste)
        default: go(.list)
        }
    }

    private func current(_ todo: GardenTodo) -> Bool {
        todo.projectID == nil || todo.projectID == studio.selected?.id
    }

    private func project(_ todo: GardenTodo) -> String {
        guard let id = todo.projectID else { return tr("未分配", "Unassigned") }
        return studio.projects.first(where: { $0.id == id })?.name ?? tr("原项目不可用", "Project unavailable")
    }

    @ViewBuilder private var list: some View {
        let open = studio.openTodos
        let all = studio.todos
        let others = all.filter { $0.completedAt == nil && !current($0) }
        let done = all.filter { $0.completedAt != nil }.sorted { ($0.completedAt ?? 0) > ($1.completedAt ?? 0) }
        HStack {
            if let selected = studio.selected {
                Label(selected.name, systemImage: "folder").lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Text(tr("仅本机", "On this Mac")).fixedSize()
        }.font(.gardenMeta).foregroundStyle(muted)
        if open.isEmpty {
            Text(all.isEmpty ? tr("记下想做的事，准备好再专注。", "Add a to-do and focus when you’re ready.") :
                    tr("当前项目没有待办。", "No open to-dos here."))
                .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }
        if !open.isEmpty { rows(open) }
        if !others.isEmpty {
            section(tr("其他项目", "Other projects"), others, $showOthers, "todo.others")
        }
        if !done.isEmpty {
            section(tr("已完成", "Completed"), done, $showDone, "todo.done")
        }
    }

    @ViewBuilder private func section(_ label: String, _ items: [GardenTodo], _ expanded: Binding<Bool>, _ id: String) -> some View {
        Divider()
        Button { expanded.wrappedValue.toggle() } label: {
            HStack {
                Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right").frame(width: 14)
                Text(label + " · \(items.count)")
                Spacer()
            }.frame(minHeight: 28).contentShape(Rectangle())
        }.foregroundStyle(muted).font(.gardenDetail).accessibilityIdentifier(id)
        if expanded.wrappedValue {
            rows(items)
        }
    }

    private func rows(_ items: [GardenTodo]) -> some View {
        LazyVStack(alignment: .leading, spacing: GardenSpace.group) {
            ForEach(items) { row($0) }
        }
    }

    private func check(_ item: GardenTodo) -> some View {
        let done = item.completedAt != nil
        let label = done ? tr("重新打开", "Reopen") : tr("标为完成", "Mark complete")
        return Button {
            failed = !studio.completeTodo(item.id, done: !done)
            if !failed { undo = item }
        } label: {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17)).foregroundStyle(tint)
                .frame(width: 26, height: 28).contentShape(Rectangle())
        }.help(label).accessibilityLabel(label + " · " + item.title).accessibilityIdentifier("todo.check." + item.id)
    }

    private func row(_ item: GardenTodo) -> some View {
        let done = item.completedAt != nil
        return HStack(spacing: GardenSpace.related) {
            check(item)
            Button { go(.detail(item.id)) } label: {
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    Text(verbatim: item.title).fontWeight(.medium).strikethrough(done).lineLimit(2)
                    if !done, !item.nextStep.isEmpty {
                        Text(tr("下一步 · ", "Next · ") + item.nextStep).lineLimit(1).font(.gardenDetail).foregroundStyle(muted)
                    }
                    if item.projectID == nil || !current(item) || !item.sessionIDs.isEmpty {
                        HStack(spacing: GardenSpace.related) {
                            if item.projectID == nil || !current(item) { Text(project(item)).lineLimit(1) }
                            if !item.sessionIDs.isEmpty {
                                if let active = studio.active, item.sessionIDs.contains(active.id) {
                                    Text(tr("本轮专注", "In focus"))
                                } else {
                                    Label(uiDuration(studio.todoSeconds(item)), systemImage: "clock")
                                }
                            }
                        }.font(.gardenMeta).foregroundStyle(muted).lineLimit(1)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.accessibilityIdentifier("todo.detail." + item.id)
            if !done && current(item) && studio.active == nil {
                Button { pick(item) } label: {
                    Text(tr("去专注", "Focus")).font(.gardenDetail.weight(.medium))
                        .padding(.horizontal, GardenSpace.related).frame(minHeight: 28)
                        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: GardenRadius.small))
                }.foregroundStyle(tint).fixedSize().accessibilityIdentifier("todo.pick." + item.id)
            }
        }
    }

    @ViewBuilder private func detail(_ item: GardenTodo) -> some View {
        let sessions = studio.todoSessions(item)
        HStack(alignment: .top, spacing: GardenSpace.related) {
            check(item)
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                Text(verbatim: item.title).font(.gardenSection).fixedSize(horizontal: false, vertical: true)
                Text(project(item)).font(.gardenMeta).foregroundStyle(muted)
                if !item.nextStep.isEmpty {
                    Text(tr("下一步 · ", "Next · ") + item.nextStep).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if item.completedAt != nil {
            Text(tr("已完成，点勾可重新打开。", "Completed. Click the checkmark to reopen."))
                .font(.gardenDetail).foregroundStyle(muted)
        } else if !current(item) {
            Text(tr("切回原项目后可专注这条待办。", "Switch to the original project to focus on this to-do."))
                .font(.gardenDetail).foregroundStyle(muted)
        } else if studio.active != nil {
            Text(tr("本轮结束后可选择待办。", "Choose a to-do after this session."))
                .font(.gardenDetail).foregroundStyle(muted)
        } else {
            Button(tr("用这条待办专注", "Focus on this to-do")) { pick(item) }
                .buttonStyle(ActionStyle()).accessibilityIdentifier("todo.pick." + item.id)
        }
        Divider()
        HStack {
            Text(tr("专注记录 · ", "Sessions · ") + String(sessions.count)).fontWeight(.medium)
            Spacer()
            Text(uiDuration(sessions.reduce(0) { $0 + $1.invested })).monospacedDigit().foregroundStyle(muted)
        }.accessibilityIdentifier("todo.history")
        if !sessions.isEmpty {
            // Keep historical notes out of the initial layout of the small popover.
            LazyVStack(alignment: .leading, spacing: GardenSpace.group) {
                ForEach(sessions) { sessionRow($0, for: item) }
            }
        }
    }

    private func sessionRow(_ session: FocusSession, for item: GardenTodo) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            HStack {
                Text(Date(timeIntervalSince1970: session.started), format: .dateTime.year().month().day().hour().minute())
                Spacer(minLength: 2)
                if let outcome = session.outcome { Text(outcome.linkedTitle) }
                Text(uiDuration(session.invested)).monospacedDigit()
                Button { DesktopCompanion.shared.openRecord(session.id) } label: {
                    Label(tr("查看本轮手记", "Open session"), systemImage: "arrow.up.right.square")
                        .labelStyle(.iconOnly).frame(width: 22, height: 22)
                }.help(tr("查看本轮手记", "Open session")).accessibilityIdentifier("todo.record." + session.id)
            }.font(.gardenMeta).foregroundStyle(muted)
            if !session.task.isEmpty, session.task != item.title {
                Text(verbatim: session.task).fontWeight(.medium)
            }
            if !session.note.isEmpty { Text(verbatim: session.note) }
            // The latest update usually doubles as the session note.
            let entries = session.entries ?? []
            let more = entries.dropLast(entries.last?.text == session.note ? 1 : 0)
            if !more.isEmpty {
                DisclosureGroup(tr("更多进展 · ", "More updates · ") + String(more.count)) {
                    ForEach(more) { entry in
                        HStack(alignment: .firstTextBaseline) {
                            Text(Date(timeIntervalSince1970: entry.created), format: .dateTime.hour().minute())
                                .font(.gardenMeta).foregroundStyle(muted).fixedSize()
                            Text(verbatim: entry.text).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            if let next = session.nextStep, !next.isEmpty {
                Text(tr("当时的下一步 · ", "Next step · ") + next).foregroundStyle(muted)
            }
        }.font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
    }

    private func edit(_ item: GardenTodo?) {
        title = item?.title ?? ""
        step = item?.nextStep ?? ""
        if let item { go(.edit(item.id)) } else { go(.add) }
    }

    private func save(_ id: String?) {
        guard !title.trimmed.isEmpty else { return }
        if let id {
            if studio.editTodo(id, title: title, nextStep: step) { go(.detail(id)) }
            else { failed = true }
        } else if studio.addTodo(title, nextStep: step) != nil {
            go(.list)
        } else { failed = true }
    }

    @ViewBuilder private func editor(_ id: String?) -> some View {
        GardenTextField(tr("要做什么？", "What needs doing?"), text: $title, axis: .vertical)
            .gardenField().lineLimit(1...4)
            .focused($writing).onAppear { writing = true }
            .accessibilityIdentifier("todo.title").onSubmit { save(id) }
        GardenTextField(tr("下一步（选填）", "Next step (optional)"), text: $step, axis: .vertical)
            .gardenField().lineLimit(1...4)
            .accessibilityIdentifier("todo.step").onSubmit { save(id) }
        Text(id == nil ? tr("待办仅保存在本机。", "To-dos are stored on this Mac.") :
                tr("修改待办不会改动专注记录。", "Editing a to-do leaves past sessions unchanged."))
            .font(.gardenDetail).foregroundStyle(muted)
        Button(tr("保存待办", "Save to-do")) { save(id) }
            .buttonStyle(ActionStyle()).disabled(title.trimmed.isEmpty).accessibilityIdentifier("todo.save")
    }

    @ViewBuilder private func confirmRemoval(_ item: GardenTodo) -> some View {
        Text(verbatim: item.title).font(.gardenSection).lineLimit(3)
        Text(tr("删除后不能恢复，已有的专注记录和时长会保留。", "This can’t be undone. Session history and focus time are kept."))
            .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        HStack {
            Button(tr("取消", "Cancel"), action: goBack)
            Spacer()
            Button(tr("删除待办", "Delete to-do"), role: .destructive) {
                if studio.deleteTodo(item.id) { go(.list) } else { failed = true }
            }.accessibilityIdentifier("todo.confirmDelete")
        }.buttonStyle(ActionStyle(secondary: true, compact: true))
    }

    @ViewBuilder private var paste: some View {
        Text(tr("每行一条，支持纯文本和 Markdown 清单。预览会跳过已勾选项。",
                "Paste plain text or a Markdown list, one item per line. Checked items are skipped."))
            .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        TextEditor(text: $pasted)
            .scrollContentBackground(.hidden).frame(height: 132).gardenField()
            .focused($writing).onAppear { writing = true }
            .accessibilityLabel(tr("待预览的文本", "Text to preview")).accessibilityIdentifier("todo.paste")
            .onChange(of: pasted) { _, _ in noLines = false }
        if noLines {
            Text(tr("没有未完成的条目，试试别的文本。", "No open items. Try pasting other text."))
                .font(.gardenDetail).foregroundStyle(warning)
        }
        Button(tr("预览", "Preview")) {
            preview = TodoImport.lines(in: pasted)
            noLines = preview.isEmpty
            if preview.count == 1 { select(preview[0]) }
            else if !preview.isEmpty { go(.choose) }
        }.buttonStyle(ActionStyle()).disabled(pasted.trimmed.isEmpty).accessibilityIdentifier("todo.preview")
    }

    private func select(_ line: TodoImport.Line) {
        title = line.title
        step = ""
        go(.review)
    }

    private var chooser: some View {
        LazyVStack(alignment: .leading, spacing: GardenSpace.group) {
            ForEach(preview) { line in
                Button { select(line) } label: {
                    HStack {
                        Text(String(line.id + 1)).font(.gardenMeta.monospacedDigit()).foregroundStyle(muted)
                        Text(verbatim: line.title).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(muted)
                    }.frame(minHeight: 28).contentShape(Rectangle())
                }.accessibilityIdentifier("todo.line.\(line.id)")
            }
        }
    }

    @ViewBuilder private var review: some View {
        GardenTextField(tr("任务", "Task"), text: $title, axis: .vertical)
            .gardenField().lineLimit(1...6).accessibilityIdentifier("todo.title")
        Text(tr("只使用上方这条文字，其他行不会保存。", "Only this text is used. Other lines aren’t saved."))
            .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        if studio.active == nil {
            Button(tr("只填入本轮", "Use for one session")) { useText(title.trimmed) }
                .buttonStyle(ActionStyle()).disabled(title.trimmed.isEmpty).accessibilityIdentifier("todo.useText")
        }
        Button(tr("存为本机待办", "Save as a local to-do")) { save(nil) }
            .buttonStyle(ActionStyle(secondary: true, compact: true)).disabled(title.trimmed.isEmpty).accessibilityIdentifier("todo.save")
    }
}
#endif
