import Foundation

private enum MergeError: Error { case needsChoice }

extension SyncIssue {
    /// Rebase metadata only. Timer evidence always belongs to the server version.
    /// A missing historical base never licenses an automatic merge.
    func rebased(project: Project?, session: FocusSession?, preferLocal: Bool = false,
                 editedNote: String? = nil) -> Change? {
        guard let first = operations.first, let last = operations.last else { return nil }
        do {
            if let local = last.project, let remote = project {
                var p: Project = try Self.merge(base: first.baseProject, local: local, remote: remote,
                    keys: ["pinnedSessionID", "continuationSessionID"],
                    preferLocal: preferLocal)
                for field in PreferenceField.allCases {
                    let automatic = first.baseProject.flatMap { field.automaticChoice(base: $0, local: local, remote: remote) }
                    guard let chosen = automatic ?? (preferLocal ? .local : nil) else { return nil }
                    if chosen == .local { field.copy(from: local, into: &p) }
                }
                return Change(project: p, baseProject: remote)
            }
            if let local = last.session, let remote = session {
                guard preferLocal || (local.phase == remote.phase && local.ended == remote.ended && local.pauses == remote.pauses)
                        || (!local.active && !remote.active)
                        || (first.baseSession.map { local.phase == $0.phase && local.ended == $0.ended && local.pauses == $0.pauses } == true)
                else { return nil }
                var s: FocusSession = try Self.merge(base: first.baseSession, local: local, remote: remote,
                    keys: ["note","task","tags","nextStep","attachment","outcome","exclusions"], preferLocal: preferLocal)
                // Corrections must extend the accepted intervals and remain valid
                // on the server's timer. Do not silently drop or double-count one.
                let accepted = remote.exclusions ?? []
                let corrections = s.exclusions ?? []
                guard corrections.starts(with: accepted), !(s.active && s.outcome != nil) else { return nil }
                s.exclusions = remote.exclusions
                for interval in corrections.dropFirst(accepted.count) {
                    guard let end = interval.end, end <= (s.ended ?? end),
                          s.exclude(from: interval.start, until: end) else { return nil }
                }
                var entries = remote.entries ?? []
                for entry in operations.flatMap({ $0.session?.entries ?? [] }) {
                    if let previous = entries.first(where: { $0.id == entry.id }) {
                        if previous != entry { return nil }
                    } else { entries.append(entry) }
                }
                if !entries.isEmpty { s.entries = entries }
                if let editedNote {
                    if !editedNote.trimmed.isEmpty && s.note != editedNote.trimmed {
                        s.entries = (s.entries ?? []) + [ProgressEntry(text: editedNote.trimmed, created: Date().timeIntervalSince1970)]
                    }
                    s.note = editedNote.trimmed
                }
                return Change(session: s, baseSession: remote)
            }
        } catch { return nil }
        return nil
    }
    private static func merge<T: Codable>(base: T?, local: T, remote: T, keys: [String],
                                          preferLocal: Bool) throws -> T {
        func object(_ value: T) throws -> NSDictionary {
            guard let obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? NSDictionary
            else { throw MergeError.needsChoice }
            return obj
        }
        let mine = try object(local), theirs = try object(remote)
        let initial = try base.map(object)
        guard initial != nil || preferLocal else { throw MergeError.needsChoice }
        var result = theirs as! [String: Any]
        for key in keys {
            let l = mine[key] as? NSObject, r = theirs[key] as? NSObject, b = initial?[key] as? NSObject
            if initial != nil && l == b { continue }
            if !preferLocal && r != b && l != r { throw MergeError.needsChoice }
            result[key] = mine[key]
        }
        result["version"] = (theirs["version"] as! Int) + 1
        return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: result))
    }
}

extension Studio {
    var openIssues: [SyncIssue] { (data.issues ?? []).filter { $0.resolved == nil } }

    func quarantine(_ op: Change, reason: String, remote: Snapshot, in next: inout LocalState) {
        let affected = next.pending.filter { $0.key == op.key }
        guard !affected.isEmpty else { return }
        var issue = SyncIssue(key: op.key, reason: reason, created: now, operations: affected,
                              remoteProject: remote.projects.first { $0.id == op.key },
                              remoteSession: remote.sessions.first { $0.id == op.key })
        next.pending.removeAll { $0.key == op.key }
        if reason == "version_conflict",
           let rebased = issue.rebased(project: issue.remoteProject, session: issue.remoteSession) {
            issue.resolved = now
            issue.decision = "独立字段已合并"
            next.pending.insert(rebased, at: 0)
        }
        next.issues = (next.issues ?? []) + [issue]
        if op.project != nil && issue.remoteProject == nil {
            let dependents = next.pending.filter { $0.session?.projectID == op.key }
            for child in dependents {
                quarantine(child, reason: "project_dependency", remote: remote, in: &next)
            }
        }
    }
    @discardableResult func resolveIssue(_ id: String, keepLocal: Bool, note: String? = nil) -> Bool {
        guard var issues = data.issues, let index = issues.firstIndex(where: { $0.id == id && $0.resolved == nil })
        else { return false }
        var next = data
        let issue = issues[index]
        let p = next.snapshot.projects.first { $0.id == issue.key }
        let s = next.snapshot.sessions.first { $0.id == issue.key }
        if keepLocal {
            guard let change = issue.rebased(project: p, session: s, preferLocal: true, editedNote: note)
            else { notice = "无法合并此场计时，可将它保留为独立历史。"; return false }
            next.pending.append(change)
            next.snapshot.apply(change)
        }
        issues[index].resolved = now
        issues[index].decision = keepLocal ? "按用户选择提交新版本" : "原始输入已归档，不重复计入工时"
        next.issues = issues
        guard save(next) else { return false }
        retry()
        return true
    }
}
