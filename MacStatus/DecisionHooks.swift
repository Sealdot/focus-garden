import Foundation

/// Optional, passive permission events. No tool input, message or transcript
/// becomes part of a signal. The command has no output or approval response.
struct DecisionHooks {
    private typealias Object = [String: Any]
    let home: URL
    let executable: URL
    private let events = ["PermissionRequest", "PostToolUse", "Stop"]
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         executable: URL = Bundle.main.executableURL!) {
        self.home = home
        self.executable = executable
    }

    private func folder(_ source: WatchSource) -> URL {
        home.appendingPathComponent("Library/Application Support/FocusGarden/PermissionSignals/" + source.rawValue)
    }

    private func config(_ source: WatchSource) -> URL {
        home.appendingPathComponent(source == .codex ? ".codex/hooks.json" : ".config/devin/config.json")
    }

    private func signalKey(_ session: String) -> String? {
        let bytes = session.utf8
        guard !bytes.isEmpty, bytes.count <= 120,
              bytes.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                (97...122).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        return "signal-" + session + ".json"
    }

    private struct Input: Decodable {
        let hook_event_name: String
        let session_id: String
        let turn_id: String?
        let prompt_id: String?
    }

    func consume(_ data: Data, source: WatchSource, now: Date = Date()) throws {
        let input = try JSONDecoder().decode(Input.self, from: data)
        let directory = folder(source)
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent("enabled").path),
              let key = signalKey(input.session_id), let id = input.turn_id ?? input.prompt_id,
              signalKey(id) != nil else { return }
        let file = directory.appendingPathComponent(key)
        if input.hook_event_name == "PermissionRequest" {
            let signal = DecisionSignal(source: source, session: input.session_id, turn: id, requested: now)
            try JSONEncoder().encode(signal).write(to: file, options: .atomic)
        } else if events.contains(input.hook_event_name),
                  let stored = try? JSONDecoder().decode(DecisionSignal.self, from: Data(contentsOf: file)),
                  stored.turn == id {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func signals(_ source: WatchSource, now: Date = Date()) throws -> [DecisionSignal] {
        let directory = folder(source)
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent("enabled").path)
        else { throw ReaderError.invalid }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("signal-") && $0.pathExtension == "json" }
            .compactMap { file -> DecisionSignal? in
                guard let signal = try? JSONDecoder().decode(DecisionSignal.self, from: Data(contentsOf: file)),
                      signal.source == source, signalKey(signal.session) == file.lastPathComponent else { return nil }
                guard (0..<600).contains(now.timeIntervalSince(signal.requested)) else {
                    try? FileManager.default.removeItem(at: file)
                    return nil
                }
                return signal
            }
    }

    private var commandPath: String {
        "'" + executable.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    func command(_ source: WatchSource) -> String {
        "if [ -x " + commandPath + " ]; then " + commandPath + " --garden-permission " + source.rawValue + "; fi"
    }

    func check(_ source: WatchSource) throws -> HookCheck {
        let path = config(source)
        guard FileManager.default.fileExists(atPath: path.path) else { return .init(state: .missing, automatic: false) }
        let config = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? Object
        let groups = config?["hooks"] as? Object
        let installed = events.allSatisfy { key in
            (groups?[key] as? [Object] ?? []).contains { group in
                (group["hooks"] as? [Object] ?? []).contains {
                    $0["command"] as? String == command(source) && $0["type"] as? String == "command"
                }
            }
        } && FileManager.default.fileExists(atPath: folder(source).appendingPathComponent("enabled").path)
        var automatic = config?["local_tools_bypass_permissions"] as? Bool == true
        if source == .codex, let file = try? String(contentsOf: home.appendingPathComponent(".codex/config.toml"), encoding: .utf8) {
            // Only the root preference. A profile or session may override it.
            automatic = file.split(separator: "\n").prefix { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("[") }
                .contains { $0.range(of: #"^\s*approval_policy\s*=\s*["']never["']\s*(#.*)?$"#, options: .regularExpression) != nil }
        }
        return .init(state: installed ? .registered : .missing, automatic: automatic)
    }

    /// Merge only our handlers. Never edit trust or permission settings. Refuse
    /// non-JSON, symlinks and concurrent edits instead of replacing configuration.
    func configure(_ source: WatchSource, enabled: Bool) throws {
        let fm = FileManager.default
        let file = config(source)
        let directory = folder(source)
        let marker = directory.appendingPathComponent("enabled")
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        if !enabled {
            if fm.fileExists(atPath: marker.path) { try fm.removeItem(at: marker) }
            for file in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where file.lastPathComponent.hasPrefix("signal-") && file.pathExtension == "json" {
                try? fm.removeItem(at: file)
            }
        }
        guard file.resolvingSymlinksInPath().standardizedFileURL == file.standardizedFileURL else {
            throw ReaderError.invalid
        }
        let exists = fm.fileExists(atPath: file.path)
        if !exists && !enabled { return }
        let original = exists ? try Data(contentsOf: file) : Data("{}".utf8)
        guard original.count <= 2_000_000, var config = try JSONSerialization.jsonObject(with: original) as? Object,
              config["hooks"] == nil || config["hooks"] is Object else { throw ReaderError.invalid }
        var map = config["hooks"] as? Object ?? [:]
        // The service always determines the command path. A missing or moved
        // application is a no-op. The host still owns its own hook review.
        let command = command(source)
        let receipt = directory.appendingPathComponent("command")
        let prior = try? String(contentsOf: receipt, encoding: .utf8)
        for event in events {
            guard map[event] == nil || map[event] is [Object] else { throw ReaderError.invalid }
            var groups = (map[event] as? [Object] ?? []).filter { group in
                guard let items = group["hooks"] as? [Object], items.count == 1,
                      let value = items.first?["command"] as? String else { return true }
                return value != command && value != prior
            }
            if enabled {
                var hook: Object = ["type":"command", "command":command, "timeout":3]
                // Leave existing definitions intact so an update preserves their trust.
                if source == .codex {
                    let old = (map[event] as? [Object] ?? []).flatMap { $0["hooks"] as? [Object] ?? [] }
                        .first { $0["command"] as? String == command }
                    let names = ["PermissionRequest":"时景 · 有操作等你确认", "PostToolUse":"时景 · 清除已处理提醒", "Stop":"时景 · 结束清理"]
                    hook["statusMessage"] = old == nil ? names[event] : old?["statusMessage"] as? String
                }
                groups.append(["matcher":"","hooks":[hook]])
            }
            map[event] = groups.isEmpty ? nil : groups
        }
        config["hooks"] = map.isEmpty ? nil : map
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: attributes)
        let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        if exists {
            let backup = directory.appendingPathComponent("before-change.json")
            try original.write(to: backup, options: .atomic)
            try fm.setAttributes([.posixPermissions:0o600], ofItemAtPath: backup.path)
            guard try Data(contentsOf: file) == original else { throw ReaderError.invalid }
        } else {
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: attributes)
        }
        try data.write(to: file, options: exists ? .atomic : .withoutOverwriting)
        try fm.setAttributes([.posixPermissions:0o600], ofItemAtPath: file.path)
        if enabled {
            try command.write(to: receipt, atomically: true, encoding: .utf8)
            try Data().write(to: marker, options: .atomic)
        } else {
            try? fm.removeItem(at: receipt)
        }
    }
}
