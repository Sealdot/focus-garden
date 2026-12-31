import Foundation
import SQLite3
import CryptoKit

/// Metadata only. No SQL, path, project or payload is supplied by a client.
/// Each snapshot is short-lived and read-only, with a bounded busy timeout.
private final class Snapshot {
    let handle: OpaquePointer
    init(_ url: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else { sqlite3_close(db); throw ReaderError.offline }
        handle = db
        sqlite3_busy_timeout(db, 200)
        sqlite3_exec(db, "PRAGMA trusted_schema=OFF", nil, nil, nil)
    }
    deinit { sqlite3_close(handle) }

    func rows(_ sql: String, session: String? = nil) throws -> [[String]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw ReaderError.invalid
        }
        defer { sqlite3_finalize(statement) }
        if let session {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(statement, 1, session, -1, transient) == SQLITE_OK else { throw ReaderError.invalid }
        }
        var rows = [[String]]()
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { return rows }
            guard result == SQLITE_ROW else { throw ReaderError.offline }
            rows.append((0..<sqlite3_column_count(statement)).map {
                sqlite3_column_text(statement, $0).map { String(cString: $0) } ?? ""
            })
        }
    }
}

struct ActivityIndex {
    let home: URL
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    /// Only after "use task labels" is enabled, for one chosen task. Never
    /// return a full filesystem path, transcript, tool input or project files.
    func label(_ source: WatchSource, session: String) throws -> WorkLabel {
        guard !session.isEmpty, session.utf8.count <= 120 else { throw ReaderError.invalid }
        let devin = source == .devin
        let db = try Snapshot(home.appendingPathComponent(devin ?
            ".local/share/devin/cli/sessions.db" : ".codex/state_5.sqlite"))
        let sql = devin ?
            "SELECT working_directory,substr(title,1,100) FROM sessions WHERE hidden=0 AND id=?1 LIMIT 1" :
            "SELECT cwd,substr(title,1,100) FROM threads WHERE archived=0 AND agent_role IS NULL AND thread_source='user' AND id=?1 LIMIT 1"
        guard let row = try db.rows(sql, session: session).first else { throw ReaderError.invalid }
        let path = row[0]
        let scope = SHA256.hash(data: Data((path.isEmpty ? source.rawValue + session : path).utf8))
            .map { String(format:"%02x",$0) }.joined()
        func clean(_ value: String, length: Int) -> String {
            guard value.range(of: #"(?i)(https?://|/Users/|/home/|\S+@\S+|password|secret|token\s*[:=]|sk-[\w-]{8,}|[A-Za-z0-9_-]{32,}|口令|密钥|密码)"#, options: .regularExpression) == nil else { return "" }
            return String(value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(length))
        }
        return WorkLabel(project: clean(String(path.split(separator: "/").last ?? ""), length: 40),
                         title: clean(row[1], length: 72), scope: scope)
    }

    func codex() throws -> [(UUID, Int64)] {
        let db = try Snapshot(home.appendingPathComponent(".codex/state_5.sqlite"))
        let rows = try db.rows("""
            SELECT id, updated_at_ms FROM threads
            WHERE archived=0 AND thread_source='user' AND agent_role IS NULL
            ORDER BY updated_at_ms DESC LIMIT 16
            """)
        return rows.compactMap { row in
            guard let id = UUID(uuidString: row[0]), let modified = Int64(row[1]) else { return nil }
            return (id, modified)
        }
    }

    /// PostToolUse and Stop can be delayed or absent. A result (including a
    /// rejection) resolves a single call enclosing the hook. For parallel
    /// calls, require a later stop on the current branch of the same session.
    func pendingDevinSignals(_ signals: [DecisionSignal], now: Date = Date()) -> [DecisionSignal] {
        guard signals.contains(where: { $0.source == .devin && $0.reviewAt <= now }),
              let db = try? Snapshot(home.appendingPathComponent(".local/share/devin/cli/sessions.db"))
        else { return signals }
        let dates = ISO8601DateFormatter()
        dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return signals.filter { signal in
            guard signal.source == .devin, signal.reviewAt <= now,
                  let rows = try? db.rows("""
                WITH RECURSIVE chain(n,depth) AS (
                  SELECT main_chain_id,0 FROM sessions WHERE id=?1 AND hidden=0
                  UNION ALL
                  SELECT m.parent_node_id,c.depth+1 FROM chain c JOIN message_nodes m
                    ON m.session_id=?1 AND m.node_id=c.n
                  WHERE c.depth<31 AND json_extract(m.chat_message,'$.metadata.is_user_input') IS NOT 1
                )
                SELECT json_extract(a.chat_message,'$.metadata.created_at'),
                       json_extract(t.chat_message,'$.metadata.created_at')
                  FROM chain c JOIN message_nodes t ON t.session_id=?1 AND t.node_id=c.n
                  JOIN message_nodes a ON a.session_id=?1 AND a.node_id=t.parent_node_id
                 WHERE json_extract(t.chat_message,'$.role')='tool'
                   AND json_extract(a.chat_message,'$.role')='assistant'
                   AND json_array_length(a.chat_message,'$.tool_calls')=1
                UNION ALL
                SELECT 'stop', json_extract(m.chat_message,'$.metadata.created_at')
                  FROM chain c JOIN message_nodes m ON m.session_id=?1 AND m.node_id=c.n
                 WHERE json_extract(m.chat_message,'$.role')='assistant'
                   AND json_extract(m.chat_message,'$.metadata.finish_reason')='stop'
                """, session: signal.session) else { return true }
            return !rows.contains { row in
                guard let end = dates.date(from: row[1]), signal.requested < end, end <= now else { return false }
                if row[0] == "stop" { return true }
                guard let start = dates.date(from: row[0]) else { return false }
                return start <= signal.requested
            }
        }
    }

    /// Devin Local stores two assistant nodes for some responses. Key by the
    /// initiating user input, never the assistant row or the model's text.
    func devin(only session: String? = nil, previous: [String: LocalTurn] = [:]) throws -> [LocalTurn] {
        let db = try Snapshot(home.appendingPathComponent(".local/share/devin/cli/sessions.db"))
        let filter = session == nil ? "" : "AND id=?1"
        let list = try db.rows("""
            SELECT id, last_activity_at, main_chain_id FROM sessions
            WHERE hidden=0 \(filter) ORDER BY last_activity_at DESC LIMIT 16
            """, session: session)
        var turns = [LocalTurn]()
        for row in list {
            let id = row[0]
            guard !id.isEmpty, id.utf8.count <= 120, let updated = TimeInterval(row[1]),
                  let head = Int64(row[2]) else { continue }
            let date = Date(timeIntervalSince1970: updated)
            if let old = previous[id], old.changed == date, old.head == head {
                turns.append(old)
                continue
            }
            // Only project role, turn markers, and end reason out of the JSON.
            // Never load the content, thinking, title or raw tool fields.
            let result = try db.rows("""
                WITH RECURSIVE chain(n,parent,depth,is_input) AS (
                  SELECT node_id,parent_node_id,0,json_extract(chat_message,'$.metadata.is_user_input') IS 1
                    FROM message_nodes
                   WHERE session_id=?1 AND node_id=\(head)
                  UNION ALL
                  SELECT m.node_id,m.parent_node_id,chain.depth+1,
                         json_extract(m.chat_message,'$.metadata.is_user_input') IS 1 FROM message_nodes m
                    JOIN chain ON m.node_id=chain.parent
                   WHERE m.session_id=?1 AND chain.is_input=0 AND chain.depth<511
                )
                SELECT m.node_id,m.created_at,
                       json_extract(m.chat_message,'$.role'),
                       json_extract(m.chat_message,'$.metadata.is_user_input'),
                       json_extract(m.chat_message,'$.metadata.finish_reason')
                  FROM chain JOIN message_nodes m ON m.session_id=?1 AND m.node_id=chain.n
                 WHERE chain.depth=0 OR chain.is_input=1
                 ORDER BY chain.depth LIMIT 2
                """, session: id)
            guard let tail = result.first, let user = result.last, user[2] == "user", user[3] == "1",
                  let start = TimeInterval(user[1]), let lastNode = TimeInterval(tail[1]) else { continue }
            var state = CodexTurn.State.unconfirmed
            if tail[2] == "assistant" && tail[4] == "stop" { state = .done }
            turns.append(.init(source: .devin, session: id, turn: user[0], started: Date(timeIntervalSince1970: start),
                               changed: Date(timeIntervalSince1970: lastNode), state: state, head: head))
        }
        return turns
    }
}
