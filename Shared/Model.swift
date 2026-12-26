import Foundation

enum Coat: String, Codable, CaseIterable, Identifiable {
    case honey, smoke, calico
    var id: Self { self }
    var title: String {
        switch self { case .honey: return "蜜橘"; case .smoke: return "青灰"; case .calico: return "玳白" }
    }
}

struct Project: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var version = 1
    var name: String
    var cat: String
    var coat: Coat
    var preset: StudioPreset?
    var pinnedSessionID: String?
    var continuationSessionID: String?
}

enum Phase: String, Codable { case running, paused, completed, early }
struct Pause: Codable, Equatable {
    var start: Double
    var end: Double?
}

struct ProgressEntry: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var text: String
    var created: Double
}

enum FocusOutcome: String, Codable, CaseIterable {
    case done, progress, interrupted
}

struct FocusSession: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var version = 1
    let projectID: String
    var task: String
    var tags: [String]
    let duration: Int
    let started: Double
    var pauses: [Pause] = []
    var phase = Phase.running
    var ended: Double?
    var note = ""
    var nextStep: String?
    var scene: SessionScene?
    var scenePhoto: String?
    var attachment: String?
    var entries: [ProgressEntry]?
    // Optional additions keep old libraries decodable. The existing wire protocol
    // uses a bounded duration for deadlines, including an open-ended timer.
    static let limit = 86400
    static let presets = [300, 600, 900, 1200, 1500, 1800, 3000]
    var countUp: Bool?
    var outcome: FocusOutcome?
    var exclusions: [Pause]?
    var stopwatch: Bool { countUp == true }

    func displaySeconds(at time: Double) -> Int {
        stopwatch ? credited(at: time) : remaining(at: time)
    }

    private func credited(at time: Double) -> Int {
        let end = ended ?? time
        let excluded = (exclusions ?? []).reduce(0.0) { sum, span in
            sum + max(0, min(end, span.end ?? span.start) - max(started, span.start))
        }
        return Int(max(0, elapsed(at: time) - excluded).rounded(.down))
    }

    // User-approved corrections affect credit, never the original deadline.
    mutating func exclude(from start: Double, until stop: Double) -> Bool {
        let low = max(started, start)
        let high = min(ended ?? stop, stop)
        guard high > low, low >= (exclusions?.last?.end ?? started),
              !pauses.contains(where: { $0.start < high && ($0.end ?? high) > low }) else { return false }
        exclusions = (exclusions ?? []) + [Pause(start: low, end: high)]
        return true
    }

    var active: Bool { phase == .running || phase == .paused }

    func elapsed(at time: Double) -> Double {
        if phase == .completed { return Double(duration) }
        let stop = ended ?? time
        let idle = pauses.reduce(0.0) { $0 + max(0, min($1.end ?? stop, stop) - $1.start) }
        return min(Double(duration), max(0, stop - started - idle))
    }
    func remaining(at time: Double) -> Int {
        Int(ceil(max(0, Double(duration) - elapsed(at: time))))
    }
    var invested: Int { credited(at: ended ?? Date().timeIntervalSince1970) }

    mutating func pause(at now: Double) -> Bool {
        guard phase == .running, remaining(at: now) > 0 else { return false }
        pauses.append(Pause(start: max(pauses.last?.end ?? started, now)))
        phase = .paused
        return true
    }
    mutating func resume(at now: Double) -> Bool {
        guard phase == .paused, let last = pauses.indices.last else { return false }
        pauses[last].end = max(pauses[last].start, now)
        phase = .running
        return true
    }
    mutating func finish(at now: Double, note: String?) -> Bool {
        guard active else { return false }
        let stop = max(started, pauses.last?.end ?? pauses.last?.start ?? started, now)
        let done = remaining(at: stop) == 0
        if phase == .paused, let last = pauses.indices.last { pauses[last].end = stop }
        // A late visit to the wrap-up screen cannot add extra work time.
        let idle = pauses.reduce(0.0) { $0 + (($1.end ?? stop) - $1.start) }
        ended = min(stop, started + Double(duration) + idle)
        phase = done ? .completed : .early
        // Entries without a text box (auto-settle, menu quick finish) pass nil and keep
        // whatever the session already carries; explicit text keeps its original meaning.
        if let note { self.note = note.trimmed }
        return true
    }
}

struct Reward: Codable, Identifiable, Equatable {
    let sessionID: String
    let projectID: String
    var id: String { sessionID }
}
struct Snapshot: Codable, Equatable {
    var projects: [Project] = []
    var sessions: [FocusSession] = []
    var rewards: [Reward] = []

    mutating func apply(_ change: Change) {
        if let project = change.project {
            projects.removeAll { $0.id == project.id }
            projects.append(project)
        }
        if let session = change.session {
            sessions.removeAll { $0.id == session.id }
            sessions.append(session)
            if session.phase == .completed && !rewards.contains(where: { $0.id == session.id }) {
                rewards.append(Reward(sessionID: session.id, projectID: session.projectID))
            }
        }
    }
}

struct Change: Codable, Equatable {
    var id = UUID().uuidString
    var project: Project?
    var session: FocusSession?
    var baseProject: Project?
    var baseSession: FocusSession?
    var key: String { project?.id ?? session!.id }
}

#if os(macOS)
/// Local to one library. The link points to a session, never the other way round.
struct GardenTodo: Identifiable, Equatable, Codable {
    var id = UUID().uuidString
    var title: String
    var nextStep = ""
    var projectID: String?
    var sessionIDs: [String] = []
    var completedAt: Double?
    var createdAt: Double
    var updatedAt: Double
    var sourceID: String?
}
#endif

struct LocalState: Codable {
    var snapshot = Snapshot()
    var pending: [Change] = []
    var recent: String?
    var endpoint = "http://127.0.0.1:8743"
    var schemaVersion: Int?
    var identity: LibraryIdentity?
    var nearby: NearbyPair?
    var nearbyLibrary: String?
    // Local navigation only. Never included in NearbyReply or the shared Snapshot.
    var priorPhoneSpaceID: String?
    var spaceID: String?
    var lastSyncedAt: Double?
    var issues: [SyncIssue]?
    var anchor: ClockAnchor?
    var clockEvents: [ClockEvent]?
    var needsClockCalibration: Bool?
    var revokedCredential: RevokedCredential?
    #if os(macOS)
    var todos: [GardenTodo]?
    #endif

    var hasRecords: Bool {
        #if os(macOS)
        if todos?.isEmpty == false { return true }
        #endif
        return !snapshot.projects.isEmpty || !snapshot.sessions.isEmpty || !pending.isEmpty
    }
}

struct RevokedCredential: Codable, Equatable {
    let key: String
    let digest: String
}
extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
func tagList(_ text: String) -> [String] {
    var seen = Set<String>()
    return text.components(separatedBy: CharacterSet(charactersIn: ",，、\n#"))
        .map(\.trimmed).filter { !$0.isEmpty && seen.insert($0).inserted }
}
func clockText(_ seconds: Int) -> String {
    String(format: "%02d:%02d", seconds / 60, seconds % 60)
}
func investedText(_ seconds: Int) -> String {
    if seconds < 60 { return "\(seconds) 秒" }
    return seconds % 60 == 0 ? "\(seconds / 60) 分" : "\(seconds / 60) 分 \(seconds % 60) 秒"
}
