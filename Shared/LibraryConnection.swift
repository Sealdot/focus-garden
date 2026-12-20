import Foundation

struct PairResult: Decodable {
    let identity: LibraryIdentity
    let token: String
    let deviceID: String
}
struct Handshake: Decodable { let identity: LibraryIdentity }

extension Studio {
    static func endpointURL(_ address: String) throws -> URL {
        guard let parts = URLComponents(string: address.trimmed),
              let scheme = parts.scheme?.lowercased(), let host = parts.host?.lowercased(),
              !host.isEmpty, parts.user == nil, parts.password == nil, parts.query == nil,
              parts.fragment == nil, ["", "/"].contains(parts.path), let url = parts.url
        else { throw SyncFailure("请输入完整的服务地址。") }
        // Keep the legacy development service on loopback. Cleartext LAN
        // addresses would expose the code, bearer token and journal content.
        let local = ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host)
        let production = Bundle.main.object(forInfoDictionaryKey: "ShijingEnvironment") as? String == "production"
        guard scheme == "https" || (scheme == "http" && local && !production)
        else { throw SyncFailure("远程服务需要 HTTPS；HTTP 仅用于本地开发。") }
        return url.standardized
    }
    func credentialKey(_ identity: LibraryIdentity, _ url: URL) -> String {
        digest(Data((identity.key + "|" + (url.scheme ?? "") + "|" + (url.host ?? "").lowercased() + "|" +
                     String(url.port ?? (url.scheme == "https" ? 443 : 80))).utf8))
    }
    func isRevoked(_ token: String, for key: String) -> Bool {
        let saved = data.revokedCredential.flatMap { $0.key == key ? $0.digest : nil }
        guard saved != nil || unsavedRevocations[key] != nil else { return false }
        let fingerprint = digest(Data(token.utf8))
        return saved == fingerprint || unsavedRevocations[key] == fingerprint
    }
    func request(_ path: String, at root: URL, identity: LibraryIdentity? = nil,
                 token: String? = nil) throws -> URLRequest {
        var req = URLRequest(url: root.appendingPathComponent(path))
        if let identity {
            let key = credentialKey(identity, root)
            guard let auth = try token ?? secrets.read(key) else { throw SyncFailure("请先配对本设备") }
            if isRevoked(auth, for: key) { throw SyncFailure("此设备授权已撤销，请重新配对。") }
            req.setValue("Bearer " + auth, forHTTPHeaderField: "Authorization")
            req.setValue(identity.libraryID, forHTTPHeaderField: "X-Library-ID")
            req.setValue(identity.serverInstanceID, forHTTPHeaderField: "X-Instance-ID")
        }
        return req
    }
    func exchange(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let sentGeneration = generation
        let (bytes, response) = try await transport.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SyncFailure("响应协议有误。") }
        if sentGeneration == generation, http.statusCode == 403,
           (try? JSONDecoder().decode(ProblemBody.self, from: bytes))?.reason == "device_revoked" {
            revokeCredential(from: request)
        }
        return (bytes, http)
    }
    private func revokeCredential(from request: URLRequest) {
        guard let identity = data.identity, let url = request.url,
              let root = try? Self.endpointURL(data.endpoint),
              request.value(forHTTPHeaderField: "X-Library-ID") == identity.libraryID,
              request.value(forHTTPHeaderField: "X-Instance-ID") == identity.serverInstanceID,
              let bearer = request.value(forHTTPHeaderField: "Authorization"), bearer.hasPrefix("Bearer ") else { return }
        let key = credentialKey(identity, root)
        guard key == credentialKey(identity, url) else { return }
        let token = String(bearer.dropFirst(7))
        var keychainError: Error?
        do {
            if let current = try secrets.read(key) {
                guard current == token else { return }
                try secrets.remove(key)
            }
        } catch { keychainError = error }
        let marker = RevokedCredential(key: key, digest: digest(Data(token.utf8)))
        credentialsNeeded = true
        connection = "需要重新配对"
        unsavedRevocations[key] = marker.digest
        var next = data
        next.revokedCredential = marker
        let persisted = save(next)
        if persisted { unsavedRevocations.removeValue(forKey: key) }
        if let keychainError {
            notice = "设备授权已撤销。旧授权未从钥匙串移除：" + keychainError.localizedDescription
            if !persisted { notice = (notice ?? "") + " 本机撤销记录也未能保存。" }
        }
    }
    // Compatibility for selecting the address of a fresh, as-yet-unpaired test/client store.
    @discardableResult func setEndpoint(_ raw: String) -> Bool {
        guard data.nearby == nil, let url = try? Self.endpointURL(raw) else { return false }
        if data.endpoint == raw { return true }
        guard data.identity == nil, data.snapshot.projects.isEmpty, data.pending.isEmpty else { return false }
        var next = data
        next.endpoint = url.absoluteString
        return save(next)
    }
    var archiveDirectory: URL { directory.appendingPathComponent("workspaces") }
    func archiveURL(_ state: LocalState) -> URL {
        let key = state.identity?.key ?? digest(Data(("local:" + (state.spaceID ?? "")).utf8))
        return archiveDirectory.appendingPathComponent(key + ".json")
    }
    func archiveCurrent() throws {
        try FileManager.default.createDirectory(at: archiveDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(data).write(to: archiveURL(data), options: .privateLibrary)
    }
    func archivedStates() -> [LocalState] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: archiveDirectory, includingPropertiesForKeys: nil)) ?? []
        return urls.compactMap { url in
            try? JSONDecoder().decode(LocalState.self, from: Data(contentsOf: url))
        }.filter { $0.identity != data.identity || $0.spaceID != data.spaceID }
    }
    func openArchive(_ archived: LocalState) throws {
        guard storageReady else { throw SyncFailure("先恢复本地损坏的数据文件。") }
        guard data.nearby == nil else { throw SyncFailure("请先解除附近设备的连接。") }
        try archiveCurrent()
        let bytes = try Data(contentsOf: archiveURL(archived))
        var next = try JSONDecoder().decode(LocalState.self, from: bytes)
        next.nearby = nil
        try switchState(next)
        retry()
    }
    private func switchState(_ next: LocalState) throws {
        nearby.stop()
        let oldAnchor = anchor
        generation = UUID()
        restoreClock(next)
        guard save(next) else { anchor = oldAnchor; throw SyncFailure("无法保存目标工作区。") }
        credentialsNeeded = false
        faultCount = 0
        confirmedAt = nil
        snapshotTag = nil
        mustRead = true
        retryAt = .distantPast
        connection = "正在连接"
        nearby.resume()
    }

    func pair(address: String, code: String, attachCurrent: Bool) async throws {
        guard storageReady else { throw SyncFailure("先恢复本地损坏的数据文件。") }
        guard data.nearby == nil else { throw SyncFailure("请先解除附近设备的连接。") }
        nearby.cancelInvitation()
        let root = try Self.endpointURL(address)
        let launchGeneration = generation
        let (hello, hr) = try await exchange(request("v1/identity", at: root))
        guard hr.statusCode == 200 else { throw SyncFailure("服务身份握手失败（\(hr.statusCode)）") }
        let identity = try JSONDecoder().decode(Handshake.self, from: hello).identity
        if Bundle.main.object(forInfoDictionaryKey: "ShijingEnvironment") as? String == "production" && identity.environment != "production" {
            throw SyncFailure("正式客户端只接入正式环境身份。")
        }
        if identity.environment == "production" && root.scheme != "https" { throw SyncFailure("正式资料库需要 HTTPS") }
        if attachCurrent, let old = data.identity, (old.libraryID != identity.libraryID || old.accountID != identity.accountID) {
            throw SyncFailure("当前资料库已绑定。请单独打开目标工作区，或使用备份迁移。")
        }
        var req = try request("v1/pair", at: root)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        #if os(macOS)
        let deviceKind = "Mac"
        #else
        let deviceKind = "iPhone"
        #endif
        req.httpBody = try JSONEncoder().encode(["code":code.trimmed, "deviceName":deviceKind + " · " + String((data.spaceID ?? "").prefix(6))])
        let (bytes, r) = try await exchange(req)
        guard r.statusCode == 200 || r.statusCode == 201 else { throw SyncFailure("配对码无效、已使用或已过期（\(r.statusCode)）") }
        let result = try JSONDecoder().decode(PairResult.self, from: bytes)
        guard data.nearby == nil, result.identity == identity, generation == launchGeneration else { throw SyncFailure("连接目标已变化，请重新配对。") }
        let (stateBytes, sr) = try await exchange(request("v1/state", at: root, identity: identity, token: result.token))
        guard sr.statusCode == 200, try JSONDecoder().decode(Handshake.self, from: stateBytes).identity == identity,
              generation == launchGeneration else { throw SyncFailure("服务身份校验失败，本地工作区仍保留。") }
        let remote = try JSONDecoder().decode(Snapshot.self, from: stateBytes)
        var target: LocalState
        if data.identity == identity || attachCurrent {
            target = data
            if data.identity != identity {
                // A v1 snapshot can contain confirmed records absent from its outbox.
                // Only bind it to a service that really contains those prior versions.
                func backed(_ id: String, _ version: Int, _ remoteVersion: Int?) -> Bool {
                    let pending = data.pending.filter { $0.key == id }
                    let first = pending.first.map { $0.project?.version ?? $0.session!.version }
                    return (remoteVersion ?? 0) >= (first.map { $0 - 1 } ?? version)
                }
                guard data.snapshot.projects.allSatisfy({ p in backed(p.id,p.version,remote.projects.first { $0.id == p.id }?.version) }),
                      data.snapshot.sessions.allSatisfy({ s in backed(s.id,s.version,remote.sessions.first { $0.id == s.id }?.version) })
                else { throw SyncFailure("目标缺少已确认的历史。请先迁移服务库，或取消接入本机资料，单独打开空库。") }
            }
        } else if let archived = archivedStates().first(where: { $0.identity == identity }) {
            target = archived
        } else {
            target = LocalState()
            target.spaceID = UUID().uuidString
        }
        guard data.nearby == nil else { throw CancellationError() }
        nearby.cancelInvitation()
        try archiveCurrent()
        let newKey = credentialKey(identity, root)
        try secrets.write(result.token, for: newKey)
        target.identity = identity
        target.endpoint = root.absoluteString
        target.revokedCredential = nil
        try switchState(target)
        unsavedRevocations.removeValue(forKey: newKey)
        if !syncing { await sync() }
    }

    func fileURL(for hash: String) -> URL? {
        guard hash.utf8.count == 64, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              let id = data.spaceID, UUID(uuidString: id) != nil else { return nil }
        return directory.appendingPathComponent("files").appendingPathComponent(id).appendingPathComponent(hash)
    }
    func storeFile(_ bytes: Data) throws -> String {
        guard !bytes.isEmpty && bytes.count <= 16 * 1024 * 1024 else { throw SyncFailure("文件须在 16 MiB 以内且有内容。") }
        let hash = digest(bytes)
        guard let url = fileURL(for: hash) else { throw SyncFailure("本机文件目录不可用。") }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let old = try? Data(contentsOf: url), digest(old) == hash { return hash }
        try bytes.write(to: url, options: .privateLibrary)
        return hash
    }
    func fetchFile(_ hash: String) async throws -> URL {
        guard let url = fileURL(for: hash) else { throw SyncFailure("文件编号有误。") }
        if let bytes = try? Data(contentsOf: url), digest(bytes) == hash { return url }
        if let pair = data.nearby, !nearby.host {
            let reply = try await nearby.call(NearbyRequest(hash: hash))
            guard data.nearby == pair, reply.library == pair.library, reply.hash == hash,
                  let bytes = reply.bytes, digest(bytes) == hash else { throw SyncFailure("文件尚未取回或校验失败。") }
            _ = try storeFile(bytes)
            return url
        }
        guard let identity = data.identity else { throw SyncFailure("请配对后恢复此文件。") }
        let gen = generation
        let root = try Self.endpointURL(data.endpoint)
        let (bytes, r) = try await exchange(request("v1/files/" + hash, at: root, identity: identity))
        guard r.statusCode == 200, gen == generation, digest(bytes) == hash else { throw SyncFailure("文件尚未取回或校验失败（\(r.statusCode)）") }
        _ = try storeFile(bytes)
        return url
    }
}

extension Studio {
    /// Recovery is explicit and leaves the original bytes available for diagnosis.
    func recoverLocalState(from source: URL) throws {
        let bytes = try Data(contentsOf: source)
        var recovered = try JSONDecoder().decode(LocalState.self, from: bytes)
        recovered.nearby = nil
        guard (recovered.schemaVersion ?? 1) <= 2 else { throw SyncFailure("恢复文件来自更高版本。") }
        let projects = Set(recovered.snapshot.projects.map(\.id))
        let sessions = Set(recovered.snapshot.sessions.map(\.id))
        guard projects.count == recovered.snapshot.projects.count, sessions.count == recovered.snapshot.sessions.count,
              recovered.snapshot.sessions.allSatisfy({ projects.contains($0.projectID) }),
              recovered.snapshot.rewards.allSatisfy({ r in recovered.snapshot.sessions.contains { $0.id == r.sessionID && $0.projectID == r.projectID && $0.phase == .completed } }),
              Set(recovered.snapshot.rewards.map(\.sessionID)).count == recovered.snapshot.rewards.count,
              recovered.pending.allSatisfy({ ($0.project == nil) != ($0.session == nil) })
        else { throw SyncFailure("恢复文件内的场次、操作或奖励关联有误。") }
        if let old = try? Data(contentsOf: file) {
            try old.write(to: directory.appendingPathComponent("before-restore-" + digest(old) + ".json"), options: .privateLibrary)
        }
        if recovered.spaceID == nil { recovered.spaceID = UUID().uuidString }
        let previous = storageReady
        storageReady = true
        do { try switchState(recovered) } catch { storageReady = previous; throw error }
        retry()
    }
}
