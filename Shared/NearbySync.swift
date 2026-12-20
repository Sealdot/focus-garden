import Foundation

struct NearbyRequest: Codable {
    var revision: UUID?
    var change: Change?
    var hash: String?
    var bytes: Data?
}

struct NearbyReply: Codable {
    var library: String
    var revision: UUID
    var time: Double
    var snapshot: Snapshot?
    var ack: String?
    var version: Int?
    var conflict: String?
    var hash: String?
    var bytes: Data?
}

extension Studio {
    var hasLocalWork: Bool {
        !data.snapshot.projects.isEmpty || !data.snapshot.sessions.isEmpty || !data.pending.isEmpty || !(data.issues ?? []).isEmpty
    }

    func originalPhoneLibrary() -> LocalState? {
        let local = archivedStates().filter { $0.identity == nil && $0.nearbyLibrary == nil }
        if let key = data.priorPhoneSpaceID { return local.first { $0.spaceID == key } }
        // An older phone build did not record a return address. Avoid guessing between archives.
        return local.count == 1 ? local.first : nil
    }

    // A phone opens the Mac library in its own workspace. It never pushes an
    // unrelated phone history just because the two devices know the same code.
    func bindNearby(_ pair: NearbyPair, host: Bool) throws {
        guard data.identity == nil, data.nearby == nil, storageReady, storageError == nil,
              retainedProgress.isEmpty, !syncing else { throw SyncFailure("请先保存本机资料。") }
        var next = data
        if host {
            guard pair.library == data.spaceID else { throw CancellationError() }
        } else if data.nearbyLibrary != pair.library {
            guard active == nil else { throw SyncFailure("请先结束当前专注。") }
            if hasLocalWork { try archiveCurrent() }
            next = archivedStates().first(where: { $0.nearbyLibrary == pair.library && $0.identity == nil }) ?? LocalState()
            if next.spaceID == nil { next.spaceID = UUID().uuidString }
            next.nearbyLibrary = pair.library
            if hasLocalWork && data.nearbyLibrary == nil { next.priorPhoneSpaceID = data.spaceID }
            else if let original = data.priorPhoneSpaceID { next.priorPhoneSpaceID = original }
        }
        next.nearby = pair
        let prior = anchor
        if data.spaceID != next.spaceID { restoreClock(next) }
        guard save(next) else { anchor = prior; throw SyncFailure("无法保存连接。") }
        generation = UUID()
        mustRead = true
        credentialsNeeded = false
        confirmedAt = nil
    }

    func nearbyReply(_ request: NearbyRequest) throws -> NearbyReply {
        guard let pair = data.nearby, pair.library == data.spaceID, data.identity == nil,
              storageReady else { throw CancellationError() }
        var reply = NearbyReply(library: pair.library, revision: nearbyRevision, time: now)
        if let hash = request.hash {
            guard request.change == nil, let url = fileURL(for: hash) else { throw CancellationError() }
            if let bytes = request.bytes {
                guard digest(bytes) == hash else { throw SyncFailure("附件校验失败。") }
                reply.hash = try storeFile(bytes)
            } else if data.snapshot.sessions.contains(where: { $0.attachment == hash || $0.scenePhoto == hash }),
                      let bytes = try? Data(contentsOf: url), digest(bytes) == hash {
                reply.hash = hash
                reply.bytes = bytes
            }
            return reply
        }
        if let change = request.change {
            guard (change.project == nil) != (change.session == nil), !change.id.isEmpty else { throw CancellationError() }
            if let previous = data.pending.last(where: { $0.id == change.id }) {
                guard previous.project == change.project, previous.session == change.session else { throw CancellationError() }
            } else if let conflict = nearbyConflict(change) {
                reply.conflict = conflict
            } else {
                guard commit(change, recent: change.session?.projectID) else { throw SyncFailure("本机写入失败。") }
            }
            if reply.conflict == nil {
                reply.ack = change.id
                reply.version = change.project?.version ?? change.session?.version
            }
        } else if request.revision == nearbyRevision {
            return reply
        }
        reply.revision = nearbyRevision
        reply.snapshot = data.snapshot
        return reply
    }

    // Apply sequential edits, never a peer-supplied replacement of the Mac store.
    // Reuse the normal conflict/archive path for incompatible concurrent changes.
    private func nearbyConflict(_ change: Change) -> String? {
        if let project = change.project {
            let old = data.snapshot.projects.first { $0.id == project.id }
            guard project.version > 0, project.version < Int.max, project.version - 1 == old?.version ?? 0,
                  change.baseProject == old else { return "version_conflict" }
            guard !project.id.isEmpty, !project.name.trimmed.isEmpty, !project.cat.trimmed.isEmpty,
                  (1...86400).contains(project.preset?.seconds ?? 1) else { return "invalid_project" }
            for ref in [project.pinnedSessionID, project.continuationSessionID].compactMap({ $0 }) {
                guard data.snapshot.sessions.contains(where: {
                    $0.id == ref && $0.projectID == project.id && !$0.active &&
                        (ref != project.pinnedSessionID || $0.phase == .completed)
                }) else { return "invalid_reference" }
            }
            return nil
        }
        guard let item = change.session, !item.id.isEmpty, projects.contains(where: { $0.id == item.projectID }),
              (1...86400).contains(item.duration), !item.stopwatch || item.duration == 86400,
              abs(item.started) < 253402300800, !item.active || item.outcome == nil else { return "invalid_session" }
        let old = data.snapshot.sessions.first { $0.id == item.id }
        guard item.version > 0, item.version < Int.max, item.version - 1 == old?.version ?? 0,
              change.baseSession == old else { return "version_conflict" }
        if let old {
            guard item.started == old.started, item.projectID == old.projectID, item.duration == old.duration,
                  item.scene == old.scene, item.countUp == old.countUp,
                  old.scenePhoto == nil || item.scenePhoto == old.scenePhoto,
                  (item.entries ?? []).starts(with: old.entries ?? []),
                  (item.exclusions ?? []).starts(with: old.exclusions ?? []) else { return "invalid_session" }
            if !old.active {
                guard item.phase == old.phase, item.ended == old.ended, item.pauses == old.pauses else { return "version_conflict" }
            } else if old.phase == .paused && item.phase != .paused {
                guard item.pauses.count == old.pauses.count, item.pauses.dropLast() == old.pauses.dropLast(),
                      item.pauses.last?.start == old.pauses.last?.start, item.pauses.last?.end != nil,
                      item.active || item.pauses.last?.end == item.ended else { return "invalid_session" }
            } else if old.phase == .running && item.phase == .paused {
                guard item.pauses.count == old.pauses.count + 1, item.pauses.starts(with: old.pauses) else { return "invalid_session" }
            } else if item.pauses != old.pauses { return "invalid_session" }
        } else {
            guard item.phase == .running, item.pauses.isEmpty else { return "invalid_session" }
            if active != nil { return "active_session" }
            if records.contains(where: { ($0.ended ?? 0) > item.started }) { return "overlap_history" }
        }
        let entries = item.entries ?? []
        guard Set(entries.map(\.id)).count == entries.count,
              item.active == (item.ended == nil), item.phase == .completed || item.scenePhoto == nil,
              (item.phase == .paused) == (item.pauses.last.map { $0.end == nil } ?? false) else { return "invalid_session" }
        var cursor = item.started, paused = 0.0
        for (index, span) in item.pauses.enumerated() {
            guard span.start >= cursor, abs(span.start) < 253402300800 else { return "invalid_session" }
            cursor = span.start
            if let end = span.end {
                guard end >= cursor, abs(end) < 253402300800 else { return "invalid_session" }
                paused += end - cursor
                cursor = end
            } else if index != item.pauses.count - 1 { return "invalid_session" }
        }
        if let end = item.ended {
            let elapsed = end - item.started - paused
            guard end >= cursor, abs(end) < 253402300800,
                  item.phase == .completed ? abs(elapsed - Double(item.duration)) < 0.0001 : elapsed < Double(item.duration)
            else { return "invalid_session" }
        }
        var checked = item
        checked.exclusions = nil
        for cut in item.exclusions ?? [] {
            guard let end = cut.end, end <= (item.ended ?? item.started + Double(item.duration) + paused),
                  checked.exclude(from: cut.start, until: end), checked.exclusions?.last == cut else { return "invalid_session" }
        }
        for hash in [item.attachment, item.scenePhoto].compactMap({ $0 }) {
            guard let file = fileURL(for: hash), let bytes = try? Data(contentsOf: file),
                  digest(bytes) == hash else { return "local_file_missing" }
        }
        return nil
    }

    func acceptNearby(_ reply: NearbyReply, pair: NearbyPair, change: Change?) throws {
        guard data.nearby == pair, reply.library == pair.library, reply.time.isFinite,
              abs(reply.time - sample().wall) < 86400 else { throw SyncFailure("请检查两端的系统时间。") }
        if let snapshot = reply.snapshot {
            try verifyHistory(snapshot)
            let identity = LibraryIdentity(environment: "nearby", accountID: "local", libraryID: pair.library, serverInstanceID: pair.id)
            let receipt = ServerReply(identity: identity, serverTime: reply.time, ackID: reply.ack,
                                      ackVersion: reply.version, reason: reply.conflict)
            try ingest(snapshot, reply: receipt, op: change, conflict: reply.conflict,
                       calibrationChanged: calibrate(serverTime: reply.time))
        } else {
            guard change == nil else { throw SyncFailure("缺少同步回执。") }
            confirmedAt = reply.time
            if connection != "已同步" { connection = "已同步" }
        }
    }
}
