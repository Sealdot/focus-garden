#if ACCEPTANCE && os(macOS)
import AppKit

/// Explicit opt-in smoke test. Does not list unrelated sessions or send a turn.
@MainActor enum StatusAcceptance {
    static func run(_ value: String) {
        guard let thread = UUID(uuidString: value), LibraryProfile.name?.hasPrefix("qa-") == true else { exit(2) }
        let link = StatusClient()
        let read: (StatusRequest) -> StatusResult = { op in
            var result: StatusResult?
            link.read(op) { result = $0 }
            while result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            return result!
        }
        guard case .turns(let rows) = read(.turn(thread: thread, turn: nil)), let row = rows.first, row.thread == thread
        else { print("FAIL local XPC turn"); exit(1) }
        print("PASS XPC Codex current turn", row.state)
        guard case .turns(let matched) = read(.turn(thread: thread, turn: row.id)), matched.first?.id == row.id
        else { print("FAIL turn mismatch"); exit(1) }
        if let prior = ProcessInfo.processInfo.environment["GARDEN_PRIOR_TURN"].flatMap(UUID.init(uuidString:)) {
            guard prior != row.id, case .turns(let earlier) = read(.turn(thread: thread, turn: prior)),
                  let old = earlier.first, old.thread == thread, old.id == prior, old.state == .done
            else { print("FAIL previous turn"); exit(1) }
            print("PASS independent completed turn in the same chat")
            // Replay only the pre-completion binding. All final state comes from
            // the real local service for this exact previously completed turn.
            let store = Studio(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            let desk = TaskDesk()
            var signals = 0
            desk.onReport = { signals += 1 }
            desk.begin(store)
            desk.select(CodexTurn(thread: thread, id: prior, started: old.started, state: .unconfirmed))
            let deadline = Date().addingTimeInterval(32)
            while signals == 0 && !desk.disconnected && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
            desk.openMenu()
            guard signals == 1 && desk.pending && desk.page == .review && desk.round?.turn == old
            else { print("FAIL real completion to desk"); exit(1) }
            desk.finish()
            print("PASS replayed binding -> live XPC completion -> one pending item -> review")
        }
        guard case .usage(let windows) = read(.usage) else { print("FAIL local XPC usage"); exit(1) }
        print("PASS exact turn and ChatGPT usage window count", windows.count)
        if ProcessInfo.processInfo.environment["GARDEN_WAITING_CHECK"] == "1" {
            guard case .context(let label) = read(.context(.codex, session: thread.uuidString.lowercased())),
                  label.scope.count == 64, !label.project.contains("/") else { print("FAIL task label"); exit(1) }
            print("PASS label sanitized, has project", !label.project.isEmpty, "has title", !label.title.isEmpty)
            guard case .offer(let offer) = read(.prepareChat) else { print("FAIL isolated chat eligibility"); exit(1) }
            print("PASS ephemeral chat eligible via XPC, no turn sent", offer.model)
        }
        link.close()
    }
}
#endif
