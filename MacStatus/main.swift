import Foundation

// A private per-app service. No Mach service registration, login item or port.
final class StatusEndpoint: NSObject, GardenStatusAPI {
    private let queue = DispatchQueue(label: "garden.status.read", qos: .utility)
    private static let passive = PassiveReaderPool { try CodexStatusReader() }
    private let subscription = AllowanceContinuity()
    private let watch = UUID()
    private var watching = false
    private var server: CodexStatusReader?
    private let allowance = DevinAllowance()
    private var previous = [String: LocalTurn]()

    func read(_ request: Data, reply: @escaping (Data) -> Void) {
        queue.async {
            let result: StatusResult
            do {
                guard request.count <= 8192 else { throw ReaderError.invalid }
                let operation = try JSONDecoder().decode(StatusRequest.self, from: request)
                switch operation {
                case .gate(let policy):
                    result = .jobs(try TaskMailbox().exchange(policy))
                case .context(let source, let session):
                    result = .context(try ActivityIndex().label(source, session: session))
                case .prepareChat:
                    self.server = try CodexStatusReader(chat: true)
                    result = try self.server?.read(operation) ?? .unsupported
                case .ask:
                    defer { self.server = nil }
                    result = try self.server?.read(operation) ?? .expired
                case .discover(.codex):
                    result = try Self.passive.read(watch: self.watch) { try $0.read(operation) }
                    self.watching = true
                case .usageSample:
                    result = try Self.passive.read { try $0.read(operation, subscription: self.subscription) }
                case .devinAllowance:
                    result = .sample(try self.allowance.read())
                case .inspect(.devin):
                    result = .inspection(try DecisionHooks().check(.devin))
                case .discover(.devin):
                    let turns = try ActivityIndex().devin(previous: self.previous)
                    self.previous = Dictionary(uniqueKeysWithValues: turns.map { ($0.session, $0) })
                    result = .activity(turns)
                case .decisions(let source, let checkActivity):
                    let signals = try DecisionHooks().signals(source)
                    result = .signals(source == .devin && checkActivity
                        ? ActivityIndex().pendingDevinSignals(signals) : signals)
                case .configureDecisions(let source, let enabled):
                    try DecisionHooks().configure(source, enabled: enabled)
                    result = .configured(enabled)
                default:
                    if self.server == nil { self.server = try CodexStatusReader() }
                    result = try self.server?.read(operation) ?? .unavailable
                }
            } catch DevinAllowance.Failure.review {
                result = .needsDirectoryReview
            } catch ReaderError.missing {
                result = .missingCLI
            } catch {
                self.server = nil
                result = .unavailable
            }
            reply((try? JSONEncoder().encode(result)) ?? Data())
        }
    }

    func close() {
        queue.async {
            self.server = nil
            if self.watching {
                Self.passive.disconnect(self.watch)
                self.watching = false
            }
        }
    }
}

final class Service: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // Only the containing app may request status, including in locally signed builds.
        let app = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard let expected = Bundle(url: app)?.executableURL?.resolvingSymlinksInPath() else { return false }
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN * 4))
        guard proc_pidpath(connection.processIdentifier, &path, UInt32(path.count)) > 0,
              URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath() == expected else { return false }
        let endpoint = StatusEndpoint()
        connection.exportedInterface = NSXPCInterface(with: GardenStatusAPI.self)
        connection.exportedObject = endpoint
        connection.invalidationHandler = { endpoint.close() }
        connection.interruptionHandler = { [weak connection] in connection?.invalidate() }
        connection.resume()
        return true
    }
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--garden-permission",
   let source = WatchSource(rawValue: CommandLine.arguments[2]) {
    // Always exit successfully without returning a permission decision.
    var payload = Data()
    while let chunk = try? FileHandle.standardInput.read(upToCount: 16384), !chunk.isEmpty {
        if payload.count <= 2_000_000 { payload.append(chunk) }
    }
    if payload.count <= 2_000_000 { try? DecisionHooks().consume(payload, source: source) }
    exit(0)
}

let service = Service()
let listener = NSXPCListener.service()
listener.delegate = service
listener.resume()
