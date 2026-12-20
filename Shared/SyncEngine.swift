import Foundation

private struct HTTPProblem: Error {
    var status: Int
    var reason: String
    var retryAfter: Double?
}
struct ProblemBody: Decodable { let reason: String? }

extension Studio {
    func setVisible(_ foreground: Bool) {
        visible = foreground
        if foreground { nearby.resume() } else { nearby.suspend() }
        if foreground { retry() }
    }
    func retry() {
        retryAt = .distantPast
        faultCount = 0
        credentialsNeeded = false
        mustRead = true
        lastRead = .distantPast
        Task { await sync() }
    }
    private func problem(_ bytes: Data, _ r: HTTPURLResponse) -> HTTPProblem {
        let reason = (try? JSONDecoder().decode(ProblemBody.self, from: bytes))?.reason ?? "http_\(r.statusCode)"
        let header = r.value(forHTTPHeaderField: "Retry-After")
        var after = header.flatMap(Double.init)
        if after == nil, let header {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
            after = f.date(from: header)?.timeIntervalSinceNow
        }
        return HTTPProblem(status: r.statusCode, reason: reason, retryAfter: after)
    }

    private func delay(_ minimum: Double? = nil) {
        mustRead = true
        if !networkUp {
            connection = "离线"
            return
        }
        faultCount += 1
        let gap = faultCount >= 5 ? 300.0 : min(60, pow(2.0,Double(faultCount)) + Double.random(in: 0...0.8))
        retryAt = Date().addingTimeInterval(max(gap,minimum ?? 0))
        connection = faultCount >= 5 ? "服务冷却中" : "暂未连通"
    }
    private func assetHashes(_ op: Change) -> [String] {
        guard let s = op.session else { return [] }
        return [(s.scenePhoto,op.baseSession?.scenePhoto),(s.attachment,op.baseSession?.attachment)]
            .compactMap { value, base in value != base ? value : nil }
    }
    private func uploadFiles(_ op: Change, _ root: URL, _ identity: LibraryIdentity, generation gen: UUID) async throws {
        for hash in Set(assetHashes(op)) {
            guard gen == generation else { throw CancellationError() }
            guard let url = fileURL(for: hash), let bytes = try? Data(contentsOf: url), digest(bytes) == hash else {
                throw HTTPProblem(status: 400, reason: "local_file_missing", retryAfter: nil)
            }
            var req = try request("v1/files/" + hash, at: root, identity: identity)
            req.httpMethod = "PUT"
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.httpBody = bytes
            let (body,r) = try await exchange(req)
            guard r.statusCode == 200 else { throw problem(body,r) }
            struct Receipt: Decodable { let sha256: String; let identity: LibraryIdentity; let size: Int }
            let receipt = try JSONDecoder().decode(Receipt.self, from: body)
            guard receipt.sha256 == hash, receipt.identity == identity, receipt.size == bytes.count else { throw SyncFailure("文件回执与本地内容不符") }
        }
    }
    func ingest(_ remoteSnapshot: Snapshot, reply: ServerReply, op: Change?, conflict: String? = nil, calibrationChanged: Bool = false) throws {
        try verifyHistory(remoteSnapshot)
        var remote = remoteSnapshot, next = data
        if let op {
            if let conflict { quarantine(op, reason: conflict, remote: remote, in: &next) }
            else {
                let sentVersion = op.session?.version ?? op.project?.version
                guard reply.ackID == op.id, reply.ackVersion == sentVersion else { throw SyncFailure("回执与发送版本不符") }
                next.pending.removeAll { $0.id == op.id }
            }
        }
        for change in next.pending { remote.apply(change) }
        if let previous = active, let finished = remote.sessions.first(where: { $0.id == previous.id && !$0.active }) {
            // Publish the acknowledgement animation only after the new state is durable.
            if !data.snapshot.sessions.contains(where: { $0.id == finished.id && !$0.active }) {
                next.recent = finished.projectID
            }
        }
        if let incoming = remote.sessions.first(where: \.active), incoming.id != active?.id { next.recent = incoming.projectID }
        let changed = next.pending != data.pending || next.issues != data.issues || remote != data.snapshot || next.recent != data.recent
        let oldActive = active?.id
        if calibrationChanged || changed || abs((data.lastSyncedAt ?? 0) - reply.serverTime) >= 30 {
            next.snapshot = remote
            next.lastSyncedAt = reply.serverTime
            guard save(next, confirmingSync: true) else { throw SyncFailure("服务回执尚未存入本机，稍后会按原编号重试。") }
            if let oldActive, remote.sessions.contains(where: { $0.id == oldActive && !$0.active }) {
                response = (oldActive, Date())
            }
        }
        confirmedAt = reply.serverTime
        systemEntries.publish(self, confirmedAt: Date(timeIntervalSince1970: reply.serverTime))
        // Reading before a write confirms reachability, but does not prove the failing write recovered.
        if op != nil || next.pending.isEmpty {
            faultCount = 0
            retryAt = .distantPast
        }
        lastRead = Date()
        if let conflict { publishSaveNotice("本机输入已保留。请在同步设置查看冲突（\(conflict)）。") }
        let label = openIssues.isEmpty ? "已同步" : "需处理冲突"
        if connection != label { connection = label }
    }
    /// Compare the known durable prefix before accepting a whole-library replacement.
    /// This also catches an empty restore deployed with the old configured instance IDs.
    func verifyHistory(_ remote: Snapshot) throws {
        let p = Dictionary(remote.projects.map { ($0.id, $0.version) }, uniquingKeysWith: max)
        let s = Dictionary(remote.sessions.map { ($0.id, $0.version) }, uniquingKeysWith: max)
        var floors: [String:Int] = [:]
        for op in data.pending where floors[op.key] == nil {
            floors[op.key] = (op.project?.version ?? op.session!.version) - 1
        }
        let awarded = Dictionary(remote.rewards.map { ($0.sessionID,$0.projectID) }, uniquingKeysWith: { a, _ in a })
        let completed = remote.sessions.filter { $0.phase == .completed }
        let good = p.count == remote.projects.count && s.count == remote.sessions.count &&
            remote.sessions.allSatisfy { p[$0.projectID] != nil } &&
            awarded.count == remote.rewards.count && awarded.count == completed.count &&
            completed.allSatisfy { awarded[$0.id] == $0.projectID } &&
            data.snapshot.projects.allSatisfy { (p[$0.id] ?? 0) >= (floors[$0.id] ?? $0.version) } &&
            data.snapshot.sessions.allSatisfy { (s[$0.id] ?? 0) >= (floors[$0.id] ?? $0.version) }
        guard good else {
            credentialsNeeded = true
            connection = "服务缺少已确认历史"
            notice = "服务库少于本机已确认的历史。已暂停同步，请恢复服务备份或切换资料库。"
            throw SyncFailure("服务历史倒退")
        }
    }

    @discardableResult func calibrate(serverTime: Double) -> Bool {
        guard serverTime.isFinite else { return false }
        if requiresCalibration || (active == nil && abs(now - serverTime) > 3) {
            let value = active == nil ? serverTime : max(now,serverTime)
            anchor = ClockAnchor(sample(), logical: value)
            requiresCalibration = false
            clockWarning = value > serverTime + 3 ? "服务时间早于最后可靠锚点，已保留原计时下限。" : nil
            return true
        }
        return false
    }

    func sync() async {
        guard storageReady, !syncing else { return }
        if abs(now - sample().wall) > 5 && clockWarning == nil {
            clockWarning = "设备时间发生变化，当前工时继续按运行基准计算。"
            _ = save(data)
        }
        if data.nearby != nil {
            guard !credentialsNeeded else { return }
            do { try await nearby.synchronize() }
            catch let error as SyncFailure { publishSaveNotice(error.localizedDescription) }
            catch { /* The channel reconnects without discarding the queue. */ }
            return
        }
        guard let identity = data.identity else {
            if connection != "未配对" { connection = "未配对" }
            return
        }
        if Bundle.main.object(forInfoDictionaryKey: "ShijingEnvironment") as? String == "production" && identity.environment != "production" {
            connection = "请配对正式资料库"
            return
        }
        guard !credentialsNeeded, Date() >= retryAt else { return }
        guard let root = try? Self.endpointURL(data.endpoint) else {
            credentialsNeeded = true
            connection = "请使用 HTTPS 或附近连接"
            return
        }
        if !networkUp && !["localhost","127.0.0.1","[::1]","::1"].contains(root.host ?? "") {
            connection = "离线"
            return
        }
        if !visible && active == nil && data.pending.isEmpty { return }
        if data.pending.isEmpty && Date().timeIntervalSince(lastRead) < (active == nil && !visible ? 30 : 1.4) { return }
        let gen = generation
        syncing = true
        defer { syncing = false }
        do {
            let key = credentialKey(identity, root)
            let token: String?
            do { token = try secrets.read(key) }
            catch {
                credentialsNeeded = true
                connection = "设备钥匙串暂不可读"
                notice = error.localizedDescription
                return
            }
            guard let token else {
                credentialsNeeded = true
                connection = data.revokedCredential?.key == key || unsavedRevocations[key] != nil ? "需要重新配对" : "需要配对"
                return
            }
            if isRevoked(token, for: key) {
                credentialsNeeded = true
                connection = "需要重新配对"
                return
            }
            repeat {
                let op = mustRead ? nil : data.pending.first
                do {
                    var req = try request(op == nil ? "v1/state" : "v1/changes", at: root, identity: identity)
                    if op == nil, !mustRead, let tag = snapshotTag { req.setValue(tag, forHTTPHeaderField: "If-None-Match") }
                    if let op {
                        try await uploadFiles(op,root,identity,generation:gen)
                        guard gen == generation else { return }
                        req.httpMethod = "POST"
                        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        req.httpBody = try JSONEncoder().encode(op)
                    }
                    let (bytes, r) = try await exchange(req)
                    guard gen == generation else { return }
                    if r.statusCode == 304, op == nil, let tag = snapshotTag,
                       r.value(forHTTPHeaderField: "ETag") == tag,
                       r.value(forHTTPHeaderField: "X-Instance-ID") == identity.serverInstanceID,
                       r.value(forHTTPHeaderField: "X-Library-ID") == identity.libraryID,
                       let t = r.value(forHTTPHeaderField: "X-Server-Time").flatMap(Double.init) {
                        let calibrated = calibrate(serverTime: t)
                        if calibrated || abs((data.lastSyncedAt ?? 0) - t) >= 30 {
                            var next = data
                            next.lastSyncedAt = t
                            guard save(next, confirmingSync: true) else { return }
                        }
                        confirmedAt = t
                        lastRead = Date()
                        faultCount = 0
                        connection = openIssues.isEmpty ? "已同步" : "需处理冲突"
                        systemEntries.publish(self, confirmedAt: Date(timeIntervalSince1970:t))
                        return
                    }
                    let error = problem(bytes,r)
                    guard r.statusCode == 200 || (r.statusCode == 409 && op != nil && error.reason != "identity_mismatch")
                    else { throw error }
                    let reply = try JSONDecoder().decode(ServerReply.self, from: bytes)
                    guard reply.identity == identity else { throw HTTPProblem(status:409,reason:"identity_mismatch",retryAfter:nil) }
                    let snapshot = try JSONDecoder().decode(Snapshot.self, from: bytes)
                    try verifyHistory(snapshot)
                    let calibrated = calibrate(serverTime: reply.serverTime)
                    try ingest(snapshot, reply: reply, op: op, conflict: r.statusCode == 409 ? error.reason : nil, calibrationChanged: calibrated)
                    mustRead = false
                    snapshotTag = r.value(forHTTPHeaderField: "ETag")
                } catch let failure as HTTPProblem {
                    guard gen == generation else { return }
                    if failure.status == 401 || ["device_revoked", "identity_mismatch", "read_only"].contains(failure.reason) {
                        credentialsNeeded = true
                        connection = failure.reason == "identity_mismatch" ? "资料库身份已变化" : failure.reason == "read_only" ? "资料库只读" : "需要重新配对"
                        return
                    }
                    if let op, [400,403,413,422].contains(failure.status) {
                        let (bytes,r) = try await exchange(request("v1/state", at:root, identity:identity))
                        guard gen == generation else { return }
                        guard r.statusCode == 200 else { throw problem(bytes,r) }
                        let reply = try JSONDecoder().decode(ServerReply.self, from: bytes)
                        guard reply.identity == identity else { throw SyncFailure("资料库身份不符") }
                        try ingest(JSONDecoder().decode(Snapshot.self, from: bytes), reply: reply, op: op, conflict: failure.reason)
                    } else { delay(failure.retryAfter); return }
                }
            } while gen == generation && !data.pending.isEmpty
        } catch {
            guard gen == generation, !credentialsNeeded else { return }
            if let e = error as? URLError, e.code == .notConnectedToInternet {
                connection = "离线"
                retryAt = Date().addingTimeInterval(4)
            } else {
                delay()
                if let e = error as? URLError, e.code == .cannotConnectToHost && faultCount < 5 { connection = "离线" }
            }
        }
    }
}
