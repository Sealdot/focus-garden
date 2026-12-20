import Foundation
import Network
import CryptoKit

enum NearbyPhase: Equatable {
    case idle, searching, searchHelp, inviting(String), connecting, online, offline, failed(String)
}

/// Only an explicit invitation uses the short code. The persistent listener
/// accepts one phone with a Keychain secret and never accepts a pairing code.
@MainActor final class NearbyLink {
    weak var studio: Studio?
    let host: Bool
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var channel: NearbyChannel?
    private var epoch = UUID()
    private var failures = 0
    private var timeout: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var requestBusy = false
    private var waitingRequests: [CheckedContinuation<Void, Never>] = []
    private var revision: UUID?
    private var invite: String?
    private var candidates: [NWEndpoint] = []
    private var tried: Set<NWEndpoint> = []
    private var deriving = false
    private var started: ContinuousClock.Instant?
    private let service: String
    var phase: NearbyPhase {
        get { studio?.nearbyPhase ?? .idle }
        set { if studio?.nearbyPhase != newValue { studio?.nearbyPhase = newValue } }
    }

    init(studio: Studio, host: Bool, service: String = NearbySecurity.service) {
        self.studio = studio
        self.host = host
        self.service = service
    }

    private func close() {
        epoch = UUID()
        listener?.cancel(); listener = nil
        browser?.cancel(); browser = nil
        channel?.connection.cancel(); channel = nil
        timeout?.cancel(); timeout = nil
        retry?.cancel(); retry = nil
        watchdog?.cancel(); watchdog = nil
        requestBusy = false
        let cancelled = waitingRequests
        waitingRequests.removeAll()
        for waiter in cancelled { waiter.resume() }
        revision = nil
        invite = nil
        started = nil
        failures = 0
        deriving = false
        candidates = []
        tried = []
    }

    func stop() { close(); phase = .idle }

    func cancelInvitation() {
        if studio?.data.nearby == nil { stop() }
    }

    func suspend() {
        guard !host else { return }
        close()
        phase = studio?.data.nearby == nil ? .idle : .offline
    }

    private func fail(_ reason: String) {
        close()
        phase = .failed(reason)
    }

    func begin(_ code: String) {
        guard let studio, studio.data.identity == nil, studio.data.nearby == nil,
              studio.storageReady, studio.storageError == nil, studio.data.spaceID != nil,
              NearbySecurity.isCode(code) else { return }
        if !studio.retainedProgress.isEmpty || studio.syncing {
            fail("请先保存本机资料。")
            return
        }
        if !host && studio.active != nil && studio.data.nearbyLibrary == nil {
            fail("请先结束手机上的专注，再连接 Mac。")
            return
        }
        close()
        let current = epoch
        invite = code
        started = .now
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, self.epoch == current, let started = self.started else { return }
            if self.phase == .searching { self.phase = .searchHelp }
            try? await Task.sleep(until: started.advanced(by: .seconds(120)), clock: .continuous)
            guard self.epoch == current else { return }
            self.fail(self.host ? "匹配码已过期，请在 Mac 上重新生成。" :
                "未能连接 Mac。请检查两端的 Wi-Fi 和本地网络权限，再用新的匹配码重试。")
        }
        if host {
            let name = NearbySecurity.invitation + UUID().uuidString.lowercased()
            phase = .inviting(code)
            derive(code, name: name) { [weak self] key in self?.listen(name, key: key) }
        } else {
            phase = .searching
            browse()
        }
    }

    private func derive(_ code: String, name: String, then: @escaping (Data) -> Void) {
        let current = epoch
        Task { [weak self] in
            let key = await Task.detached(priority: .userInitiated) {
                try? NearbySecurity.invitationKey(code: code, name: name)
            }.value
            guard let self, self.epoch == current else { return }
            guard let key else { self.fail("无法创建连接。"); return }
            then(key)
        }
    }

    func resume() {
        guard let studio, let pair = studio.data.nearby, studio.storageReady,
              studio.data.identity == nil, host || studio.visible,
              channel == nil, listener == nil, browser == nil, invite == nil else { return }
        close()
        phase = .offline
        guard let key = secret(pair) else { return }
        if host { listen(pair.service, key: key) } else { browse() }
    }

    private func secret(_ pair: NearbyPair) -> Data? {
        guard let studio, let value = try? studio.secrets.read(pair.key),
              let key = Data(base64Encoded: value), key.count == 32,
              String(digest(key).prefix(32)) == pair.id else {
            fail("连接凭据不可用，请解除连接后重新匹配。")
            return nil
        }
        return key
    }

    func forget() {
        guard let studio, let pair = studio.data.nearby else { stop(); return }
        close()
        var next = studio.data
        next.nearby = nil
        if studio.save(next) {
            studio.confirmedAt = nil
            phase = .idle
            do { try studio.secrets.remove(pair.key) }
            catch { phase = .failed("连接已停用，钥匙串清理失败。") }
        } else { resume() }
    }

    private func restart() {
        close()
        phase = .offline
        let current = epoch
        retry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, self.epoch == current else { return }
            self.resume()
        }
    }

    private func listen(_ name: String, key: Data) {
        let current = epoch
        do {
            let params = NearbySecurity.parameters(key: key)
            params.acceptLocalOnly = true
            let server = try NWListener(using: params)
            server.service = .init(name: name, type: service)
            listener = server
            server.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.epoch == current else { return }
                    if case .failed = state { self.unavailable() }
                    if case .waiting(.dns(-65570)) = state { self.unavailable() }
                }
            }
            server.newConnectionHandler = { [weak self] incoming in
                Task { @MainActor in
                    guard let self, self.epoch == current, self.channel == nil else { incoming.cancel(); return }
                    self.connect(incoming, name: name)
                }
            }
            server.start(queue: .main)
        } catch { unavailable() }
    }

    private func unavailable() {
        fail("请在系统设置中允许时景访问本地网络，然后重试。")
    }

    private func browse() {
        let current = epoch
        let params = NWParameters.tcp
        params.includePeerToPeer = false
        params.prohibitedInterfaceTypes = [.cellular, .other]
        let search = NWBrowser(for: .bonjour(type: service, domain: "local."), using: params)
        browser = search
        search.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.epoch == current else { return }
                if case .failed = state { self.unavailable() }
                if case .waiting(.dns(-65570)) = state { self.unavailable() }
            }
        }
        search.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in
                guard let self, self.epoch == current else { return }
                self.candidates = results.map(\.endpoint).filter { endpoint in
                    guard case .service(let name, _, _, _) = endpoint else { return false }
                    if let pair = self.studio?.data.nearby { return name == pair.service }
                    return self.invite != nil && name.hasPrefix(NearbySecurity.invitation)
                }
                self.tryNext()
            }
        }
        search.start(queue: .main)
    }

    private func tryNext() {
        guard !deriving, channel == nil, let endpoint = candidates.first(where: { !tried.contains($0) }),
              case .service(let name, _, _, _) = endpoint else { return }
        tried.insert(endpoint)
        if let code = invite {
            deriving = true
            phase = .connecting
            derive(code, name: name) { [weak self] key in
                guard let self else { return }
                self.deriving = false
                self.connect(NWConnection(to: endpoint, using: NearbySecurity.parameters(key: key)), name: name)
            }
        } else if let pair = studio?.data.nearby, let key = secret(pair) {
            connect(NWConnection(to: endpoint, using: NearbySecurity.parameters(key: key)), name: name)
        }
    }

    private func connect(_ connection: NWConnection, name: String) {
        let stream = NearbyChannel(connection)
        channel = stream
        deadline(stream, seconds: 12)
        connection.stateUpdateHandler = { [weak self, weak stream] state in
            Task { @MainActor in
                guard let self, let stream, self.channel === stream else { return }
                switch state {
                case .ready:
                    guard NearbySecurity.validate(stream.connection) else { self.dropped(stream); return }
                    do {
                        if self.invite != nil {
                            try await self.exchangeKeys(stream, name: name)
                        } else {
                            guard let pair = self.studio?.data.nearby, name == pair.service else {
                                self.dropped(stream); return
                            }
                            self.watchdog?.cancel()
                            self.phase = .online
                            if self.host { try await self.serve(stream, pair: pair) }
                            else { self.studio?.retry() }
                        }
                    } catch { self.dropped(stream) }
                case .failed, .cancelled: self.dropped(stream)
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func deadline(_ stream: NearbyChannel, seconds: UInt64) {
        watchdog?.cancel()
        watchdog = Task { [weak self, weak stream] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled, let stream else { return }
            self?.dropped(stream)
        }
    }

    private func dropped(_ stream: NearbyChannel) {
        guard channel === stream else { return }
        channel = nil
        stream.connection.cancel()
        watchdog?.cancel()
        guard invite != nil else { restart(); return }
        failures += 1
        if failures >= 5 { fail("匹配失败次数过多，请在 Mac 上重新生成匹配码。"); return }
        if !host {
            if candidates.contains(where: { !tried.contains($0) }) { tryNext() }
            else { fail("未能匹配。请核对两端的六位数字，并确认在同一网络。") }
        }
    }

    private func exchangeKeys(_ stream: NearbyChannel, name: String) async throws {
        guard let studio, let space = studio.data.spaceID, let started else { throw CancellationError() }
        let privateKey = Curve25519.KeyAgreement.PrivateKey()
        try await stream.send(privateKey.publicKey.rawRepresentation)
        let remote = try await stream.receive(limit: 32)
        let secret = try NearbySecurity.linkKey(privateKey, peer: remote, name: name)
        let library: String
        if host {
            library = space
            try await stream.send(Data(space.utf8))
        } else {
            let bytes = try await stream.receive(limit: 36)
            guard let value = String(data: bytes, encoding: .utf8), UUID(uuidString: value) != nil else { throw CancellationError() }
            library = value
        }
        guard started.duration(to: .now) < .seconds(120), channel === stream,
              studio.data.spaceID == space, studio.data.identity == nil,
              studio.data.nearby == nil, invite != nil else { throw CancellationError() }
        let pair = NearbyPair(library: library, id: String(digest(secret).prefix(32)))
        do { try studio.secrets.write(secret.base64EncodedString(), for: pair.key) }
        catch { fail("无法保存连接，请检查钥匙串及本机资料后重试。"); return }
        do {
            if host {
                guard try await stream.receive(limit: 1) == Data([1]), channel === stream,
                      started.duration(to: .now) < .seconds(120),
                      studio.data.spaceID == space, studio.data.identity == nil else { throw CancellationError() }
            }
            try studio.bindNearby(pair, host: host)
        } catch {
            try? studio.secrets.remove(pair.key)
            if channel === stream { fail("无法保存连接，请检查钥匙串及本机资料后重试。") }
            throw error
        }
        // Mark this as a durable link before the final write. A dropped socket
        // should retry the saved link, never go back to accepting the old code.
        invite = nil
        if !host { try await stream.send(Data([1])) }
        guard channel === stream else { return }
        close()
        resume()
    }

    private func serve(_ stream: NearbyChannel, pair: NearbyPair) async throws {
        while channel === stream {
            deadline(stream, seconds: 45)
            let frame = try await stream.receive(limit: 26 * 1024 * 1024)
            guard channel === stream, let studio, studio.data.nearby == pair, studio.data.spaceID == pair.library,
                  studio.data.identity == nil, studio.storageReady else { throw CancellationError() }
            let request = try JSONDecoder().decode(NearbyRequest.self, from: frame)
            let reply = try studio.nearbyReply(request)
            try await stream.send(JSONEncoder().encode(reply))
        }
    }

    func call(_ request: NearbyRequest) async throws -> NearbyReply {
        guard !host, phase == .online, let stream = channel else {
            throw SyncFailure("等待 Mac 连接，稍后重试。")
        }
        // Album cells may load together during a sync. Keep each request and
        // its reply on the same connection, handing the slot to one waiter.
        if requestBusy {
            await withCheckedContinuation { waitingRequests.append($0) }
            guard channel === stream, phase == .online else { throw CancellationError() }
        } else {
            requestBusy = true
        }
        defer {
            if channel === stream {
                watchdog?.cancel()
                if waitingRequests.isEmpty { requestBusy = false }
                else { waitingRequests.removeFirst().resume() }
            }
        }
        try Task.checkCancellation()
        deadline(stream, seconds: 30)
        do {
            try await stream.send(JSONEncoder().encode(request))
            let frame = try await stream.receive(limit: 32 * 1024 * 1024)
            guard channel === stream else { throw CancellationError() }
            return try JSONDecoder().decode(NearbyReply.self, from: frame)
        } catch {
            dropped(stream)
            throw error
        }
    }

    func synchronize() async throws {
        guard let studio, !host, let pair = studio.data.nearby, phase == .online,
              !requestBusy, !studio.syncing, studio.visible else { return }
        let gen = studio.generation
        studio.syncing = true
        defer { studio.syncing = false }
        repeat {
            let change = studio.mustRead ? nil : studio.data.pending.first
            if let item = change?.session {
                for (hash, old) in [(item.attachment, change?.baseSession?.attachment),
                                    (item.scenePhoto, change?.baseSession?.scenePhoto)] {
                    guard let hash, hash != old else { continue }
                    guard let file = studio.fileURL(for: hash), let bytes = try? Data(contentsOf: file),
                          digest(bytes) == hash else { throw SyncFailure("本机附件缺失，已保留待同步记录。") }
                    let receipt = try await call(NearbyRequest(hash: hash, bytes: bytes))
                    guard receipt.hash == hash, gen == studio.generation, pair == studio.data.nearby else { throw CancellationError() }
                }
            }
            let reply = try await call(NearbyRequest(revision: studio.mustRead ? nil : revision, change: change))
            guard studio.generation == gen, studio.data.nearby == pair, reply.library == pair.library else { throw CancellationError() }
            try studio.acceptNearby(reply, pair: pair, change: change)
            revision = reply.revision
            studio.mustRead = false
        } while !studio.data.pending.isEmpty && phase == .online
    }
}
