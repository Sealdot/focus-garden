import Foundation

/// A job is created by a cooperating launcher. Only exchange small, typed
/// receipts. There is deliberately no way to pass a command to the service.
struct TaskMailbox {
    let directory: URL

    init(directory: URL? = nil) {
        let edition = Bundle.main.bundleIdentifier == "studio.shijing.focusgarden.status" ? "mac" : "preview"
        self.directory = directory ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/FocusGarden/WorkGate/" + edition)
    }

    func exchange(_ policy: GatePolicy, now: Double = Date().timeIntervalSince1970) throws -> [GateJob] {
        let files = FileManager.default
        if !files.fileExists(atPath: directory.path) { return [] }
        let info = try files.attributesOfItem(atPath: directory.path)
        guard info[.type] as? FileAttributeType == .typeDirectory,
              info[.ownerAccountID] as? UInt32 == getuid(),
              (info[.posixPermissions] as? Int ?? 0o777) & 0o077 == 0 else { throw CocoaError(.fileReadNoPermission) }
        var rows = [GateJob]()
        for url in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            let stem = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension == "job", UUID(uuidString: stem) != nil,
                  let attributes = try? files.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let n = attributes[.size] as? Int, n > 0, n < 2048,
                  let data = try? Data(contentsOf: url), let job = try? JSONDecoder().decode(GateJob.self, from: data),
                  job.id.uuidString.lowercased() == stem, job.valid else { continue }
            guard job.updated <= now + 2, now - job.updated < (job.pending || job.stage == .running ? 20 : 120) else {
                if now - job.updated > 180 { try? files.removeItem(at: url) }
                continue
            }
            rows.append(job)
        }
        rows.sort { ($0.rank, $0.created, $0.id.uuidString) < ($1.rank, $1.created, $1.id.uuidString) }
        let visible = Array(rows.prefix(12))
        let target = directory.appendingPathComponent("reply.json")
        if visible.contains(where: { $0.pending }) || policy.stopping || files.fileExists(atPath: target.path) {
            // The launcher also checks its own pressure and both locks. A late XPC
            // response cannot refresh a stale permit or apply it to a different job.
            let reply = policy.reply(to: visible, now: now)
            if visible.contains(where: { $0.pending }) || policy.stopping {
                try JSONEncoder().encode(reply).write(to: target, options: .atomic)
            } else { try? files.removeItem(at: target) }
        }
        return visible
    }
}
