import Foundation

/// A private, empty terminal for the built-in /usage screen. Never accepts
/// input, paths or prompts from the app. A UI change fails closed.
final class DevinAllowance {
    enum Failure: Error { case review }
    private let executable = URL(fileURLWithPath:
        "/Applications/Devin.app/Contents/Resources/app/extensions/windsurf/devin/bin/devin")
    private var account: String?
    private var continuity = UUID()
    private static let ansi = try! NSRegularExpression(pattern: #"\x1b\[[0-?]*[ -/]*[@-~]"#)
    private static let usage = try! NSRegularExpression(pattern:
        #"(?:^|[\r\n])\s*(Daily|Weekly)[^\r\n0-9]{0,120}([0-9]{1,3})% used\s*·\s*resets in\s+((?:[0-9]+[dhms] *){1,4})[ \t]*(?:\r|\n)"#)
    private static let unit = try! NSRegularExpression(pattern: #"([0-9]+)([dhms])"#)

    static func parse(_ text: String, now: Date) -> [CodexWindow]? {
        let plain = ansi.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        let string = plain as NSString
        var values: [Int: CodexWindow] = [:]
        for entry in usage.matches(in: plain, range: NSRange(location: 0, length: string.length)) {
            let minutes = string.substring(with: entry.range(at: 1)) == "Daily" ? 1440 : 10080
            guard let used = Int(string.substring(with: entry.range(at: 2))), (0...100).contains(used) else { return nil }
            var seconds: Double = 0
            var last: Double = .infinity
            for part in unit.matches(in: plain, range: entry.range(at: 3)) {
                guard let n = Double(string.substring(with: part.range(at: 1))),
                      let factor = ["d":86400.0, "h":3600, "m":60, "s":1][string.substring(with: part.range(at: 2))],
                      factor < last else { return nil }
                seconds += n * factor
                last = factor
            }
            guard seconds >= 0, seconds <= Double(minutes * 60) + 3600 else { return nil }
            values[minutes] = .init(percentLeft: 100 - used, minutes: minutes, resets: now.addingTimeInterval(seconds))
        }
        guard let daily = values[1440], let weekly = values[10080] else { return nil }
        return [daily, weekly]
    }

    private func process(_ cwd: URL) -> Process {
        let p = Process()
        p.executableURL = executable
        p.currentDirectoryURL = cwd
        p.environment = ["HOME": FileManager.default.homeDirectoryForCurrentUser.path, "USER": NSUserName(),
                         "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TERM": "xterm-256color", "LANG": "en_US.UTF-8"]
        return p
    }

    private func finish(_ p: Process) {
        if p.isRunning { p.terminate() }
        for _ in 0..<25 where p.isRunning { usleep(20_000) }
        if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        p.waitUntilExit()
    }

    // Devin can leave its private ACP worker behind when the terminal
    // stalls. Capture only direct children in our own process group, with
    // the exact binary path. Never signal a whole group or another session.
    private func workers(of parent: pid_t) -> [pid_t] {
        guard parent > 1, getpgid(parent) == parent, parent != getpgrp() else { return [] }
        var children = [pid_t](repeating: 0, count: 16)
        let n = children.withUnsafeMutableBytes { buffer in
            proc_listchildpids(parent, buffer.baseAddress, Int32(buffer.count))
        }
        guard n > 0 else { return [] }
        return children.filter { isWorker($0, group: parent) }
    }

    private func isWorker(_ pid: pid_t, group: pid_t) -> Bool {
        guard pid > 1, pid != group, getpgid(pid) == group else { return false }
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN * 4))
        return proc_pidpath(pid, &path, UInt32(path.count)) > 0 &&
            String(cString: path) == executable.resolvingSymlinksInPath().path
    }

    // Compare only the local public account identifier. Never send it to the app.
    private func identity(_ cwd: URL) throws -> String {
        let p = process(cwd), out = Pipe()
        p.arguments = ["auth", "status", "--process-model", "in-process"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        defer { finish(p) }
        for _ in 0..<120 where p.isRunning { usleep(50_000) }
        guard !p.isRunning, p.terminationStatus == 0,
              let data = try out.fileHandleForReading.readToEnd(), data.count < 32768,
              let line = String(decoding: data, as: UTF8.self).split(separator: "\n")
                .map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { $0.hasPrefix("User ID:") })
        else { throw ReaderError.offline }
        let id = line.dropFirst(8).trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { throw ReaderError.invalid }
        return id
    }

    func read() throws -> UsageSample {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: executable.path) else { throw ReaderError.missing }
        let cwd = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FocusGarden/Allowance", isDirectory: true)
        guard cwd.resolvingSymlinksInPath().standardizedFileURL.path == cwd.standardizedFileURL.path else {
            throw ReaderError.invalid
        }
        try fm.createDirectory(at: cwd, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let attrs = try fm.attributesOfItem(atPath: cwd.path)
        guard attrs[.ownerAccountID] as? UInt32 == getuid(),
              let mode = attrs[.posixPermissions] as? Int, mode & 0o077 == 0,
              try fm.contentsOfDirectory(atPath: cwd.path).isEmpty else { throw ReaderError.invalid }
        let owner = try identity(cwd)
        if account != owner { account = owner; continuity = UUID() }
        var master: Int32 = -1, slave: Int32 = -1
        var size = winsize(ws_row: 36, ws_col: 144, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else { throw ReaderError.offline }
        let terminal = FileHandle(fileDescriptor: master, closeOnDealloc: true)
        let child = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        let p = process(cwd)
        p.arguments = ["--process-model", "in-process"]
        p.standardInput = child
        p.standardOutput = child
        p.standardError = child
        try p.run()
        try? child.close()
        defer {
            let group = p.processIdentifier
            let helpers = workers(of: group)
            if p.isRunning {
                try? terminal.write(contentsOf: Data([3,3]))
                for _ in 0..<15 where p.isRunning { usleep(20_000) }
            }
            finish(p)
            try? terminal.close()
            for pid in helpers where isWorker(pid, group: group) {
                kill(pid, SIGTERM)
                for _ in 0..<20 where isWorker(pid, group: group) { usleep(25_000) }
                if isWorker(pid, group: group) { kill(pid, SIGKILL) }
            }
        }
        var chunk = [UInt8](repeating: 0, count: 16384), data = Data()
        let deadline = ProcessInfo.processInfo.systemUptime + 12
        enum Phase { case welcome, suggestion, results }
        var phase = Phase.welcome
        var cursorReported = false
        while p.isRunning && ProcessInfo.processInfo.systemUptime < deadline && data.count < 262144 {
            var item = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            let ready = poll(&item, 1, 200)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { break }
            let n = Darwin.read(master, &chunk, chunk.count)
            guard n > 0 else { break }
            data.append(contentsOf: chunk.prefix(n))
            let raw = String(decoding: data, as: UTF8.self)
            if !cursorReported && raw.contains("\u{1B}[6n") {
                try terminal.write(contentsOf: Data("\u{1B}[1;1R".utf8))
                cursorReported = true
            }
            let text = Self.ansi.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: "")
            if text.contains("Do you trust the authors of this directory?") { throw Failure.review }
            switch phase {
            case .welcome where text.contains("Devin CLI") && text.contains("Ask Devin"):
                try terminal.write(contentsOf: Data("/usage".utf8))
                phase = .suggestion
                data.removeAll()
            case .suggestion where text.contains("/usage") && text.contains("Show session usage of credits"):
                try terminal.write(contentsOf: Data([13]))
                phase = .results
                data.removeAll()
            case .results where text.contains("Weekly"):
                if let windows = Self.parse(text, now: Date()) {
                    return UsageSample(continuity: continuity, windows: windows)
                }
            default: break
            }
        }
        throw ReaderError.invalid
    }
}
