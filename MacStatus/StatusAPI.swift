#if os(macOS)
import Foundation

// Fixed operations only. No commands, file paths or model configuration.
// Chat requires its own one-use ticket, separate from read-only observations.
@objc(GardenStatusAPI) protocol GardenStatusAPI {
    func read(_ request: Data, reply: @escaping (Data) -> Void)
}

enum StatusRequest: Codable {
    case recent
    case turn(thread: UUID, turn: UUID?)
    case usage
    case discover(WatchSource)
    case decisions(WatchSource)
    case configureDecisions(WatchSource, enabled: Bool)
    case usageSample, devinAllowance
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
    var id: String { source.rawValue + "/" + session + "/" + turn }
}

struct UsageSample: Codable {
    /// A random identifier per continuous local account, not a user identifier.
    let continuity: UUID
    let windows: [CodexWindow]
}
#endif
