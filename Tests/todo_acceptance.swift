import Foundation
@testable import FocusGarden

/// Use a fresh, named test profile, a deterministic clock and no UI or network.
@main @MainActor enum TodoAcceptance {
    struct Failure: Error { let reason: String }

    static func check(_ passed: Bool, _ reason: String) throws {
        guard passed else { throw Failure(reason: reason) }
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, args[1] == "--profile", args[3] == "--library",
              let name = LibraryProfile.name, name.hasPrefix("qa-") else {
            throw Failure(reason: "Use --profile DIR --library qa-UNIQUE")
        }
        let fm = FileManager.default
        let root = URL(fileURLWithPath: args[2], isDirectory: true)
        try check(!fm.fileExists(atPath: root.path), "Expected a fresh profile")
        defer { LibraryProfile.defaults.removePersistentDomain(forName: "studio.profile." + name) }

        var clock = ClockSample(wall: 1_803_000_000, uptime: 60, boot: "todo-qa")
        func advance(_ seconds: Double) {
            clock.wall += seconds
            clock.uptime += seconds
        }
        let studio = Studio(directory: root, clock: { clock })
        studio.networkUp = false
        let original = try Data(contentsOf: studio.file)
        let legacy = try JSONDecoder().decode(LocalState.self, from: original)
        try check(legacy.todos == nil && studio.todos.isEmpty && !legacy.hasRecords, "Legacy library without a task list")
        let revision = studio.nearbyRevision
        try check(studio.addTodo(" \n ") == nil, "Reject blank task")
        guard let first = studio.addTodo("  local-title ", nextStep: " local-step\n") else {
            throw Failure(reason: "Create the first task")
        }
        try check(first.title == "local-title" && first.nextStep == "local-step" && first.projectID == nil &&
                  studio.openTodos == [first] && studio.data.hasRecords && studio.projects.isEmpty &&
                  studio.data.pending.isEmpty && studio.nearbyRevision == revision, "Local capture needs no project or sync")
        try check(studio.resumeChoice == nil && studio.focusChoices.first?.item == first, "Capture alone is not progress")
        try check(!studio.startTodo(first.id, seconds: 0, countUp: false, includeTitle: true) &&
                  studio.projects.isEmpty, "Invalid time must not create a project")

        // Block the actual atomic write without changing permissions or touching other stores.
        let backup = root.appendingPathComponent("before-failure.json")
        try fm.moveItem(at: studio.file, to: backup)
        try fm.createDirectory(at: studio.file, withIntermediateDirectories: false)
        try check(!studio.startTodo(first.id, seconds: 25, countUp: false, includeTitle: true) &&
                  studio.storageError != nil && studio.active == nil && studio.projects.isEmpty &&
                  studio.data.pending.isEmpty && studio.todos == [first], "No partial project, timer or link on write failure")
        try check(studio.addTodo("lost") == nil && !studio.editTodo(first.id, title: "lost", nextStep: "") &&
                  !studio.completeTodo(first.id, done: true) && !studio.deleteTodo(first.id) &&
                  studio.todos == [first], "Local mutations report a failed disk write")
        try fm.removeItem(at: studio.file)
        try fm.moveItem(at: backup, to: studio.file)
        try check(studio.startTodo(first.id, seconds: 25, countUp: false, includeTitle: false), "Retry after storage recovery")
        guard let session = studio.active, let project = studio.selected else { throw Failure(reason: "First task timer") }
        try check(session.task.isEmpty && session.projectID == project.id && session.duration == 25 &&
                  project.name == tr("日常", "Everyday") && studio.todo(forSession: session.id)?.projectID == project.id &&
                  studio.data.pending.count == 2 && studio.data.pending.first?.project == project &&
                  studio.data.pending.last?.session == session, "First project and anonymous session committed in order")
        let wire = try JSONEncoder().encode(studio.data.pending) + JSONEncoder().encode(studio.data.snapshot)
        for value in [first.id, first.title, first.nextStep, "todos", "sessionIDs"] {
            try check(wire.range(of: Data(value.utf8)) == nil, "Private task fields in shared data")
        }
        let disk = try JSONDecoder().decode(LocalState.self, from: Data(contentsOf: studio.file))
        try check(disk.todos?.first?.sessionIDs == [session.id] && disk.snapshot.sessions == [session],
                  "Link and live timer persisted together")
        print("PASS local capture, atomic start, write failures and privacy")

        advance(10)
        try check(studio.pause(session.id) && studio.resumeChoice == nil &&
                  studio.todoSeconds(first) == 0 && studio.todoSessions(first).isEmpty &&
                  studio.keepTodo(sessionID: session.id, nextStep: "later") == nil &&
                  !studio.startTodo(first.id, seconds: 60, countUp: false, includeTitle: true), "Paused timer remains active")
        let paused = studio.active
        let pausedQueue = studio.data.pending
        guard let captured = studio.addTodo("During focus") else { throw Failure(reason: "Add without leaving focus") }
        try check(captured.projectID == project.id && captured.sessionIDs.isEmpty &&
                  studio.completeTodo(captured.id, done: true) && studio.deleteTodo(captured.id) &&
                  studio.active == paused && studio.todo(forSession: session.id)?.id == first.id &&
                  studio.data.pending == pausedQueue, "Capturing another task cannot take over or resume the timer")
        advance(30)
        try check(studio.resume(session.id), "Resume")
        advance(50)
        try check(studio.settleDueSessions() == 1 && studio.settleDueSessions() == 0 &&
                  studio.todoSeconds(first) == 25 && studio.data.snapshot.rewards.count == 1, "Exact deadline without pauses")
        try check(studio.changeSession(session.id) {
            $0.outcome = .progress
            return $0.exclude(from: session.started + 2, until: session.started + 6)
        } && studio.todoSeconds(first) == 21, "Corrected credit")
        let history = studio.data.snapshot
        let pending = studio.data.pending
        try check(studio.keepTodo(sessionID: session.id, nextStep: " revised ")?.id == first.id &&
                  studio.todos.first?.nextStep == "revised" && studio.todos.count == 1, "Update linked task only")
        try check(studio.completeTodo(first.id, done: true) && studio.openTodos.isEmpty &&
                  !studio.startTodo(first.id, seconds: 20, countUp: false, includeTitle: true) &&
                  studio.completeTodo(first.id, done: false) && !studio.editTodo(first.id, title: " ", nextStep: "") &&
                  studio.editTodo(first.id, title: "visible-title", nextStep: "local-step") &&
                  studio.data.snapshot == history && studio.data.pending == pending, "Completion and edits preserve journal, outcome and reward")

        try check(studio.startTodo(first.id, seconds: 60, countUp: true, includeTitle: true), "Start another linked session")
        guard let second = studio.active else { throw Failure(reason: "Count-up timer") }
        advance(13)
        try check(second.stopwatch && second.task == "visible-title" && studio.todoSeconds(first) == 21 &&
                  studio.todoSessions(first).map(\.id) == [session.id], "Active time is excluded, title requires explicit consent")
        try check(studio.finish(second.id) && studio.todoSeconds(first) == 34 &&
                  studio.todoSessions(first).map(\.id) == [second.id, session.id], "Newest first with early credit")
        var repeated = studio.data
        repeated.todos?[0].sessionIDs.append(session.id)
        try check(studio.save(repeated) && studio.todoSeconds(first) == 34, "Duplicate links never double-count")
        print("PASS credited session history, completion, reopening and count-up")

        try check(studio.quickStart(seconds: 60, task: "visible-title"), "Regular quick start")
        guard let plain = studio.active else { throw Failure(reason: "No quick timer") }
        advance(7)
        try check(studio.finish(plain.id) && studio.todo(forSession: plain.id) == nil &&
                  studio.todoSeconds(first) == 34, "No inferred association by name")
        try check(studio.resumeChoice?.item?.id == first.id &&
                  studio.changeSession(plain.id) { $0.nextStep = "  Read again  "; return true },
                  "A later ordinary round does not replace task progress")
        guard let journal = studio.records.first(where: { $0.id == plain.id }),
              let earlier = studio.todoSessions(first).first else { throw Failure(reason: "Missing finished rounds") }
        try check(studio.setContinuation(journal, pinned: true) && studio.resumeChoice?.item == nil &&
                  studio.resumeChoice?.value == "Read again" && studio.setContinuation(journal, pinned: false),
                  "An explicitly pinned journal step takes priority without assigning a to-do")
        let plainHistory = studio.data.snapshot
        guard let other = studio.keepTodo(sessionID: plain.id, nextStep: " proofread ") else {
            throw Failure(reason: "Save task from history")
        }
        try check(other.id != first.id && other.title == "visible-title" && other.nextStep == "proofread" &&
                  studio.keepTodo(sessionID: plain.id, nextStep: "")?.nextStep == "" &&
                  studio.todoSeconds(other) == 7 && studio.data.snapshot == plainHistory, "Independent matching titles")
        try check(studio.editTodo(other.id, title: "写周报", nextStep: "核对渠道差异") &&
                  studio.editTodo(first.id, title: "旧任务", nextStep: "local-step") &&
                  studio.resumeChoice?.item?.id == other.id, "Use the latest credited end time, not edit order")
        try check(studio.setContinuation(earlier, pinned: true) && studio.resumeChoice?.item?.id == first.id &&
                  studio.focusChoices.filter { $0.item?.id == first.id }.count == 1, "Resume the earlier pinned to-do once")
        try check(studio.completeTodo(first.id, done: true) && studio.resumeChoice?.item?.id == other.id &&
                  !studio.focusChoices.contains { $0.value == earlier.task }, "Completed pins never reappear as text")
        try check(studio.setContinuation(earlier, pinned: false) && studio.completeTodo(first.id, done: false) &&
                  studio.editTodo(other.id, title: "写周报", nextStep: "先核对渠道差异"), "Restore open tasks")
        for title in ["寄样书", "补图例", "整理访谈"] {
            try check(studio.addTodo(title) != nil, "Capture after pausing work")
        }
        let choices = studio.focusChoices
        try check(studio.openTodos.firstIndex { $0.id == other.id } == 3 &&
                  studio.resumeChoice?.item?.nextStep == "先核对渠道差异" &&
                  choices.count == 3 && choices.first?.item?.id == other.id && choices.last?.value == "补图例",
                  "A fourth-place task keeps its step and leaves two suggestion slots for new captures")
        print("PASS latest credited work, fourth-place continuation and explicit project pins")
        try check(studio.quickStart(seconds: 60), "Untitled quick start")
        guard let untitled = studio.active else { throw Failure(reason: "No untitled timer") }
        try check(studio.finish(untitled.id) && studio.keepTodo(sessionID: untitled.id, nextStep: "  ") == nil &&
                  studio.keepTodo(sessionID: untitled.id, nextStep: " next ")?.title == "next", "Promote a nonempty next step")
        try check(studio.resumeChoice?.item?.id == other.id, "An immediately cancelled round earned no time")
        let beforeDelete = studio.data.snapshot
        try check(studio.deleteTodo(other.id) && studio.todo(forSession: plain.id) == nil &&
                  studio.todoSessions(other).isEmpty && studio.data.snapshot == beforeDelete, "Deleting a task keeps its sessions")
        try check(studio.resumeChoice?.item?.id == first.id, "Fall back to earlier work after deletion")

        let source = String(repeating: "e", count: 64)
        let queue = studio.data.pending
        guard let ai = studio.addTodo("check", sourceID: source, unassigned: true) else { throw Failure(reason: "AI action") }
        try check(ai.projectID == nil && studio.editTodo(ai.id, title: "edited", nextStep: "recheck") &&
                  studio.completeTodo(ai.id, done: true) && studio.addTodo("again", sourceID: source, unassigned: true)?.id == ai.id &&
                  studio.todos.first?.completedAt != nil && studio.todos.first?.title == "edited" &&
                  studio.todos.filter({ $0.sourceID == source }).count == 1 && studio.data.pending == queue,
                  "Duplicate AI source preserves user edits and completion")
        try check(studio.completeTodo(ai.id, done: false) && studio.openTodos.first?.id == ai.id &&
                  studio.create(name: "B", cat: "B", coat: .honey) && studio.openTodos.map(\.id) == [ai.id] &&
                  !studio.startTodo(first.id, seconds: 60, countUp: false, includeTitle: false), "Only unassigned tasks follow project changes")
        try check(studio.resumeChoice == nil, "Never resume an earlier project's task in a new project")
        try check(studio.startTodo(ai.id, seconds: 60, countUp: false, includeTitle: false), "Adopt project B")
        guard let active = studio.active else { throw Failure(reason: "No timer in B") }
        advance(4)
        try check(studio.todoSeconds(ai) == 0 && studio.todoSeconds(first) == 34 && studio.finish(active.id) &&
                  studio.todoSeconds(ai) == 4 && studio.todo(forSession: active.id)?.projectID == active.projectID, "Separate credit by task")
        try check(studio.resumeChoice?.item?.id == ai.id, "Resume adopted project B task")
        studio.select(project.id)
        try check(studio.resumeChoice?.item?.id == first.id, "Returning restores project A's earlier work")
        try check(!studio.openTodos.contains(where: { $0.id == ai.id }) && studio.openTodos.contains(where: { $0.id == first.id }),
                  "Adopted task stays with B")
        let after = try JSONEncoder().encode(studio.data.pending)
        for value in [ai.id, source, "recheck", "local-step"] {
            try check(after.range(of: Data(value.utf8)) == nil, "Source and private steps must stay local")
        }
        print("PASS manual capture, independent task identities and project scope")

        // Migrate an existing journal without inferring any links from its text.
        let oldRoot = root.appendingPathComponent("prior-version")
        try fm.createDirectory(at: oldRoot, withIntermediateDirectories: false)
        var old = studio.data
        old.todos = nil
        try JSONEncoder().encode(old).write(to: oldRoot.appendingPathComponent("studio.json"))
        let upgraded = Studio(directory: oldRoot, clock: { clock })
        upgraded.networkUp = false
        try check(upgraded.storageReady && upgraded.todos.isEmpty && upgraded.addTodo("visible-title")?.sessionIDs == [] &&
                  upgraded.data.snapshot == old.snapshot && upgraded.data.pending == old.pending,
                  "Existing journals upgrade without implicit tasks or changes to the sync queue")

        let reopened = Studio(directory: root, clock: { clock })
        reopened.networkUp = false
        try check(reopened.todos == studio.todos && reopened.resumeChoice?.item?.id == first.id && reopened.todoSeconds(first) == 34 &&
                  reopened.todo(forSession: active.id)?.id == ai.id, "Library reload")
        let originalState = reopened.data
        try reopened.archiveCurrent()
        var blank = LocalState()
        blank.spaceID = UUID().uuidString
        try check(reopened.save(blank) && reopened.todos.isEmpty && reopened.todoSeconds(first) == 0 &&
                  !reopened.completeTodo(ai.id, done: true) && reopened.addTodo("new", sourceID: source, unassigned: true)?.id != ai.id &&
                  reopened.todos.count == 1, "Independent source and task scopes after a library switch")
        try reopened.openArchive(originalState)
        try check(reopened.todos == studio.todos && reopened.todoSeconds(first) == 34 &&
                  reopened.todoSeconds(ai) == 4, "Original library restores its own tasks and links")
        print("PASS isolated library persistence and archive restoration")
    }
}
