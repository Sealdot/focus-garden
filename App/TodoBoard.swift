#if os(macOS)
import SwiftUI

/// Each candidate is a single line. Use its position as identity so two equal
/// titles stay distinct. Nothing outside the selected line goes into a draft.
enum TodoImport {
    struct Line: Identifiable, Equatable {
        let id: Int
        let title: String
    }

    struct Preview {
        var lines = [Line]()
        var skipped = 0
    }

    static func lines(in text: String) -> [Line] {
        preview(in: text).lines
    }

    static func preview(in text: String) -> Preview {
        var result = Preview()
        let rows = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, raw) in rows.enumerated() {
            var title = String(raw).trimmed
            let number = title.prefix(while: \.isNumber)
            if let first = title.first, "-+*•".contains(first), title.dropFirst().first?.isWhitespace != false {
                title = String(title.dropFirst()).trimmed
            } else if !number.isEmpty, let marker = title.dropFirst(number.count).first,
                      ".)、".contains(marker), marker == "、" || title.dropFirst(number.count + 1).first?.isWhitespace != false {
                title = String(title.dropFirst(number.count + 1)).trimmed
            }
            if title.hasPrefix("[x]") || title.hasPrefix("[X]") || title.hasPrefix("[✓]") ||
                title.hasPrefix("☑") || title.hasPrefix("☑️") || title.hasPrefix("✅") || title.hasPrefix("✓") ||
                (title.hasPrefix("~~") && title.hasSuffix("~~")) {
                result.skipped += 1
                continue
            }
            if title.hasPrefix("[ ]") {
                title = String(title.dropFirst(3)).trimmed
            } else if title.hasPrefix("☐") || title.hasPrefix("□") {
                title = String(title.dropFirst()).trimmed
            }
            if !title.isEmpty { result.lines.append(Line(id: index, title: title)) }
        }
        return result
    }
}

@Observable final class TodoFlow {
    var quickTitle = ""
    var options = false
    var allProjects = true
    var savedLocally = false
    var hasDraft: Bool {
        switch page {
        case .add, .edit, .paste, .choose, .review: return true
        default: return !quickTitle.isEmpty
        }
    }

    enum Page: Hashable {
        case list, add, detail(String), edit(String), remove(String), paste, choose, review

        var title: String {
            switch self {
            case .list: return PawPage.todos.title
            case .add: return tr("新建待办", "New to-do")
            case .detail: return tr("待办详情", "To-do details")
            case .edit: return tr("编辑待办", "Edit to-do")
            case .remove: return tr("删除待办？", "Delete to-do?")
            case .paste: return tr("从文本导入", "Import from text")
            case .choose: return tr("选择一条", "Choose a line")
            case .review: return tr("确认内容", "Review text")
            }
        }
    }

    var page = Page.list
    var showDone = false
    var showOthers = false
    var undo: GardenTodo?
    var failed = false
    var title = ""
    var step = ""
    var pasted = ""
    var preview = TodoImport.Preview()
    var noLines = false
}

struct TodoBoard: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.colorScheme) private var scheme
    @Bindable var flow: TodoFlow
    let scope: String
    let pick: (GardenTodo) -> Void
    let useText: (String) -> Void
    let back: () -> Void

    var openRecord: ((String) -> Void)? = nil
    private var expanded: Bool { openRecord != nil }
    private typealias Page = TodoFlow.Page
    @FocusState private var writing: Bool

    private var tint: Color { GardenPalette(scheme).accent }
    private var muted: Color { GardenPalette(scheme).muted }
    private var warning: Color { GardenPalette(scheme).warning }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            if expanded {
                HStack {
                    if flow.page != .list {
                        Button(action: goBack) {
                            Label(tr("返回", "Back"), systemImage: "chevron.left")
                        }.foregroundStyle(tint).accessibilityIdentifier("todo.back")
                    }
                    Text(flow.page.title).font(.gardenTitle)
                    Spacer()
                    actions
                }.frame(minHeight: 32)
            } else {
                PawHeader(title: flow.page.title, identifier: "todo.back", back: goBack) { actions }
            }
            if flow.page == .list && flow.options {
                HStack {
                    Button { go(.paste) } label: {
                        Label(tr("从文本导入", "Import from text"), systemImage: "doc.on.clipboard")
                    }.accessibilityIdentifier("todo.import")
                    Spacer()
                    Button(tr("新建并写下一步", "Add with next step")) { edit(nil) }
                        .accessibilityIdentifier("todo.new")
                }.font(.gardenLink).foregroundStyle(tint).frame(minHeight: 28)
                Text(tr("待办只保存在这台 Mac，不会随专注记录同步。", "To-dos stay on this Mac and don’t sync with sessions."))
                    .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                Divider()
            }
            if let active = studio.active {
                HStack(spacing: GardenSpace.related) {
                    let label = active.phase == .paused ? tr("已暂停", "Paused") : tr("专注中", "Focusing")
                    let activeTitle = studio.displayTitle(for: active)
                    Text(activeTitle.isEmpty ? label : label + " · " + activeTitle).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(studio.menuClockCaption).monospacedDigit().fixedSize()
                }.font(.gardenDetail.weight(.medium)).foregroundStyle(tint)
                    .accessibilityElement(children: .combine).accessibilityIdentifier("todo.timer")
            }
            if flow.page == .list {
                HStack(spacing: GardenSpace.related) {
                    GardenTextField(tr("写下待办，回车添加", "New to-do · press Return"), text: $flow.quickTitle)
                        .gardenField().focused($writing)
                        .onAppear { writing = true }
                        .onSubmit { quickAdd() }.accessibilityIdentifier("todo.quickTitle")
                    if expanded { projectPicker }
                    Button(tr("添加", "Add")) { quickAdd() }
                        .buttonStyle(ActionStyle()).fixedSize(horizontal: true, vertical: false)
                        .disabled(flow.quickTitle.trimmed.isEmpty).accessibilityIdentifier("todo.quickAdd")
                }
            }
            if flow.savedLocally && !flow.failed && flow.undo == nil && !flow.options && flow.quickTitle.isEmpty {
                Label(tr("已保存到这台 Mac，待办不会同步。", "Saved on this Mac. To-dos don’t sync."), systemImage: "checkmark")
                    .font(.gardenDetail).foregroundStyle(muted)
                    .accessibilityIdentifier("todo.localReceipt")
                    .task {
                        do { try await Task.sleep(for: .seconds(5)) } catch { return }
                        flow.savedLocally = false
                    }
            }
            if flow.failed {
                Text(tr("未能保存更改，请重试。", "Couldn’t save changes. Try again."))
                    .font(.gardenDetail).foregroundStyle(warning)
            } else if let receipt = flow.undo {
                HStack {
                    Text((receipt.completedAt == nil ? tr("已完成 · ", "Completed · ") : tr("已重新打开 · ", "Reopened · ")) + receipt.title)
                        .lineLimit(1).foregroundStyle(muted)
                    Spacer(minLength: 4)
                    Button(tr("撤销", "Undo")) {
                        if studio.completeTodo(receipt.id, done: receipt.completedAt != nil) {
                            flow.undo = nil
                        } else { flow.failed = true }
                    }.foregroundStyle(tint).fixedSize().accessibilityIdentifier("todo.undo")
                }.font(.gardenDetail)
            }
            if expanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: GardenSpace.group) { content }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, GardenSpace.related)
                }.id(flow.page)
            } else {
                PawList(limit: PawLayout.listHeight - (flow.page == .list ? 86 : 0) - (flow.options ? 90 : 0) - (flow.failed || flow.undo != nil ? 36 : 0)) {
                    content
                }.id(flow.page)
                if flow.page == .list {
                    Divider()
                    Button { DesktopCompanion.shared.openWorkspace(.todos) } label: {
                        Label(tr("在工作室管理待办", "Manage to-dos in Studio"), systemImage: "arrow.up.right.square")
                            .frame(maxWidth: .infinity, minHeight: 28).contentShape(Rectangle())
                    }.font(.gardenLink).foregroundStyle(tint).accessibilityIdentifier("todo.studio")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .todoBack)) { _ in
            if !expanded { goBack() }
        }
    }

    @ViewBuilder private var actions: some View {
        switch flow.page {
        case .list:
            Button { flow.options.toggle() } label: {
                if expanded {
                    Label(tr("待办操作", "To-do actions"), systemImage: flow.options ? "chevron.up" : "chevron.down")
                        .font(.gardenLink).foregroundStyle(tint).frame(minHeight: 28).contentShape(Rectangle())
                } else {
                    Image(systemName: flow.options ? "ellipsis.circle.fill" : "ellipsis.circle")
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
            }.accessibilityIdentifier("todo.options").accessibilityLabel(tr("更多待办操作", "More to-do actions"))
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

    @ViewBuilder private var content: some View {
        switch flow.page {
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
    }

    private var unavailable: some View {
        Text(tr("找不到这条待办。", "This to-do is no longer available.")).foregroundStyle(muted)
    }

    private func todo(_ id: String) -> GardenTodo? {
        studio.todos.first { $0.id == id }
    }

    private func go(_ target: Page) {
        flow.failed = false
        flow.undo = nil
        if target == .list {
            flow.pasted = ""
            flow.preview = TodoImport.Preview()
            flow.noLines = false
            flow.title = ""
            flow.step = ""
        }
        flow.options = false
        flow.savedLocally = false
        flow.page = target
    }

    private func goBack() {
        if flow.options { flow.options = false; return }
        switch flow.page {
        case .list: back()
        case .edit(let id), .remove(let id): go(.detail(id))
        case .review: go(flow.preview.lines.count > 1 ? .choose : .paste)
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

    @ViewBuilder private var projectPicker: some View {
        if let selected = studio.selected, studio.projects.count > 1 {
            HStack(spacing: GardenSpace.label) {
                Text(expanded ? tr("添加到", "Add to") : tr("当前项目", "Project")).fixedSize()
                Menu {
                    ForEach(studio.projects) { option in
                        Button { studio.select(option.id) } label: {
                            if option.id == selected.id { Label(option.name, systemImage: "checkmark") }
                            else { Text(option.name) }
                        }
                    }
                } label: {
                    Label(selected.name, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                }.menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: expanded ? 112 : 192, alignment: .leading)
                    .disabled(studio.active != nil || !flow.quickTitle.isEmpty)
                    .help(tr("切换当前项目", "Change current project") + " · " + selected.name)
                    .accessibilityIdentifier("todo.project")
            }.font(.gardenDetail).foregroundStyle(muted).frame(minHeight: 28)
        }
    }

    @ViewBuilder private var list: some View {
        let open = studio.openTodos
        let all = studio.todos
        let others = all.filter { $0.completedAt == nil && !current($0) }
        let done = all.filter { $0.completedAt != nil }.sorted { ($0.completedAt ?? 0) > ($1.completedAt ?? 0) }
        if expanded {
            HStack {
                if studio.projects.count > 1 {
                    Menu {
                        Button(tr("全部项目", "All projects")) { flow.allProjects = true }
                        Button(tr("当前项目和未分配", "Current and unassigned")) { flow.allProjects = false }
                    } label: {
                        Label(flow.allProjects ? tr("全部项目", "All projects") : tr("当前项目和未分配", "Current and unassigned"),
                              systemImage: "line.3.horizontal.decrease")
                    }.menuStyle(.borderlessButton).fixedSize().accessibilityIdentifier("todo.scope")
                }
                Spacer()
                Picker(tr("状态", "Status"), selection: $flow.showDone) {
                    Text(tr("未完成", "Open")).tag(false)
                    Text(tr("已完成", "Completed")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 172).accessibilityIdentifier("todo.status")
            }.font(.gardenDetail).foregroundStyle(muted)
            let visible = (flow.showDone ? done : all.filter { $0.completedAt == nil }).filter { flow.allProjects || current($0) }
            if visible.isEmpty {
                VStack(spacing: GardenSpace.related) {
                    Image(systemName: flow.showDone ? "checkmark.circle" : "tray").font(.gardenTitle)
                    Text(flow.showDone ? tr("还没有已完成的待办", "No completed to-dos") : tr("在上方写下待办，回车添加", "Type a to-do above and press Return"))
                }.font(.gardenBody).foregroundStyle(muted).frame(maxWidth: .infinity, minHeight: 152)
            } else { rows(visible) }
        } else {
            projectPicker
            if all.isEmpty {
                VStack(spacing: GardenSpace.related) {
                    Image(systemName: "tray").font(.gardenQuestion).accessibilityHidden(true)
                    Text(tr("还没有待办", "No to-dos yet")).font(.gardenDetail)
                }.foregroundStyle(muted).frame(maxWidth: .infinity, minHeight: 54)
            } else if open.isEmpty {
                Text(tr("当前项目没有待办。", "No open to-dos here."))
                    .font(.gardenDetail).foregroundStyle(muted)
            }
            if !open.isEmpty { rows(open) }
            if !others.isEmpty {
                section(tr("其他项目", "Other projects"), others, $flow.showOthers, "todo.others")
            }
            if !done.isEmpty {
                section(tr("已完成", "Completed"), done, $flow.showDone, "todo.done")
            }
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
            ForEach(items) { item in
                row(item)
                if expanded { Divider() }
            }
        }
    }

    private func check(_ item: GardenTodo) -> some View {
        let done = item.completedAt != nil
        let label = done ? tr("重新打开", "Reopen") : tr("标为完成", "Mark complete")
        return Button {
            flow.savedLocally = false
            flow.failed = !studio.completeTodo(item.id, done: !done)
            if !flow.failed { flow.undo = item }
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
                    if expanded || item.projectID == nil || !current(item) || !item.sessionIDs.isEmpty {
                        HStack(spacing: GardenSpace.related) {
                            if expanded || item.projectID == nil || !current(item) { Text(project(item)).lineLimit(1) }
                            if !item.sessionIDs.isEmpty {
                                if let active = studio.active, item.sessionIDs.contains(active.id) {
                                    Text(tr("本轮专注", "In focus"))
                                } else {
                                    let sessions = studio.todoSessions(item)
                                    if expanded { Text(tr("\(sessions.count) 轮", sessions.count == 1 ? "1 session" : "\(sessions.count) sessions")) }
                                    Label(uiDuration(sessions.reduce(0) { $0 + $1.invested }), systemImage: "clock")
                                }
                            }
                        }.font(expanded ? .gardenDetail : .gardenMeta).foregroundStyle(muted).lineLimit(1)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.accessibilityIdentifier("todo.detail." + item.id)
            if expanded && !done && !current(item) && studio.active == nil && studio.projects.contains(where: { $0.id == item.projectID }) {
                Button(tr("查看详情", "Details")) { go(.detail(item.id)) }
                    .font(.gardenDetail).foregroundStyle(tint)
            } else if !done && current(item) && studio.active == nil {
                Button { pick(item) } label: {
                    Text(expanded ? tr("去专注", "Focus") : tr("选中", "Select")).font(.gardenDetail.weight(.medium))
                        .padding(.horizontal, GardenSpace.related).frame(minHeight: 28)
                        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: GardenRadius.small))
                }.foregroundStyle(tint).fixedSize().accessibilityIdentifier("todo.pick." + item.id)
                    .accessibilityHint(tr("仅选中，不开始计时", "Selects without starting the timer"))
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
            if expanded, studio.active == nil, let id = item.projectID, studio.projects.contains(where: { $0.id == id }) {
                Button(tr("切换到该项目", "Switch to this project")) { studio.select(id) }
                    .foregroundStyle(tint).accessibilityIdentifier("todo.switch")
            }
            Text(tr("切回原项目后可专注这条待办。", "Switch to the original project to focus on this to-do."))
                .font(.gardenDetail).foregroundStyle(muted)
        } else if studio.active != nil {
            Text(tr("本轮结束后可选择待办。", "Choose a to-do after this session."))
                .font(.gardenDetail).foregroundStyle(muted)
        } else {
            Button(expanded ? tr("去专注", "Focus") : tr("选中这条待办", "Select this to-do")) {
                go(.list)
                pick(item)
            }
                .buttonStyle(ActionStyle()).accessibilityIdentifier("todo.pick." + item.id)
                .accessibilityHint(tr("仅选中，不开始计时", "Selects without starting the timer"))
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
                Button { if let openRecord { openRecord(session.id) } else { DesktopCompanion.shared.openRecord(session.id) } } label: {
                    Label(tr("查看本轮手记", "Open session"), systemImage: "arrow.up.right.square")
                        .labelStyle(.iconOnly)
                        .frame(width: GardenSurface.menu.tapHeight, height: GardenSurface.menu.tapHeight)
                        .contentShape(Rectangle())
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

    private func quickAdd() {
        guard scope == studio.focusDraftScope, !flow.quickTitle.trimmed.isEmpty, !FocusInput.composing else { return }
        let first = studio.todos.isEmpty
        guard studio.addTodo(flow.quickTitle) != nil else { flow.failed = true; return }
        if expanded { flow.showDone = false }
        flow.quickTitle = ""
        flow.savedLocally = first
        flow.failed = false
        flow.undo = nil
        writing = true
    }

    private func edit(_ item: GardenTodo?) {
        flow.title = item?.title ?? flow.quickTitle
        flow.step = item?.nextStep ?? ""
        if let item { go(.edit(item.id)) } else { go(.add) }
    }

    private func save(_ id: String?) {
        guard scope == studio.focusDraftScope, !FocusInput.composing, !flow.title.trimmed.isEmpty else { return }
        if let id {
            if studio.editTodo(id, title: flow.title, nextStep: flow.step) { go(.detail(id)) }
            else { flow.failed = true }
        } else if studio.addTodo(flow.title, nextStep: flow.step) != nil {
            if expanded { flow.showDone = false }
            if flow.page == .add { flow.quickTitle = "" }
            go(.list)
        } else { flow.failed = true }
    }

    @ViewBuilder private func editor(_ id: String?) -> some View {
        GardenTextField(tr("要做什么？", "What needs doing?"), text: $flow.title, axis: .vertical)
            .gardenField().lineLimit(1...4)
            .focused($writing).onAppear { writing = true }
            .accessibilityIdentifier("todo.title").onSubmit { save(id) }
        GardenTextField(tr("下一步（选填）", "Next step (optional)"), text: $flow.step, axis: .vertical)
            .gardenField().lineLimit(1...4)
            .accessibilityIdentifier("todo.step").onSubmit { save(id) }
        Text(id == nil ? tr("待办仅保存在本机。", "To-dos are stored on this Mac.") :
                tr("修改待办不会改动专注记录。", "Editing a to-do leaves past sessions unchanged."))
            .font(.gardenDetail).foregroundStyle(muted)
        Button(tr("保存待办", "Save to-do")) { save(id) }
            .buttonStyle(ActionStyle()).disabled(flow.title.trimmed.isEmpty).accessibilityIdentifier("todo.save")
    }

    @ViewBuilder private func confirmRemoval(_ item: GardenTodo) -> some View {
        Text(verbatim: item.title).font(.gardenSection).lineLimit(3)
        Text(tr("删除后不能恢复，已有的专注记录和时长会保留。", "This can’t be undone. Session history and focus time are kept."))
            .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        HStack {
            Button(tr("取消", "Cancel"), action: goBack)
            Spacer()
            Button(tr("删除待办", "Delete to-do"), role: .destructive) {
                if studio.deleteTodo(item.id) { go(.list) } else { flow.failed = true }
            }.accessibilityIdentifier("todo.confirmDelete")
        }.buttonStyle(ActionStyle(secondary: true, compact: true))
    }

    @ViewBuilder private var paste: some View {
        Text(tr("粘贴纯文本或 Markdown 清单，每行一条。只取选中的一条，跳过已完成项。",
                "Paste plain text or Markdown, one item per line. Choose just one. Completed items are skipped."))
            .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        TextEditor(text: $flow.pasted)
            .scrollContentBackground(.hidden).frame(height: 132).gardenField()
            .focused($writing).onAppear { writing = true }
            .accessibilityLabel(tr("待预览的文本", "Text to preview")).accessibilityIdentifier("todo.paste")
            .onChange(of: flow.pasted) { _, _ in flow.noLines = false }
        if flow.noLines {
            if flow.preview.skipped > 0 { importSummary }
            Text(tr("没有未完成的条目，试试别的文本。", "No open items. Try pasting other text."))
                .font(.gardenDetail).foregroundStyle(warning)
        }
        Button(tr("预览并选一条", "Preview & choose one")) {
            flow.preview = TodoImport.preview(in: flow.pasted)
            flow.noLines = flow.preview.lines.isEmpty
            if flow.preview.lines.count == 1 { select(flow.preview.lines[0]) }
            else if !flow.preview.lines.isEmpty { go(.choose) }
        }.buttonStyle(ActionStyle()).disabled(flow.pasted.trimmed.isEmpty).accessibilityIdentifier("todo.preview")
    }

    private func select(_ line: TodoImport.Line) {
        flow.title = line.title
        flow.step = ""
        go(.review)
    }

    private var importSummary: some View {
        let count = flow.preview.lines.count
        let skipped = flow.preview.skipped
        return Text(tr("可选 \(count) 条 · 已跳过 \(skipped) 条已完成项", "\(count) available · Skipped \(skipped) completed"))
            .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("todo.importSummary")
    }

    @ViewBuilder private var chooser: some View {
        importSummary
        Text(tr("本次只取一条，其他行不会保存。", "Choose one. Other lines won’t be saved."))
            .font(.gardenDetail).foregroundStyle(muted)
        LazyVStack(alignment: .leading, spacing: GardenSpace.group) {
            ForEach(flow.preview.lines) { line in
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
        importSummary
        GardenTextField(tr("任务", "Task"), text: $flow.title, axis: .vertical)
            .gardenField().lineLimit(1...6).accessibilityIdentifier("todo.title")
        Text(tr("已选 1 条，其他行不会保存。", "1 selected. Other lines won’t be saved."))
            .font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        if studio.active == nil {
            Button(tr("只填入本轮", "Use for one session")) {
                let text = flow.title.trimmed
                go(.list)
                useText(text)
            }
                .buttonStyle(ActionStyle()).disabled(flow.title.trimmed.isEmpty).accessibilityIdentifier("todo.useText")
        }
        Button(tr("存为本机待办", "Save as a local to-do")) { save(nil) }
            .buttonStyle(ActionStyle(secondary: true, compact: true)).disabled(flow.title.trimmed.isEmpty).accessibilityIdentifier("todo.save")
    }
}
#endif
