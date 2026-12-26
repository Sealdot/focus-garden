import Foundation
import AppKit
@testable import FocusGarden

/// Headless, two separate stores and a unique Bonjour type. Never opens the
/// installed library or authenticates against a normal Focus Garden device.
@main @MainActor enum NearbyTests {
    struct Failure: Error { let message: String }
    static func check(_ value: Bool, _ message: String) throws {
        guard value else { throw Failure(message: message) }
        print("PASS", message)
        fflush(stdout)
    }
    static func wait(_ message: String, seconds: Double = 18, until: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !until() && Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
        try check(until(), message)
    }
    static func main() async {
        do { try await run() }
        catch { print("FAIL", error); exit(1) }
    }
    static func run() async throws {
        guard let name = LibraryProfile.name, name.hasPrefix("qa-") else { throw Failure(message: "Use --library qa-UNIQUE") }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("nearby-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = "_sj" + UUID().uuidString.lowercased().prefix(8) + "._tcp"
        func make(_ host: Bool) -> Studio {
            let studio = Studio(directory: root.appendingPathComponent(host ? "mac" : "phone"))
            studio.nearby = NearbyLink(studio: studio, host: host, service: service)
            return studio
        }
        try check((try? Studio.endpointURL("http://192.168.1.2:8743")) == nil &&
                  (try? Studio.endpointURL("http://test.local:8743")) == nil &&
                  (try? Studio.endpointURL("https://example.com")) != nil &&
                  (try? Studio.endpointURL("http://127.0.0.1:8743")) != nil, "manual connection requires HTTPS off loopback")
        let mac = make(true), phone = make(false)
        defer { mac.nearby.stop(); phone.nearby.stop() }
        try check(NearbySecurity.isCode("012345") && !NearbySecurity.isCode("12345") &&
                  !NearbySecurity.isCode("１２３４５６"), "six ASCII digits, including leading zero")
        try check(mac.create(name: "Study", cat: "Chestnut", coat: .honey), "Mac project saved")
        try check(phone.create(name: "Local", cat: "Mocha", coat: .smoke), "phone project saved")
        try check(phone.quickStart(task: "Only on phone"), "start personal session before pairing")
        guard let localSession = phone.active?.id else { throw Failure(message: "no local timer") }
        try check(phone.finish(localSession, note: "Private draft") && phone.records.count == 1,
                  "existing phone record before pairing")
        let local = phone.data.spaceID
        let code = String(format:"%06d",Int.random(in:0...999999))
        let different = code == "123456" ? "000000" : "123456"
        phone.nearby.begin(code)
        phone.nearby.cancelInvitation()
        try check(phone.nearbyPhase == .idle && phone.data.spaceID == local, "cancel search keeps local workspace")
        mac.nearby.begin(code)
        mac.nearby.cancelInvitation()
        try check(mac.nearbyPhase == .idle && mac.data.nearby == nil, "cancel during code setup")
        mac.nearby.begin(code)
        phone.nearby.begin(different)
        try await wait("wrong code refused") { if case .failed = phone.nearbyPhase { return true }; return false }
        try check(mac.data.nearby == nil && phone.data.nearby == nil && phone.projects.first?.name == "Local",
                  "no access or workspace switch on failure")
        mac.nearby.cancelInvitation()
        try await Task.sleep(for: .seconds(2))
        phone.nearby.begin(code)
        try await wait("discovery shows troubleshooting within 15 seconds with no host", seconds: 15) {
            phone.nearbyPhase == .searchHelp
        }
        mac.nearby.begin(code)
        do {
            try await wait("matching code and authenticated reconnection", seconds: 30) {
                mac.nearbyPhase == .online && phone.nearbyPhase == .online
            }
        } catch {
            print("diagnostic",mac.data.nearby != nil,phone.data.nearby != nil,phone.nearbyPhase)
            throw error
        }
        try await wait("first Mac snapshot reached phone") { phone.projects.first?.name == "Study" && !phone.syncing }
        try check(phone.archivedStates().contains { $0.spaceID == local && $0.snapshot.projects.first?.name == "Local" },
                  "phone’s independent history archived")
        let navigation = WorkspaceNavigation()
        navigation.panel = .sync
        navigation.libraryChanged(paired: phone.data.nearby != nil)
        guard case .sync? = navigation.panel else { throw Failure(message: "pairing result closed") }
        try check(phone.originalPhoneLibrary()?.spaceID == local && phone.data.priorPhoneSpaceID == local &&
                  phone.nearbyPhase == .online, "late host connects, sync panel remains and original archive is identified")
        let previousRecords = phone.originalPhoneLibrary()?.snapshot.sessions.filter { !$0.active }
        try check(previousRecords?.count == 1 && previousRecords?.first?.id == localSession &&
                  phone.records.isEmpty && mac.records.isEmpty,
                  "one original phone record reported without merging it into the paired library")
        navigation.panel = .edit("previous-space-record")
        navigation.libraryChanged(paired: true)
        try check(navigation.panel == nil, "record editor never crosses workspaces")
        let token = try mac.secrets.read(mac.data.nearby!.key)!
        let bytes = try Data(contentsOf: mac.file)
        try check(bytes.range(of: Data(token.utf8)) == nil, "no connection secret in studio.json")
        try check(mac.quickStart(seconds: 1500, task:"draft"), "start on Mac")
        await phone.sync()
        guard let id = mac.active?.id else { throw Failure(message:"no active session") }
        try check(phone.active?.id == id && phone.pause(id), "same timer, pause on phone")
        await phone.sync()
        try check(mac.active?.phase == .paused && phone.data.pending.isEmpty, "pause acknowledged once")
        let hash = try phone.storeFile(Data(repeating: 50, count: 180000))
        try check(phone.changeSession(id) { $0.attachment = hash; return true }, "attach test file")
        await phone.sync()
        try check(mac.active?.attachment == hash && (try? Data(contentsOf: mac.fileURL(for: hash)!))?.count == 180000, "authenticated file upload")
        try FileManager.default.removeItem(at: phone.fileURL(for: hash)!)
        _ = try await phone.fetchFile(hash)
        try check((try? Data(contentsOf: phone.fileURL(for: hash)!))?.count == 180000, "verified file download")
        let extra = try mac.storeFile(Data("not shared".utf8))
        async let lookup = phone.nearby.call(NearbyRequest(hash: extra))
        async let asset = phone.nearby.call(NearbyRequest(hash: hash))
        async let refresh = phone.nearby.call(NearbyRequest())
        let (blocked, image, fresh) = try await (lookup, asset, refresh)
        try check(image.hash == hash && image.bytes.map(digest) == hash &&
                  fresh.snapshot == mac.data.snapshot, "concurrent photo and sync requests keep their own replies")
        try check(blocked.bytes == nil, "unreferenced files not disclosed")
        try check((try? mac.nearbyReply(NearbyRequest(hash: hash, bytes: Data([4])))) == nil,
                  "refuse an attachment with the wrong digest")
        let op = mac.data.pending.last!
        let count = mac.data.pending.count
        _ = try mac.nearbyReply(NearbyRequest(change: op))
        try check(mac.data.pending.count == count, "deduplicated replay of applied change")
        var stale = op
        stale.id = UUID().uuidString
        let conflict = try mac.nearbyReply(NearbyRequest(change: stale))
        try check(conflict.conflict == "version_conflict" && mac.data.pending.count == count,
                  "stale update cannot replace an accepted session")
        let invalid = NearbyPair(library: UUID().uuidString, id: UUID().uuidString)
        try check((try? phone.acceptNearby(conflict, pair: invalid, change: nil)) == nil,
                  "wrong library ignored")
        mac.nearby.stop(); phone.nearby.stop()
        try check(phone.resume(id) && phone.finish(id, note:"finished offline"), "offline work saved")
        let laptop = make(true), mobile = make(false)
        defer { laptop.nearby.stop(); mobile.nearby.stop() }
        laptop.nearby.resume(); mobile.nearby.resume()
        try await wait("restart with no code and replay offline edits", seconds:25) {
            laptop.records.first?.note == "finished offline" && mobile.data.pending.isEmpty
        }
        try check(laptop.records.count == 1 && laptop.records.first?.id == id && mobile.records.count == 1, "same session, no duplicates")
        guard let todo = laptop.addTodo("Mac checklist", nextStep: "Private step", sourceID: "local-only") else {
            throw Failure(message: "create local to-do while paired")
        }
        try check(laptop.sharesFocusRecords && laptop.startTodo(todo.id, seconds: 1500, countUp: true, includeTitle: false),
                  "start a linked count-up on Mac")
        await mobile.sync()
        try check(mobile.active?.stopwatch == true, "count-up reaches iPhone")
        guard let running = mobile.active else { throw Failure(message:"count-up missing") }
        try check(abs(running.displaySeconds(at: mobile.now) - (laptop.active?.displaySeconds(at: laptop.now) ?? -100)) <= 2 &&
                  running.displaySeconds(at: mobile.now) < 60, "count-up clock within two seconds, not 24 h countdown")
        try check(running.task.isEmpty && mobile.todos.isEmpty && mobile.todo(forSession: running.id) == nil,
                  "only the anonymous timer reaches the paired library")
        try check(mobile.pause(running.id), "pause count-up on phone")
        await mobile.sync()
        try check(laptop.active?.phase == .paused && mobile.finish(running.id), "count-up pause synced and saved")
        await mobile.sync()
        try check(laptop.active == nil && laptop.records.count == 2, "count-up saved on both devices")
        try check(laptop.todoSessions(todo).map(\.id) == [running.id] && laptop.openTodos.first?.nextStep == todo.nextStep &&
                  mobile.todos.isEmpty, "remote finish preserves the local link and leaves the to-do open")
        let a = laptop.data.nearby!
        laptop.nearby.forget()
        try check(laptop.data.nearby == nil && (try? laptop.secrets.read(a.key)) == nil && laptop.records.count == 2,
                  "unlink drops saved secret but retains local history")
        mobile.nearby.stop()
        if let pair = mobile.data.nearby { try mobile.secrets.remove(pair.key) }
        mobile.nearby.resume()
        try check(mobile.saveStatus.kind == .needsAttention && mobile.saveStatus.detail.contains("连接凭据"),
                  "missing credentials surfaced as action required")
        mobile.nearby.forget()
        try check((try? laptop.nearbyReply(NearbyRequest())) == nil, "no reads after unlink")
        try mobile.openArchive(mobile.archivedStates().first { $0.spaceID == local }!)
        try check(mobile.projects.first?.name == "Local" && mobile.records.count == 1 &&
                  mobile.records.first?.id == localSession && mobile.records.first?.note == "Private draft",
                  "switch back to original phone workspace and recover its exact record and note")
    }
}
