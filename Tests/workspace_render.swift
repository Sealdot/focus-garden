import SwiftUI
@testable import FocusGarden

/// Exercise the two real SwiftUI roots in AppKit without showing a panel, taking
/// application focus or loading a normal library. No external AX permission needed.
@main @MainActor enum WorkspaceReview {
    struct Failure: LocalizedError {
        let reason: String
        init(_ reason: String) { self.reason = reason }
        var errorDescription: String? { reason }
    }

    @MainActor final class QueueFixture: TaskStatusReading {
        var visible = true
        var request = GateJob(id: UUID(), tool: .codex, action: .build, project: "星河 3.2.5",
                              folder: String(repeating: "a", count: 64), created: 1_798_610_400, updated: 1_798_610_402,
                              stage: .waiting, reason: .memory,
                              detail: .init(work: .compile, configuration: .release, platform: .mac))
        func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
            if case .gate = request { reply(.jobs(visible ? [self.request] : [])) } else { reply(.unsupported) }
        }
        func close() {}
    }

    static func reviewEnvelope(_ studio: Studio, shot: (Host, String) throws -> Void) throws {
        let desk = TaskDesk.shared
        let menu = MenuPresentation.shared
        let oldTask = menu.showTask, oldPage = menu.showPage
        let host = PetHost(rootView: DesktopPetView().environmentObject(studio))
        let panel = Host(contentRect: NSRect(x: 0, y: 0, width: 200, height: 116),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        defer {
            menu.showTask = oldTask
            menu.showPage = oldPage
            desk.finish()
            panel.close()
        }
        // No opaque artwork under the badge. This must work even above a transparent sky.
        host.mask = { [] }
        var pages = [PawPage](), tasks = 0, taps = 0
        menu.showPage = { pages.append($0) }
        menu.showTask = { tasks += 1; desk.openMenu() }
        host.onTap = { _ in taps += 1 }
        let center = NSPoint(x: 186, y: 102)
        func hits(_ point: NSPoint) -> Bool {
            host.hitTest(host.convert(host.convert(point, from: nil), to: host.superview)) === host
        }
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: center, modifierFlags: [], timestamp: 0,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 1,
                               clickCount: 1, pressure: 1)!
        }
        let down = event(.leftMouseDown), up = event(.leftMouseUp)
        guard !hits(center) else { throw Failure("Empty sky blocked mouse") }
        desk.begin(studio)
        let turn = CodexTurn(thread: UUID(), id: UUID(), started: Date(), state: .running)
        desk.select(turn)
        desk.receive(CodexTurn(thread: turn.thread, id: turn.id, started: turn.started, state: .done))
        desk.openHome()
        try shot(panel, "task-envelope")
        guard host.acceptsFirstMouse(for: down), hits(center), !hits(NSPoint(x: 170, y: 102)) else { throw Failure("Pending envelope hit region") }
        host.mouseDown(with: down)
        host.mouseUp(with: up)
        guard tasks == 1, desk.page == .review, desk.pending else { throw Failure("Task envelope missed review") }
        desk.finish()
        guard !hits(center) else { throw Failure("Cleared envelope still intercepted clicks") }

        let client = OfflineInbox()
        client.daily = 3
        let suite = "studio.envelope." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let inbox = LiveInbox(defaults: prefs, report: { _ in }, makeClient: { client })
        menu.showTask = { tasks += 1; desk.openMenu(inbox: inbox) }
        inbox.toggleUsage(true, source: .devin)
        defer { inbox.toggleUsage(false, source: .devin) }
        tick(host)
        host.envelope = { PetEnvelope.target(queue: .shared, desk: desk, inbox: inbox) }
        guard inbox.badge == 1, hits(center) else { throw Failure("Unread envelope ignored") }
        host.mouseDown(with: down)
        host.mouseUp(with: up)
        guard tasks == 2, inbox.visible, inbox.badge == 1 else { throw Failure("Unread click lost or dismissed alert") }
        host.mouseDown(with: down)
        var job = UUID()
        host.envelope = { .queue(job) }
        host.mouseUp(with: up)
        host.mouseDown(with: down)
        job = UUID()
        host.mouseUp(with: up)
        guard pages.isEmpty, tasks == 2 else { throw Failure("Click redirected to a different alert") }
        host.mouseDown(with: down)
        host.mouseUp(with: up)
        guard pages == [.queue], tasks == 2, taps == 0 else { throw Failure("Wrong queue or pet action") }
        print("PASS hidden pet envelope: transparent sky, task review, unread, stale clicks and queue")
    }

    static func reviewCare(_ studio: Studio, shot: (Host, String) throws -> Void) throws {
        let suite = "qa-feature-" + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        let tips = FeatureTips(defaults: prefs)
        let client = QueueFixture()
        let queue = CareCoordination(client: client, defaults: prefs)
        defer {
            queue.setEnabled(false)
            prefs.removePersistentDomain(forName: suite)
            AppLanguage.shared.choice = .zhHans
        }
        let oldPage = MenuPresentation.shared.showPage
        var selected: PawPage?
        MenuPresentation.shared.showPage = { selected = $0 }
        defer { MenuPresentation.shared.showPage = oldPage }
        var closed = 0
        let surface = FeatureSuggestion(tip: .care, close: { closed += 1 }, tips: tips)
            .buttonStyle(.plain).font(.gardenLink).foregroundStyle(Color.ink)
            .padding(GardenSpace.related).frame(width: 222)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: GardenRadius.card))
            .overlay(RoundedRectangle(cornerRadius: GardenRadius.card).strokeBorder(Color.ink, lineWidth: 1.5))
        let tip = mounted(surface, studio: studio, width: 222, height: 140)
        if let view = tip.contentView { tip.setContentSize(view.fittingSize) }
        try shot(tip, "care-feature-tip")
        try press("tips.view", in: tip)
        guard selected == .care && !ComputerCare.shared.enabled && closed == 1 else { throw Failure("View opted in") }
        try press("tips.later", in: tip)
        try press("tips.hide", in: tip)
        guard closed == 3, tips.schedule.next["care"] != nil, tips.schedule.hidden.contains("care")
        else { throw Failure("Tip actions did not persist") }
        tip.close()
        queue.setEnabled(true)
        func page(_ scheme: ColorScheme = .light) -> some View {
            let colors = GardenPalette(scheme)
            return VStack(alignment: .leading, spacing: GardenSpace.group) {
                Text(tr("安排重任务", "Coordinate jobs")).font(.gardenSection)
                CoordinationPanel(queue: queue, care: .shared)
            }.padding(16).frame(width: 348).fixedSize(horizontal: false, vertical: true)
                .background(colors.paper).font(.gardenBody).buttonStyle(.plain)
                .foregroundStyle(colors.ink).tint(colors.accent).environment(\.colorScheme, scheme)
        }
        let body = page()
        let panel = mounted(body, studio: studio, width: 348)
        guard client.request.taskTitle == "编译 Mac 发布版", client.request.impact.contains("优化代码"),
              client.request.status.contains("内存吃紧") else { throw Failure("Missing job explanation") }
        try shot(panel, "care-queue-request")
        for id in ["queue.once", "queue.day", "queue.return"] {
            let item = try button(id, in: panel)
            guard let frame = item.accessibilityFrame?(), frame.height >= GardenSurface.menu.tapHeight
            else { throw Failure("Small job action " + id) }
        }
        let dark = mounted(page(.dark), studio: studio, width: 348)
        try shot(dark, "care-queue-dark")
        dark.close()
        try press("queue.once", in: panel)
        try shot(panel, "care-queue-once")
        guard queue.plan.allowed(client.request, now: Date()), queue.plan.today.isEmpty else { throw Failure("Bad scope") }
        try press("queue.reserve", in: panel)
        guard queue.plan.reservedUntil != nil else { throw Failure("No reserve") }
        try shot(panel, "care-queue-reserved")
        try press("queue.reserve", in: panel)
        guard queue.plan.reservedUntil == nil else { throw Failure("Reserve didn't release") }
        try press("queue.return", in: panel)
        guard queue.plan.returned.contains(client.request.id) else { throw Failure("Not withdrawn") }
        queue.setEnabled(false)
        guard queue.plan.today.isEmpty && queue.jobs.isEmpty else { throw Failure("Old authorizations") }
        queue.setEnabled(true)
        if let root = panel.contentView {
            tick(root)
            panel.setContentSize(NSSize(width: 348, height: ceil(root.fittingSize.height)))
            tick(root)
        }
        try press("queue.day", in: panel)
        guard queue.plan.today.isEmpty, !queue.plan.allowed(client.request, now: Date()) else { throw Failure("Preview granted access") }
        try shot(panel, "care-queue-confirm")
        try press("queue.day.cancel", in: panel)
        guard queue.plan.today.isEmpty, !queue.plan.allowed(client.request, now: Date()) else { throw Failure("Back granted access") }
        try press("queue.day", in: panel)
        try press("queue.day.confirm", in: panel)
        guard queue.plan.today.count == 1 else { throw Failure("Missing daily scope") }
        try shot(panel, "care-queue-day")
        try press("queue.revoke", in: panel)
        guard !queue.plan.allowed(client.request, now: Date()) else { throw Failure("Day scope not revoked") }
        try press("queue.day", in: panel)
        client.request.detail?.configuration = .debug
        queue.refresh()
        if let root = panel.contentView { tick(root) }
        _ = try button("queue.once", in: panel)
        guard queue.plan.today.isEmpty else { throw Failure("Scope change kept confirmation") }
        client.request.stage = .running
        queue.refresh()
        try shot(panel, "care-queue-running")
        let home = mounted(MenuContent(queue: queue).frame(width: 348).fixedSize(horizontal: false, vertical: true),
                           studio: studio, width: 348)
        guard (try? button("menu.careNotice", in: home)) == nil else { throw Failure("Running job requested action") }
        client.visible = false
        queue.refresh()
        try shot(home, "care-queue-missing-home")
        guard (try? button("menu.careNotice", in: home)) == nil else { throw Failure("Missing receipt on home") }
        try shot(panel, "care-queue-missing")
        guard let frame = try button("queue.dismissReceipt", in: panel).accessibilityFrame?(),
              frame.height >= GardenSurface.menu.tapHeight else { throw Failure("Small dismissal target") }
        try press("queue.dismissReceipt", in: panel)
        queue.refresh()
        try shot(panel, "care-queue-dismissed")
        guard queue.missingReceipts.isEmpty, (try? button("queue.dismissReceipt", in: panel)) == nil
        else { throw Failure("Receipt returned after dismissal") }
        client.visible = true
        client.request = GateJob(id: UUID(), tool: .devin, action: .simulator, project: "星河 2.0",
                                 folder: String(repeating: "b", count: 64), created: 20, updated: 21,
                                 stage: .waiting, reason: .lock)
        queue.invalidate()
        queue.refresh()
        try shot(panel, "care-queue-simulator")
        try press("menu.careNotice", in: home)
        _ = try button("queue.once", in: home)
        home.close()
        client.request = GateJob(id: UUID(), tool: .antigravity, action: .build, project: "星河笔记多窗口工作区体验版 3.2.5",
                                 folder: String(repeating: "c", count: 64), created: 30, updated: 31,
                                 stage: .waiting, reason: .cpu,
                                 detail: .init(work: .test, configuration: .debug, platform: .iosSimulator))
        queue.invalidate()
        queue.refresh()
        try shot(panel, "care-queue-test")
        AppLanguage.shared.choice = .english
        queue.invalidate()
        queue.refresh()
        let english = mounted(page(), studio: studio, width: 348)
        try shot(english, "care-queue-english")
        client.visible = false
        queue.refresh()
        try shot(english, "care-queue-missing-en")
        try press("queue.dismissReceipt", in: english)
        client.visible = true
        english.close()
        AppLanguage.shared.choice = .zhHans
        client.request = GateJob(id: UUID(), tool: .codex, action: .build, project: "源码",
                                 folder: String(repeating: "d", count: 64), created: 40, updated: 41,
                                 stage: .waiting, reason: .paging)
        guard client.request.displayProject == "项目未识别" else { throw Failure("Generic folder used as project") }
        queue.invalidate()
        queue.refresh()
        try shot(panel, "care-queue-legacy")
        client.request = GateJob(id: UUID(), tool: .codex, action: .build, project: "星河 3.2.5",
                                 folder: String(repeating: "a", count: 64), created: 50, updated: 351,
                                 stage: .waiting, reason: .settling, schedule: .automatic,
                                 detail: .init(work: .compile, configuration: .release, platform: .mac))
        queue.refresh()
        guard queue.decisionID == nil else { throw Failure("Automatic work asked for approval") }
        try shot(panel, "queue-auto")
        client.request.schedule = .prolonged
        queue.refresh()
        guard queue.decisionID == client.request.id else { throw Failure("Decision not signalled") }
        try shot(panel, "queue-prolonged")
        let pet = mounted(DesktopPetView(queue: queue), studio: studio, width: 200, height: 116)
        try shot(pet, "queue-envelope")
        guard PetMetrics.hitsEnvelope(CGPoint(x: 188, y: 10), in: CGSize(width: 200, height: 116)),
              !PetMetrics.hitsEnvelope(CGPoint(x: 165, y: 10), in: CGSize(width: 200, height: 116))
        else { throw Failure("Wrong envelope hit area") }
        let bubble = mounted(BubbleLabel(kind: .queue, desk: .shared, studio: studio, close: {},
                                       question: "Codex · 星河 3.2.5\n编译 Mac 发布版\n" + queue.decisionReason(client.request)),
                             studio: studio, width: 222, height: 130)
        if let view = bubble.contentView { bubble.setContentSize(view.fittingSize) }
        try shot(bubble, "queue-bubble")
        selected = nil
        try press("bubble.open", in: bubble)
        guard selected == .queue && queue.decisionID != nil else { throw Failure("Opening approved job") }
        try press("queue.once", in: panel)
        guard queue.decisionID == nil else { throw Failure("Stale decision") }
        try shot(pet, "queue-cleared")
        pet.close()
        bubble.close()
        print("PASS automatic queue, persistent envelope, hit region, bubble route and decision cleared")
        panel.close()
        print("PASS offscreen tip view/later/hide, queue one-off, reserve, handback, scope preview, back, confirm, revoke and scope change")
    }

    final class Host: NSPanel {
        var didDismiss = false
        override func orderOut(_ sender: Any?) {
            didDismiss = true
            super.orderOut(sender)
        }
        override func close() {
            didDismiss = true
            super.close()
        }
    }

    static func tick(_ view: NSView) {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.20))
        view.layoutSubtreeIfNeeded()
    }

    static func mounted<V: View>(_ view: V, studio: Studio, width: Int = 640, height: Int = 540) -> Host {
        let root = NSHostingView(rootView: view.environmentObject(studio).environment(\.accessibilityEnabled, true)
            .environment(\.gardenSurface, width == 348 ? .menu : .studio)
            .environment(\.colorScheme, .light).background(Color.paper))
        let panel = Host(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .aqua)
        panel.contentView = root
        tick(root)
        if width == 348 {
            let size = root.fittingSize
            panel.setContentSize(NSSize(width: width, height: Int(ceil(size.height))))
            tick(root)
        }
        return panel
    }

    static func button(_ id: String, in panel: Host) throws -> AnyObject {
        guard !panel.isVisible, let view = panel.contentView else { throw Failure("Expected hidden host") }
        var visited = Set<ObjectIdentifier>()
        func find(_ node: AnyObject) -> AnyObject? {
            guard visited.insert(ObjectIdentifier(node)).inserted else { return nil }
            // AppKit can expose a borderless Menu under its SF Symbol name.
            if id == "focus.more", node.accessibilityIdentifier?() == "ellipsis.circle",
               node.accessibilityRole?() == .menuButton,
               node.accessibilityTitle?() == tr("更多", "More") { return node }
            if node.accessibilityIdentifier?() == id { return node }
            for child in node.accessibilityChildren?() ?? [] {
                if let hit = find(child as AnyObject) { return hit }
            }
            return nil
        }
        if let hit = find(view) { return hit }
        // Some SwiftUI controls are only exposed through AX hit testing.
        for y in stride(from: view.bounds.maxY-5, to: view.bounds.minY, by: -10) {
            for x in stride(from: 8.0, to: view.bounds.width, by: 14) {
                let p = panel.convertPoint(toScreen: view.convert(CGPoint(x: x, y: y), to: nil))
                if let hit = view.accessibilityHitTest(p), let control = find(hit as AnyObject) { return control }
            }
        }
        throw Failure("Missing AX control \(id)")
    }

    static func checkAction(_ id: String, in panel: Host, surface: GardenSurface) throws {
        let item = try button(id, in: panel)
        guard let rect = item.accessibilityFrame?(), abs(rect.height - surface.controlHeight) <= 1 else {
            throw Failure("Action geometry " + id + ": " + String(describing: item.accessibilityFrame?()))
        }
        print("PASS action height", id, rect.height)
    }

    static func checkNavigationTargets(in panel: Host) throws {
        for (id, x, width) in [("menu.back", 16, 28), ("menu.close", 304, 28), ("menu.volume", 16, 316)] {
            let item = try button(id, in: panel)
            guard let rect = item.accessibilityFrame?(),
                  abs(panel.convertFromScreen(rect).minX - CGFloat(x)) <= 1,
                  abs(rect.width - CGFloat(width)) <= 1, rect.height >= 28 else {
                throw Failure("Menu hit area " + id + ": " + String(describing: item.accessibilityFrame?()))
            }
        }
        print("PASS menu edge targets and full-width list row")
    }

    static func press(_ id: String, in panel: Host) throws {
        let control = try button(id, in: panel)
        guard control.accessibilityPerformPress?() == true else { throw Failure("Can't press \(id)") }
        if let root = panel.contentView {
            tick(root)
            if root.bounds.width == 348 {
                panel.setContentSize(NSSize(width: 348, height: ceil(root.fittingSize.height)))
                root.layoutSubtreeIfNeeded()
            }
        }
    }

    // Some AppKit versions expose NSSwitch without the SwiftUI identifier.
    // Both settings under test are the first switch in their respective panel.
    static func toggleFirstSwitch(_ id: String, in panel: Host) throws {
        guard !panel.isVisible, let root = panel.contentView else { throw Failure("Expected offscreen settings") }
        func switches(_ view: NSView) -> [NSSwitch] {
            if let toggle = view as? NSSwitch { return [toggle] }
            return view.subviews.flatMap(switches)
        }
        if let control = switches(root).max(by: { $0.convert($0.bounds, to: nil).midY < $1.convert($1.bounds, to: nil).midY }) {
            control.performClick(nil)
            tick(root)
        } else {
            try press(id, in: panel)
        }
    }

    // Exercise the same commands as the menubar while keeping all sources
    // disconnected from the user's real account and tool configuration.
    @MainActor final class OfflineInbox: TaskStatusReading {
        // Repeated polls read the same request until the source clears it.
        private let requested = Date()
        var owner = UUID()
        var completed: Date?
        var hasSignal = true
        var codexState: CodexTurn.State = .running
        var daily = 92
        var weekly = 61
        func close() {}
        func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
            switch request {
            case .discover(let source):
                let codex = source == .codex
                reply(.activity((0..<(codex ? 1 : 12)).map { index in
                    LocalTurn(source: source, session: codex ? "test-b40318" : "test-87ce64",
                              turn: codex ? "sample" : "auto-\(index)", started: requested.addingTimeInterval(-36),
                              changed: completed ?? requested, state: codex ? codexState : .done)
                }))
            case .decisions(let source, _):
                reply(.signals(hasSignal ? [.init(source: source, session: "test-b40318", turn: "sample", requested: requested)] : []))
            case .configureDecisions(_, let enabled): reply(.configured(enabled))
            case .devinAllowance:
                let time = requested.addingTimeInterval(1200)
                reply(.sample(.init(continuity: owner, windows: [.init(percentLeft: daily, minutes: 1440, resets: time),
                    .init(percentLeft: weekly, minutes: 10080, resets: time.addingTimeInterval(86400))])))
            case .inspect(let source): reply(.inspection(.init(state: source == .codex ? .trusted : .registered, automatic: true)))
            default: fatalError("Unexpected service call")
            }
        }
    }

    static func reviewAlertReading(_ studio: Studio, shot: (Host, String) throws -> Void) throws {
        let suite = "studio.alert-ui." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let client = OfflineInbox()
        let inbox = LiveInbox(defaults: defaults, report: { _ in }, makeClient: { client })
        let status = NSButton()
        let binding = bindPawStatus(status, studio: studio, inbox: inbox)
        var anchor = NSRect.zero
        let observation = observePawAnchor(status) { anchor = $0 }
        defer { observation.cancel() }
        let originalTitle = status.title
        let popover = NSPopover()
        let previous = MenuPresentation.shared.popover
        MenuPresentation.shared.popover = popover
        let home = mounted(MenuContent(inbox: inbox).fixedSize(horizontal: false, vertical: true),
                           studio: studio, width: 348)
        defer {
            binding.cancel()
            home.close()
            MenuPresentation.shared.popover = previous
            inbox.toggleUsage(false, source: .devin)
            defaults.removePersistentDomain(forName: suite)
        }
        let root = home.contentView!
        let compact = root.fittingSize.height
        func sample(_ daily: Int, _ weekly: Int = 61) {
            client.daily = daily
            client.weekly = weekly
            inbox.toggleUsage(true, source: .devin)
            tick(root)
        }
        func bubble(_ note: TaskAlert) -> Host {
            mounted(BubbleLabel(kind: .automatic, desk: .shared, studio: studio, close: {},
                                alert: note, inbox: inbox), studio: studio, width: 222, height: 120)
        }
        func closeMenu() {
            NotificationCenter.default.post(name: NSPopover.willCloseNotification, object: popover)
            tick(root)
        }
        AppLanguage.shared.choice = .english
        sample(3)
        try shot(home, "quota-unread-en")
        AppLanguage.shared.choice = .zhHans
        sample(2)
        let low = inbox.top!
        let expired = bubble(low)
        expired.close()
        try shot(home, "quota-unread-zh")
        _ = try button("menu.start", in: home)
        _ = try button("menu.quotaHint", in: home)
        guard inbox.badge == 1, status.title.hasSuffix("1"), (try? button("menu.message", in: home)) == nil,
              root.fittingSize.height - compact <= 42 else { throw Failure("Low quota took over Home") }
        let alert = bubble(low)
        try press("bubble.dismiss", in: alert)
        alert.close()
        try shot(home, "quota-dismissed-zh")
        guard inbox.badge == 0, status.title == originalTitle, inbox.devinWindows.first?.percentLeft == 2,
              root.fittingSize.height == compact else { throw Failure("Dismissal must restore compact Home") }
        sample(1)
        guard inbox.badge == 0 else { throw Failure("Replayed acknowledged low quota") }
        sample(0, 12)
        _ = try button("menu.message", in: home)
        _ = try button("menu.quotaHint", in: home)
        try shot(home, "quota-exhausted-zh")
        guard inbox.badge == 2, inbox.feed.homeMessages.map(\.kind) == [.exhausted] else {
            throw Failure("Keep distinct quota windows and severity")
        }
        closeMenu()
        guard inbox.badge == 1, inbox.top?.kind == .exhausted else { throw Failure("Only mark the visible hint") }
        status.setFrameSize(NSSize(width: 146, height: 24))
        guard anchor.midX == 73 else { throw Failure("Unread anchor") }
        let exhausted = bubble(inbox.top!)
        try press("bubble.open", in: exhausted)
        exhausted.close()
        status.setFrameSize(NSSize(width: 54, height: 24))
        guard anchor == status.bounds && anchor.midX == 27 else { throw Failure("Stale anchor after reading") }
        print("PASS unread-to-read paw anchor followed status button bounds")
        try shot(home, "quota-open-zh")
        guard inbox.visible, inbox.badge == 0, status.title == originalTitle, inbox.feed.reading != nil,
              (try? button("alerts.dismiss." + inbox.feed.reading!.id, in: home)) == nil else {
            throw Failure("Opening the alert must show the balance without a second confirmation")
        }
        try press("alerts.back", in: home)
        guard !inbox.visible, inbox.feed.updates.isEmpty else { throw Failure("Read alert came back on Home") }
        sample(80, 75)
        sample(6, 8)
        guard inbox.badge == 0 else { throw Failure("Same-cycle bounce replayed a quota") }
        client.owner = UUID() // A different account has its own unseen daily and weekly notices.
        sample(6, 8)
        try press("menu.more", in: home)
        closeMenu()
        guard inbox.badge == 2 else { throw Failure("A hidden hint was marked read") }
        try press("menu.back", in: home)
        let shown = inbox.feed.quotaHint!
        try press("menu.quotaHint", in: home)
        guard inbox.badge == 1, inbox.feed.reading == shown.notice else { throw Failure("Wrong window opened") }
        try press("alerts.back", in: home)
        closeMenu()
        guard inbox.badge == 0 else { throw Failure("Visible hint did not clear on close") }
        client.completed = Date().addingTimeInterval(1)
        inbox.setNotifyAll(true)
        inbox.toggle(.devin, true)
        tick(root)
        _ = try button("menu.message", in: home)
        guard inbox.badge == 12, status.title.hasSuffix("12") else { throw Failure("Routine batch") }
        let first = inbox.top!
        closeMenu()
        guard inbox.badge == 11, status.title.hasSuffix("11"), inbox.feed.quiet == [first] else {
            throw Failure("Closing Home should archive only the displayed completion")
        }
        try press("menu.message", in: home)
        guard inbox.badge == 10, inbox.feed.opened?.kind == .routine else { throw Failure("Open one result") }
        try press("alerts.back", in: home)
        guard inbox.badge == 10, inbox.feed.quiet.count == 2 else { throw Failure("Keep read results available") }
        inbox.setNotifyAll(false)
        client.codexState = .failed
        client.completed = Date().addingTimeInterval(1)
        inbox.toggle(.codex, true)
        tick(root)
        try press("menu.message", in: home)
        guard let failure = inbox.feed.opened, failure.kind == .problem, inbox.badge == 0 else {
            throw Failure("Opening the failure should mark it read and keep its card visible")
        }
        try shot(home, "failure-open-zh")
        sample(0)
        try press("alerts.dismiss." + failure.id, in: home)
        guard inbox.visible, inbox.feed.reading == nil, inbox.feed.updates.map(\.kind) == [.exhausted],
              inbox.badge == 1, inbox.feed.quiet.count == 12 else {
            throw Failure("Dismissing the open failure should leave the new alert and quiet history intact")
        }
        try press("alerts.back", in: home)
        guard inbox.badge == 1 else { throw Failure("Back dismissed another alert") }
        inbox.toggle(.codex, false)
        inbox.toggle(.devin, false)
        print("PASS dismiss an opened failure without clearing a later alert")
        print("PASS native status item and visible-only reading for a batch of 12 completions")
        print("PASS passive bubble, explicit X, compact Home, 2→1→0, unseen window, one-click balance and close")
    }

    @MainActor final class OfflineGuide: TaskStatusReading {
        var requests: [StatusRequest] = []
        var sent = [String]()
        var resultText = "测试回复"
        var unavailable = false
        let key = UUID()
        func close() {}
        func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
            requests.append(request)
            switch request {
            case .context: reply(.context(.init(project: "时景", title:"接入等待时的主动互动", scope:"digest")))
            case .prepareChat: reply(unavailable ? .exhausted : .offer(.init(ticket:key, model:"offline-fixture")))
            case .ask(let ticket, let text):
                precondition(ticket == key)
                sent.append(text)
                reply(.answer(resultText))
            default: fatalError("Unexpected service call")
            }
        }
    }

    /// Exercise the actual text fields and the AppKit end-editing path without
    /// sending events to the desktop or changing the user's input method.
    static func reviewInput(_ dir: URL) throws {
        let studio = Studio(directory: dir.appendingPathComponent("input"))
        studio.networkUp = false
        let panel = mounted(MenuContent().frame(width: 348).fixedSize(horizontal: false, vertical: true),
                            studio: studio, width: 348)
        defer { panel.close() }
        let root = panel.contentView!
        func find(_ view: NSView) -> NSView? {
            if let field = view as? NSTextField, field.isEditable { return field }
            if let text = view as? NSTextView, text.isEditable { return text }
            return view.subviews.lazy.compactMap(find).first
        }
        func focus() throws -> NSTextView {
            tick(root)
            guard !panel.isKeyWindow, !panel.isVisible, let control = find(root), panel.makeFirstResponder(control),
                  let editor = (panel.firstResponder as? NSTextView) ?? ((control as? NSTextField)?.currentEditor() as? NSTextView)
            else { throw Failure("No local field editor") }
            return editor
        }
        func enter(_ editor: NSTextView) {
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            tick(root)
        }
        func mark(_ text: String) throws -> NSTextView {
            let editor = try focus()
            editor.string = ""
            editor.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: 0))
            tick(root)
            guard editor.hasMarkedText(), FocusInput.composing else { throw Failure("Composition not started") }
            return editor
        }
        func checkInput(_ spelling: String, _ text: String, active: String?) throws {
            enter(try mark(spelling))
            guard studio.active?.id == active, studio.todos.isEmpty else { throw Failure("Premature Return") }
            let editor = try mark(spelling)
            guard let save = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                    characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
            else { throw Failure("Missing shortcut") }
            _ = panel.performKeyEquivalent(with: save)
            tick(root)
            guard studio.active?.id == active, studio.todos.isEmpty, editor.hasMarkedText()
            else { throw Failure("Premature Command-Return") }
            editor.insertText(text, replacementRange: editor.markedRange())
            tick(root)
            guard editor.string == text && !FocusInput.composing else { throw Failure("Commit missed") }
            enter(editor)
        }
        try checkInput("zhou", "周报", active: nil)
        guard let session = studio.active, session.task == "周报", studio.todos.isEmpty else { throw Failure("Start once") }
        try press("menu.capture", in: panel)
        enter(try focus())
        guard studio.active == session, studio.todos.isEmpty else { throw Failure("Empty capture") }
        try checkInput("yue", "约访谈", active: session.id)
        guard studio.active == session, studio.todos.map(\.title) == ["约访谈"], !panel.isKeyWindow, !panel.isVisible
        else { throw Failure("Capture once and keep the timer") }
        print("PASS native AppKit fields: marked Return and Command-Return, blank capture, Chinese commit and single submit")
    }

    static func scrollView(_ view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for child in view.subviews {
            if let scroll = scrollView(child) { return scroll }
        }
        return nil
    }

    static func reviewWorkspaceTodos(_ dir: URL, shot: (Host, String) throws -> Void) throws {
        var clock = ClockSample(wall: Date().timeIntervalSince1970 - 2400, uptime: 60, boot: "workspace-todos")
        let studio = Studio(directory: dir.appendingPathComponent("studio-todos"), clock: { clock })
        studio.networkUp = false
        studio.data.endpoint = ""
        let nav = WorkspaceNavigation()
        let host = mounted(WorkspaceView(navigation: nav), studio: studio, width: 540, height: 470)
        defer { host.close(); AppLanguage.shared.choice = .zhHans }
        func hit(_ id: String) throws { try press(id, in: host) }
        func visible(_ ids: [String]) throws {
            for id in ids {
                let target = try button(id, in: host)
                guard let frame = target.accessibilityFrame?(), host.frame.insetBy(dx: -1, dy: -1).contains(frame),
                      !host.isVisible, !host.isKeyWindow else { throw Failure("Clipped or visible host: " + id) }
            }
        }
        guard nav.destination == .home, studio.projects.isEmpty else { throw Failure("Non-empty new library") }
        try visible(["focus.home", "focus.todos", "focus.history", "focus.paws", "focus.more"])
        try hit("focus.chooseTodo")
        try shot(host, "studio-todos-empty")
        guard nav.destination == .todos, studio.projects.isEmpty else { throw Failure("Navigation changed data") }
        try hit("todo.options")
        try hit("todo.new")
        // The native text fields can lose their SwiftUI identifiers. Find the
        // next-step editor by its prompt and verify an actual draft survives.
        func stepEditor(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable,
               field.accessibilityPlaceholderValue() == tr("下一步（选填）", "Next step (optional)") { return field }
            for child in view.subviews {
                if let field = stepEditor(child) { return field }
            }
            return nil
        }
        guard let step = stepEditor(host.contentView!) else { throw Failure("Missing next-step field") }
        step.stringValue = "补上示例"
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: step)
        tick(host.contentView!)
        try hit("focus.history")
        try hit("focus.todos")
        guard stepEditor(host.contentView!)?.stringValue == "补上示例" else { throw Failure("Lost next-step draft") }
        try hit("todo.back")
        guard let first = studio.addTodo("准备下周的分享", nextStep: "调整开场"),
              let other = studio.addTodo("准备下周的分享", nextStep: "核对演示数据") else { throw Failure("Seed") }
        tick(host.contentView!)
        try hit("todo.pick." + first.id)
        guard nav.destination == .home, nav.selectedTodoID == first.id, studio.active == nil else {
            throw Failure("Selecting started a timer")
        }
        try visible(["focus.clearTodo", "focus.start", "focus.includeTitle"])
        try shot(host, "studio-todos-selected")
        try hit("focus.start")
        guard let active = studio.active, active.task.isEmpty, studio.todo(forSession: active.id)?.id == first.id,
              studio.todoSessions(other).isEmpty else { throw Failure("Wrong title, link or duplicate handling") }
        try hit("focus.todos")
        try visible(["todo.timer"])
        guard (try? button("todo.pick." + other.id, in: host)) == nil else { throw Failure("Offered another timer") }
        clock.wall += 615
        clock.uptime += 615
        guard studio.finish(active.id), let saved = studio.records.first,
              studio.recordLabel(saved) == first.title, saved.task.isEmpty, studio.todoSeconds(first) == 615 else {
            throw Failure("Incorrect saved time or a local title leaked into the journal")
        }
        tick(host.contentView!)
        try hit("todo.detail." + first.id)
        try shot(host, "studio-todos-detail")
        try hit("todo.back")
        try hit("todo.check." + first.id)
        try hit("todo.undo")
        guard studio.openTodos.contains(where: { $0.id == first.id }) else { throw Failure("Undo") }
        try hit("focus.history")
        try shot(host, "studio-local-history")
        try hit("focus.paws")
        try hit("focus.todos")
        try hit("todo.pick." + first.id)
        guard studio.completeTodo(first.id, done: true) else { throw Failure("External edit") }
        tick(host.contentView!)
        guard (try button("focus.start", in: host)).isAccessibilityEnabled?() == false else {
            throw Failure("Stale selection allowed an unlinked session")
        }
        try hit("focus.clearTodo")
        guard studio.completeTodo(first.id, done: false), studio.addTodo("写周报", nextStep: "核对渠道差异") != nil else {
            throw Failure("Could not reopen")
        }
        try hit("focus.todos")
        host.setContentSize(NSSize(width: 640, height: 540))
        try shot(host, "studio-todos-zh")
        AppLanguage.shared.choice = .english
        host.setContentSize(NSSize(width: 540, height: 470))
        try shot(host, "studio-todos-en")
        try visible(["focus.home", "focus.todos", "focus.history", "focus.paws", "focus.more", "todo.options"])
        guard studio.active == nil, studio.records.count == 1 else { throw Failure("Browsing changed sessions") }
        print("PASS Studio four tabs, draft return, explicit start, private link, duplicate names, undo and stale selection")
    }

    /// Navigate both lazy lists through the real scroll view, including the rows
    /// that were outside the viewport when the popover first appeared.
    static func reviewLongLists(_ dir: URL) throws {
        var clock = ClockSample(wall: 1_800_000_000, uptime: 60, boot: "long-list")
        let studio = Studio(directory: dir.appendingPathComponent("history"), clock: { clock })
        studio.networkUp = false
        guard let item = studio.addTodo("核对提纲") else { throw Failure("No to-do") }
        for _ in 0..<40 {
            guard studio.startTodo(item.id, seconds: 60, countUp: false, includeTitle: false)
            else { throw Failure("Start linked session") }
            clock.uptime += 61
            clock.wall += 61
            guard studio.settleDueSessions() == 1 else { throw Failure("Complete linked session") }
        }
        for n in 1...30 {
            guard studio.addTodo("访谈 \(n)", nextStep: n.isMultiple(of: 2) ? "确认时间" : "") != nil
            else { throw Failure("Create long list") }
        }
        let panel = mounted(MenuContent(page: .todos).frame(width: 348).fixedSize(horizontal: false, vertical: true),
                            studio: studio, width: 348)
        defer { panel.close() }
        let root = panel.contentView!
        func reach(_ id: String, end: Bool) throws {
            guard let scroll = scrollView(root), let document = scroll.documentView,
                  document.bounds.height > document.visibleRect.height else { throw Failure("Expected scrollable list") }
            // Lazy height estimates refine as new rows come into view.
            for _ in 0..<4 {
                let bottom = max(0, document.bounds.height - document.visibleRect.height)
                document.scroll(NSPoint(x: 0, y: end == document.isFlipped ? bottom : 0))
                scroll.reflectScrolledClipView(scroll.contentView)
                tick(root)
            }
            let row = try button(id, in: panel)
            guard let frame = row.accessibilityFrame?(), panel.frame.intersects(frame),
                  !panel.isVisible, !panel.isKeyWindow else { throw Failure("Did not reach \(id)") }
        }
        let oldest = "todo.detail." + item.id
        try reach(oldest, end: true)
        try press(oldest, in: panel)
        let sessions = studio.todoSessions(item)
        guard sessions.count == 40, studio.todoSeconds(item) == 2400, let first = sessions.first,
              let last = sessions.last else { throw Failure("Missing linked history") }
        try reach("todo.record." + last.id, end: true)
        try reach("todo.record." + first.id, end: false)
        print("PASS scroll to oldest to-do, first and last linked sessions, total across 40 rounds")
    }

    /// Exercise the mounted paw. All edits go to a separate temporary library.
    static func reviewTodos(_ dir: URL, shot: (Host, String) throws -> Void) throws {
        let previousDay = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-14 * 3600)
        var clock = ClockSample(wall: previousDay.timeIntervalSince1970, uptime: 60, boot: "todo-test")
        let studio = Studio(directory: dir.appendingPathComponent("todo"), clock: { clock })
        studio.networkUp = false
        studio.data.endpoint = ""
        let lang = AppLanguage.shared
        let panel = mounted(MenuContent().frame(width: 348).fixedSize(horizontal: false, vertical: true),
                            studio: studio, width: 348)
        defer { panel.close(); lang.choice = .zhHans }
        func update() {
            let root = panel.contentView!
            tick(root)
            panel.setContentSize(NSSize(width: 348, height: ceil(root.fittingSize.height)))
        }
        func hit(_ id: String) throws { try press(id, in: panel) }
        func check(_ value: Bool, _ message: String) throws {
            if !value { throw Failure(message) }
        }
        func fill(_ id: String, _ value: String) throws {
            // AppKit may omit the SwiftUI identifier on the single native editor.
            func editor(_ view: NSView) -> NSView? {
                if let field = view as? NSTextField, field.isEditable { return field }
                if let text = view as? NSTextView, text.isEditable { return text }
                for child in view.subviews { if let hit = editor(child) { return hit } }
                return nil
            }
            let control: AnyObject
            if let native = editor(panel.contentView!) { control = native }
            else { control = try button(id, in: panel) }
            if let field = control as? NSTextField {
                field.stringValue = value
                NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
            } else if let editor = control as? NSTextView {
                editor.string = value
                editor.didChangeText()
            } else {
                control.setAccessibilityValue?(value)
            }
            update()
        }
        func marked(_ body: () throws -> Void) throws {
            // Real marked text, local field editor and key equivalents. This
            // does not activate a window, post global keys or change the IME.
            let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 70, height: 24))
            editor.isFieldEditor = true
            panel.contentView!.addSubview(editor)
            defer {
                editor.unmarkText()
                panel.makeFirstResponder(nil)
                editor.removeFromSuperview()
            }
            try check(panel.makeFirstResponder(editor), "Local responder")
            editor.setMarkedText("zhou", selectedRange: NSRange(location: 4, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: 0))
            try check(FocusInput.composing && !panel.isKeyWindow && !panel.isVisible, "Marked editor in hidden panel")
            try body()
            try check(editor.hasMarkedText(), "Candidate must not be committed by the app")
        }
        let homeHeight = panel.contentView!.fittingSize.height
        try check((try? button("menu.resumeTodo", in: panel)) == nil, "No continuation without progress")
        try hit("menu.todos")
        try shot(panel, "todo-empty-zh")
        _ = try button("todo.studio", in: panel)
        try check((try? button("todo.import", in: panel)) == nil && (try? button("todo.new", in: panel)) == nil,
                  "Advanced actions belong inside More")
        try check(panel.contentView!.fittingSize.height >= PawLayout.minimumHeight, "Consistent compact height")
        try check((try button("todo.quickAdd", in: panel)).isAccessibilityEnabled?() == false, "Empty quick add")
        try hit("todo.back")
        _ = try button("menu.start", in: panel)
        try check(studio.quickStart(seconds: 1500, task: "写周报"), "Start ordinary focus")
        clock.wall += 1080
        clock.uptime += 1080
        try check(studio.finish(studio.active!.id) && studio.todos.isEmpty, "No implicit to-do")
        let first = studio.records[0]
        try check(studio.changeSession(first.id) { $0.nextStep = "核对渠道差异"; $0.note = "总数已对上"; return true },
                  "Initial progress")
        update()
        try shot(panel, "todo-receipt-zh")
        try hit("menu.today")
        try hit("outcome.step")
        try hit("outcome.keep")
        guard let item = studio.todos.first, item.sessionIDs == [first.id] else { throw Failure("Keep for later") }
        try hit("menu.back")
        try fill("menu.task", "  ")
        let blank = try button("menu.saveTodo", in: panel)
        try check(blank.isAccessibilityEnabled?() == false, "No whitespace-only to-do")
        try fill("menu.task", "整理访谈")
        try shot(panel, "todo-save-zh")
        try hit("menu.saveTodo")
        try check(studio.active == nil && studio.todos.count == 2, "Save without focus")
        try shot(panel, "todo-saved-zh")
        try fill("menu.task", "寄出样书")
        try hit("menu.todos")
        try hit("todo.back")
        // Send a key equivalent only to this invisible host. No system events or foreground window.
        guard let save = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                          timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                          characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
        else { throw Failure("Command-Return event") }
        try marked {
            try check(panel.performKeyEquivalent(with: save), "Command-Return while composing")
            try hit("menu.start")
            try check(studio.active == nil && studio.todos.count == 2, "Blocked submit while composing")
        }
        try check(panel.performKeyEquivalent(with: save), "Command-Return shortcut not bound")
        update()
        try check(studio.active == nil && studio.todos.count == 3 && studio.todos.first?.title == "寄出样书",
                  "Command-Return saves the restored draft exactly once")
        try hit("menu.todos")
        try hit("todo.options")
        try hit("todo.new")
        try shot(panel, "todo-new-zh")
        try hit("todo.back")
        try hit("todo.options")
        try hit("todo.import")
        try shot(panel, "todo-paste-zh")
        try fill("todo.paste", "- [x] 已做\n- [ ] 给海报补图例\n2. 复核文案")
        try hit("todo.preview")
        try shot(panel, "todo-import-zh")
        try hit("todo.line.1")
        try shot(panel, "todo-review-zh")
        try hit("todo.save")
        try check(studio.todos.count == 4 && studio.todos.first?.title == "给海报补图例", "Save selected line only")
        try check(studio.openTodos.last?.id == item.id, "Report is fourth in the edited list")
        try shot(panel, "todo-fourth-zh")
        // Roll over before opening the continuation, through the same
        // notification path as the running app. Never change the system clock.
        clock.wall += 86400
        clock.uptime += 86400
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        update()
        try check(studio.paws.current.seconds == 0 && studio.paws.yesterday.seconds == 1080,
                  "New day starts at zero, with yesterday intact")
        try hit("todo.back")
        try check(abs(panel.contentView!.fittingSize.height - homeHeight) < 1, "Progress must not grow the paw")
        try shot(panel, "todo-resume-zh")
        try hit("menu.resumeTodo")
        try check(studio.active == nil, "Selecting the last task should not start focus")
        try shot(panel, "todo-continue-zh")
        for id in ["menu.changeTodo", "menu.clearTask"] {
            let item = try button(id, in: panel)
            guard let frame = item.accessibilityFrame?(), frame.height >= GardenSurface.menu.tapHeight else {
                throw Failure("Small to-do action " + id)
            }
            print("PASS to-do action height", id, frame.height)
        }
        try hit("menu.changeTodo")
        try hit("todo.check." + item.id)
        try check(!studio.openTodos.contains(where: { $0.id == item.id }), "Complete")
        try hit("todo.undo")
        try shot(panel, "todo-list-zh")
        try hit("todo.pick." + item.id)
        try check(studio.active == nil, "Pick before starting")
        try shot(panel, "todo-picked-zh")
        try hit("menu.duration")
        try hit("menu.countUp")
        try hit("menu.start")
        guard let active = studio.active, active.stopwatch, active.task.isEmpty,
              studio.todo(forSession: active.id)?.id == item.id else { throw Failure("Private linked stopwatch") }
        clock.wall += 72
        clock.uptime += 72
        update()
        try shot(panel, "todo-running-zh")
        let runningHeight = panel.contentView!.fittingSize.height
        try hit("menu.capture")
        let emptyCapture = try button("menu.captureSave", in: panel)
        try check(emptyCapture.isAccessibilityEnabled?() == false, "Blank capture is disabled")
        try fill("menu.captureText", "约下周的访谈")
        let finish = try button("menu.finish", in: panel)
        try check(finish.isAccessibilityEnabled?() == false, "Do not end the session from the capture editor")
        try marked {
            try hit("menu.captureSave")
            try check(studio.todos.count == 4 && studio.active == active, "No partial capture while composing")
        }
        let captureHeight = panel.contentView!.fittingSize.height
        try check(abs(captureHeight - runningHeight) < 1, "Stable capture height \(runningHeight) -> \(captureHeight)")
        try hit("menu.todos")
        _ = try button("todo.timer", in: panel)
        let before = studio.menuClockCaption
        clock.wall += 8
        clock.uptime += 8
        update()
        update()
        try check(studio.menuClockCaption != before && studio.menuClockCaption == "↑ 01:20", "Clock ticks on the list")
        try check((try? button("todo.pick." + item.id, in: panel)) == nil, "No second start from the active list")
        try shot(panel, "todo-active-list-zh")
        try hit("todo.back")
        try shot(panel, "todo-capture-zh")
        try hit("menu.captureSave")
        try check(studio.active == active && studio.todos.first?.title == "约下周的访谈", "Timer unaffected")
        let restored = try button("menu.finish", in: panel)
        try check(restored.isAccessibilityEnabled?() == true, "Can finish after capture")
        try hit("menu.todos")
        try shot(panel, "todo-after-capture-zh")
        try hit("todo.back")
        print("PASS empty and marked AppKit editor, Command-Return, capture geometry and finish protection")
        try check(studio.pause(active.id), "Pause before browsing")
        update()
        let paused = studio.active
        try hit("menu.todos")
        try shot(panel, "todo-paused-list-zh")
        try hit("todo.back")
        try check(studio.active == paused && studio.resume(active.id), "Browsing must not resume or replace a timer")
        clock.wall += 820
        clock.uptime += 820
        try check(studio.finish(active.id, note: "找到了渠道差异") && studio.todoSeconds(item) == 1980, "Round time")
        try check(studio.paws.current.seconds == 900 && studio.paws.yesterday.seconds == 1080 &&
                  studio.paws.current.prints == 0 && studio.paws.yesterday.prints == 0, "No combining days for a paw")
        update()
        try hit("menu.today")
        try hit("outcome.done")
        try check(studio.openTodos.contains(where: { $0.id == item.id }), "Round done must leave item open")
        try hit("outcome.step")
        try fill("outcome.text", "把差异原因补进图注")
        try hit("outcome.keep")
        try check(studio.todo(forSession: first.id)?.nextStep == "把差异原因补进图注" &&
                  studio.records.first?.nextStep == nil && studio.todos.count == 5, "Update only local step")
        try shot(panel, "todo-outcome-zh")
        try hit("outcome.finishTodo")
        try check(studio.todo(forSession: active.id)?.completedAt != nil, "Explicit completion")
        try hit("outcome.finishTodo")
        try hit("menu.back")
        try check(panel.contentView!.fittingSize.height <= 300, "No backlog on first screen")
        try shot(panel, "todo-home-zh")
        print("PASS local midnight notification 18 -> 0, resume, 15 today and 33 total")
        try check(studio.focusChoices.count == 3 && studio.focusChoices.first?.item?.id == item.id, "Bounded choices")
        try hit("menu.todos")
        try hit("todo.detail." + item.id)
        try shot(panel, "todo-detail-zh")
        try hit("todo.edit")
        try shot(panel, "todo-edit-zh")
        try hit("todo.back")
        try hit("todo.delete")
        try shot(panel, "todo-delete-zh")
        try hit("todo.back")
        try check(studio.openTodos.contains(where: { $0.id == item.id }), "Back must keep to-do")
        lang.choice = .english
        update()
        try shot(panel, "todo-detail-en")
        try hit("todo.back")
        try hit("todo.back")
        try shot(panel, "todo-home-en")
        try hit("menu.resumeTodo")
        try shot(panel, "todo-picked-en")
        try hit("menu.clearTask")
        try fill("menu.task", "Call two conference venues to confirm their meeting room capacity")
        try shot(panel, "todo-save-en")
        try hit("menu.clearTask")
        try hit("menu.resumeTodo")
        try hit("menu.includeTitle")
        try hit("menu.start")
        try check(studio.active?.task == item.title, "Explicit title opt-in")
        try hit("menu.editTask")
        try fill("menu.titleText", "Check the latest figures")
        try hit("menu.todos")
        try hit("todo.back")
        try check(studio.active?.task == item.title, "Browsing must not submit a title edit")
        try hit("menu.captureSave")
        guard let running = studio.active else { throw Failure("Editing unexpectedly stopped focus") }
        try check(running.task == "Check the latest figures" && studio.displayTitle(for: running) == running.task &&
                  studio.todo(forSession: running.id)?.title == item.title, "Preserve edited session title separately")
        try hit("menu.editTask")
        try fill("menu.titleText", "Discard this edit")
        try hit("menu.captureCancel")
        try check(studio.active == running, "Cancel keeps the original title and timer")
        _ = try button("menu.editTask", in: panel)
        let turn = CodexTurn(thread: UUID(), id: UUID(), started: Date(), state: .done)
        let round = TaskDesk.Round(scope: "test", session: nil, project: "AI", turn: turn)
        func source(_ kind: TaskAlert.Kind, turnID: UUID = turn.id) -> String? {
            let row = LocalTurn(source: .codex, session: turn.thread.uuidString, turn: turnID.uuidString,
                                started: turn.started, changed: Date(), state: .done)
            return TodoCheck.sourceID(for: TaskAlert(id: row.id, source: row.source, kind: kind,
                                                     session: row.session, message: "Hidden", time: Date()))
        }
        let sourceID = TodoCheck.sourceID(for: round)
        try check(source(.completion) == sourceID && source(.routine) == sourceID && source(.problem) == sourceID &&
                  source(.decision) == nil && source(.low) == nil && source(.reset) == nil &&
                  source(.completion, turnID: UUID()) != sourceID, "Manual and automatic turn identity")
        let result = mounted(TodoCheck(sourceID: sourceID, check: "Review contrast", identifier: "result"),
                             studio: studio, width: 348)
        try press("result", in: result)
        guard let saved = studio.todos.first, saved.title == "Review contrast" else { throw Failure("Store AI check") }
        try check(saved.projectID == nil && saved.sessionIDs.isEmpty && studio.active == running, "Independent AI check")
        result.close()
        try check(studio.setContinuation(first, pinned: true) && studio.focusChoices.first?.item?.id == item.id &&
                  studio.focusChoices.filter { $0.item?.id == item.id }.count == 1, "Prioritize pinned record once")
        try check(studio.completeTodo(item.id, done: true) &&
                  !studio.focusChoices.contains { $0.item?.id == item.id || $0.value == first.task },
                  "No stale suggestion after completion")
        try hit("menu.todos")
        let beforeQuick = studio.todos.count
        try fill("todo.quickTitle", "  Check proof  ")
        try hit("todo.back")
        try hit("menu.todos")
        try marked { try hit("todo.quickAdd") }
        try check(studio.todos.count == beforeQuick, "IME must not save a partial title")
        update()
        try hit("todo.quickAdd")
        try check(studio.todos.count == beforeQuick + 1 && studio.todos.first?.title == "Check proof" &&
                  studio.active == running && studio.todos.first?.projectID == studio.selected?.id,
                  "Inline quick add without touching a running timer")
        try fill("todo.quickTitle", "Send proof")
        try hit("todo.quickAdd")
        try check(studio.todos.count == beforeQuick + 2 && studio.todos.first?.title == "Send proof", "Repeat quick add")
        try shot(panel, "todo-quick-en")
        print("PASS paw to-do capture, import, completion, undo, privacy, resumption and 33-minute history")
    }

    /// The native transient popover loses its view on an outside click. Reattach
    /// the same host, as StatusMenu does, without activating a real status item.
    static func reviewReading(_ studio: Studio, shot: (Host, String) throws -> Void) throws {
        let client = OfflineGuide()
        let story = FrontierStory(source: .paper, url: URL(string: "https://huggingface.co/papers/2601.00024")!,
                                  published: Date().addingTimeInterval(-300), title: "A World Model for Robotic Control",
                                  excerpt: "", angle: .world)
        let second = FrontierStory(source: .blog, url: URL(string: "https://huggingface.co/blog/second")!,
                                   published: Date().addingTimeInterval(-600), title: "Another example",
                                   excerpt: "", angle: .vision)
        let guide = WaitingGuide(news: { [story, second] in [story, second] }, client: { client })
        guide.load("fixture-reading")
        guide.choose(.init(id: "reading", source: nil, session: nil, started: Date()))
        guide.visible = true
        guide.readFrontier()
        let panel = mounted(MenuContent(waiting: guide).fixedSize(), studio: studio, width: 348)
        defer { panel.close() }
        let root = panel.contentView!
        client.resultText = """
        想象一只机械臂，面前摆着一只杯子。我们想知道它伸手一推，下一秒会发生什么。

        先让模型看一段短视频，记住杯子在桌面上的位置。再告诉它，机械臂会向右移动两厘米。它就能根据这两条线索，画出自己预测的下一帧。

        现在把刚才预测出来的画面交还给模型，让它继续往下推演。重复几次，就能看到杯子慢慢滑到桌边。

        可是，画面看起来很自然，能说明模型真的懂得这次推动的后果吗？

        我们可以只换一个条件。保持桌面、杯子和光线不变，分别让机械臂向左推、向右推，或者停在原处。

        如果三段预测里杯子都向右滑，那画面即使再逼真，也无法帮我们选择动作。

        反过来，同一个动作重复做几次，结果也可能略有差别。比如杯底的摩擦力，可能很难从画面中看出来。

        我们真正关心的是，改变动作后，杯子的轨迹也会跟着改变。
        """
        try press("waiting.ask", in: panel)
        try press("waiting.example", in: panel)
        try press("waiting.post", in: panel)
        try shot(panel, "reading-start")
        guard guide.story == story, let first = guide.exchanges.last?.id, client.sent.count == 1,
              let scroll = scrollView(root), let document = scroll.documentView,
              scroll.bounds.height >= 300, document.bounds.height > scroll.bounds.height,
              let bar = scroll.verticalScroller else { throw Failure("Long answer needs a readable viewport") }

        // The long selectable text is the tallest leaf in the scroll document.
        // Measure it against the expanded native track, even when the thumb fades.
        func leaves(_ view: NSView) -> [NSView] {
            view.subviews.isEmpty ? [view] : view.subviews.flatMap(leaves)
        }
        guard let text = leaves(document).max(by: { $0.bounds.height < $1.bounds.height }),
              text.bounds.height > scroll.bounds.height,
              text.convert(text.bounds, to: scroll).maxX < bar.frame.minX else {
            throw Failure("The vertical scroller overlaps the selectable answer")
        }
        document.scroll(NSPoint(x: 0, y: 181))
        scroll.reflectScrolledClipView(scroll.contentView)
        try shot(panel, "reading-middle")
        let offset = document.visibleRect.minY
        panel.contentView = nil
        tick(root)
        guard !guide.visible, offset > 0 else { throw Failure("Expected dismissed chat mid-answer") }
        panel.contentView = root
        try shot(panel, "reading-home")
        _ = try button("menu.wait", in: panel)
        _ = try button("menu.start", in: panel)
        try press("waiting.resume", in: panel)
        try shot(panel, "reading-resumed")
        guard let resumed = scrollView(root), let restored = resumed.documentView,
              abs(restored.visibleRect.minY - offset) <= 1, guide.exchanges.last?.id == first,
              guide.story == story, client.sent.count == 1, client.requests.count == 2 else {
            throw Failure("Resume should keep the same text and line without an AI request")
        }
        let bottom = restored.bounds.height - restored.visibleRect.height
        restored.scroll(NSPoint(x: 0, y: bottom))
        resumed.reflectScrolledClipView(resumed.contentView)
        try shot(panel, "reading-end")
        guard restored.visibleRect.maxY >= restored.bounds.maxY - 1 else { throw Failure("Last line unreachable") }
        guide.reply = "换个例子呢？"
        tick(root)
        try press("waiting.back", in: panel)
        try press("waiting.resume", in: panel)
        guard guide.reply == "换个例子呢？", let tail = scrollView(root)?.documentView,
              abs(tail.visibleRect.minY - bottom) <= 1 else { throw Failure("Lost draft or end of answer") }
        try press("waiting.post", in: panel)
        tick(root)
        guard client.sent.count == 2, let next = scrollView(root)?.documentView,
              next.visibleRect.minY > bottom, next.visibleRect.maxY < next.bounds.maxY else {
            throw Failure("New follow-up should start at its own question")
        }
        try press("waiting.options", in: panel)
        try press("waiting.clear", in: panel)
        try press("waiting.confirm", in: panel)
        guard !guide.canResume, guide.readingProgress == nil, (try? button("waiting.resume", in: panel)) == nil
        else { throw Failure("Cleared chat still on Home") }
        print("PASS readable transcript, native scroller clearance, resume at", offset, "pt, draft, follow-up and clear")
    }

    static func reviewFrontier(_ studio: Studio, shot: (Host, String) throws -> Void) throws {
        let lang = AppLanguage.shared
        let client = OfflineGuide()
        let now = Date().addingTimeInterval(-300)
        let first = FrontierStory(source: .paper, url: URL(string:"https://huggingface.co/papers/2601.00001")!,
                                  published: now, title: "LayerShare: A Shared Cross-Layer KV Cache",
                                  excerpt: "An offline fixture about sharing cache entries.", angle: .sharedCache)
        let second = FrontierStory(source: .blog, url: URL(string:"https://huggingface.co/blog/fixture")!,
                                   published: now.addingTimeInterval(-3600), title: "A closer look at distillation",
                                   excerpt: "", angle: .distillation)
        let guide = WaitingGuide(news: { [first, second] in [second, first] }, client: { client })
        var opens = [URL]()
        var accepts = false
        let visit = OpenURLAction { url in
            opens.append(url)
            return accepts ? .handled : .discarded
        }
        guide.load("fixture-news")
        guide.choose(.init(id: "test", source: nil, session: nil, started: Date()))
        let panel = mounted(VStack(alignment: .leading, spacing: 12) { WaitingCard(guide: guide) }
            .padding(16).frame(width: 348).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Color.ink).tint(Color.moss).buttonStyle(.plain)
            .environment(\.openURL, visit), studio: studio, width: 348)
        defer { lang.choice = .zhHans; panel.close() }
        try press("waiting.news", in: panel)
        try shot(panel, "frontier-start")
        try press("waiting.once", in: panel)
        for _ in 0..<15 where guide.readingNews { tick(panel.contentView!) }
        guard guide.story == first, !guide.prefs.invites, client.requests.isEmpty else { throw Failure("One-time reading") }
        try press("waiting.next", in: panel)
        guard guide.story == second, client.requests.isEmpty else { throw Failure("Read another without AI") }
        guide.project()
        guide.clearRecent()
        tick(panel.contentView!)
        try press("waiting.news", in: panel)
        try press("waiting.follow", in: panel)
        guard guide.story == first, guide.prefs.frontier == true, client.requests.isEmpty,
              guide.unseenStory(at: Date()) == second else { throw Failure("News opt-in") }
        try shot(panel, "frontier-story")
        let batch = ["opaque-batch"]
        let nowForInvite = Date()
        var invitationText: String?
        _ = guide.inviteFrontier(at: nowForInvite, target: "sample", batch: batch) { _ in false }
        guard guide.prefs.last == nil, guide.unseenStory(at: nowForInvite) == second else {
            throw Failure("A suppressed bubble should not consume a story")
        }
        _ = guide.inviteFrontier(at: nowForInvite, target: "sample", batch: batch) {
            invitationText = $0.invitation
            return true
        }
        guard guide.prefs.last == nowForInvite, guide.prefs.recentBatch == batch, invitationText == second.invitation,
              guide.unseenStory(at: nowForInvite) == nil, client.requests.isEmpty else { throw Failure("News invitation") }
        guide.open(studio, invited: true)
        guard guide.story == second, client.requests.isEmpty else { throw Failure("The bubble opened another story") }
        guard !guide.hasNextStory else { throw Failure("Recycled a seen recommendation") }
        try press("waiting.recent", in: panel)
        try press("waiting.revisit." + first.id, in: panel)
        try checkAction("waiting.source", in: panel, surface: .menu)
        try press("waiting.source", in: panel)
        guard guide.linkFailed && opens == [first.url] else { throw Failure("Failed link is recoverable") }
        _ = try button("waiting.copyLink", in: panel)
        try shot(panel, "frontier-retry")
        accepts = true
        try press("waiting.source", in: panel)
        guard !guide.linkFailed && guide.wasOpened(first) else { throw Failure("Link retry") }
        try press("waiting.recent", in: panel)
        try shot(panel, "frontier-recent")
        try press("waiting.revisit." + second.id, in: panel)
        guard guide.story == second && !guide.wasOpened(second) else { throw Failure("Recommended vs opened") }
        try press("waiting.recent", in: panel)
        try press("waiting.revisit." + first.id, in: panel)
        let bubble = mounted(BubbleLabel(kind: .interest, desk: TaskDesk.shared, studio: studio,
                                         close: {}, story: first, guide: guide)
            .environment(\.openURL, visit), studio: studio, width: 222, height: 150)
        try shot(bubble, "frontier-invitation")
        try press("bubble.source", in: bubble)
        try press("bubble.open", in: bubble)
        guard opens == Array(repeating: first.url, count: 4), client.requests.isEmpty, !guide.visible else {
            throw Failure("Reading opens the exact URL without asking a model")
        }
        bubble.close()
        lang.choice = .english
        let english = mounted(WaitingCard(guide: guide).padding(16).frame(width: 348)
            .fixedSize(horizontal: false, vertical: true).buttonStyle(.plain), studio: studio, width: 348)
        try shot(english, "frontier-en")
        english.close()
        lang.choice = .zhHans
        try press("waiting.ask", in: panel)
        try shot(panel, "frontier-composer")
        try press("waiting.example", in: panel)
        guard client.requests.isEmpty && guide.reply == first.angle.question else { throw Failure("Ask drafts only") }
        try checkAction("waiting.post", in: panel, surface: .menu)
        guard let frame = try button("waiting.prepare", in: panel).accessibilityFrame?(),
              frame.height >= GardenSurface.menu.tapHeight else { throw Failure("Small review control") }
        try press("waiting.prepare", in: panel)
        try shot(panel, "frontier-review")
        guard guide.preview?.contains(first.excerpt) == true, client.sent.isEmpty else { throw Failure("Review source") }
        try press("waiting.cancel", in: panel)
        client.resultText = "想象每层都要写一份读书笔记。共用缓存就像只写一份，各层按需读，省下了重复存储的空间。"
        try press("waiting.post", in: panel)
        guard client.sent.count == 1, guide.preview == nil, guide.answer == client.resultText,
              client.sent[0].contains(first.title) else { throw Failure("Explain without preview") }
        guide.reply = "那会不会丢掉细节？"
        try shot(panel, "frontier-follow")
        client.resultText = "有可能。可以把同一段长文交给两种模型，对比它们找回细节的准确率和占用的显存。"
        try press("waiting.post", in: panel)
        guard client.sent.count == 2, guide.preview == nil, guide.exchanges.count == 2,
              client.sent[1].contains("读书笔记"), client.sent[1].hasSuffix("那会不会丢掉细节？")
              else { throw Failure("Inline follow-up") }
        try shot(panel, "frontier-answers")
        guide.reply = "还有哪些方法？"
        tick(panel.contentView!)
        try press("waiting.prepare", in: panel)
        guard client.sent.count == 2, guide.preview?.contains("还有哪些方法") == true else { throw Failure("Optional preview") }
        try press("waiting.cancel", in: panel)
        guard guide.reply == "还有哪些方法？", guide.exchanges.count == 2 else { throw Failure("Cancelled preview") }
        client.unavailable = true
        try press("waiting.post", in: panel)
        try shot(panel, "frontier-quota")
        guard client.sent.count == 2, guide.reply == "还有哪些方法？", guide.preview == nil,
              !guide.issue.isEmpty else { throw Failure("Keep draft after quota failure") }
        try press("waiting.keepDraft", in: panel)
        guard !guide.visible, guide.reply == "还有哪些方法？", client.sent.count == 2 else {
            throw Failure("Keep a question without spending quota")
        }
        let other = WaitingGuide(news: { [first, second] in [first, second] }, client: { client })
        other.load("bubble-shortcut")
        other.choose(.init(id: "test", source: nil, session: nil, started: Date()))
        other.prefs.frontier = true
        other.readFrontier()
        for _ in 0..<15 where other.readingNews { tick(panel.contentView!) }
        client.unavailable = false
        _ = other.inviteFrontier(at: Date(), target: "task", batch: batch) { $0 == second }
        let direct = mounted(BubbleLabel(kind: .interest, desk: TaskDesk.shared, studio: studio, close: {},
                                          story: second, guide: other), studio: studio, width: 222, height: 165)
        try press("bubble.explain", in: direct)
        try press("bubble.explain", in: direct)
        direct.close()
        guard client.sent.count == 2, other.asking, other.reply.isEmpty, other.story == second,
              other.preview == nil else { throw Failure("Ask only opens the composer") }
        print("PASS exact invitation opens for reading or editing without automatic answers")
        print("PASS offscreen one-time reading, opt-in, local next story, direct explanation, inline follow-up and retry safety")
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, args[1] == "--profile", args[3] == "--library",
              let name = LibraryProfile.name, name.hasPrefix("qa-"),
              !FileManager.default.fileExists(atPath: args[2]) else {
            throw Failure("Use a fresh --profile DIR and --library qa-UNIQUE")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let dir = URL(fileURLWithPath: args[2], isDirectory: true)
        var clock = ClockSample(wall: Date().timeIntervalSince1970 - 1800, uptime: 60, boot: "studio-test")
        let studio = Studio(directory: dir.appendingPathComponent("store"), clock: { clock })
        studio.data.endpoint = ""
        studio.networkUp = false
        let lang = AppLanguage.shared
        let rest = CoffeeBreak.shared
        rest.attach(studio)
        defer {
            rest.skip()
            LibraryProfile.defaults.removePersistentDomain(forName: "studio.profile." + name)
        }
        func shot(_ panel: Host, _ name: String) throws {
            guard let view = panel.contentView else { throw Failure("Detached host") }
            tick(view)
            if view.bounds.width == 348 {
                let fit = view.fittingSize
                guard fit.width <= 349 && fit.height <= 700 else {
                    throw Failure("Card overflow " + name + ": " + String(describing: fit))
                }
                panel.setContentSize(NSSize(width: 348, height: ceil(fit.height)))
                tick(view)
            }
            guard !panel.isVisible, !panel.isKeyWindow, let b = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { throw Failure("Unexpected window state") }
            view.cacheDisplay(in: view.bounds, to: b)
            guard let data = b.representation(using: .png, properties: [:]), data.count > 4096 else {
                throw Failure("Missing pixels in \(name)")
            }
            try data.write(to: dir.appendingPathComponent(name + ".png"))
        }
        func menu() -> Host {
            mounted(MenuContent().frame(width: 348).fixedSize(horizontal: false, vertical: true), studio: studio, width: 348)
        }
        func check(_ passed: Bool, _ label: String) throws {
            guard passed else { throw Failure(label) }
        }
        lang.choice = .zhHans
        try check(!uiEnglish && AppLanguage().choice == .zhHans, "Chinese preference did not persist")
        let taskDesk = TaskDesk.shared
        taskDesk.attach(studio)
        try reviewEnvelope(studio, shot: shot)
        try reviewCare(studio, shot: shot)
        try reviewAlertReading(studio, shot: shot)
        try reviewFrontier(studio, shot: shot)
        try reviewReading(studio, shot: shot)
        try reviewWorkspaceTodos(dir, shot: shot)
        try reviewLongLists(dir)
        try reviewInput(dir)
        try reviewTodos(dir, shot: shot)
        let entry = menu()
        do {
            WaitingGuide.shared.start(studio)
            try shot(entry, "paw-home-zh")
            try checkAction("menu.start", in: entry, surface: .menu)
            try check(entry.contentView!.fittingSize.height <= 300, "First screen must fit a compact card")
            for hidden in ["waiting.open", "waiting.resume", "alerts.open", "menu.nearby", "menu.brew", "menu.openStudio", "menu.countUp", "menu.resumeTodo", "menu.saveTodo", "menu.continue"] {
                try check((try? button(hidden, in: entry)) == nil, "Secondary control leaked: " + hidden)
            }
            try press("menu.mute", in: entry)
            try check(taskDesk.muted && !DesktopCompanion.shared.petHidden, "Quiet must not hide the pet")
            try shot(entry, "paw-quiet")
            try press("menu.unmute", in: entry)
            try check(!taskDesk.muted, "Restore bubbles")
            try press("menu.more", in: entry)
            try check((try? button("menu.todos", in: entry)) == nil, "Duplicate to-do entry in More")
            try shot(entry, "paw-more-zh")
            try checkNavigationTargets(in: entry)
            for id in ["menu.studio", "menu.records", "menu.desktop", "menu.help", "menu.care", "menu.volume", "menu.settings"] {
                _ = try button(id, in: entry)
            }
            try press("menu.breakLength", in: entry)
            _ = try button("break.minutes.5", in: entry)
            try check(!rest.isRunning, "Opening break options started a break")
            try press("menu.breakLength", in: entry)
            // The acceptance host never starts VolumeCare. Drive the real settings
            // controls against qa defaults without binding a real output device.
            let volume = VolumeCare.shared
            try press("menu.volume", in: entry)
            try check(!volume.settings.enabled && volume.report == nil, "Opening volume must not enable it")
            try toggleFirstSwitch("volume.enabled", in: entry)
            try check(volume.settings.enabled && volume.report == nil, "Volume opt-in and hardware isolation")
            try press("menu.volumeRules", in: entry)
            try check(volume.settings.rules.isEmpty, "Browsing rules must not add any")
            try press("menu.back", in: entry)
            try press("menu.volumeHistory", in: entry)
            try toggleFirstSwitch("volume.notice", in: entry)
            try check(!volume.settings.showNotice && volume.settings.enabled, "Separate pet notice setting")
            try press("menu.back", in: entry)
            try toggleFirstSwitch("volume.enabled", in: entry)
            try check(!volume.settings.enabled && !taskDesk.muted && !ComputerCare.shared.enabled,
                      "Disabling volume must leave other settings alone")
            try press("menu.back", in: entry)
            print("PASS volume navigation, enable, rules, history, pet hint, disable, return to More")
            try press("menu.settings", in: entry)
            try press("menu.quit", in: entry)
            try press("quit.cancel", in: entry)
            try press("menu.back", in: entry)
            try press("menu.help", in: entry)
            try shot(entry, "paw-help-zh")
            try press("menu.news", in: entry)
            try press("waiting.back", in: entry)
            _ = try button("menu.news", in: entry)
            try press("menu.back", in: entry)
            try press("menu.care", in: entry)
            try check(!ComputerCare.shared.enabled, "Opening care must not start sampling")
            try shot(entry, "paw-care-zh")
            try press("care.enable", in: entry)
            try check(ComputerCare.shared.enabled && ComputerCare.shared.readings.heat != nil, "No thermal reading")
            try shot(entry, "care-enabled")
            try press("menu.queue", in: entry)
            try check(!CareCoordination.shared.enabled, "Viewing the queue must not authorize jobs")
            try press("menu.back", in: entry)
            ComputerCare.shared.recordAlert(.memory)
            let historyCount = ComputerCare.shared.history.count
            try press("care.pause", in: entry)
            try shot(entry, "care-paused")
            try check(ComputerCare.shared.alertsPaused && ComputerCare.shared.enabled &&
                      ComputerCare.shared.history.count == historyCount, "Pause kept care")
            try press("care.resume", in: entry)
            try check((try? button("care.stop", in: entry)) == nil, "Stop is inside details")
            try press("care.details", in: entry)
            try shot(entry, "care-details")
            try press("care.stop", in: entry)
            try shot(entry, "care-stop")
            try press("care.stop.cancel", in: entry)
            try check(ComputerCare.shared.enabled && !ComputerCare.shared.alertsPaused, "Cancel kept care")
            try press("care.stop", in: entry)
            try press("care.stop.confirm", in: entry)
            try check(!ComputerCare.shared.enabled && ComputerCare.shared.readings.heat == nil &&
                      !ComputerCare.shared.hasNotice && ComputerCare.shared.history.count == historyCount, "Care did not stop")
            try press("menu.back", in: entry)
            try press("menu.help", in: entry)
            try press("waiting.open", in: entry)
            try check(WaitingGuide.shared.visible && !WaitingGuide.shared.prefs.enabled, "Silent install")
            try shot(entry, "waiting-empty")
            try press("waiting.options", in: entry)
            try press("waiting.settings", in: entry)
            try shot(entry, "waiting-first")
            try press("waiting.back", in: entry)
            try press("waiting.back", in: entry)
            try press("waiting.back", in: entry)
            try check(!WaitingGuide.shared.visible, "Step back to chat before leaving the card")
            let bubble = mounted(BubbleLabel(kind: .invitation, desk: taskDesk, studio: studio, close: {}),
                                 studio: studio, width: 222, height: 112)
            try shot(bubble, "waiting-bubble")
            let issue = TaskAlert(id: "sample", source: .codex, kind: .problem, session: nil,
                                  message: "任务失败", time: Date())
            let notice = mounted(BubbleLabel(kind: .automatic, desk: taskDesk, studio: studio,
                                             close: {}, alert: issue), studio: studio, width: 222, height: 96)
            try shot(notice, "task-bubble")
            notice.close()
            try press("bubble.open", in: bubble)
            try check(WaitingGuide.shared.visible && !bubble.isKeyWindow, "Invitation routes to card")
            WaitingGuide.shared.visible = false
            let greeting = mounted(BubbleLabel(kind: .chat, desk: taskDesk, studio: studio, close: {}),
                                   studio: studio, width: 222, height: 88)
            try shot(greeting, "pet-chat")
            try press("bubble.open", in: greeting)
            try check(WaitingGuide.shared.visible && !greeting.isKeyWindow, "Pet chat opens the card")
            _ = try button("waiting.news", in: entry)
            greeting.close()
            WaitingGuide.shared.visible = false
            bubble.close()
            let adviceClient = OfflineGuide()
            let advice = WaitingGuide(client: { adviceClient })
            let summary = ComputerCare.questionText([.memory, .cpu])
            advice.prepareOnce(summary)
            try check(advice.canSend && advice.preview == summary && adviceClient.sent.isEmpty &&
                      !summary.contains("/") && !summary.contains(studio.systemLibraryID), "Only generic symptoms in preview")
            advice.cancel()
            advice.send()
            try check(adviceClient.sent.isEmpty, "Cancel must not send computer symptoms")
            advice.prepareOnce(summary)
            advice.preview = "only my edited question"
            advice.send()
            advice.send()
            try check(adviceClient.sent == ["only my edited question"], "Send edited preview exactly once")
            print("PASS local care advice: no hidden context, cancel, single edited send with offline fixture")
            let mock = OfflineGuide()
            let guide = WaitingGuide(client: { mock })
            guide.load("first")
            let work = WaitingWork(id:"row", source:.codex, session:"abc456", started:Date())
            guide.choose(.init(id: "free", source: nil, session: nil, started: Date()))
            guide.reply = "  \n"
            guide.prepare()
            try check(!guide.canPrepare && mock.requests.isEmpty && guide.preview == nil, "No question, no connection")
            guide.reply = "写一个例子"
            try check(guide.canPrepare, "Question entered")
            guide.open(studio, invited: true)
            try check(guide.reply == "写一个例子", "Invitation cannot replace an unsent draft")
            guide.choose(work)
            try check(mock.requests.isEmpty && guide.canPrepare, "Concrete question can preview without a reply")
            guide.prefs.enabled = true
            guide.prefs.labels = true
            for t in ["英语俚语","阅读","园艺"] { guide.prefs.add(t) }
            guide.choose(work)
            try check(guide.work?.project == "时景" && mock.requests.count == 1, "Single title, no AI call")
            let panel22 = mounted(VStack(alignment: .leading, spacing: 12) {
                WaitingCard(guide: guide)
            }.padding(16).frame(width: 348).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.ink).tint(Color.moss).buttonStyle(.plain), studio: studio, width: 348)
            try shot(panel22, "waiting-project")
            try check(panel22.contentView!.fittingSize.height < 300, "Compact first question")
            for id in ["waiting.check", "waiting.remember", "waiting.settings", "waiting.send", "waiting.personal"] {
                try check((try? button(id, in: panel22)) == nil, "Unexpected first-screen action " + id)
            }
            // AppKit can expose a multiline field as an editable NSTextView
            // without forwarding the SwiftUI identifier to the AX leaf.
            func editors(_ view: NSView) -> Int {
                if let text = view as? NSTextView, text.isEditable { return 1 }
                if let field = view as? NSTextField, field.isEditable { return 1 }
                return view.subviews.reduce(0) { $0 + editors($1) }
            }
            try check(editors(panel22.contentView!) == 1, "Only the reply editor should be editable")
            guide.reply = "先看第一步"
            try press("waiting.next", in: panel22)
            try shot(panel22, "waiting-keep")
            try press("waiting.keep", in: panel22)
            try check(guide.reply == "先看第一步", "Keep reply when cancelling a change")
            try press("waiting.prepare", in: panel22)
            try check(guide.preview?.contains("核对点") == false && mock.sent.isEmpty, "No implicit check or send")
            try press("waiting.cancel", in: panel22)
            guide.reply = ""
            try press("waiting.options", in: panel22)
            try shot(panel22, "waiting-options")
            try press("waiting.note", in: panel22)
            try shot(panel22, "waiting-note")
            try press("waiting.remember", in: panel22)
            try press("waiting.back", in: panel22)
            try press("waiting.back", in: panel22)
            guide.bridge("英语俚语")
            try shot(panel22, "waiting-perspective")
            try press("waiting.options", in: panel22)
            let savedCheck = guide.check
            try check(!savedCheck.isEmpty && guide.reply.isEmpty, "Note-only draft")
            try press("waiting.personal", in: panel22)
            try press("waiting.keep", in: panel22)
            try check(guide.check == savedCheck, "Keep check when cancelling a change")
            try press("waiting.personal", in: panel22)
            try press("waiting.confirm", in: panel22)
            try check(guide.check.isEmpty, "Clear check only after confirmation")
            try press("waiting.options", in: panel22)
            try press("waiting.more", in: panel22)
            try check(guide.prefs.preferred == ["英语俚语"], "Preference")
            try shot(panel22, "waiting-personal")
            try press("waiting.options", in: panel22)
            try shot(panel22, "waiting-reason")
            try press("waiting.back", in: panel22)
            guide.prefs.style = .short
            guide.reply = "再给我一个例子"
            tick(panel22.contentView!)
            try press("waiting.prepare", in: panel22)
            try check(guide.canSend && mock.sent.isEmpty && guide.preview?.contains("时景") == false && guide.preview?.contains("只回一句") == true, "Preview, no send")
            try shot(panel22, "waiting-preview")
            try checkAction("waiting.send", in: panel22, surface: .menu)
            guide.preview = String(repeating: "提", count: 1066) + "12"
            try check(guide.canSend && guide.excessBytes == 0, "Allowed at exactly 3200 bytes")
            guide.preview?.append("3")
            guide.send()
            try check(!guide.canSend && guide.excessBytes == 1 && mock.sent.isEmpty, "Blocked at 3201 bytes")
            try shot(panel22, "waiting-too-long")
            guide.preview = "   "
            try check(!guide.canSend, "Disabled for an empty edit")
            try press("waiting.cancel", in: panel22)
            try press("waiting.edit", in: panel22)
            try check(guide.preview == "   " && mock.sent.isEmpty, "Keep edits on back")
            try press("waiting.cancel", in: panel22)
            try press("waiting.discardEdits", in: panel22)
            try check(guide.reply == "再给我一个例子" && !guide.canSend, "Keep unsent reply")
            try press("waiting.prepare", in: panel22)
            guide.preview = "only edited"
            try press("waiting.send", in: panel22)
            guide.send()
            try check(mock.sent == ["only edited"] && guide.answer == "测试回复", "One explicit send")
            try shot(panel22, "waiting-answer")
            let before = mock.requests.count
            guide.prepare()
            try check(guide.preview == nil && mock.requests.count == before, "Blank follow-up")
            guide.reply = "再说一次"
            guide.prepare()
            try check(guide.preview?.contains("测试回复") == true, "Visible follow-up")
            guide.cancel()
            try check(guide.answer == "测试回复", "Cancelling a follow-up must keep the answer")
            mock.unavailable = true
            guide.prepare()
            try shot(panel22, "waiting-unavailable")
            print("PASS blank start and follow-up, invitation draft, 3200 / 3201 UTF-8 bytes, offline retry")
            try check(!guide.canSend && guide.preview != nil && !guide.issue.isEmpty, "No auto-switch on limit")
            let previousDraft = guide.preview
            taskDesk.begin(studio)
            taskDesk.update(\.draft, "仅供这轮等待")
            taskDesk.finish()
            guide.open(studio)
            try check(taskDesk.round == nil && guide.preview == previousDraft && guide.reply == "再说一次" &&
                      !guide.canSend && mock.sent == ["only edited"], "End wait keeps the separate chat draft")
            guide.revoke(.codex)
            try check(guide.preview == nil && guide.answer.isEmpty && guide.work == nil, "Revoke")
            guide.load("second")
            try check(guide.prefs.topics.isEmpty && !guide.prefs.labels, "Separate scope")
            guide.load("first")
            try check(guide.prefs.reminders["digest"] != nil && guide.prefs.preferred == ["英语俚语"], "Remember explicit feedback")
            panel22.close()
            print("PASS native invitation, blank start, visible context, personal mode, edited one-use send, revoke and per-library memory")
        }
        try press("alerts.open", in: entry)
        try check(LiveInbox.shared.visible && !LiveInbox.shared.any, "Opening must not authorize any provider")
        let setup = menu()
        try shot(setup, "auto-alerts-zh")
        try press("alerts.back", in: setup)
        try check(!LiveInbox.shared.visible && !LiveInbox.shared.any, "Back from auto alerts")
        setup.close()
        var notices = [TaskAlert]()
        let signal = OfflineInbox()
        let fixture = LiveInbox(report: { notices.append($0) }, makeClient: { signal })
        let inboxPanel = mounted(VStack(alignment: .leading, spacing: 12) {
            InboxCard(inbox: fixture, desk: taskDesk)
        }.padding(16).frame(width: 348).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Color.ink).tint(Color.moss).buttonStyle(.plain), studio: studio, width: 348)
        try press("alerts.sources", in: inboxPanel)
        signal.completed = Date().addingTimeInterval(1)
        try press("alerts.both", in: inboxPanel)
        try check(fixture.sources.count == 2 && fixture.badge == 0 && fixture.permission.isEmpty &&
                  fixture.feed.quietSessions.map(\.count) == [12] && !fixture.feed.notifyAll, "Quiet by default")
        try shot(inboxPanel, "auto-sources-zh")
        try press("alerts.back", in: inboxPanel)
        try press("alerts.delivery", in: inboxPanel)
        try shot(inboxPanel, "alerts-delivery-zh")
        try toggleFirstSwitch("alerts.allCompletions", in: inboxPanel)
        try check(fixture.feed.notifyAll && fixture.badge == 0, "All completions only applies going forward")
        try toggleFirstSwitch("alerts.allCompletions", in: inboxPanel)
        try check(!fixture.feed.notifyAll && notices.isEmpty, "No routine bubble")
        try press("alerts.back", in: inboxPanel)
        try press("alerts.allowance", in: inboxPanel)
        try check(!fixture.usage && !fixture.devinUsage, "Opening options cannot start polling")
        try press("alerts.back", in: inboxPanel)
        try press("alerts.approvals", in: inboxPanel)
        try press("alerts.permissions", in: inboxPanel)
        try shot(inboxPanel, "both-consent-zh")
        try press("alerts.cancelHooks", in: inboxPanel)
        try check(fixture.permission.isEmpty, "Combined consent cancellation")
        try press("alerts.recheck", in: inboxPanel)
        try check(fixture.badge == 0 && fixture.sources.count == 2 && fixture.feed.quiet.count == 12,
                  "Self-check duplicated messages")
        try press("alerts.permission.Codex", in: inboxPanel)
        try shot(inboxPanel, "auto-consent-zh")
        try check(fixture.permission.isEmpty, "Hook permissions need separate consent")
        try press("alerts.cancelHooks", in: inboxPanel)
        try check(fixture.permission.isEmpty, "Cancelling must not enable a hook")
        try press("alerts.permission.Codex", in: inboxPanel)
        try press("alerts.allowHooks", in: inboxPanel)
        try check(fixture.badge == 1 && fixture.top?.kind == .decision, "Prioritize approvals")
        try check(fixture.checks[.codex]?.state == .trusted && fixture.received[.codex] != nil, "Trust and real events differ")
        try shot(inboxPanel, "auto-check-zh")
        try press("alerts.back", in: inboxPanel)
        try press("alerts.switch", in: inboxPanel)
        try check(fixture.feed.running.count == 1 && fixture.feed.runningWithoutApproval.isEmpty,
                  "Approval and running progress should share a single card")
        _ = try button("alerts.remind.Codex/test-b40318/sample", in: inboxPanel)
        try shot(inboxPanel, "auto-inbox-zh")
        let note = fixture.top!
        let alert = mounted(BubbleLabel(kind: .automatic, desk: taskDesk, studio: studio, close: {}, alert: note, inbox: fixture),
                            studio: studio, width: 222, height: 96)
        try shot(alert, "auto-bubble-zh")
        try press("bubble.dismiss", in: alert)
        try check(fixture.badge == 1 && fixture.top == note, "Closing a bubble cannot ignore approval")
        try press("bubble.open", in: alert)
        try check(fixture.visible && fixture.badge == 1 && !alert.isKeyWindow, "Reading still needs a decision")
        fixture.visible = false
        alert.close()
        try check((try? button("alerts.dismiss." + note.id, in: inboxPanel)) == nil, "Cannot dismiss pending")
        try press("alerts.later." + note.id, in: inboxPanel)
        fixture.recheck()
        try check(fixture.badge == 1 && fixture.feed.runningWithoutApproval.isEmpty && fixture.top?.deferred == true,
                  "Later keeps the same approval pending")
        try shot(inboxPanel, "approval-later")
        try press("alerts.resume." + note.id, in: inboxPanel)
        try check(fixture.badge == 1 && fixture.top?.deferred == false, "Resume keeps the request")
        signal.hasSignal = false
        fixture.recheck()
        tick(inboxPanel.contentView!)
        try check(fixture.badge == 0 && fixture.feed.quiet.count == 12 && notices.map(\.kind) == [.decision],
                  "Only the approval should be announced")
        try check(fixture.feed.runningWithoutApproval.count == 1, "Only the original source clearing approval restores the running turn")
        let turnID = "Codex/test-b40318/sample"
        try press("alerts.remind." + turnID, in: inboxPanel)
        try check(fixture.feed.reminders == [turnID], "Follow only this turn")
        try press("alerts.quiet", in: inboxPanel)
        try shot(inboxPanel, "quiet-expanded-zh")
        try press("alerts.remind." + turnID, in: inboxPanel)
        try check(fixture.feed.reminders.isEmpty && fixture.badge == 0, "Cancel one alert and keep history quiet")
        lang.choice = .english
        try press("alerts.quiet", in: inboxPanel)
        try shot(inboxPanel, "quiet-collapsed-en")
        lang.choice = .zhHans
        fixture.toggleUsage(true, source: .devin)
        try check(fixture.devinWindows.count == 2 && !fixture.usage, "Independent Devin windows")
        try shot(inboxPanel, "devin-allowance-zh")
        fixture.toggleUsage(false, source: .devin)
        let previewPanel = mounted(BubbleLabel(kind: .preview, desk: taskDesk, studio: studio, close: {}),
                             studio: studio, width: 222, height: 100)
        try press("bubble.open", in: previewPanel)
        try check(!LiveInbox.shared.visible && fixture.badge == 0 && notices.count == 1, "Preview or polling left a message")
        previewPanel.close()
        let relaunched = LiveInbox(report: { _ in }, makeClient: { OfflineInbox() })
        relaunched.start()
        try check(relaunched.permission == [.codex] && relaunched.sources.count == 2, "Restore authorizations")
        for source in WatchSource.allCases {
            fixture.toggle(source, false)
            relaunched.toggle(source, false)
        }
        try check(fixture.permission == [.codex] && relaunched.permission == [.codex], "Progress is independent of hooks")
        fixture.configure(.codex, false)
        relaunched.configure(.codex, false)
        try check(fixture.badge == 0 && !fixture.any && !relaunched.any, "Stop watchers and remove hooks")
        inboxPanel.close()
        print("PASS native inbox: opt-in, permission review, cancel, approve, alert routing, dismiss, relaunch and revoke")
        try press("menu.back", in: entry)
        try press("menu.back", in: entry)
        try press("menu.wait", in: entry)
        try check(taskDesk.page == .waiting, "Wait entry")
        try press("task.connect", in: entry)
        try check(taskDesk.page == .choose && taskDesk.rows.isEmpty, "Task consent")
        try press("task.back", in: entry)
        try check(taskDesk.page == .waiting && taskDesk.round?.turn == nil, "Back keeps manual wait")
        try press("task.note", in: entry)
        try press("task.ask", in: entry)
        try check(taskDesk.page == .ask, "Ask from a note")
        try press("task.back", in: entry)
        let waiting = WaitingGuide.shared
        waiting.open(studio)
        waiting.check = "test checklist"
        waiting.pin()
        try check(taskDesk.round?.check == "test checklist", "Retain check on matching wait")
        waiting.visible = false
        taskDesk.update(\.check, "在手机上检查海报小字")
        try press("task.review", in: entry)
        try check(studio.todos.isEmpty, "Review alone created a to-do")
        try press("task.todo", in: entry)
        guard let waitTodo = studio.todos.first, waitTodo.title == "在手机上检查海报小字", waitTodo.projectID == nil,
              waitTodo.sessionIDs.isEmpty, taskDesk.round?.checked == false else { throw Failure("Save only check text") }
        try shot(entry, "todo-ai-zh")
        try press("task.later", in: entry)
        try press("task.review", in: entry)
        try check((try? button("task.todo", in: entry)) == nil && studio.todos.count == 1, "Wait check duplicate")
        try press("task.later", in: entry)
        try check(studio.deleteTodo(waitTodo.id), "Clear fixture")
        try check(taskDesk.round?.check == "在手机上检查海报小字", "Lost note")
        entry.close()
        taskDesk.finish()
        var opened = 0
        var closed = 0
        MenuPresentation.shared.showTask = { taskDesk.openMenu(); opened += 1 }
        let greeting = mounted(BubbleLabel(kind: .hello, desk: taskDesk, studio: studio, close: { closed += 1 }),
                               studio: studio, width: 222, height: 90)
        try shot(greeting, "hello-zh")
        try press("bubble.open", in: greeting)
        try check(opened == 1 && closed == 1 && !greeting.isKeyWindow, "Bubble open")
        greeting.close()
        let cup = mounted(BubbleLabel(kind: .cup, desk: taskDesk, studio: studio, close: { closed += 1 }),
                          studio: studio, width: 222, height: 90)
        try press("bubble.open", in: cup)
        try check(opened == 2 && closed == 2 && !cup.isKeyWindow, "Cup route")
        cup.close()
        MenuPresentation.shared.showTask = nil
        print("PASS native wait, consent, manual, review, later, cat and cup bubble actions without a key window")
        let popup = menu()
        try shot(popup, "menu-zh")
        try check(MenuPresentation.shared.window === popup && DesktopCompanion.shared.studio == nil,
                  "Menu did not bind to its own host or a companion was unexpectedly attached")
        try press("menu.today", in: popup)
        try press("menu.openStudio", in: popup)
        try check(popup.didDismiss, "Opening studio didn't dismiss the menu")
        let second = menu()
        let coordinator = MenuPresentation()
        coordinator.window = second
        var sawDismissed = false
        coordinator.openStudio { sawDismissed = second.didDismiss }
        try check(second.didDismiss && !sawDismissed, "Studio must wait for the popover to dismiss")
        tick(second.contentView!)
        try check(sawDismissed, "Studio callback didn't run after dismissal")
        popup.close()
        second.close()
        print("PASS real menu AX button dismisses its own host, next-turn studio callback runs after dismissal")

        let nav = WorkspaceNavigation()
        let panel = mounted(WorkspaceView(navigation: nav), studio: studio)
        defer { panel.close() }
        try shot(panel, "first-zh")
        try checkAction("focus.start", in: panel, surface: .studio)
        let create = mounted(FormPanel(title: "新建项目") { ProjectForm(coat: .constant(.honey)) {} },
                             studio: studio, width: 440, height: 490)
        try shot(create, "create-zh")
        create.close()
        let durationForm = mounted(DurationForm(seconds: .constant(1500)), studio: studio, width: 440, height: 500)
        try shot(durationForm, "duration-zh")
        durationForm.close()
        lang.choice = .english
        try shot(panel, "first-en")
        let enIdle = menu()
        try shot(enIdle, "idle-en")
        enIdle.close()
        lang.choice = .zhHans
        tick(panel.contentView!)
        try press("focus.history", in: panel)
        try check(nav.showingHistory && studio.projects.isEmpty, "History should be reachable without a project")
        try shot(panel, "empty-zh")
        try press("focus.home", in: panel)
        try press("focus.start", in: panel)
        guard let session = studio.active, session.duration == 1500, studio.selected?.name == "日常" else {
            throw Failure("First launch needs a direct 25-minute start")
        }
        clock.uptime += 720
        clock.wall += 720
        try press("focus.pause", in: panel)
        try check(studio.active?.phase == .paused, "Pause failed")
        let saved = try Data(contentsOf: studio.file)
        lang.choice = .english
        try shot(panel, "paused-en")
        for (id, title) in [("focus.pause", "Resume"), ("focus.finish", "End early")] {
            let item = try button(id, in: panel)
            let displayed = [item.accessibilityLabel?(), item.accessibilityTitle?()].compactMap { $0 }
            try check(displayed.contains(title), "Live translation " + id + " " + displayed.joined(separator: " / "))
        }
        let enMenu = menu()
        try shot(enMenu, "menu-en")
        try checkAction("menu.pause", in: enMenu, surface: .menu)
        try checkAction("menu.finish", in: enMenu, surface: .menu)
        try press("menu.finish", in: enMenu)
        try check(studio.active?.phase == .paused, "Menu ended a paused session without confirmation")
        try shot(enMenu, "confirm-finish-en")
        try press("menu.cancelFinish", in: enMenu)
        try check(studio.active?.phase == .paused, "Cancel in menu changed session state")
        try press("menu.today", in: enMenu)
        try press("menu.openStudio", in: enMenu)
        try check(enMenu.didDismiss && !panel.didDismiss, "Reopening the menu dismissed the wrong panel")
        enMenu.close()
        try check(uiEnglish && AppLanguage().choice == .english && AppLanguage().locale.language.languageCode?.identifier == "en",
                  "English preference did not persist")
        try check(try Data(contentsOf: studio.file) == saved, "Switching language changed the active session")
        clock.uptime += 90
        clock.wall += 90
        try press("focus.pause", in: panel)
        try check(studio.active?.phase == .running && studio.active?.remaining(at: studio.now) == 780,
                  "Pause time was lost on locale switch")
        try shot(panel, "running-en")
        try press("focus.finish", in: panel)
        try check(studio.active?.id == session.id && studio.records.isEmpty, "First press must not end a session")
        try press("focus.cancelFinish", in: panel)
        try check(studio.active?.phase == .running && studio.active?.remaining(at: studio.now) == 780, "Cancel changed clock")
        try press("focus.finish", in: panel)
        try press("focus.confirmFinish", in: panel)
        print("PASS early end requires confirmation and cancel preserves the clock")
        try check(studio.active == nil && studio.records.count == 1 && studio.records.first?.invested == 720 &&
                  nav.panel == nil, "Early finish should record real time without forcing an editor")
        print("PASS new library → 25 min start → pause → live language switch → resume → finish, exactly 720 seconds saved")
        try check(studio.annotate(session.id, task: "读完第三章", tags: [], note: "整理了三条读书笔记"), "Note failed")
        lang.choice = .zhHans
        try shot(panel, "return-zh")
        try press("focus.history", in: panel)
        try shot(panel, "history-zh")
        try press("history.filter", in: panel)
        try shot(panel, "filters-zh")
        try press("history.filter", in: panel)
        let editor = mounted(RecordForm(id: session.id, startEditing: true), studio: studio, width: 470, height: 610)
        try shot(editor, "edit-zh")
        editor.close()
        let room = mounted(ProjectRoom(project: studio.selected!), studio: studio, width: 450, height: 460)
        try shot(room, "room-zh")
        room.close()
        var backToFocus = 0
        let photos = mounted(AlbumView(projectID: studio.selected!.id) { backToFocus += 1 },
                             studio: studio, width: 470, height: 500)
        try shot(photos, "album-zh")
        try press("album.focus", in: photos)
        try check(backToFocus == 1 && studio.active == nil, "Album returns without starting the timer")
        photos.close()
        do {
            let manual = mounted(SyncSettings(address: "", showManual: true), studio: studio, width: 475, height: 610)
            try shot(manual, "manual-zh")
            manual.close()
            var remote = studio.records[0]
            remote.note = "补充了一条例子"
            let issue = SyncIssue(key: remote.id, reason: "两端都修改了这条记录", created: clock.wall,
                                  operations: [Change(session: studio.records[0])], remoteSession: remote)
            var local = studio.records[0]
            local.task = "本机改任务"
            var other = remote
            other.task = "另一端改任务和进展"
            let conflict = SyncIssue(key: remote.id, reason: "两端都修改任务", created: clock.wall,
                                     operations: [Change(session: local, baseSession: studio.records[0])], remoteSession: other)
            try check(conflict.proposedNote == remote.note, "Editing a task must preserve remote-only progress")
            let recovery = mounted(IssueForm(issue: issue), studio: studio, width: 475, height: 610)
            try shot(recovery, "conflict-zh")
            recovery.close()
        }
        let data = try Data(contentsOf: studio.file)
        lang.choice = .english
        try shot(panel, "history-en")
        try check(nav.showingHistory && studio.records.first?.note == "整理了三条读书笔记" &&
                  studio.selected?.name == "日常", "Language switch dropped selection or user text")
        try check(try Data(contentsOf: studio.file) == data, "Viewing history changed saved data")
        let detail = mounted(RecordForm(id: session.id), studio: studio, width: 460, height: 570)
        try shot(detail, "detail-en")
        detail.close()
        let settings = mounted(ProjectSettings(project: studio.selected!), studio: studio, width: 470, height: 600)
        try shot(settings, "project-en")
        settings.close()
        let sync = mounted(SyncSettings(address: ""), studio: studio, width: 475, height: 600)
        try shot(sync, "sync-en")
        sync.close()
        let dress = mounted(MenuContent(dressing: true).frame(width: 348).fixedSize(horizontal: false, vertical: true),
                            studio: studio, width: 348)
        try shot(dress, "dress-en")
        try toggleFirstSwitch("style.dayCycle", in: dress)
        try check(!BrewStyle.shared.showDayCycle && !BrewStyle().showDayCycle, "Disable the sky and remember it")
        try shot(dress, "sky-off-en")
        lang.choice = .zhHans
        try toggleFirstSwitch("style.dayCycle", in: dress)
        try check(BrewStyle.shared.showDayCycle && BrewStyle().showDayCycle, "Enable local sky")
        try shot(dress, "sky-on-zh")
        lang.choice = .english
        dress.close()
        print("PASS Style day-cycle switch in English and Chinese, immediate toggle and persistent value")
        try press("focus.home", in: panel)
        panel.setContentSize(NSSize(width: 540, height: 470))
        try shot(panel, "compact-en")
        rest.start(minutes: 5, studio: studio)
        try shot(panel, "break-en")
        try press("focus.break.skip", in: panel)
        try check(!rest.isRunning && studio.records.count == 1, "Skipping a break changed focus history")
        let defaults = UserDefaults(suiteName: "studio.profile." + name + ".other")!
        defer { defaults.removePersistentDomain(forName: "studio.profile." + name + ".other") }
        try check(AppLanguage(defaults: defaults).choice == .system, "Language leaked between profiles")
        let other = Studio(directory: dir.appendingPathComponent("other"), clock: { clock })
        other.networkUp = false
        try check(other.quickStart() && other.selected?.name == "Everyday" && other.selected?.cat == "Chestnut",
                  "English defaults on a fresh install")
        lang.choice = .system
        try check(AppLanguage().choice == .system, "System preference did not persist")
        print("PASS history, annotation, locale persistence and isolation, compact break controls, no user text rewritten")

        // Use a fixed Monday to ensure the week total differs from the sum
        // across midnight. Paused seconds belong to neither side.
        let zone = TimeZone(secondsFromGMT: 0)!
        let midnight = ISO8601DateFormatter().date(from: "2026-12-14T00:00:00Z")!
        let t = midnight.timeIntervalSince1970
        func record(_ start: Double, _ amount: Int, _ task: String) -> FocusSession {
            var s = FocusSession(projectID: "reading", task: task, tags: [], duration: amount, started: start)
            precondition(s.finish(at: start + Double(amount), note: nil))
            return s
        }
        var split = FocusSession(projectID: "reading", task: "Split", tags: [], duration: 3600, started: t - 600)
        try check(split.pause(at: t - 120) && split.resume(at: t + 60) && split.finish(at: t + 480, note: nil),
                  "Failed to build split fixture")
        let intro = record(t + 600, 1200, "Read")
        let pending = FocusSession(projectID: "reading", task: "", tags: [], duration: 300, started: t + 2000)
        let b = PawBook([split, split, intro, pending], at: midnight, zone: zone)
        try check(b.current.seconds == 1620 && b.current.prints == 1 && b.current.remaining == 1380 &&
                  b.current.compact == "27m" && b.yesterday.seconds == 480 &&
                  b.weekTotals(of: midnight) == (1620,1,1), "Calendar split, pause or deduplication")
        try check(b.current.reaction(for: split.id) != nil && b.current.reaction(for: pending.id) == nil, "Invalid feedback")
        let shifted = PawBook([split, intro], at: midnight, zone: TimeZone(secondsFromGMT: 8*3600)!)
        try check(shifted.current.seconds == 2100 && shifted.yesterday.seconds == 0, "Local time zone was ignored")
        let dst = ISO8601DateFormatter().date(from: "2026-03-08T05:00:00Z")!
        let long = record(dst.timeIntervalSince1970, 86400, "DST")
        let shortDay = PawBook([long], at: dst, zone: TimeZone(identifier: "America/New_York")!)
        try check(shortDay.current.seconds == 82800 && shortDay.day(dst.addingTimeInterval(86400)).seconds == 3600,
                  "Spring forward boundary")
        let stages = [(0,0),(299,0),(300,1),(1499,1),(1500,2),(3000,3),(4500,4),(6000,5),(7500,5)]
        for (seconds, stage) in stages {
            try check(PawDay(seconds: seconds).stage == stage, "Scene threshold \(seconds)")
        }
        try check(PawDay(seconds: 5100).compact == "1h25m" && PawDay(seconds: 7500).prints == 5, "Over 100 min")
        print("PASS local midnight, DST, active exclusion, pauses, early saves, deduplication, 27 min, weekly totals and scenes")

        // A separate library exercises the calendar month controls and
        // read-only per-day details with native AppKit accessibility actions.
        let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(43200)
        var sample = ClockSample(wall: noon.timeIntervalSince1970, uptime: 60, boot: "paw-tests")
        let shelf = Studio(directory: dir.appendingPathComponent("paw-library"), clock: { sample })
        shelf.networkUp = false
        shelf.data.endpoint = ""
        lang.choice = .zhHans
        let status = NSButton(frame: .zero)
        let binding = bindPawStatus(status, studio: shelf)
        defer { binding.cancel() }
        try check(status.title.isEmpty && status.image != nil, "Empty day should have just the paw")
        try check(shelf.quickStart(seconds: 1500, task: "读完第三章"), "Start of the day")
        try check(shelf.firstFocus?.id == shelf.active?.id && shelf.paws.current.seconds == 0, "First greeting")
        try check(status.title == "25:00" && status.image == nil, "Focus timer must replace the paw")
        try check(shelf.pause(shelf.active!.id) && status.title.hasPrefix("Ⅱ "), "Paused status")
        try check(shelf.resume(shelf.active!.id), "Resume")
        sample.uptime += 1198
        sample.wall += 1198
        try check(shelf.finish(shelf.active!.id), "First save")
        try check(shelf.quickStart(seconds: 1500, task: "整理读书笔记"), "Second start")
        sample.uptime += 423
        sample.wall += 423
        let lastID = shelf.active!.id
        try check(shelf.finish(lastID) && shelf.paws.current.seconds == 1621 &&
                  shelf.paws.current.reaction(for: lastID)?.contains("第一枚") == true, "Early threshold")
        try check(status.title == "27m" && status.image != nil && status.imagePosition == .imageLeading,
                  "Saved status should show paw and 27m")
        rest.start(minutes: 5, studio: shelf)
        try check(status.title.hasPrefix("休 ") && status.image == nil, "Rest priority")
        rest.skip()
        try check(status.title == "27m", "Rest must restore the saved total")
        let menu27 = mounted(MenuContent().frame(width: 348).fixedSize(horizontal: false, vertical: true), studio: shelf, width: 348)
        try shot(menu27, "paws-27-zh")
        try press("menu.today", in: menu27)
        _ = try button("menu.paws", in: menu27)
        try press("menu.back", in: menu27)
        lang.choice = .english
        try shot(menu27, "paws-27-en")
        menu27.close()
        let profile = BrewStyle.shared
        profile.iconOnly = true
        try check(status.title.isEmpty && status.image != nil && status.toolTip?.contains("27m") == true,
                  "Icon preference should hide only the idle digits")
        profile.decorations = Set(PawDecor.allCases)
        try check(BrewStyle().iconOnly && BrewStyle().unlocked(1623).isEmpty && BrewStyle().unlocked(21600).count == 3,
                  "Preferences, locks and persistence")
        profile.iconOnly = false
        profile.decorations = []
        let anchor = shelf.paws.today.timeIntervalSince1970 + 3600
        let samples = [0, 7, 25, 50, 75, 100, 125]
        for (i, minutes) in samples.enumerated() {
            shelf.data.snapshot.sessions = minutes > 0 ? [record(anchor, minutes*60, "Reading")] : []
            let screen = mounted(MenuContent().frame(width: 348).fixedSize(horizontal: false, vertical: true), studio: shelf, width: 348)
            try shot(screen, "paws-stage-\(i)")
            screen.close()
        }
        let names = ["Review notes", "Read a chapter", "Write a summary"]
        var fixtures = [record(anchor, 25*60, names[0]), record(anchor+3600, 50*60, names[1]), record(anchor+7200, 25*60, names[2])]
        for i in [1, 3, 4, 6, 9, 10, 12, 13, 17, 20, 21, 23, 26, 29] {
            fixtures.append(record(anchor-Double(i*86400), 300 + (i % 5)*1500, "Reading"))
        }
        shelf.data.snapshot.sessions = fixtures
        let desk = mounted(MenuContent(dressing: true).frame(width: 348).fixedSize(horizontal: false, vertical: true),
                           studio: shelf, width: 348)
        try press("style.accessories", in: desk)
        for item in PawDecor.allCases {
            try press("decor." + item.rawValue, in: desk)
        }
        try check(BrewStyle().unlocked(shelf.growth.investedSeconds).count == 3, "Select all desk items")
        try shot(desk, "desk-en")
        desk.close()
        profile.decorations = []
        let archive = try Data(contentsOf: shelf.file)
        let path = WorkspaceNavigation()
        let calendar = mounted(WorkspaceView(navigation: path), studio: shelf)
        try press("focus.paws", in: calendar)
        try check(path.showingPaws, "Calendar route")
        try shot(calendar, "calendar-en")
        try press("paws.previous", in: calendar)
        try shot(calendar, "calendar-previous")
        try press("paws.next", in: calendar)
        try press("paws.today", in: calendar)
        lang.choice = .zhHans
        for (i, task) in ["整理读书笔记", "读完第三章", "写一段总结"].enumerated() {
            fixtures[i].task = task
            fixtures[i].outcome = FocusOutcome.allCases[i]
        }
        shelf.data.snapshot.sessions = fixtures
        try shot(calendar, "calendar-zh")
        calendar.setContentSize(NSSize(width: 540, height: 470))
        try shot(calendar, "calendar-compact")
        try press("paws.entry." + fixtures[2].id, in: calendar)
        try check(path.panel?.id == "edit-" + fixtures[2].id, "Wrong record detail")
        calendar.close()
        try check(try Data(contentsOf: shelf.file) == archive, "Calendar changed saved records")
        sample.wall += 86400
        sample.uptime += 86400
        shelf.refreshPaws()
        try check(shelf.paws.current.seconds == 0 && shelf.paws.yesterday.prints == 4, "Day rollover")
        try check(status.title.isEmpty && status.image != nil, "Status should clear at midnight")
        print("PASS AppKit status button, focus and break priority, icon-only mode, desktop selections and midnight")
        print("PASS first greeting, two early rounds, preference persistence, native calendar navigation, record detail, read-only browsing and rollover")
        lang.choice = .zhHans
        try check(FocusSession.presets == [300, 600, 900, 1200, 1500, 1800, 3000], "Quick durations")
        try check(studio.savePersonalTime(1200) && studio.defaultTime == 1200, "Personal 20 min default")
        try check(studio.quickStart(seconds: 900, task: "补完周报"), "15-minute quick start")
        func advance(_ seconds: Double) { clock.wall += seconds; clock.uptime += seconds }
        advance(900)
        try check(studio.settleDueSessions() == 1 && studio.repeatTime == 900 && studio.defaultTime == 1200,
                  "Last selection must not replace default")
        let prev = studio.records.first!
        try check(studio.changeSession(prev.id) { $0.nextStep = "补上渠道分析"; return true }, "Add next step")
        let plan = menu()
        try shot(plan, "34-menu")
        try press("menu.today", in: plan)
        try press("outcome.progress", in: plan)
        try check(studio.records.first?.outcome == .progress, "Missing optional progress")
        try press("menu.back", in: plan)
        try check(studio.setContinuation(prev, pinned: true), "Explicitly pin an ordinary next step")
        tick(plan.contentView!)
        try press("menu.resumeTodo", in: plan)
        try check(studio.setContinuation(prev, pinned: false), "Restore the ordinary continuation setting")
        try shot(plan, "34-continue")
        try press("menu.duration", in: plan)
        try shot(plan, "paw-duration")
        try press("menu.otherTimes", in: plan)
        try press("menu.time.60", in: plan)
        try check(studio.active == nil && studio.defaultTime == 1200, "Duration chooser started or rewrote default")
        try press("menu.duration", in: plan)
        try press("menu.countUp", in: plan)
        try check(studio.active == nil, "Stopwatch started before confirmation")
        try press("menu.start", in: plan)
        guard let up = studio.active, up.stopwatch, up.task == "补上渠道分析", up.duration == 86400 else {
            throw Failure("Explicit continuation/count up")
        }
        try check(studio.menuClockCaption == "↑ 00:00", "Count up caption")
        advance(420)
        try check(studio.pause(up.id), "Count up pause")
        advance(82)
        try check(studio.active?.displaySeconds(at: studio.now) == 420, "Count up should freeze")
        try check(studio.resume(up.id), "Count up resume")
        advance(33)
        let timerView = menu()
        try shot(timerView, "34-timer")
        try press("menu.wait", in: timerView)
        try check(studio.active?.phase == .running && taskDesk.isWaiting, "Waiting paused focus")
        try check(!taskDesk.showsCard, "Concurrent wait must leave focus controls visible")
        try press("menu.todos", in: timerView)
        _ = try button("todo.timer", in: timerView)
        try press("todo.back", in: timerView)
        try check(studio.active?.id == up.id && taskDesk.isWaiting, "Browsing while waiting kept both activities")
        try press("menu.waitDetails", in: timerView)
        try check(taskDesk.page == .waiting, "Wait details")
        try press("task.back", in: timerView)
        tick(timerView.contentView!)
        timerView.setContentSize(timerView.contentView!.fittingSize)
        let shortcuts = DesktopCompanion.shared.pawMenu(for: studio).items.filter { $0.action != nil }
        try check(shortcuts.count == 6 && shortcuts.first?.title == "暂停" && shortcuts[1].title == "打开工作室", "Shortcuts for a running timer")
        try shot(timerView, "paw-concurrent-zh")
        try press("menu.stopWait", in: timerView)
        try check(!taskDesk.isWaiting && studio.active?.phase == .running, "Stopping wait ended focus")
        timerView.close()
        plan.close()
        try check(studio.finish(up.id) && studio.records.first?.invested == 453 && studio.repeatTime == nil,
                  "Count up should record elapsed only")
        let again = menu()
        try press("menu.start", in: again)
        try check(studio.active?.duration == 1200 && studio.active?.task == "" && studio.active?.stopwatch == false,
                  "One click with no goal")
        again.close()
        advance(15)
        try check(studio.finish(studio.active!.id), "Finish untitled")
        let prefs = menu()
        try press("menu.more", in: prefs)
        try press("menu.settings", in: prefs)
        try press("menu.preferences", in: prefs)
        if let root = prefs.contentView { prefs.setContentSize(root.fittingSize) }
        try shot(prefs, "34-settings")
        try press("preferences.awareness", in: prefs)
        if let root = prefs.contentView { prefs.setContentSize(root.fittingSize) }
        try shot(prefs, "awareness-zh")
        try press("awareness.back", in: prefs)
        if let root = prefs.contentView { prefs.setContentSize(root.fittingSize) }
        let pet = DesktopCompanion.shared
        try check(pet.window == nil && pet.displayScope == .current, "Expected a detached pet on this desktop")
        try press("preferences.display", in: prefs)
        try press("scope.follow", in: prefs)
        try check(pet.displayScope == .follow && PetDisplayScope.load() == .follow, "Follow selection")
        if let root = prefs.contentView { prefs.setContentSize(root.fittingSize) }
        try shot(prefs, "display-scope-zh")
        try check(pet.displayScopeItem().title == "显示范围", "Chinese menu")
        lang.choice = .english
        if let root = prefs.contentView { tick(root) }
        try press("scope.all", in: prefs)
        try check(pet.displayScope == .all && PetDisplayScope.load() == .all, "All desktops selection")
        if let root = prefs.contentView { prefs.setContentSize(root.fittingSize) }
        try shot(prefs, "display-scope-en")
        let scopeItem = pet.displayScopeItem()
        guard let choices = scopeItem.submenu else { throw Failure("Missing display scope submenu") }
        try check(scopeItem.title == "Display scope" && choices.items.map(\.title) == PetDisplayScope.allCases.map(\.title)
                  && choices.items.map(\.state) == [.off, .on, .off], "English checkmark state")
        choices.performActionForItem(at: 0)
        try check(pet.displayScope == .current && PetDisplayScope.load() == .current, "Context menu selection")
        lang.choice = .zhHans
        print("PASS display scope: Chinese and English controls, context menu, checked state and preferences")
        try press("guide.back", in: prefs)
        prefs.close()
        let firstProject = studio.selected!
        try check(studio.create(name: "旅行", cat: "栗子", coat: .honey) && studio.focusChoices.isEmpty, "Task leakage")
        try check(studio.updateProject(studio.selected!.id) {
            var preset = StudioPreset()
            preset.seconds = 1800
            $0.preset = preset
        } && studio.defaultTime == 1800 && studio.personalPreset.seconds == 1200, "Project override")
        for tiny in [30, 60] {
            try check(studio.quickStart(seconds: tiny), "Legacy custom")
            advance(Double(tiny))
            try check(studio.settleDueSessions() == 1 && studio.repeatTime == nil, "No short repeat")
        }
        studio.select(firstProject.id)
        let loaded = Studio(directory: dir.appendingPathComponent("store"), clock: { clock })
        loaded.networkUp = false
        try check(loaded.defaultTime == 1200 && loaded.records.contains { $0.id == up.id && $0.stopwatch && $0.invested == 453 } &&
                  loaded.records.contains { $0.id == prev.id && $0.outcome == .progress }, "Reopen 3.4 library")
        print("PASS 3.4 presets, personal/project default, last, task continuation, blank start, count up, pause and reopen")

        var options = GuideOptions()
        try check(!options.enabled && !options.sites && !options.localMatching, "Privacy defaults")
        options.reminders = true
        options.applications = ["d": "Demo"]
        var watch = GuideRound()
        var goal = FocusSession(projectID: "p", task: "周报", tags: [], duration: 900, started: 0)
        for t in 0...200 {
            watch.sample(goal, at: Double(t), idle: 0, locked: false, marked: t == 75 ? nil : "d", options: options)
            if t < 166 { try check(watch.prompt == nil, "Do not accumulate non-contiguous time") }
            if t == 166 {
                try check(watch.prompt?.reason == .detour("d"), "Missing 90s nudge")
                watch.dismiss(allow: true)
            }
        }
        try check(watch.prompt == nil, "Session allowance")
        options.away = true
        watch.sample(goal, at: 210, idle: 0, locked: false, marked: nil, options: options)
        watch.sample(goal, at: 545, idle: 335, locked: true, marked: nil, options: options)
        try check(watch.prompt == nil && goal.exclusions == nil, "No automatic deduction or lock prompt")
        watch.sample(goal, at: 570, idle: 0, locked: false, marked: nil, options: options)
        try check(watch.prompt?.reason == .returned(210, 570), "Ask after return")
        try check(goal.finish(at: 960, note: nil) && goal.invested == 900 && goal.outcome == nil, "Default keep")
        try check(goal.exclude(from: 210, until: 570) && !goal.exclude(from: 210, until: 580) && goal.invested == 540,
                  "Exclude only once")
        let credited = PawBook([goal], at: Date(timeIntervalSince1970: 960), zone: TimeZone(secondsFromGMT: 0)!)
        try check(credited.current.seconds == 540 && credited.current.entries.first?.seconds == 540, "Paw accounting")
        print("PASS 3.4 fake foreground dwell, interruption reset, per-round allowance, away confirmation and paw accounting")

        let domains = ["example.com": "财报", "work.example.com": "写周报"]
        try check(SiteRules.domain(" Example.com ") == "example.com" &&
                  SiteRules.domain("https://example.com/key") == nil &&
                  SiteRules.domain("user@example.com") == nil && SiteRules.domain("foo..com") == nil,
                  "Keep credentials and paths out of the rules")
        try check(SiteRules.match("https://foo.work.example.com/abc?x=1", rules: domains) == "work.example.com" &&
                  SiteRules.match("https://example.com.bad.org/", rules: domains) == nil &&
                  SiteRules.match("https://example.com@other.org", rules: domains) == nil &&
                  SiteRules.match("https://fakeexample.com", rules: domains) == nil &&
                  SiteRules.match("file:///example.com", rules: domains) == nil,
                  "Exact domain boundaries and most specific rule")
        try check(SiteRules.related("整理财报数据", to: "财报") && !SiteRules.related("", to: "财报") &&
                  !SiteRules.related("计划一次徒步", to: "汇总季度财务报表"), "Local topic decision")
        for browser in [SiteRules.chrome, SiteRules.safari] {
            let query = SiteRules.request(for: browser, pid: 12345)
            try check(query?.paramDescriptor(forKeyword: 0x2d2d2d2d) != nil, "Cannot construct browser URL request")
        }
        try check(SiteRules.request(for: "other", pid: 12345) == nil, "Unexpected browser")
        print("PASS 3.4 host, URL and topic rules, two Apple event descriptors built without sending")
        var base = goal
        base.exclusions = nil
        var remote = base
        remote.note = "来自另一台设备"
        remote.version += 1
        goal.outcome = .progress
        let issue = SyncIssue(key: goal.id, reason: "test", created: 1, operations: [Change(session: goal, baseSession: base)])
        let merge = issue.rebased(project: nil, session: remote)?.session
        try check(merge?.note == remote.note && merge?.invested == 540 && merge?.outcome == .progress,
                  "Outcome or correction lost in merge")
        try check(remote.exclude(from: 220, until: 290) &&
                  issue.rebased(project: nil, session: remote, preferLocal: true) == nil, "Double correction")
        print("PASS 3.4 merge retains the other note and checks conflicting time corrections")
        let guide = FocusGuide.shared
        try check(studio.quickStart(seconds: 1500, task: "补完周报"), "Guide start")
        let guided = studio.active!
        advance(390)
        let checkin = NSButton(frame: .zero)
        let subscription = bindPawStatus(checkin, studio: studio)
        defer { subscription.cancel() }
        guide.preview(.init(id: guided.id, reason: .detour("Demo"), raised: studio.now))
        try check(checkin.title.hasPrefix("• ") && checkin.toolTip != nil, "Hidden pet status fallback")
        let detour = menu()
        try shot(detour, "34-detour")
        try press("guide.allow", in: detour)
        try check(guide.notice == nil && !checkin.title.hasPrefix("• ") && studio.active?.id == guided.id, "Allow for round")
        detour.close()
        guide.preview(.init(id: guided.id, reason: .returned(guided.started + 30, guided.started + 390), raised: studio.now))
        let away = menu()
        try shot(away, "34-return")
        try press("guide.exclude", in: away)
        try check(guide.notice == nil && studio.active?.remaining(at: studio.now) == 1110, "Deadline moved")
        try check(studio.finish(guided.id) && studio.records.first?.invested == 30, "Confirmed correction")
        away.close()
        guide.options.sites = true
        guide.options.domains = domains
        guide.options.localMatching = true
        // The isolated subpage needs the same container and plain buttons as MenuContent.
        let site = mounted(VStack(alignment: .leading, spacing: GardenSpace.group) {
            WebsitePreferences(close: {})
        }.padding(GardenSurface.menu.pageInset).frame(width: PawLayout.width)
            .font(.gardenBody).buttonStyle(.plain).foregroundStyle(Color.ink).tint(Color.moss)
            .fixedSize(horizontal: false, vertical: true), studio: studio, width: 348)
        try shot(site, "34-websites")
        site.close()
        guide.options = GuideOptions()
        print("PASS 3.4 status dot, allow and exclude actions, original deadline and exact credited time")
    }
}
