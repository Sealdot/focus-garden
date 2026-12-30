import SwiftUI
import Network
@testable import FocusGarden

// Native controls, including the segmented pickers and text field, need an
// AppKit host. This panel never appears on screen or takes keyboard focus.
@main @MainActor enum MenuRender {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, args[1] == "--profile", args[3] == "--library",
              let name = LibraryProfile.name, name.hasPrefix("qa-") else {
            throw Failure("Use --profile DIR and --library qa-UNIQUE")
        }
        let root = URL(fileURLWithPath: args[2], isDirectory: true)
        guard !FileManager.default.fileExists(atPath: root.path) else {
            throw Failure("Expected a fresh output directory")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        var clock = ClockSample(wall: 1_800_000_000, uptime: 60, boot: "menu-render")
        let studio = Studio(directory: root.appendingPathComponent("store"), clock: { clock })
        studio.networkUp = false
        let rest = CoffeeBreak.shared
        rest.attach(studio)
        defer {
            rest.skip()
            LibraryProfile.defaults.removePersistentDomain(forName: "studio.profile." + name)
        }

        var frames = Set<Data>()
        func render(_ state: String, dressing: Bool = false, dark: Bool = false, page: PawPage = .home) throws {
            let menu = MenuContent(dressing: dressing, page: page)
            let content = menu.environmentObject(studio)
                .environment(\.locale, Locale(identifier: AppLanguage.shared.choice.usesEnglish ? "en_US" : "zh_CN"))
                .environment(\.colorScheme, dark ? .dark : .light)
                .frame(width: 348)
                .fixedSize(horizontal: false, vertical: true)
            let host = NSHostingView(rootView: content)
            let panel = CompanionWindow(contentRect: NSRect(x: 0, y: 0, width: 348, height: 500),
                                        styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            defer { panel.close() }
            panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            panel.contentView = host
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            // Sparse task substeps size to their content. Bound the home and wait
            // surfaces separately so a duplicate toolbar cannot fill them again.
            let compact = ["idle", "task-wait", "task-choose", "task-ask"]
            let base = state.replacingOccurrences(of: "-dark", with: "").replacingOccurrences(of: "-en", with: "")
            let range: ClosedRange<CGFloat>
            if state.hasPrefix("page-") { range = 100...560 }
            else { range = compact.contains(base) ? 155...350 : 200...700 }
            guard size.width == 348, range.contains(size.height) else {
                throw Failure("Unexpected menu size for \(state): \(size)")
            }
            panel.setContentSize(NSSize(width: size.width, height: ceil(size.height)))
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            host.layoutSubtreeIfNeeded()
            // Scrolling groups report their content height after the first layout.
            // Refit the host as the real status popover does before capturing.
            let fitted = host.fittingSize
            guard fitted.width == 348, range.contains(fitted.height) else {
                throw Failure("Menu settled outside its size budget for \(state): \(fitted)")
            }
            panel.setContentSize(NSSize(width: fitted.width, height: ceil(fitted.height)))
            host.layoutSubtreeIfNeeded()
            guard !panel.isVisible, !panel.isKeyWindow,
                  let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                throw Failure("Missing offscreen surface for \(state)")
            }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]),
                  png.count > 4_096, frames.insert(png).inserted else {
                throw Failure("Empty or duplicate menu image for \(state)")
            }
            try png.write(to: root.appendingPathComponent(state + ".png"))
            print("PASS offscreen menu", state, bitmap.pixelsWide, "x", bitmap.pixelsHigh)
        }

        let language = AppLanguage.shared
        let initialLanguage = language.choice
        let menuPages: [PawPage] = [.more, .duration, .todos, .records, .desktop, .help, .settings,
                                    .preferences, .care, .queue, .volume, .volumeRules, .volumeHistory, .quit]
        for choice in [LanguageChoice.zhHans, .english] {
            language.choice = choice
            let suffix = choice == .english ? "-en" : ""
            try render("idle" + suffix)
            try render("idle" + suffix + "-dark", dark: true)
            for page in menuPages {
                let name = "page-" + page.rawValue + suffix
                try render(name, page: page)
                try render(name + "-dark", dark: true, page: page)
            }
        }
        language.choice = initialLanguage
        let initialTime = studio.defaultTime
        language.choice = .english
        guard studio.savePersonalTime(1440 * 60) else { throw Failure("Fixture duration") }
        try render("page-duration-long-en", page: .duration)
        language.choice = .zhHans
        guard studio.savePersonalTime(20 * 60) else { throw Failure("Fixture duration") }
        try render("page-duration-20-zh", page: .duration)
        language.choice = initialLanguage
        guard studio.savePersonalTime(initialTime) else { throw Failure("Restore fixture duration") }
        let desk = TaskDesk.shared
        desk.begin(studio)
        desk.update(\.check, "缩到手机宽度看浅色字")
        try render("task-wait")
        try render("task-wait-dark", dark: true)
        desk.go(.choose)
        try render("task-choose")
        try render("task-choose-dark", dark: true)
        desk.go(.ask)
        desk.update(\.draft, "怎样检查屏幕稿的对比度？")
        try render("task-ask")
        try render("task-ask-dark", dark: true)
        let turn = CodexTurn(thread: UUID(), id: UUID(), started: Date(), state: .done)
        desk.select(turn)
        try render("task-review")
        try render("task-review-dark", dark: true)
        desk.finish()
        let style = BrewStyle.shared
        style.nickname = "Maple"
        style.cup = .mint
        style.coat = .calico
        guard studio.quickStart(seconds: 1500), let session = studio.active else {
            throw Failure("Could not start the fixture")
        }
        clock.wall += 810
        clock.uptime += 810
        try render("active")
        try render("active-dark", dark: true)
        language.choice = .english
        try render("page-todos-active-en-dark", dark: true, page: .todos)
        language.choice = initialLanguage
        let coffee = DeskCoffee.shared
        let receipt = try Data(contentsOf: studio.file)
        let builder = DesktopCompanion.shared
        let caption = DesktopCompanion.peekLabel(BrewProgress.read(studio, breakLeft: 0, at: Date()), studio: studio)
        let cupMenu = builder.cupMenu(caption: caption)
        guard cupMenu.items.count == 2, !cupMenu.items[0].isEnabled, cupMenu.items[0].title == caption,
              cupMenu.items[1].isEnabled, cupMenu.items[1].title == coffee.title, !coffee.hasCoffee
        else { throw Failure("Empty cup offers one explicit action below the clock") }
        let pouredAt = Date()
        cupMenu.performActionForItem(at: 1)
        guard coffee.hasCoffee, !builder.cupMenu(caption: caption).items[1].isEnabled,
              try Data(contentsOf: studio.file) == receipt else { throw Failure("Menu pour must preserve focus") }
        // The home page no longer duplicates the desktop preview.
        try render("pour", page: .desktop)
        print("PASS native cup menu: clock, explicit brew, unchanged focus, no manual sip or refill")
        let pet = DesktopCompanion.shared
        let evidence = try Data(contentsOf: studio.file)
        let audio = AudioActivity(bundle: "com.apple.Music", input: false, output: true)
        let call = AudioActivity(bundle: "us.zoom.xos", input: true, output: true)
        pet.receiveAudio([audio], now: 0)
        pet.receiveAudio([audio], now: 2)
        guard pet.environment == .listening else { throw Failure("Music not reflected in pet") }
        pet.receiveAudio([audio, call], now: 4)
        try render("meeting")
        guard pet.panelHidden && !pet.petHidden && !LibraryProfile.defaults.bool(forKey: DesktopCompanion.Keys.hidden)
        else { throw Failure("Call must hide temporarily") }
        pet.setShowDuringMeeting(true)
        guard !pet.panelHidden else { throw Failure("One-call override") }
        pet.receiveAudio([audio], now: 12)
        guard !pet.showDuringMeeting && pet.environment == .listening else { throw Failure("Call ended") }
        pet.receiveAudio([call], now: 14)
        guard pet.panelHidden else { throw Failure("Second call must hide") }
        pet.receiveAudio([], now: 22)
        guard !pet.panelHidden && pet.environment == .normal && studio.active?.id == session.id,
              try Data(contentsOf: studio.file) == evidence else { throw Failure("Focus changed across call") }
        print("PASS meeting visibility: temporary hide, override reset, original focus and defaults intact")
        guard studio.pause(session.id) else { throw Failure("Could not pause") }
        try render("paused")
        try render("paused-dark", dark: true)
        let paused = try Data(contentsOf: studio.file)
        pet.peek()
        pet.peek()
        guard pet.peeking, pet.window == nil else { throw Failure("Expected an in-place time peek") }
        try render("peek", page: .desktop)
        let limit = Date(timeIntervalSinceNow: 5)
        while pet.peeking && Date() < limit {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        guard !pet.peeking, studio.active?.remaining(at: studio.now) == 690,
              try Data(contentsOf: studio.file) == paused else {
            throw Failure("Peek did not expire or changed the paused focus")
        }
        print("PASS repeated peeks expire without changing the paused session")
        guard studio.resume(session.id) else { throw Failure("Could not resume") }
        clock.wall += 690
        clock.uptime += 690
        guard studio.settleDueSessions() == 1, studio.growth.investedSeconds == 1500 else {
            throw Failure("Could not save exactly one completed session")
        }
        let before = try Data(contentsOf: studio.file)
        try render("done")
        rest.start(minutes: 5, studio: studio)
        guard rest.isRunning else { throw Failure("Break did not start") }
        // The peek expires at three seconds. The greeting lasts four and
        // must clear via its own timer even with the desktop window hidden.
        let limitForGreeting = pouredAt.addingTimeInterval(5.5)
        while coffee.picture.reaction != nil && Date() < limitForGreeting {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        guard coffee.picture.depth == 12, coffee.picture.pour == nil, coffee.picture.reaction == nil else {
            throw Failure("Coffee should outlast the completed focus round without replay")
        }
        print("PASS pour and reaction expire independently of focus, break and hidden panel",
              String(format: "%.2f s", Date().timeIntervalSince(pouredAt)))
        try render("break")
        let original = AppLanguage.shared.choice
        AppLanguage.shared.choice = .zhHans
        if original.usesEnglish { try render("coffee-zh", page: .desktop) }
        AppLanguage.shared.choice = .english
        try render("coffee-en", dark: true, page: .desktop)
        AppLanguage.shared.choice = original
        rest.skip()
        style.charm = .flower
        try render("dress", dressing: true)
        style.nickname = "LongName1234"
        try render("dress-dark", dressing: true, dark: true)
        pet.pet()
        guard try Data(contentsOf: studio.file) == before, !rest.isRunning else {
            throw Failure("Break or wardrobe changed the saved session")
        }
        print("PASS offscreen menu preserves the saved session")
        // A long private title belongs in the list, never on the unexpanded home card.
        guard let report = studio.keepTodo(sessionID: session.id, nextStep: "核对渠道差异"),
              studio.editTodo(report.id, title: "写周报 · " + String(repeating: "Channel comparison ", count: 4),
                              nextStep: "核对渠道差异"),
              studio.resumeChoice?.item?.id == report.id else { throw Failure("Missing continuation") }
        let beforeBrowsing = try Data(contentsOf: studio.file)
        language.choice = .zhHans
        try render("resume-zh-dark", dark: true)
        language.choice = .english
        try render("resume-en-dark", dark: true)
        try render("page-todos-long-en-dark", dark: true, page: .todos)
        language.choice = initialLanguage
        // Keep the real panel hidden throughout. Inject the first sample before
        // yielding the main actor, then cancel the reader via manual hide.
        pet.attach(studio)
        pet.receiveAudio([call], now: 30)
        guard let panel = pet.window, !panel.isVisible, pet.meetingHidden else { throw Failure("Startup call") }
        let frame = DesktopCompanion.persistedFrame()
        pet.setDisplayScope(.follow)
        pet.setPetHidden(true)
        pet.receiveAudio([], now: 40)
        guard pet.petHidden && pet.panelHidden && !panel.isVisible && pet.displayScope == .follow,
              DesktopCompanion.persistedFrame() == frame, try Data(contentsOf: studio.file) == beforeBrowsing
        else { throw Failure("Manual hide or scope lost") }
        print("PASS startup call: offscreen panel, manual hide survives hangup, fixed position and follow mode intact")
        try failedWriteTrial(at: root.appendingPathComponent("offline", isDirectory: true))
        try realTimeTrial(at: root.appendingPathComponent("trial", isDirectory: true))
    }

    /// Force an actual atomic-write failure after the timer reaches zero.
    /// Only the new fixture's JSON is moved, never a live library.
    private static func failedWriteTrial(at directory: URL) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: directory.path) else { throw Failure("Expected a new offline fixture") }
        var clock = ClockSample(wall: 1_800_200_000, uptime: 60, boot: "offline-retry")
        let store = Studio(directory: directory, clock: { clock })
        store.networkUp = false
        store.data.endpoint = ""
        store.transport.invalidateAndCancel()
        guard store.data.identity == nil,
              store.create(name: "B", cat: "Maple", coat: .smoke), let b = store.selected,
              store.create(name: "A", cat: "Toast", coat: .honey), let a = store.selected,
              store.start(projectID: a.id, task: "Outline", tags: ["draft"], duration: 60),
              let first = store.active, store.appendProgress(first.id, text: "Page one") else {
            throw Failure("Could not prepare project A")
        }
        func blockWrite(_ attempt: () -> Bool) throws {
            let backup = directory.appendingPathComponent("before-write.json")
            let original = try Data(contentsOf: store.file)
            try files.moveItem(at: store.file, to: backup)
            try files.createDirectory(at: store.file, withIntermediateDirectories: false)
            let succeeded = attempt()
            guard try files.contentsOfDirectory(atPath: store.file.path).isEmpty else {
                throw Failure("The write blocker should be empty")
            }
            try files.removeItem(at: store.file)
            try files.moveItem(at: backup, to: store.file)
            guard !succeeded, store.storageError != nil, store.saveStatus.kind == .writeFailed,
                  try Data(contentsOf: store.file) == original else {
                throw Failure("A failed commit must report the error and preserve the previous file")
            }
        }

        let queued = store.data.pending
        clock.uptime += 60
        clock.wall += 60
        try blockWrite { store.settleDueSessions() != 0 }
        let cup = BrewProgress.read(store, breakLeft: 0, at: Date())
        guard store.active?.id == first.id, store.active?.remaining(at: store.now) == 0,
              store.response == nil, cup.level == 3, cup.caption == (uiEnglish ? "Saving…" : "等待保存"),
              store.growth == Studio.GrowthStats(), store.paws.days.isEmpty, store.data.snapshot.rewards.isEmpty,
              store.data.pending == queued else {
            throw Failure("A failed settlement must stay pending with no growth or reward")
        }
        guard store.settleDueSessions() == 1, store.settleDueSessions() == 0,
              store.storageError == nil, store.active == nil, store.records.count == 1,
              let done = store.records.first, done.id == first.id, done.phase == .completed,
              done.task == "Outline", done.note == "Page one", done.tags == ["draft"],
              let photo = done.scenePhoto, let file = store.fileURL(for: photo),
              try digest(Data(contentsOf: file)) == photo,
              store.growth.investedSeconds == 60, store.paws.invested(through: store.paws.today) == 60,
              store.data.pending.count == queued.count + 1,
              store.data.snapshot.rewards.map(\.id) == [first.id],
              BrewProgress.read(store, breakLeft: 0, at: Date()).level == 4 else {
            throw Failure("Retry should settle the original session exactly once")
        }
        print("PASS offline settlement: atomic write failed, saucer stayed at 3/4, retry saved one session and reward")

        store.select(b.id)
        let suite = "studio.offline.qa." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { throw Failure("Missing offline suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let rest = CoffeeBreak(defaults: defaults, now: { Date(timeIntervalSince1970: clock.wall) })
        rest.start(minutes: 5, studio: store)
        let beforeStart = store.data.pending
        try blockWrite { store.quickStart(seconds: done.duration) }
        clock.uptime += 5
        clock.wall += 5
        rest.refresh()
        guard store.active == nil, rest.remaining == 295, store.data.pending == beforeStart else {
            throw Failure("Failed start should preserve the original break deadline")
        }
        guard store.quickStart(seconds: done.duration), !rest.isRunning, let next = store.active,
              next.projectID == b.id, next.id != done.id, next.duration == done.duration,
              next.task.isEmpty, next.note.isEmpty, next.tags.isEmpty, next.scenePhoto == nil,
              store.records == [done], try digest(Data(contentsOf: file)) == photo else {
            throw Failure("Repeating a duration should leave the original project and photo intact")
        }
        let disk = try JSONDecoder().decode(LocalState.self, from: Data(contentsOf: store.file))
        guard disk.snapshot.sessions == [done, next], disk.snapshot.rewards.map(\.id) == [done.id],
              disk.pending == store.data.pending, store.pause(next.id) else {
            throw Failure("Persisted project switch or queued changes do not match")
        }
        print("PASS failed start kept break ticking, retry used B with only A's duration and preserved A's photo hash")
    }

    /// Exercise the production deadline task on a real clock, with no menu
    /// or companion window attached. Only the scheduler may end this round.
    private static func realTimeTrial(at directory: URL) throws {
        guard !FileManager.default.fileExists(atPath: directory.path) else {
            throw Failure("A trial requires a fresh local store")
        }
        let trial = Studio(directory: directory)
        guard trial.data.identity == nil else { throw Failure("The trial must be unpaired") }
        trial.data.endpoint = ""
        trial.transport.invalidateAndCancel()
        trial.activate()
        trial.monitor.cancel()
        trial.networkUp = false
        guard trial.quickStart(seconds: 30), let session = trial.active else {
            throw Failure("Could not start real-time trial")
        }
        var levels: [Int] = []
        while true {
            let elapsed = trial.now - session.started
            let progress = BrewProgress.read(trial, breakLeft: 0, at: Date())
            if levels.last != progress.level {
                levels.append(progress.level)
                print("Real-time trial", String(format: "%.2f s", elapsed), "saucer", progress.level, "of 4")
            }
            if trial.active == nil { break }
            guard elapsed < 50 else { throw Failure("Automatic settlement timed out") }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        guard levels == [0, 1, 2, 3, 4],
              trial.records.count == 1, let done = trial.records.first,
              done.id == session.id, done.phase == .completed, done.invested == 30,
              trial.growth.investedSeconds == 30, trial.data.snapshot.rewards.map(\.id) == [session.id],
              let photo = done.scenePhoto, let file = trial.fileURL(for: photo),
              try digest(Data(contentsOf: file)) == photo,
              !trial.menuClockTimerActive, trial.settleDueSessions() == 0 else {
            throw Failure("Expected one automatically saved round, one intact photo and four lit saucer marks")
        }
        let disk = try JSONDecoder().decode(LocalState.self, from: Data(contentsOf: trial.file))
        guard disk.snapshot.sessions == [done], disk.snapshot.rewards == trial.data.snapshot.rewards else {
            throw Failure("Saved trial and in-memory results differ")
        }
        print("PASS real-time 30s: automatic settlement, one session, one verified photo, no second settlement")
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
