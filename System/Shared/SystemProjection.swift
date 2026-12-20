import Foundation
import CryptoKit

/// This small projection is the only business data read by the system entries.
struct SystemProject: Codable, Equatable, Identifiable {
    let id: String
    let name: String
}

enum SystemLink: Equatable {
    case project(String), session(String)

    var id: String {
        switch self { case let .project(id), let .session(id): return id }
    }

    func url(scope: String, scheme: String = SystemFiles.scheme) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "open"
        let field: String
        switch self { case .project: field = "project"; case .session: field = "session" }
        parts.queryItems = [URLQueryItem(name: "space", value: scope), URLQueryItem(name: field, value: id)]
        return parts.url
    }

    static func parse(_ url: URL, scope: String, scheme: String = SystemFiles.scheme) -> Self? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == scheme, parts.host == "open", parts.path.isEmpty,
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let items = parts.queryItems, items.count == 2,
              items.contains(URLQueryItem(name: "space", value: scope)),
              let target = items.first(where: { $0.name != "space" }),
              let id = target.value, !id.isEmpty, id.utf8.count <= 512,
              id.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        switch target.name { case "project": return .project(id); case "session": return .session(id); default: return nil }
    }
}

struct SystemSnapshot: Codable, Equatable {
    static let kind = "studio.shijing.widget.studio"
    static let format = 1
    static let freshSeconds: TimeInterval = 300
    enum Phase: String, Codable { case idle, running, paused }
    var schemaVersion = format
    let scope: String
    let projects: [SystemProject]
    let projectID: String?
    let projectName: String
    let sessionId: String?
    let revision: Int
    let phase: Phase
    let task: String
    let latestId: String?
    let latestNote: String
    let frozenSeconds: Int
    let deadline: Date?
    let savedAt: Date
    let lastSyncedAt: Date?
    let pending: Bool
    // Optional so a widget can still decode an older app's last projection.
    // The deadline remains the safety limit, independent of credited time.
    var countUpStart: Date?
    var localOnly: Bool?
    var todaySummary: String?

    func dailyText(at date: Date) -> String? {
        guard let todaySummary else { return nil }
        return Calendar.current.isDate(savedAt, inSameDayAs: date) ? todaySummary : nil
    }

    func displaySeconds(at date: Date) -> Int {
        guard let countUpStart else { return seconds(at: date) }
        let current = phase == .running ? max(savedAt, min(date, deadline ?? savedAt)) : savedAt
        return max(0, Int(current.timeIntervalSince(countUpStart).rounded(.down)))
    }

    func seconds(at date: Date) -> Int {
        if phase == .running, let deadline {
            return min(frozenSeconds, max(0, Int(ceil(deadline.timeIntervalSince(date)))))
        }
        return max(0, frozenSeconds)
    }

    func phaseLabel(at date: Date) -> String {
        switch phase {
        case .idle: return "待开工"
        case .running:
            if seconds(at: date) == 0 { return "已到时，准备收工" }
            return countUpStart == nil ? "专注中" : "正计时 ↑"
        case .paused: return countUpStart == nil ? "已暂停" : "正计时 · 已暂停"
        }
    }

    func isStale(at date: Date) -> Bool {
        if localOnly == true { return false }
        guard let lastSyncedAt else { return true }
        let age = date.timeIntervalSince(lastSyncedAt)
        return age < -5 || age >= Self.freshSeconds
    }

    func boundaries(after date: Date) -> [Date] {
        let staleDate = lastSyncedAt?.addingTimeInterval(Self.freshSeconds)
        let midnight = dailyText(at: date) == nil ? nil : Calendar.current.dateInterval(of: .day, for: date)?.end
        return Array(Set([phase == .running ? deadline : nil, staleDate, midnight].compactMap { $0 }.filter { $0 > date })).sorted()
    }

    func link(forProgress: Bool) -> SystemLink? {
        if forProgress, let latestId { return .session(latestId) }
        if let sessionId { return .session(sessionId) }
        return projectID.map(SystemLink.project)
    }

    func sameContent(as other: Self) -> Bool {
        guard scope == other.scope, projects == other.projects, projectID == other.projectID, projectName == other.projectName,
              sessionId == other.sessionId, revision == other.revision, phase == other.phase, task == other.task,
              latestId == other.latestId, latestNote == other.latestNote, pending == other.pending, localOnly == other.localOnly,
              todaySummary == other.todaySummary,
              todaySummary == nil || Calendar.current.isDate(savedAt, inSameDayAs: other.savedAt),
              (countUpStart == nil) == (other.countUpStart == nil) else { return false }
        if let deadline, let priorDeadline = other.deadline { return abs(deadline.timeIntervalSince(priorDeadline)) < 1 }
        return deadline == other.deadline && frozenSeconds == other.frozenSeconds
    }
}

struct FocusChoice: Codable, Equatable {
    var eventID = UUID()
    let scope: String?
    let projectID: String?

    func preferred<T: Identifiable>(scope currentScope: String, projects: [T], active: Bool, overridden: UUID?) -> T? where T.ID == String {
        guard !active, overridden != eventID, scope == currentScope, let projectID, projectID != "__personal_defaults__" else { return nil }
        return projects.first { $0.id == projectID }
    }
}

struct SystemFiles {
    let directory: URL

    static var scheme: String {
        (Bundle.main.object(forInfoDictionaryKey: "GardenURLScheme") as? String) ?? "shijing"
    }
    static func scopeKey(_ scope: String) -> String {
        SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    static var installed: Self? {
        #if os(iOS)
        #if ACCEPTANCE
        if CommandLine.arguments.contains("--standalone") { return nil }
        #endif
        guard let group = Bundle.main.object(forInfoDictionaryKey: "GardenAppGroup") as? String,
              group.hasPrefix("group."), let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        #else
        #if ACCEPTANCE
        if let at = CommandLine.arguments.firstIndex(where: { $0 == "--profile" || $0 == "--verify-features" }),
           at + 1 < CommandLine.arguments.count {
            return Self(directory: URL(fileURLWithPath: CommandLine.arguments[at + 1]).appendingPathComponent("SystemEntries"))
        }
        #endif
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        var root = base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "studio.shijing.focusgarden")
        // A named data profile gets its own SystemEntries subdirectory so its display
        // projection never overwrites the running 2.x install's file. Default unchanged.
        if let profile = LibraryProfile.name {
            root = root.appendingPathComponent("Libraries/" + profile, isDirectory: true)
        }
        #endif
        return Self(directory: root.appendingPathComponent("SystemEntries", isDirectory: true))
    }
    private func write<T: Encodable>(_ value: T, name: String) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let bytes = try JSONEncoder().encode(value)
        #if os(iOS)
        try bytes.write(to: directory.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try bytes.write(to: directory.appendingPathComponent(name), options: .atomic)
        #endif
    }
    func snapshot() throws -> SystemSnapshot {
        let data = try Data(contentsOf: directory.appendingPathComponent("display.json"))
        let result = try JSONDecoder().decode(SystemSnapshot.self, from: data)
        guard result.schemaVersion == SystemSnapshot.format else { throw CocoaError(.coderReadCorrupt) }
        return result
    }
    func publish(_ snapshot: SystemSnapshot) throws { try write(snapshot, name: "display.json") }
    func choice() throws -> FocusChoice {
        let data = try Data(contentsOf: directory.appendingPathComponent("focus.json"))
        return try JSONDecoder().decode(FocusChoice.self, from: data)
    }
    func setFocus(_ choice: FocusChoice) throws { try write(choice, name: "focus.json") }
}
