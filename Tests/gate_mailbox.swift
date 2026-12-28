import Foundation

/// Compile with MacStatus/StatusAPI.swift and MacStatus/TaskMailbox.swift.
/// Requires a fresh fixture directory, never the live XPC mailbox.
@main struct MailboxFixture {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        precondition(root.lastPathComponent.hasPrefix("test-gate-"))
        let box = TaskMailbox(directory: root)
        let now = Date().timeIntervalSince1970
        let rows = try box.exchange(GatePolicy(issued: now), now: now)
        precondition(rows.count == 3 && rows.allSatisfy { $0.valid && $0.pending })
        precondition(rows.map(\.tool) == [.codex, .devin, .antigravity])
        precondition(rows[0].scope != rows[2].scope)
        precondition(rows[0].project == "星河 3.2.5" && rows[0].detail == .init(work: .compile, configuration: .release, platform: .mac))
        precondition(rows[1].detail == nil && rows[2].detail == nil)
        let grants = rows.prefix(2).map { GatePolicy.Grant(id: $0.id, scope: $0.scope, until: now + 7) }
        let policy = GatePolicy(issued: now, grants: grants, returned: [rows[1].id])
        let encoded = try JSONEncoder().encode(StatusRequest.gate(policy))
        guard case let .gate(readBack) = try JSONDecoder().decode(StatusRequest.self, from: encoded)
            else { fatalError("bad request") }
        let result = try box.exchange(readBack, now: now)
        let encodedReply = try JSONEncoder().encode(StatusResult.jobs(result))
        guard case let .jobs(jobs) = try JSONDecoder().decode(StatusResult.self, from: encodedReply)
            else { fatalError("bad reply") }
        precondition(jobs == rows)
        print("PASS Swift mailbox and status protocol round trip")
    }
}
