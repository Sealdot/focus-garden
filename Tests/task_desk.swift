import SwiftUI
@testable import FocusGarden

@MainActor private final class TestSource: TaskStatusReading {
    var replies = [(StatusResult) -> Void]()
    func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
        replies.append(reply)
    }
    func close() {}
}

/// Never creates a status item or orders a panel front.
@main @MainActor enum TaskDeskTest {
    static func main() async throws {
        guard let name = LibraryProfile.name, name.hasPrefix("qa-") else { exit(2) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: root)
            LibraryProfile.defaults.removePersistentDomain(forName: "studio.profile." + name)
        }
        let studio = Studio(directory: root)
        studio.networkUp = false
        let source = TestSource()
        let desk = TaskDesk(monitor: source)
        desk.attach(studio)
        precondition(!desk.isWaiting && !desk.showsCard && !desk.pending)
        precondition(studio.quickStart(seconds: 1500))
        let initial = studio.active!.id
        desk.begin(studio)
        precondition(studio.active?.phase == .running && desk.page == .waiting && source.replies.isEmpty)
        desk.update(\.check, "contrast")
        desk.go(.ask)
        desk.update(\.draft, "hello + & #中文?")
        let url = TaskDesk.compose(desk.round!.draft)!
        precondition(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == desk.round?.draft)
        let thread = UUID(), current = UUID(), previous = UUID()
        precondition(TaskDesk.threadID("codex://threads/" + thread.uuidString) == thread)
        precondition(TaskDesk.threadID("https://example.com/" + thread.uuidString) == nil)
        func sample(_ state: CodexTurn.State, _ id: UUID = current) -> CodexTurn {
            .init(thread: thread, id: id, started: Date(), state: state)
        }
        var reports = 0
        desk.onReport = { reports += 1 }
        desk.select(sample(.unconfirmed))
        try await Task.sleep(nanoseconds: 30_000_000)
        precondition(source.replies.count == 1)
        desk.detach()
        desk.select(sample(.running))
        try await Task.sleep(nanoseconds: 30_000_000)
        source.replies[0](.turns([sample(.done)]))
        precondition(!desk.pending && desk.working)
        source.replies[1](.turns([sample(.done, previous)]))
        precondition(desk.disconnected && !desk.pending)
        desk.retry()
        try await Task.sleep(nanoseconds: 30_000_000)
        desk.go(.ask)
        source.replies[2](.turns([sample(.done)]))
        desk.receive(sample(.failed))
        precondition(desk.pending && reports == 1 && desk.page == .ask && desk.round?.turn?.state == .done)
        desk.dismissBubble()
        desk.openMenu()
        precondition(desk.page == .review && desk.round?.draft == "hello + & #中文?" && desk.round?.check == "contrast")
        desk.go(.waiting)
        desk.openMenu()
        precondition(desk.page == .review && desk.pending)
        desk.update(\.next, "check text")
        precondition(studio.active?.phase == .running)
        precondition(studio.pause(initial))
        desk.returnToFocus(studio, resume: true)
        precondition(!desk.isWaiting && !desk.pending && studio.active?.id == initial &&
                     studio.active?.phase != .paused && desk.nextStep(studio) == "check text")
        desk.clearNext(studio)
        precondition(desk.nextStep(studio) == nil)
        desk.begin(studio)
        desk.select(sample(.done))
        precondition(desk.page == .review && !desk.pending && reports == 1)
        desk.finish()
        for state in [CodexTurn.State.failed, .stopped] {
            desk.begin(studio)
            desk.select(sample(.running))
            desk.receive(sample(state))
            precondition(desk.pending && desk.round?.turn?.state == state)
            desk.finish()
        }
        precondition(studio.pause(initial))
        desk.begin(studio)
        desk.go(.home)
        desk.finish()
        precondition(studio.active?.id == initial && studio.active?.phase == .paused)
        precondition(studio.resume(initial))
        for invalid in ["0", "1441", "2.5", ""] { precondition(FocusDraft.duration(invalid) == nil) }
        precondition(FocusDraft.duration(" 37 ") == 2220 && FocusDraft.duration("1440") == 86400)
        let screen = CGRect(x: -1200, y: 80, width: 1200, height: 680)
        let size = CGSize(width: 222, height: 85)
        for x in [-1200, -180] {
            for y in [80, 690] {
                let anchor = CGRect(x: x, y: y, width: 180, height: 65)
                let point = DeskBubble.position(size, anchor: anchor, screen: screen, below: false)
                precondition(screen.contains(CGRect(origin: point, size: size)))
            }
        }
        let shared = TaskDesk.shared
        let button = NSButton()
        let subscription = bindPawStatus(button, studio: studio)
        shared.begin(studio)
        let waiting = button.title
        shared.select(sample(.running))
        shared.receive(sample(.done))
        precondition(button.title != waiting && button.image != nil)
        shared.openMenu()
        precondition(shared.page == .review && shared.pending)
        shared.finish()
        withExtendedLifetime(subscription) {}
        print("PASS TaskDesk manual / active / mismatch / disconnect / late reply / completed / failed / stopped / deferred / draft / pause & resume / paw / geometry")
    }
}
