import Foundation
import SQLite3

/// Temporary home only. No external AI config, hooks, project or account needed.
@main enum SourceTests {
    static func testPassiveReads() throws {
        final class Fake {
            var count = 0
            func visit() { count += 1 }
        }
        var starts = 0
        weak var live: Fake?
        let pool = PassiveReaderPool {
            starts += 1
            let reader = Fake()
            live = reader
            return reader
        }
        let first = UUID(), next = UUID()
        try pool.read { $0.visit() }
        precondition(live == nil && starts == 1, "Allowance alone must not keep a process")
        try pool.read(watch: first) { $0.visit() }
        DispatchQueue.concurrentPerform(iterations: 500) { i in
            try! pool.read(watch: i.isMultiple(of: 2) ? next : nil) { $0.visit() }
        }
        precondition(starts == 2 && live?.count == 501)
        pool.disconnect(first)
        precondition(live != nil)
        do {
            try pool.read { _ in throw ReaderError.offline }
            preconditionFailure("Failed stream should be discarded")
        } catch ReaderError.offline {}
        precondition(live == nil)
        try pool.read(watch: next) { $0.visit() }
        precondition(live?.count == 1 && starts == 3)
        pool.disconnect(next)
        precondition(live == nil)
        let salt = UUID()
        let stable = AllowanceContinuity.reminderID("account-one", source: .devin, salt: salt)
        let request = try JSONEncoder().encode(StatusRequest.devinAllowance(reminderSalt: salt))
        guard case .devinAllowance(let restored) = try JSONDecoder().decode(StatusRequest.self, from: request) else {
            preconditionFailure("Missing reminder scope")
        }
        precondition(AllowanceContinuity.reminderID("account-one", source: .devin, salt: restored) == stable)
        precondition(AllowanceContinuity.reminderID("account-two", source: .devin, salt: restored) != stable)
        precondition(AllowanceContinuity.reminderID("account-one", source: .codex, salt: restored) != stable)
        precondition(AllowanceContinuity.reminderID("account-one", source: .devin, salt: UUID()) != stable)
        let wire = try JSONEncoder().encode(StatusResult.sample(.init(continuity: stable, windows: [])))
        precondition(!String(decoding: wire, as: UTF8.self).contains("account-one"))
        print("PASS reminder identity stable across connections, scoped to profile, provider and account")
        let a = AllowanceContinuity(), b = AllowanceContinuity()
        let id = a.sample("one")
        precondition(a.sample("one") == id && b.sample("one") != id)
        precondition(a.sample("two") != id && a.sample(nil) != a.sample(nil))
        let loggedIn = a.sample("one")
        _ = a.sample(nil)
        precondition(a.sample("one") != loggedIn)
        print("PASS concurrent passive reads share one process, last disconnect, short-lived allowance, recovery and isolated accounts")
    }

    static func main() throws {
        try testPassiveReads()
        let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("test-" + UUID().uuidString)
        let fm = FileManager.default
        defer { try? fm.removeItem(at: home) }
        let hooks = DecisionHooks(home: home, executable: home.appendingPathComponent("test's folder/Service"))
        let now = Date()
        for source in WatchSource.allCases {
            let path = home.appendingPathComponent(source == .codex ? ".codex/hooks.json" : ".config/devin/config.json")
            try fm.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            let original = Data(#"{"version":1,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo existing"}]}]}}"#.utf8)
            try original.write(to: path)
            try hooks.configure(source, enabled: true)
            try hooks.configure(source, enabled: true)
            let check = try hooks.check(source)
            precondition(check.state == .registered)
            let config = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as! [String:Any]
            let map = config["hooks"] as! [String:[Any]]
            precondition(map["PermissionRequest"]?.count == 1 && map["Stop"]?.count == 2)
            let turn = source == .codex ? "turn_id" : "prompt_id"
            func payload(_ event: String) throws -> Data {
                try JSONSerialization.data(withJSONObject: [
                    "hook_event_name": event, "session_id":"local-1", turn:"turn1", "tool_input":"never shipped"
                ])
            }
            try hooks.consume(payload("PermissionRequest"), source: source, now: now)
            let events = try hooks.signals(source, now: now.addingTimeInterval(1))
            let bytes = try JSONEncoder().encode(events)
            precondition(events.count == 1 && !String(decoding: bytes, as: UTF8.self).contains("never shipped"))
            try hooks.consume(payload("PostToolUse"), source: source)
            let cleared = try hooks.signals(source)
            precondition(cleared.isEmpty)
            try hooks.consume(payload("PermissionRequest"), source: source, now: now)
            let expired = try hooks.signals(source, now: now.addingTimeInterval(601))
            precondition(expired.isEmpty)
            try hooks.configure(source, enabled: false)
            let removed = try hooks.check(source)
            precondition(removed.state == .missing)
            let restored = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as! NSDictionary
            let expected = try JSONSerialization.jsonObject(with: original) as! NSDictionary
            precondition(restored == expected)
            let malformed = Data("{bad".utf8)
            try malformed.write(to: path)
            do { try hooks.configure(source, enabled: true); fatalError("Overwrote malformed config") } catch {}
            let preserved = try Data(contentsOf: path)
            precondition(preserved == malformed)
        }
        print("PASS Codex + Devin permission signals: merge, idempotence, metadata only, resolution, expiry, uninstall, malformed JSON")
        let file = home.appendingPathComponent(".local/share/devin/cli/sessions.db")
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        precondition(sqlite3_open(file.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        func sql(_ text: String) { precondition(sqlite3_exec(db, text, nil, nil, nil) == SQLITE_OK) }
        sql("""
            CREATE TABLE sessions(id TEXT PRIMARY KEY, main_chain_id INT, last_activity_at INT, hidden INT);
            CREATE TABLE message_nodes(session_id TEXT,node_id INT,parent_node_id INT,chat_message TEXT,created_at INT);
            INSERT INTO sessions VALUES ('example',2,123,0);
            INSERT INTO message_nodes VALUES ('example',1,NULL,'{"role":"user","metadata":{"is_user_input":true}}',122);
            INSERT INTO message_nodes VALUES ('example',2,1,'{"role":"assistant","metadata":{"finish_reason":"tool_calls"}}',123);
            """)
        let reader = ActivityIndex(home: home)
        sql("""
            ALTER TABLE sessions ADD COLUMN working_directory TEXT;
            ALTER TABLE sessions ADD COLUMN title TEXT;
            UPDATE sessions SET working_directory='/Users/test/private/Acorn',title=' Check   illustration ';
            """)
        let label = try reader.label(.devin, session:"example")
        precondition(label.project == "Acorn" && label.title == "Check illustration" && label.scope.count == 64)
        sql("UPDATE sessions SET title='sk-123456789abcdefgh'")
        let redacted = try reader.label(.devin, session:"example")
        precondition(redacted.title.isEmpty && redacted.scope == label.scope)
        do { _ = try reader.label(.devin, session:"missing"); fatalError("unrelated label returned") } catch {}
        print("PASS single task label, no full path, sensitive title suppressed")
        // PermissionRequest can outlive a non-interactive rejection until Stop.
        // Keep the original timing, with synthetic sessions and no tool arguments.
        sql("""
            INSERT INTO sessions VALUES ('checked',12,1740000001,0,NULL,NULL);
            INSERT INTO message_nodes VALUES ('checked',10,NULL,'{"role":"assistant","tool_calls":[{}],"metadata":{"created_at":"2026-01-01T00:00:00.770Z"}}',0);
            INSERT INTO message_nodes VALUES ('checked',11,10,'{"role":"tool","metadata":{"created_at":"2026-01-01T00:00:01.225Z","extensions":{"chisel/tool_failure":{"reason":{"Rejected":{"interactive":false}}}}}}',1);
            INSERT INTO message_nodes VALUES ('checked',12,11,'{"role":"assistant","metadata":{"finish_reason":"tool_calls"}}',2);
            """)
        let instant = Date(timeIntervalSince1970: 1767225600.974)
        func request(_ session: String, _ offset: Double = 0) -> DecisionSignal {
            .init(source: .devin, session: session, turn: "one", requested: instant.addingTimeInterval(offset))
        }
        let rejected = request("checked"), other = request("elsewhere"), later = request("checked", 0.5)
        let snapshot = [rejected, other, later]
        precondition(reader.pendingDevinSignals(snapshot, now: instant.addingTimeInterval(2.999)) == snapshot)
        precondition(reader.pendingDevinSignals(snapshot, now: instant.addingTimeInterval(3)) == [other, later])
        precondition(reader.pendingDevinSignals(snapshot, now: instant.addingTimeInterval(4)) == [other, later])
        sql("UPDATE message_nodes SET chat_message=json_set(chat_message,'$.tool_calls',json('[{},{}]')) WHERE session_id='checked' AND node_id=10")
        precondition(reader.pendingDevinSignals(snapshot, now: instant.addingTimeInterval(4)) == snapshot)
        sql("""
            UPDATE message_nodes SET chat_message=json_set(chat_message,'$.tool_calls',json('[{}]'))
              WHERE session_id='checked' AND node_id=10;
            UPDATE message_nodes SET chat_message=json_remove(chat_message,'$.metadata.extensions')
              WHERE session_id='checked' AND node_id=11;
            """)
        let resolved = reader.pendingDevinSignals(snapshot, now: instant.addingTimeInterval(4))
        precondition(resolved == [other, later], "Completed tool with delayed PostToolUse still shown")
        sql("""
            UPDATE message_nodes SET chat_message='{"role":"assistant","metadata":{"finish_reason":"stop","created_at":"2026-01-01T00:00:02.000Z"}}'
              WHERE session_id='checked' AND node_id=12;
            """)
        let next = request("checked", 1.5)
        precondition(reader.pendingDevinSignals(snapshot + [next], now: instant.addingTimeInterval(5)) == [other, next])
        print("PASS Devin completed tool and terminal turn with missing hooks, later request preserved")
        sql("DELETE FROM sessions WHERE id='checked'")
        print("PASS Devin auto-rejection before Stop, exact 3s boundary, later request, other session and ambiguous calls")
        let active = try reader.devin()
        precondition(active.count == 1 && active[0].state == .unconfirmed)
        sql("""
            INSERT INTO message_nodes VALUES ('example',3,2,'{"role":"assistant","metadata":{"finish_reason":"stop"}}',124);
            UPDATE sessions SET main_chain_id=3,last_activity_at=124;
            """)
        let result = try reader.devin(previous: ["example": active[0]])
        precondition(result[0].id == active[0].id && result[0].state == .done)
        sql("UPDATE sessions SET last_activity_at=130")
        let reopened = try reader.devin()
        precondition(reopened[0].changed == result[0].changed)
        sql("""
            INSERT INTO message_nodes VALUES ('example',4,3,'{"role":"user","metadata":{"is_user_input":true}}',124);
            UPDATE sessions SET main_chain_id=4,last_activity_at=124;
            """)
        let fresh = try reader.devin(previous: ["example": result[0]])
        precondition(fresh[0].id != result[0].id && fresh[0].state == .unconfirmed)
        let text = " Usage\r\n Daily  ■■■  \u{1B}[32m0% used\u{1B}[0m · resets in 22h 16m\r\n Weekly  ■  33% used · resets in 1d 22h\r\n"
        let windows = DevinAllowance.parse(text, now: now)!
        precondition(windows.map(\.percentLeft) == [100,67])
        precondition(windows[1].resets == now.addingTimeInterval(46 * 3600))
        precondition(DevinAllowance.parse("Pro · 67% remaining", now: now) == nil)
        precondition(DevinAllowance.parse(String(text.prefix(58)), now: now) == nil)
        precondition(DevinAllowance.parse(text.replacingOccurrences(of: "33%", with: "105%"), now: now) == nil)
        precondition(DevinAllowance.parse(text.replacingOccurrences(of: "Weekly", with: "Daily"), now: now) == nil)
        print("PASS Devin daily/weekly parser, ANSI, incomplete and out-of-range data")
        print("PASS Devin metadata: a tool call is not a completion, final stop matches user turn")
    }
}
