#if os(macOS)
import Foundation

// Fixed operations only. No commands, file paths or model configuration.
// Chat requires its own one-use ticket, separate from read-only observations.
@objc(GardenStatusAPI) protocol GardenStatusAPI {
    func read(_ request: Data, reply: @escaping (Data) -> Void)
}

enum StatusRequest: Codable {
    case recent
    case gate(GatePolicy)
    case turn(thread: UUID, turn: UUID?)
    case usage
    case discover(WatchSource)
    case decisions(WatchSource, checkActivity: Bool)
    case configureDecisions(WatchSource, enabled: Bool)
    case usageSample(reminderSalt: UUID? = nil)
    case devinAllowance(reminderSalt: UUID)
    case context(WatchSource, session: String)
    case prepareChat
    case ask(ticket: UUID, preview: String)
    case inspect(WatchSource)
}

struct CodexTurn: Codable, Equatable, Identifiable {
    enum State: String, Codable {
        case running, unconfirmed, done, stopped, failed
        var terminal: Bool { self == .done || self == .failed || self == .stopped }
    }
    let thread: UUID
    let id: UUID
    let started: Date
    let state: State
    var shortID: String { String(thread.uuidString.lowercased().suffix(6)) }
}

struct CodexWindow: Codable, Equatable {
    let percentLeft: Int
    let minutes: Int?
    let resets: Date?
}

enum StatusResult: Codable {
    case jobs([GateJob])
    case activity([LocalTurn])
    case context(WorkLabel)
    case offer(ChatOffer)
    case answer(String)
    case exhausted, expired, unsupported
    case signals([DecisionSignal])
    case configured(Bool)
    case sample(UsageSample)
    case turns([CodexTurn])
    case usage([CodexWindow])
    case inspection(HookCheck)
    case needsDirectoryReview
    case missingCLI, unavailable, noChatGPT, notFound
}

struct WorkLabel: Codable, Equatable {
    let project: String
    let title: String
    let scope: String
}

struct ChatOffer: Codable, Equatable {
    let ticket: UUID
    let model: String
}

struct HookCheck: Codable, Equatable {
    enum State: String, Codable { case registered, trusted, review, missing, unknown }
    let state: State
    let automatic: Bool
}

enum WatchSource: String, CaseIterable, Codable, Identifiable {
    case codex = "Codex", devin = "Devin"
    var id: String { rawValue }
}

struct LocalTurn: Codable, Equatable, Identifiable {
    let source: WatchSource
    let session: String
    let turn: String
    let started: Date
    let changed: Date
    let state: CodexTurn.State
    var head: Int64? = nil
    var id: String { source.rawValue + "/" + session + "/" + turn }
    var sessionKey: String { source.rawValue + "/" + session }
}

/// Permission hooks cannot approve, deny, or send back any tool arguments.
struct DecisionSignal: Codable, Equatable, Identifiable {
    let source: WatchSource
    let session: String
    let turn: String
    let requested: Date
    var reviewAt: Date { requested.addingTimeInterval(source == .devin ? 3 : 0) }
    var id: String { source.rawValue + "/" + session + "/" + turn }
}

struct UsageSample: Codable {
    /// Opaque and profile-scoped for reminders. Chat keeps its ephemeral identity.
    let continuity: UUID
    let windows: [CodexWindow]
}

struct GateJob: Identifiable, Codable, Equatable {
    enum Stage: String, Codable { case waiting, running, done, failed, returned, expired }
    enum Reason: String, Codable { case approval, memory, cpu, paging, disk, settling, lock, unknown, ready }
    enum Action: String, Codable { case build, simulator }
    enum Tool: String, Codable { case codex = "Codex", devin = "Devin", antigravity = "Antigravity", runSlip = "RunSlip", terminal = "Terminal" }
    struct Detail: Codable, Equatable {
        enum Work: String, Codable {
            case compile, archive, test, testOnly, prepareTests, analyze, clean, packages
            case exportArchive = "export"
        }
        enum Platform: String, Codable { case mac, ios, iosSimulator, watchSimulator, tvSimulator, visionSimulator }
        enum Configuration: String, Codable { case release, debug }
        let work: Work
        var configuration: Configuration?
        var platform: Platform?
    }
    let id: UUID
    let tool: Tool
    let action: Action
    let project: String
    let folder: String
    let created: Double
    var updated: Double
    var stage: Stage
    var reason: Reason
    enum Schedule: String, Codable { case automatic, critical, prolonged }
    var schedule: Schedule? = nil
    var detail: Detail? = nil
    var pending: Bool { stage == .waiting }
    var rank: Int { pending ? 0 : stage == .running ? 1 : 2 }
    var scope: String {
        var fields = [folder, project, tool.rawValue, action.rawValue]
        if let detail {
            fields += [detail.work.rawValue, detail.configuration?.rawValue ?? "", detail.platform?.rawValue ?? ""]
        }
        return fields.joined(separator: "/")
    }
    var valid: Bool {
        (action == .build || detail == nil) && created <= updated && updated.isFinite && created.isFinite &&
        folder.count == 64 && folder.allSatisfy { $0.isASCII && $0.isHexDigit } &&
        (1...36).contains(project.count) && project.allSatisfy { $0.isLetter || $0.isNumber || " ._-".contains($0) }
    }
}

struct GatePolicy: Codable {
    struct Grant: Codable {
        let id: UUID
        let scope: String
        let until: Double
        var automatic: Bool = false
    }
    struct Reply: Codable {
        let until: Double
        let permit: [UUID]
        let cancel: [UUID]
    }
    var issued: Double
    var stopping = false
    var grants = [Grant]()
    var returned = [UUID]()

    func reply(to jobs: [GateJob], now: Double) -> Reply {
        let pending = jobs.filter(\.pending)
        let cancelled = pending.filter { stopping || returned.contains($0.id) }.map(\.id)
        let grant = grants.first { grant in
            grant.until > now && !cancelled.contains(grant.id) &&
            pending.contains { $0.id == grant.id && $0.scope == grant.scope && $0.reason == .ready &&
                (!grant.automatic || $0.schedule == .automatic) }
        }
        let expires = min(issued + 7, grant?.until ?? .infinity)
        return Reply(until: expires, permit: issued <= now + 1 && expires > now ? [grant?.id].compactMap { $0 } : [], cancel: cancelled)
    }
}
#endif
