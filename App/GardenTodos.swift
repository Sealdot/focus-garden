#if os(macOS)
import Foundation

private extension LocalState {
    // Keep edit order even for changes during the same clock tick.
    mutating func putTodo(_ todo: GardenTodo) {
        var items = todos ?? []
        items.removeAll { $0.id == todo.id }
        items.insert(todo, at: 0)
        todos = items
    }
}

@MainActor extension Studio {
    var todos: [GardenTodo] { data.todos ?? [] }

    var openTodos: [GardenTodo] {
        let projectID = selected?.id
        return todos.filter { $0.completedAt == nil && ($0.projectID == nil || $0.projectID == projectID) }
    }

    func todo(forSession id: String) -> GardenTodo? {
        todos.first { $0.sessionIDs.contains(id) }
    }

    /// Read the current library's records, including any later time corrections.
    /// A saved view value may predate another session or a switch of library.
    func todoSessions(_ todo: GardenTodo) -> [FocusSession] {
        guard let current = todos.first(where: { $0.id == todo.id }) else { return [] }
        var ids = Set(current.sessionIDs)
        return data.snapshot.sessions.filter {
            !$0.active && $0.ended != nil && $0.projectID == current.projectID && ids.remove($0.id) != nil
        }.sorted { ($0.ended ?? 0) > ($1.ended ?? 0) }
    }

    func todoSeconds(_ todo: GardenTodo) -> Int {
        todoSessions(todo).reduce(0) { $0 + $1.invested }
    }

    // A local edit must never enqueue a Change or modify the focus journal.
    private func saveTodo(_ item: GardenTodo) -> GardenTodo? {
        if todos.contains(item) { return item }
        var updated = item
        updated.updatedAt = now
        var next = data
        next.putTodo(updated)
        return save(next) ? updated : nil
    }

    @discardableResult
    func addTodo(_ title: String, nextStep: String = "", sourceID: String? = nil,
                 unassigned: Bool = false) -> GardenTodo? {
        if let sourceID {
            guard !sourceID.trimmed.isEmpty else { return nil }
            if let prior = todos.first(where: { $0.sourceID == sourceID }) { return prior }
        }
        let title = title.trimmed
        guard !title.isEmpty else { return nil }
        let time = now
        return saveTodo(GardenTodo(title: title, nextStep: nextStep.trimmed,
                                   projectID: unassigned ? nil : selected?.id,
                                   createdAt: time, updatedAt: time, sourceID: sourceID))
    }

    @discardableResult
    func editTodo(_ id: String, title: String, nextStep: String) -> Bool {
        let title = title.trimmed
        guard !title.isEmpty, var item = todos.first(where: { $0.id == id }) else { return false }
        item.title = title
        item.nextStep = nextStep.trimmed
        return saveTodo(item) != nil
    }

    @discardableResult
    func completeTodo(_ id: String, done: Bool) -> Bool {
        guard var item = todos.first(where: { $0.id == id }) else { return false }
        if (item.completedAt != nil) == done { return true }
        item.completedAt = done ? now : nil
        return saveTodo(item) != nil
    }

    @discardableResult
    func deleteTodo(_ id: String) -> Bool {
        guard todos.contains(where: { $0.id == id }) else { return false }
        var next = data
        next.todos?.removeAll { $0.id == id }
        return save(next)
    }

    @discardableResult
    func keepTodo(sessionID: String, nextStep: String) -> GardenTodo? {
        guard let session = data.snapshot.sessions.first(where: { $0.id == sessionID }),
              !session.active, session.ended != nil else { return nil }
        let step = nextStep.trimmed
        let task = session.task.trimmed
        if var item = todo(forSession: sessionID) {
            item.nextStep = task.isEmpty && step == item.title ? "" : step
            return saveTodo(item)
        }
        guard !task.isEmpty || !step.isEmpty else { return nil }
        let time = now
        return saveTodo(GardenTodo(title: task.isEmpty ? step : task, nextStep: task.isEmpty ? "" : step,
                                   projectID: session.projectID, sessionIDs: [sessionID],
                                   createdAt: time, updatedAt: time))
    }

    @discardableResult
    func startTodo(_ id: String, seconds: Int, countUp: Bool, includeTitle: Bool) -> Bool {
        guard var item = openTodos.first(where: { $0.id == id }) else { return false }
        let current = selected
        let cat = personalProject?.cat ?? ""
        let project = current ?? Project(name: tr("日常", "Everyday"),
                                         cat: cat.isEmpty ? tr("栗子", "Chestnut") : cat,
                                         coat: personalProject?.coat ?? .honey)
        return startSession(in: project, task: includeTitle ? item.title : "", tags: [],
                            duration: seconds, countUp: countUp) { next, session in
            if current == nil {
                let creation = Change(project: project)
                next.snapshot.apply(creation)
                next.pending.append(creation)
            }
            item.projectID = project.id
            item.sessionIDs.append(session.id)
            item.updatedAt = session.started
            next.putTodo(item)
        }
    }
}
#endif
