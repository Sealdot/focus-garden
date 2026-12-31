#if os(macOS)
import SwiftUI
import Combine

/// Reading an update can shrink the status button in place. Follow the
/// post-layout bounds, including changes that arrive after the page transition.
@MainActor func observePawAnchor(_ button: NSButton, update: @escaping (NSRect) -> Void) -> AnyCancellable {
    button.postsFrameChangedNotifications = true
    return NotificationCenter.default.publisher(for: NSView.frameDidChangeNotification, object: button)
        .sink { [weak button] _ in
            guard let button, !button.bounds.isEmpty else { return }
            update(button.bounds)
        }
}

/// Use the same binding for the real status item and an offscreen AppKit button.
@MainActor func bindPawStatus(_ button: NSButton, studio: Studio, inbox: LiveInbox? = nil) -> AnyCancellable {
    let inbox = inbox ?? .shared
    let paw = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: nil)
    button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    paw?.isTemplate = true

    // Published delivers before the setter returns. Always render the incoming
    // values, including the language change on a paused or idle timer.
    let clocks = Publishers.CombineLatest3(studio.$menuClockCaption,
                                        CoffeeBreak.shared.$remaining,
                                        AppLanguage.shared.$choice)
    return Publishers.CombineLatest4(clocks, studio.$paws, BrewStyle.shared.$iconOnly, FocusGuide.shared.$notice)
        .combineLatest(TaskDesk.shared.$pending, TaskDesk.shared.$round.map { $0.map { $0.turn != nil } }.removeDuplicates(),
                       TaskDesk.shared.$disconnected)
        .combineLatest(inbox.$feed.map { $0.unread.count }.removeDuplicates())
        .combineLatest(ComputerCare.shared.$hasNotice.removeDuplicates())
        .combineLatest(CareCoordination.shared.$decisionID.removeDuplicates())
        .sink { [weak button] pair, decision in
            let (taskState, careNotice) = pair
            let (deskState, count) = taskState
            let (clocksAndStyle, pending, waiting, disconnected) = deskState
            let (values, book, iconOnly, prompt) = clocksAndStyle
            let (caption, remaining, choice) = values
            guard let button else { return }
            let english = choice.usesEnglish
            let name = english ? "Focus Garden" : "时景"
            let rest = remaining > 0 ? (english ? "Break " : "休 ") + clockText(remaining) : ""
            let clock = caption.isEmpty ? rest : caption
            let day = book.current
            let result = (english ? "Today " : "今日专注 ") + day.compact
            let label = day.seconds == 0 ? name : name + " · " + result
            let title = clock.isEmpty ? (iconOnly ? "" : day.compact) : clock
            if decision != nil {
                let label = (english ? "Job decision" : "任务等你决定") + (count > 0 ? " · +\(count)" : "")
                button.title = "• " + (clock.isEmpty ? label : clock + " · " + label)
                button.image = paw
                button.imagePosition = .imageLeading
                button.toolTip = label
                button.setAccessibilityLabel(name + " · " + label)
                return
            }
            if count > 0 {
                let updates = (english ? "AI updates " : "AI 消息 ") + String(count)
                button.title = "• " + (clock.isEmpty ? updates : clock + " · " + String(count))
                button.image = paw
                button.imagePosition = .imageLeading
                button.toolTip = updates
                button.setAccessibilityLabel(name + " · " + updates)
                return
            }
            if careNotice && !pending {
                button.title = "• " + clock
                button.image = paw
                button.imagePosition = .imageLeading
                button.toolTip = english ? "Check your Mac" : "看看电脑的情况"
                button.setAccessibilityLabel(name + " · " + (button.toolTip ?? ""))
                return
            }
            if let waiting {
                let state = disconnected ? (english ? "• Offline" : "• 暂时连不上")
                    : pending ? (english ? "• Codex" : "• 有新消息") : waiting ? (english ? "Waiting" : "等 AI") : (english ? "Timer" : "计时")
                button.title = clock.isEmpty ? state : clock + " · " + state
                button.image = paw
                button.imagePosition = .imageLeading
                let detail = waiting ? state : state + (english ? " · No alert" : " · 未设提醒")
                button.toolTip = clock.isEmpty ? detail : detail + " · " + clock
                button.setAccessibilityLabel(name + " · " + detail)
                return
            }
            let hint = english ? "Focus check-in" : "有一条专注提醒"
            button.title = prompt == nil ? title : "• " + title
            button.image = clock.isEmpty ? paw : nil
            button.imagePosition = clock.isEmpty ? (title.isEmpty ? .imageOnly : .imageLeading) : .noImage
            button.toolTip = prompt == nil ? (clock.isEmpty ? label : nil) : hint
            button.setAccessibilityLabel((clock.isEmpty ? label : name + " · " + clock) + (prompt == nil ? "" : " · " + hint))
        }
}

/// Dismiss the actual popover first. A standalone host can also mount
/// the same controls without creating a status item.
@MainActor final class MenuPresentation {
    static let shared = MenuPresentation()
    weak var paw: NSStatusBarButton?
    var showTask: (() -> Void)?
    var showPage: ((PawPage) -> Void)?
    var showGuide: (() -> Void)?
    var customTime: (() -> Void)?
    weak var popover: NSPopover?
    weak var window: NSWindow?

    func openStudio(_ open: @escaping () -> Void) {
        if let popover { popover.close() } else { window?.close() }
        DispatchQueue.main.async { open() }
    }
}

private struct MenuWindowProbe: NSViewRepresentable {
    final class Probe: NSView {
        private weak var previous: NSWindow?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                MenuPresentation.shared.window = window
            } else if MenuPresentation.shared.window === previous {
                MenuPresentation.shared.window = nil
            }
            previous = window
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

enum PawPage: String {
    case home, more, duration, todos, records, desktop, help, settings, preferences, care, queue, volume, volumeRules, volumeHistory, quit

    var parent: Self {
        switch self {
        case .home, .duration, .todos, .more: return .home
        case .preferences, .quit: return .settings
        case .care: return .more
        case .queue: return .care
        case .volumeRules, .volumeHistory: return .volume
        case .records, .desktop, .help, .settings, .volume: return .more
        }
    }

    var title: String {
        switch self {
        case .home: return tr("首页", "Home")
        case .more: return tr("更多", "More")
        case .duration: return tr("本轮时长", "Session duration")
        case .todos: return tr("我的待办", "My to-dos")
        case .records: return tr("专注概览", "Focus overview")
        case .desktop: return tr("桌宠与外观", "Pet & appearance")
        case .help: return tr("提醒与聊天", "Alerts & chat")
        case .settings: return tr("设置", "Settings")
        case .preferences: return tr("专注与陪伴", "Focus & companion")
        case .queue: return tr("安排重任务", "Coordinate jobs")
        case .care: return tr("照看电脑", "Computer care")
        case .volume: return tr("音量保护", "Volume protection")
        case .volumeRules: return tr("应用与设备规则", "App & output rules")
        case .volumeHistory: return tr("最近的调整", "Recent changes")
        case .quit: return tr("退出时景", "Quit Focus Garden")
        }
    }
}

/// A shortcut has no intermediate screens. Back follows the pages actually visited.
struct PawPath {
    private var stack: [PawPage]
    var current: PawPage { stack.last ?? .home }

    init(_ page: PawPage = .home) {
        stack = page == .home ? [] : [page]
    }

    mutating func show(_ page: PawPage) {
        if page == .home { stack.removeAll() }
        else if let index = stack.firstIndex(of: page) { stack.removeSubrange((index + 1)...) }
        else { stack.append(page) }
    }

    mutating func back() { _ = stack.popLast() }
}

extension Notification.Name {
    static let todoBack = Notification.Name("studio.shijing.todoBack")
    static let pawPage = Notification.Name("studio.shijing.pawPage")
}

private struct PawPortrait: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.displayScale) private var scale
    // Same pixel mask as the Windows card. Keep each cell on the pixel grid.
    private static let rows = [
        "...##..............##...",
        "...#f#............#f#...",
        "...#ff#..........#ff#...",
        "...#fpp##########ppf#...",
        "...#fppffstfftsffppf#...",
        "...#fffffstfftsfffff#...",
        "..#ffffffftfftfffffff#..",
        "..#sffffffffffffffffs#..",
        ".#fssffffffffffffffssf#.",
        ".#fffff##ffffff##fffff#.",
        ".#fffff##ffffff##fffff#.",
        ".#fffff##fccccf##fffff#.",
        ".#ffppffccccccccffppff#.",
        "###ffffccccnnccccffff###",
        "..#ffffcccc##ccccffff#..",
        "###sffffcc#cc#ccffffs###",
        "...##sfffccccccfffs##...",
        ".....###ssssssss###.....",
        "........########........"
    ]

    var body: some View {
        let coat = BrewStyle.shared.coat ?? studio.personalProject?.coat ?? .honey
        let fur = Color(hex: coat == .honey ? 0xDEAA69 : coat == .smoke ? 0x9AA9AA : 0xEDDFC1)
        let palette: [Character: Color] = [
            "#": Color(hex: 0x66563F), "f": fur, "t": Color(hex: coat == .smoke ? 0x788B8E : 0xBC844E),
            "s": Color(hex: coat == .smoke ? 0x717E80 : 0xA77449), "p": Color(hex: 0xD78F71),
            "n": Color(hex: 0xA36C5B), "c": Color(hex: 0xF1DDB5)
        ]
        Canvas { context, size in
            let unit = max(1, floor(size.width * scale / 24))
            let left = floor((size.width * scale - 24 * unit) / 2)
            let top = floor((size.height * scale - 19 * unit) / 2)
            for (y, row) in Self.rows.enumerated() {
                for (x, pixel) in row.enumerated() {
                    guard let color = palette[pixel] else { continue }
                    let rect = CGRect(x: (left + CGFloat(x) * unit) / scale, y: (top + CGFloat(y) * unit) / scale,
                                      width: unit / scale, height: unit / scale)
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }.accessibilityHidden(true)
    }
}

enum PawLayout {
    static let width: CGFloat = 348
    static let minimumHeight: CGFloat = 232
    static let listHeight: CGFloat = 388
    // Icon and gap occupy the same column as the back button's hit target.
    static let iconWidth = GardenSurface.menu.tapHeight - GardenSpace.related
    static let rowHeight: CGFloat = 32
}

/// Align the visible symbol to the outer edge without narrowing its hit area.
private struct PawEdgeIcon: View {
    enum Edge { case back, dismiss }
    let edge: Edge

    var body: some View {
        let size = GardenSurface.menu.tapHeight
        Image(systemName: edge == .back ? "chevron.left" : "chevron.down")
            // Compensate only the SF Symbol side bearings, inside the 28 pt target.
            .offset(x: edge == .back ? -1 : 2)
            .frame(width: size, height: size, alignment: edge == .back ? .leading : .trailing)
            .contentShape(Rectangle())
    }
}

/// Shared by navigation and status rows. Variable-width symbols must not move the text.
struct PawRowIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).frame(width: PawLayout.iconWidth).accessibilityHidden(true)
    }
}

/// Text and symbol remain a single accessible label on buttons and switches.
struct PawRowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: GardenSpace.related) {
            configuration.icon.frame(width: PawLayout.iconWidth).accessibilityHidden(true)
            configuration.title
        }
    }
}

/// Reuse the same back and dismiss targets throughout the paw popover.
struct PawHeader<Actions: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let identifier: String
    let back: () -> Void
    var pet = false
    var context: String? = nil
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(spacing: GardenSpace.related) {
            HStack(spacing: 0) {
                Button(action: back) {
                    PawEdgeIcon(edge: .back)
                }
                .accessibilityLabel(tr("返回", "Back")).accessibilityIdentifier(identifier)
                .help(tr("返回", "Back"))
                if pet { PawPortrait().frame(width: 33, height: 27).padding(.trailing, GardenSpace.related) }
                Text(title).font(.gardenSection).lineLimit(1)
            }.layoutPriority(1)
            if let context, !context.isEmpty {
                Text(verbatim: context).font(.gardenDetail)
                    .foregroundStyle(GardenPalette(scheme).muted)
                    .lineLimit(1).truncationMode(.middle).help(context)
            }
            Spacer(minLength: 0)
            actions()
                .font(.gardenLink).foregroundStyle(GardenPalette(scheme).accent)
                .frame(minHeight: GardenSurface.menu.tapHeight)
            PawDismiss()
        }.font(.gardenBody.weight(.medium))
    }
}

struct PawDismiss: View {
    var body: some View {
        Button { MenuPresentation.shared.popover?.close() } label: {
            PawEdgeIcon(edge: .dismiss)
        }
        .accessibilityLabel(tr("收起", "Close card")).accessibilityIdentifier("menu.close")
        .help(tr("收起小卡，计时照常", "Close card without changing the timer"))
    }
}

/// Short pages size to their contents. Long lists scroll below a stationary header.
struct PawList<Content: View>: View {
    var limit: CGFloat = PawLayout.listHeight
    var spacing: CGFloat = GardenSpace.group
    @ViewBuilder var content: () -> Content
    @State private var height: CGFloat?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, GardenSpace.label)
                .onGeometryChange(for: CGFloat.self, of: { ceil($0.size.height) }) { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height ?? limit, limit))
    }
}

/// The menu observes the same clock, pet and local break as the desktop panel.
/// Neither timing nor settlement depends on the menu remaining open.
struct MenuContent: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var companion = DesktopCompanion.shared
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject private var style = BrewStyle.shared
    @ObservedObject private var weather = LocalWeather.shared
    @ObservedObject private var rest = CoffeeBreak.shared
    @ObservedObject private var coffee = DeskCoffee.shared
    @ObservedObject private var desk = TaskDesk.shared
    @ObservedObject private var inbox: LiveInbox
    @ObservedObject private var waiting: WaitingGuide
    @ObservedObject private var startup = MacStartup.shared
    @ObservedObject private var care = ComputerCare.shared
    @ObservedObject private var queue: CareCoordination
    @ObservedObject private var volume = VolumeCare.shared
    @State private var breakOptions = false
    @State private var path = PawPath()
    private var route: PawPage { path.current }
    @State private var draft = FocusDraft()
    @State private var todoFlow = TodoFlow()
    @State private var pendingForms: [String: TodoFlow] = [:]
    @State private var viewedSave: String?
    @State private var wardrobeSection = 0
    @State private var confirmingReset = false
    @State private var dressing: Bool

    init(dressing: Bool = false, page: PawPage = .home, inbox: LiveInbox? = nil, waiting: WaitingGuide? = nil,
         queue: CareCoordination? = nil) {
        self.inbox = inbox ?? .shared
        self.waiting = waiting ?? .shared
        self.queue = queue ?? .shared
        _path = State(initialValue: PawPath(page))
        _dressing = State(initialValue: dressing)
    }

    private var ink: Color { GardenPalette(scheme).ink }
    private var muted: Color { GardenPalette(scheme).muted }
    private var paper: Color { GardenPalette(scheme).paper }
    private var tint: Color { GardenPalette(scheme).accent }
    private var warning: Color { GardenPalette(scheme).warning }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            if startup.otherPet {
                Text(tr("另一版时景正在运行。退出它后，桌宠会自动回来。", "Another edition is running. The pet returns when it quits."))
                    .font(.gardenMeta).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            if waiting.visible {
                WaitingCard(guide: waiting)
            } else if inbox.visible {
                InboxCard(inbox: inbox, desk: desk)
            } else if desk.showsCard {
                TaskCard(desk: desk)
            } else if dressing {
                wardrobe(invested: studio.growth.investedSeconds)
            } else if route == .preferences {
                CompanionPreferences { path.back() }
            } else if route == .todos {
                TodoBoard(flow: todoFlow, scope: studio.focusDraftScope, pick: { item in
                    draft.pick(item)
                    path.show(.home)
                }, useText: { text in
                    draft.pick(nil, text: text)
                    path.show(.home)
                }, back: { path.show(.home) })
                .id(studio.focusDraftScope)
            } else if route == .home {
                home
            } else {
                navigation
                if route == .more {
                    PawList(spacing: GardenSpace.label) { pages }
                } else { pages }
            }
        }
        .padding(GardenSurface.menu.pageInset)
        .frame(width: PawLayout.width)
        .frame(minHeight: PawLayout.minimumHeight, alignment: .topLeading)
        .environment(\.gardenSurface, .menu)
        .font(.gardenBody)
        .background(paper)
        .background(MenuWindowProbe().allowsHitTesting(false))
        .environment(\.locale, language.locale)
        .foregroundStyle(ink)
        .tint(tint)
        .buttonStyle(.plain)
        .onAppear { rest.refresh(); coffee.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSText.didChangeNotification)) { FocusInput.changed($0) }
        .onDisappear {
            FocusInput.reset()
            confirmingReset = false
            dressing = false
            if !todoFlow.hasDraft { todoFlow = TodoFlow() }
            path.show(.home)
            inbox.visible = false
            waiting.visible = false
        }
        .onChange(of: studio.focusDraftScope) { previous, current in
            draft = FocusDraft()
            if todoFlow.hasDraft { pendingForms[previous] = todoFlow }
            todoFlow = pendingForms.removeValue(forKey: current) ?? TodoFlow()
        }
        .onChange(of: studio.systemLibraryID) { _, _ in
            pendingForms.removeAll()
            todoFlow = TodoFlow()
        }
        .onChange(of: route) { _, _ in breakOptions = false }
        .onChange(of: studio.active?.id) { _, id in
            breakOptions = false
            draft.titleDraft = nil
            draft.capturing = false
            if id != nil { viewedSave = studio.response?.session }
            if id != nil && route == .duration { path.show(.home) }
        }
        .onExitCommand(perform: back)
        .onReceive(NotificationCenter.default.publisher(for: .customFocus)) { _ in
            if studio.active == nil { jump(.duration) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pawPage)) { note in
            if let page = note.object as? PawPage { jump(page) }
        }
    }

    private func jump(_ page: PawPage) {
        waiting.visible = false
        inbox.visible = false
        if desk.showsCard { desk.go(.home) }
        confirmingReset = false
        dressing = false
        path = PawPath(page)
    }

    private func back() {
        if waiting.visible { waiting.visible = false }
        else if inbox.visible { inbox.visible = false }
        else if desk.showsCard { desk.go(desk.page == .waiting ? .home : .waiting) }
        else if dressing && confirmingReset { confirmingReset = false }
        else if dressing { dressing = false }
        else if route == .more && breakOptions { breakOptions = false }
        else if route == .home { MenuPresentation.shared.popover?.close() }
        else if route == .todos { NotificationCenter.default.post(name: .todoBack, object: nil) }
        else if route == .care && (care.question.sending || care.question.previewEdited) { path.back() }
        else if route == .care && care.question.preview != nil { care.question.cancel() }
        else if route == .care && !care.question.answer.isEmpty { care.question.discard() }
        else { path.back() }
    }

    private var navigation: some View {
        PawHeader(title: route.title, identifier: "menu.back", back: back) {
            if route == .volume {
                Text(volume.settings.enabled ? tr("已开启", "On") : tr("已关闭", "Off"))
                    .font(.gardenDetail.weight(.medium)).foregroundStyle(volume.settings.enabled ? tint : muted)
                Toggle(route.title, isOn: Binding(get: { volume.settings.enabled },
                    set: { on in volume.change { $0.enabled = on } }))
                    .labelsHidden().toggleStyle(.switch).accessibilityIdentifier("volume.enabled")
            }
        }
    }

    private var restorePet: Bool { companion.meetingHidden || companion.petHidden || companion.mouseThrough }

    private var hasMessage: Bool { !inbox.feed.homeMessages.isEmpty || desk.pending }

    private var todayText: String {
        let day = studio.paws.current
        let duration = day.seconds == 0 ? FocusDraft.label(0) : day.duration
        return tr("今天已专注 ", "Today · ") + duration
    }

    private var saved: (session: String, date: Date)? {
        guard studio.active == nil, let response = studio.response, viewedSave != response.session,
              (0..<12).contains(Date().timeIntervalSince(response.date)),
              studio.records.first?.id == response.session else { return nil }
        return response
    }

    @ViewBuilder private var home: some View {
        HStack(spacing: GardenSpace.group) {
            PawPortrait().frame(width: 48, height: 39)
            VStack(alignment: .leading, spacing: 2) {
                Text(companion.catName).font(.gardenSection).lineLimit(1)
                let receipt = saved
                Button {
                    viewedSave = studio.response?.session
                    path.show(.records)
                } label: {
                    HStack(spacing: GardenSpace.label) {
                        if receipt != nil {
                            Image(systemName: "checkmark")
                            Text(tr("已保存 · 查看记录", "Saved · View record"))
                        } else { Text(todayText) }
                        Image(systemName: "chevron.right").font(.gardenMeta)
                    }.frame(minHeight: GardenSurface.menu.tapHeight).contentShape(Rectangle())
                }.font(.gardenDetail).foregroundStyle(receipt == nil ? muted : tint)
                    .help(todayText).accessibilityIdentifier("menu.today")
                    .task(id: receipt?.session) {
                        guard let receipt else { return }
                        let remaining = max(0, 12 + receipt.date.timeIntervalSinceNow)
                        do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
                        viewedSave = receipt.session
                    }
            }
            Spacer(minLength: 0)
            let mute = desk.muted ? tr("恢复气泡", "Resume bubbles") : tr("暂停气泡", "Mute bubbles")
            Button { desk.muted.toggle() } label: {
                Image(systemName: desk.muted ? "bell.slash.fill" : "bell")
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }.accessibilityIdentifier("menu.mute").accessibilityLabel(mute)
                .foregroundStyle(desk.muted ? warning : muted)
                .help(mute + tr(" · 爪印仍显示消息", " · Updates stay on the paw"))
            PawDismiss()
        }
        if desk.muted {
            HStack {
                Text(tr("气泡已暂停，消息仍在爪印", "Bubbles muted. Updates stay here."))
                    .foregroundStyle(muted)
                Spacer()
                Button(tr("恢复", "Resume")) { desk.muted = false }
                    .frame(minHeight: 28).foregroundStyle(tint).accessibilityIdentifier("menu.unmute")
            }.font(.gardenDetail)
        }
        if restorePet {
            HStack {
                Text(companion.meetingHidden ? tr("会议中", "On a call") :
                     companion.petHidden ? tr("桌宠已隐藏", "Pet hidden") : tr("鼠标穿透中", "Click-through on"))
                    .foregroundStyle(muted)
                Spacer()
                petAction.foregroundStyle(tint)
            }.font(.gardenDetail)
        }
        if hasMessage {
            TaskSummary(desk: desk, inbox: inbox)
        }
        if let notice = queue.decisionPrompt ?? (care.hasNotice ? care.headline : nil) {
            let showCare = queue.decisionPrompt == nil
            Button { path.show(showCare ? .care : .queue) } label: {
                HStack(spacing: GardenSpace.related) {
                    Image(systemName: showCare ? "desktopcomputer" : "envelope.badge.fill")
                    Text(notice).font(.gardenLink).lineLimit(2)
                    Spacer()
                    Image(systemName: "chevron.right").font(.gardenMeta)
                }.padding(.horizontal, GardenSpace.group)
                    .frame(minHeight: GardenSurface.menu.controlHeight)
                    .foregroundStyle(showCare ? warning : tint)
                    .background(showCare ? warning.opacity(0.11) : GardenPalette(scheme).secondary,
                                in: RoundedRectangle(cornerRadius: GardenRadius.control))
                    .contentShape(Rectangle())
            }.accessibilityIdentifier("menu.careNotice")
        }
        GuidePrompt()
        if let session = studio.active {
            focus(session)
        } else {
            if rest.isRunning {
                HStack {
                    Text(tr("休息还剩 ", "Break · ") + clockText(rest.remaining)).monospacedDigit()
                    Spacer()
                    Button(tr("结束休息", "End break")) { rest.skip() }.foregroundStyle(tint)
                }
            }
            if let next = desk.nextStep(studio) {
                HStack {
                    Text(tr("下一步 · ", "Next · ") + next).lineLimit(1).help(next)
                    Spacer()
                    Button { desk.clearNext(studio) } label: { Image(systemName: "checkmark.circle") }
                        .accessibilityLabel(tr("完成这一步", "Complete this step"))
                }.font(.gardenDetail)
            }
            QuickFocus(draft: $draft, scope: studio.focusDraftScope, secondary: hasMessage,
                       duration: { path.show(.duration) }, todos: { path.show(.todos) })
                .id(studio.focusDraftScope)
        }
        if desk.isWaiting {
            WaitProgress(desk: desk)
        }
        if waiting.canResume { resumeChat }
        if let hint = inbox.feed.quotaHint {
            Button { inbox.open(hint) } label: {
                HStack(spacing: GardenSpace.related) {
                    Text(hint.source.rawValue + " · " + (hint.brief ?? hint.message))
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                }
                .font(.gardenDetail).foregroundStyle(muted)
                .frame(minHeight: 28).contentShape(Rectangle())
            }
            .accessibilityIdentifier("menu.quotaHint")
            .help(hint.source.rawValue + " · " + hint.message)
            .readOnMenuClose(hint, inbox: inbox)
        }
        saveNotice
        Divider()
        HStack(spacing: GardenSpace.related) {
            if !desk.isWaiting {
                Button {
                    desk.begin(studio)
                    if studio.active != nil { desk.go(.home) }
                } label: {
                    Label(tr("等待计时", "Wait timer"), systemImage: "hourglass")
                        .frame(minHeight: 28).contentShape(Rectangle())
                }.accessibilityIdentifier("menu.wait")
            } else if !waiting.canResume {
                WaitingButton()
            }
            Spacer(minLength: 0)
            Button { path.show(.todos) } label: {
                Label(tr("待办", "To-dos"), systemImage: "checklist")
                    .padding(.horizontal, GardenSpace.related)
                    .frame(minHeight: GardenSurface.menu.tapHeight).contentShape(Rectangle())
            }.fixedSize().accessibilityIdentifier("menu.todos")
            Button { path.show(.more) } label: {
                HStack(spacing: GardenSpace.label) {
                    Text(tr("更多", "More"))
                    Image(systemName: "chevron.right").font(.gardenMeta)
                }.frame(minHeight: 28).contentShape(Rectangle())
            }.accessibilityIdentifier("menu.more")
        }.font(.gardenDetail.weight(.medium)).foregroundStyle(tint)
    }

    private var resumeChat: some View {
        // Reveal the existing card without choosing a new task, fetching
        // another story or showing private text on the paw's home page.
        Button { waiting.visible = true } label: {
            HStack(spacing: GardenSpace.related) {
                let news = waiting.story != nil && !waiting.asking && waiting.preview == nil && waiting.reply.isEmpty && waiting.answer.isEmpty
                Image(systemName: news ? "book" : "bubble.left.and.bubble.right")
                Text(news ? tr("继续阅读", "Continue reading") : tr("继续聊天", "Resume chat"))
                    .font(.gardenLink)
                Spacer(minLength: 0)
                Group {
                    if waiting.busy { Text(tr("等待回复中", "Waiting for reply")) }
                    else if waiting.preview != nil || !waiting.reply.trimmed.isEmpty { Text(tr("草稿", "Draft")) }
                    else if news { Text(tr("AI 前沿", "AI news")) }
                }.font(.gardenDetail).foregroundStyle(muted)
                Image(systemName: "chevron.right").font(.gardenMeta)
            }
            .padding(.horizontal, GardenSpace.group)
            .frame(minHeight: GardenSurface.menu.controlHeight)
            .background(GardenPalette(scheme).secondary, in: RoundedRectangle(cornerRadius: GardenRadius.control))
            .contentShape(Rectangle())
        }.foregroundStyle(tint).accessibilityIdentifier("waiting.resume")
    }

    private var petAction: some View {
        Button {
            if companion.meetingHidden { companion.setShowDuringMeeting(true) }
            else if companion.petHidden { companion.setPetHidden(false) }
            else if companion.mouseThrough { companion.setMouseThrough(false) }
            else { companion.setPetHidden(true) }
        } label: {
            if companion.meetingHidden { Text(companion.meetingOverrideTitle) }
            else if companion.petHidden { Text(tr("叫\(companion.catName)出来", "Bring \(companion.catName) back")) }
            else if companion.mouseThrough { Text(tr("恢复点击\(companion.catName)", "Enable clicks")) }
            else { Text(tr("让\(companion.catName)回窝", "Hide \(companion.catName)")) }
        }.accessibilityIdentifier("menu.pet").help(tr("不改变计时或提醒", "Keeps timers and alerts running"))
    }

    private func entry(_ page: PawPage, _ icon: String, _ hint: String? = nil) -> some View {
        row(page.title, icon, hint, id: "menu." + page.rawValue) {
            path.show(page)
        }
    }

    private func row(_ title: String, _ icon: String, _ hint: String?, id: String, indicator: String = "chevron.right",
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: GardenSpace.related) {
                PawRowIcon(symbol: icon).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    Text(title).fontWeight(.medium).lineLimit(1)
                    if let hint { Text(hint).foregroundStyle(muted).font(.gardenDetail).lineLimit(2) }
                }
                Spacer(minLength: 1)
                Image(systemName: indicator).font(.gardenMeta).foregroundStyle(muted)
            }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
        }.accessibilityIdentifier(id)
    }

    @ViewBuilder private var pages: some View {
        switch route {
        case .more:
            row(tr("打开工作室", "Open Studio"), "macwindow", nil, id: "menu.studio", indicator: "arrow.up.right") { companion.openStudio() }
            entry(.records, "clock")
            breakMenu
            Divider()
            entry(.desktop, "pawprint")
            entry(.help, "bell", inbox.badge > 0 ? tr("\(inbox.badge) 条新消息", "\(inbox.badge) new") : nil)
            Divider()
            entry(.care, "desktopcomputer", care.enabled ? care.headline : nil)
            entry(.volume, "speaker.wave.2", volume.settings.enabled ? volume.status : nil)
            Divider()
            if studio.data.identity == nil {
                row(studio.data.nearby == nil ? tr("连接 iPhone", "Connect iPhone") : tr("我的 iPhone", "My iPhone"),
                    "iphone", nil, id: "menu.nearby", indicator: "arrow.up.right") { companion.openNearby() }
            }
            entry(.settings, "gearshape")
        case .records:
            records
        case .duration:
            FocusDuration(draft: $draft) { path.show(.home) }
        case .desktop:
            BrewPreview(studio: studio).frame(width: 145, height: 84).frame(maxWidth: .infinity)
            HStack {
                Button { confirmingReset = false; wardrobeSection = 0; dressing = true } label: {
                    Label(tr("装扮", "Style"), systemImage: "tshirt")
                }.accessibilityIdentifier("menu.style")
                Spacer()
                petAction
            }.foregroundStyle(tint).frame(minHeight: 28)
            Divider()
            interactions(invested: studio.growth.investedSeconds)
        case .help:
            row(tr("任务提醒", "Task alerts"), inbox.badge > 0 ? "envelope.badge" : "bell",
                inbox.badge > 0 ? tr("有 \(inbox.badge) 条新消息", "\(inbox.badge) new") : nil,
                id: "alerts.open") { inbox.open() }
            row(tr("AI 前沿", "AI news"), "newspaper",
                waiting.recentStories.isEmpty ? nil : tr("近期推荐", "Recent stories"),
                id: "menu.news") { waiting.openNews(studio) }
            row(tr("在小卡里问", "Ask here"), "bubble.left.and.bubble.right", waiting.canResume ? tr("继续上次对话", "Resume conversation") : nil,
                id: "waiting.open") { waiting.open(studio) }
            Divider()
            TipPreferences(tips: .shared)
        case .care:
            CarePanel(care: care)
            if care.enabled && care.question.preview == nil && care.question.answer.isEmpty {
                entry(.queue, "list.bullet.rectangle", queue.liveSummary)
            }
        case .queue:
            CoordinationPanel(queue: queue, care: care)
        case .volume, .volumeRules, .volumeHistory:
            VolumePanel(care: volume, page: route) { path.show($0) }
        case .settings:
            HStack { Text(tr("语言", "Language")); Spacer(); LanguagePicker() }
            StartupControl()
            entry(.preferences, "slider.horizontal.3")
            row(tr("同步与资料库", "Sync and library"), "arrow.triangle.2.circlepath", nil,
                id: "menu.library", indicator: "arrow.up.right") { companion.openLibrary() }
            Divider()
            Button(tr("退出时景", "Quit Focus Garden")) { path.show(.quit) }
                .accessibilityIdentifier("menu.quit")
        case .quit:
            if studio.storageError != nil {
                Text(tr("有更改还没保存，退出后可能会丢失。", "Unsaved changes may be lost if you quit."))
                    .foregroundStyle(warning).fixedSize(horizontal: false, vertical: true)
            }
            if let current = studio.active, current.phase == .running {
                Text(tr("这轮专注还在计时。退出后时间照算，想停表可以先暂停。",
                        "This session keeps counting after you quit. Pause first to stop the clock."))
                    .fixedSize(horizontal: false, vertical: true)
                Button(tr("先暂停再退出", "Pause and quit")) {
                    if studio.pause(current.id) { NSApp.terminate(nil) }
                }.buttonStyle(ActionStyle(secondary: true, compact: true)).accessibilityIdentifier("quit.pause")
            }
            if desk.isWaiting || !draft.task.isEmpty || waiting.preview != nil || !waiting.reply.isEmpty ||
               care.question.preview != nil || !waiting.check.isEmpty {
                Text(tr("本轮等待、临时纸条和没发出的草稿会清除。AI 任务仍会继续。",
                        "Unsaved notes, drafts and this wait will be cleared. AI tasks keep running."))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if volume.settings.enabled {
                Text(tr("退出后会停止音量保护，音量和静音状态保持不变。", "Quitting stops volume protection and leaves volume and mute unchanged."))
                    .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            if queue.enabled {
                Text(tr("退出会停止协调，今日授权失效。已启动的任务仍由原工具管理。",
                        "Scheduling and daily permissions end. Running jobs stay with their original tools."))
                    .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("退出会关闭桌宠和提醒，清空近期推荐、临时聊天、电脑提醒和音量调整记录。已保存的专注和待办会保留。",
                    "Quitting stops the pet and alerts. Recent stories, chats, care alerts and volume logs clear. Saved focus records and to-dos stay."))
                .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("取消", "Cancel"), action: back).accessibilityIdentifier("quit.cancel")
                Spacer()
                Button(tr("退出时景", "Quit Focus Garden")) { NSApp.terminate(nil) }
                    .foregroundStyle(warning).accessibilityIdentifier("quit.confirm")
            }
        case .preferences, .todos, .home:
            EmptyView()
        }
    }

    @ViewBuilder private var breakMenu: some View {
        if studio.active == nil && !rest.isRunning {
            row(tr("休息一下", "Take a break"), "cup.and.saucer", nil, id: "menu.breakLength",
                indicator: breakOptions ? "chevron.up" : "chevron.down") { breakOptions.toggle() }
            if breakOptions {
                HStack(spacing: GardenSpace.related) {
                    ForEach([1, 5, 15], id: \.self) { minutes in
                        Button(FocusDraft.label(minutes * 60)) {
                            rest.start(minutes: minutes, studio: studio)
                            path.show(.home)
                        }.buttonStyle(ActionStyle(secondary: true, compact: true))
                            .accessibilityIdentifier("break.minutes.\(minutes)")
                    }
                }.padding(.vertical, GardenSpace.label)
            }
        }
    }

    @ViewBuilder private var records: some View {
        let today = studio.paws.current
        HStack {
            Text(tr("今天已专注 ", "Today · ") + (today.seconds == 0 ? FocusDraft.label(0) : today.duration)).font(.gardenSection)
            Spacer()
            PawMarks(day: today, tint: tint)
        }
        Text(today.nextText).font(.gardenMeta).foregroundStyle(muted)
        if studio.growth.investedSeconds > 0 {
            Text(tr("累计 ", "Total · ") + uiDuration(studio.growth.investedSeconds)).font(.gardenDetail).foregroundStyle(muted)
        }
        if let project = studio.selected { Divider(); Text(project.name).font(.gardenSection).lineLimit(1) }
        if let previous = studio.records.first(where: { $0.projectID == studio.selected?.id }) {
            Text(tr("上次 · ", "Last · ") + studio.recordLabel(previous) + " · " + uiDuration(previous.invested))
                .lineLimit(2).font(.gardenDetail)
            OutcomeButtons(record: previous).id(previous.id)
        }
        Divider()
        Button { companion.openWorkspace(.history) } label: { Label(tr("查看全部专注记录", "View all sessions"), systemImage: "book") }
            .buttonStyle(ActionStyle()).accessibilityIdentifier("menu.openStudio")
        row(tr("爪印日历", "Paw calendar"), "calendar", nil, id: "menu.paws", indicator: "arrow.up.right") {
            companion.openPaws()
        }
    }

    @ViewBuilder private var saveNotice: some View {
        let save = studio.saveStatus
        let alert = save.kind == .writeFailed || save.kind == .conflict || save.kind == .needsAttention
        if alert || save.kind == .offline || save.kind == .pending {
            Label(save.uiTitle, systemImage: save.icon)
                .foregroundStyle(alert ? warning : muted).font(.gardenMeta).lineLimit(2)
                .help(save.uiDetail).accessibilityHint(save.uiDetail)
        }
    }

    @ViewBuilder private func focus(_ session: FocusSession) -> some View {
        let remaining = session.remaining(at: studio.now)
        HStack {
            Text(remaining == 0 ? tr("时间到了，正在保存", "Saving…")
                 : session.phase == .paused ? tr("已暂停", "Paused")
                 : session.stopwatch ? tr("已专注", "Elapsed") : tr("还剩", "Remaining"))
                .fontWeight(.medium).foregroundStyle(tint)
            Spacer()
            Text(verbatim: clockText(session.displaySeconds(at: studio.now)))
                .font(.gardenClock)
        }.padding(GardenSpace.group).background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: GardenRadius.control))
        RunningTask(session: session, capture: $draft.capture, titleDraft: $draft.titleDraft,
                    adding: $draft.capturing).id(session.id)
        FocusActions(session: session, scope: "menu", editingTask: draft.capturing || draft.titleDraft != nil)
            .id(session.id)
        if remaining == 0, let message = studio.presentedNotice {
            Text(uiMessage(message)).lineLimit(2).font(.gardenMeta).foregroundStyle(warning).help(uiMessage(message))
        }
    }


    private func scene<Details: View>(@ViewBuilder details: () -> Details) -> some View {
        HStack(spacing: GardenSpace.label) {
            VStack(alignment: .leading, spacing: GardenSpace.label, content: details)
                .frame(maxWidth: .infinity, alignment: .leading)
            BrewPreview(studio: studio).frame(width: 145, height: 84)
        }
        .padding(.leading, GardenSpace.group).padding(.trailing, GardenSpace.label).padding(.vertical, GardenSpace.related)
        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: GardenRadius.card))
    }

    // Offer the highest threshold crossed by this save. Old history alone
    // should never produce a "new" announcement at launch.
    private func newlyUnlocked(invested: Int) -> String? {
        guard studio.active == nil, let response = studio.response,
              let last = studio.records.first, last.id == response.session else { return nil }
        let before = invested - last.invested
        let charms = BrewCharm.allCases.filter { $0 != .none && $0 != style.equipped(invested: invested) }
            .map { ($0.seconds, $0.title) }
        let decor = PawDecor.allCases.filter { !style.decorations.contains($0) }.map { ($0.seconds, $0.title) }
        return (charms + decor).filter { before < $0.0 && $0.0 <= invested }.max { $0.0 < $1.0 }?.1
    }

    private func interactions(invested: Int) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            HStack(spacing: GardenSpace.related) {
                if coffee.hasCoffee {
                    Label(coffee.title, systemImage: "cup.and.saucer.fill")
                } else {
                    Button { _ = coffee.brew() } label: {
                        Label(coffee.title, systemImage: "cup.and.saucer")
                            .fontWeight(.semibold).padding(.horizontal, GardenSpace.related).padding(.vertical, GardenSpace.label)
                            .background(tint.opacity(0.1), in: Capsule())
                    }.accessibilityIdentifier("menu.brew")
                }
                Spacer(minLength: 2)
                Text(coffee.hasCoffee ? tr("下一杯", "Next cup") : tr("喝完时间", "Duration"))
                    .foregroundStyle(muted).font(.gardenMeta)
                Menu {
                    ForEach(DeskCoffee.durations, id: \.self) { minutes in
                        Button { coffee.choose(minutes: minutes) } label: {
                            if coffee.minutes == minutes {
                                Label(uiDuration(minutes * 60), systemImage: "checkmark")
                            } else {
                                Text(uiDuration(minutes * 60))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: GardenSpace.label) {
                        Text(uiDuration(coffee.minutes * 60))
                        Image(systemName: "chevron.down").font(.gardenMeta)
                    }
                    .padding(.horizontal, GardenSpace.related).padding(.vertical, GardenSpace.label)
                    .background(tint.opacity(0.08), in: Capsule())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(tr("喝完时间", "Coffee duration"))
                    .accessibilityValue(uiDuration(coffee.minutes * 60))
                    .accessibilityIdentifier("menu.coffeeDuration")
            }.font(.gardenDetail).foregroundStyle(tint)
            HStack(spacing: GardenSpace.related) {
                Button { companion.pet() } label: {
                    Label(tr("抚摸 ⌘P", "Pet ⌘P"), systemImage: "heart")
                }
                .keyboardShortcut("p", modifiers: .command)
                .accessibilityLabel(tr("抚摸 ", "Pet ") + companion.catName)
                Button { companion.peek() } label: {
                    Label(tr("看杯子 ⌘I", "Check cup ⌘I"), systemImage: "clock")
                }
                .keyboardShortcut("i", modifiers: .command)
                .accessibilityLabel(tr("看杯子", "Check cup"))
                Spacer(minLength: 0)
                desktopMenu
            }
            HStack(spacing: GardenSpace.related) {
                if companion.meetingHidden {
                    Button(companion.meetingOverrideTitle) { companion.setShowDuringMeeting(true) }
                        .foregroundStyle(tint).fontWeight(.semibold)
                    Spacer(minLength: 0)
                } else if let title = newlyUnlocked(invested: invested) {
                    Button(tr("新解锁 \(title) · 去装扮 ›", "New · \(title) ›")) { confirmingReset = false; wardrobeSection = 1; dressing = true }
                        .fontWeight(.semibold).foregroundStyle(tint)
                    Spacer(minLength: 0)
                } else {
                    Text(companion.petHidden || companion.mouseThrough
                         ? tr("点「看杯子」看时间 ·", "Check cup for time ·") : tr("点杯子看进度 ·", "Click cup for progress ·"))
                }
                Text(tr("快捷键仅限本页", "Shortcuts only here"))
            }
            .font(.gardenMeta).foregroundStyle(muted)
        }
    }

    private var desktopMenu: some View {
        Menu {
            Toggle(tr("没在计时时只显示爪印", "Icon only when idle"), isOn: $style.iconOnly)
            Divider()
            if companion.environment == .meeting {
                Button(companion.meetingOverrideTitle) {
                    companion.setShowDuringMeeting(!companion.showDuringMeeting)
                }
            }
            if restorePet {
                Button(companion.visibilityTitle) { companion.setPetHidden(!companion.petHidden) }
            }
            Button(companion.mouseThrough ? tr("恢复点击", "Disable click-through") : tr("让鼠标点到后面的窗口", "Enable click-through")) {
                companion.setMouseThrough(!companion.mouseThrough)
            }
            Menu(tr("显示范围", "Display scope")) {
                ForEach(PetDisplayScope.allCases) { scope in
                    Button { companion.setDisplayScope(scope) } label: {
                        if companion.displayScope == scope { Label(scope.title, systemImage: "checkmark") }
                        else { Text(scope.title) }
                    }
                    .help(scope.detail)
                }
            }
            Menu(tr("伙伴大小", "Companion size")) {
                ForEach([50, 75, 100, 150, 200], id: \.self) { percent in
                    Button {
                        companion.setScale(Double(percent) / 100)
                    } label: {
                        if abs(companion.scale - Double(percent) / 100) < 0.05 {
                            Label("\(percent)%", systemImage: "checkmark")
                        } else {
                            Text("\(percent)%")
                        }
                    }
                }
            }
        } label: {
            Text(companion.meetingHidden ? tr("会议中", "In a call") : companion.petHidden ? tr("已隐藏", "Hidden") : companion.mouseThrough ? tr("不挡鼠标", "Click-through") : tr("桌面", "Desktop"))
        }
        .fixedSize().help(tr("显示范围、鼠标设置与伙伴大小", "Display scope, click-through and size"))
    }

    @ViewBuilder private var skyControls: some View {
        Toggle(isOn: Binding(get: { style.showDayCycle }, set: { on in
            style.showDayCycle = on
            if !on { weather.setEnabled(false) }
        })) {
            HStack {
                Label(tr("昼夜动效", "Day & night"), systemImage: "sun.horizon")
                Spacer()
                if let sky = DeskSky.scene(at: Date(), enabled: style.showDayCycle, moving: false,
                                           focusing: false, site: weather.site) {
                    Text(sky.phaseName).font(.gardenMeta).foregroundStyle(muted)
                }
            }
        }
        .toggleStyle(.switch).controlSize(.small)
        .accessibilityLabel(tr("昼夜动效", "Day & night"))
        .help(tr("关闭后也会停止定位和天气更新", "Turning this off also stops location and weather updates"))
        .accessibilityIdentifier("style.dayCycle")
        if style.showDayCycle {
            HStack {
                Toggle(tr("本地天气", "Local weather"), isOn: Binding(
                    get: { weather.enabled }, set: { weather.setEnabled($0) }
                ))
                .toggleStyle(.checkbox)
                .disabled(companion.panelHidden && !weather.enabled)
                .accessibilityIdentifier("style.localWeather")
                Spacer(minLength: 4)
                Text(companion.panelHidden ? tr("桌宠已隐藏", "Pet hidden") : weather.summary)
                    .font(.gardenMeta).foregroundStyle(muted)
            }
            HStack(spacing: GardenSpace.label) {
                Text(tr("仅在开启后发送大致位置给", "When on, send approx. location to"))
                Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
            }
            .font(.gardenMeta).foregroundStyle(muted)
        }
    }

    @ViewBuilder private func wardrobe(invested: Int) -> some View {
        PawHeader(title: tr("装扮", "Style"), identifier: "style.back", back: {
            if confirmingReset { confirmingReset = false } else { dressing = false }
        }) {
            if !confirmingReset {
                Button(tr("重置本页", "Reset tab")) { confirmingReset = true }
                    .font(.gardenDetail).foregroundStyle(tint).frame(minHeight: 28)
                    .accessibilityIdentifier("style.reset")
            }
        }
        if confirmingReset {
            Text(wardrobeSection == 0
                 ? tr("重置昵称、毛色、杯子和昼夜显示？天气和饰品布置会保留。", "Reset name, coat, cup and day cycle? Weather, charm and decorations stay.")
                 : tr("移除当前饰品和桌面布置？外观、天气和已解锁的物品会保留。", "Remove the charm and desk decorations? Appearance, weather and unlocked items stay."))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("取消", "Cancel")) { confirmingReset = false }
                    .frame(minHeight: 28).accessibilityIdentifier("style.reset.cancel")
                Spacer()
                Button(tr("确认重置本页", "Reset this tab")) {
                    if wardrobeSection == 0 {
                        style.nickname = ""
                        style.coat = nil
                        style.cup = .clay
                        style.showDayCycle = true
                    } else {
                        style.charm = .none
                        style.decorations = []
                    }
                    confirmingReset = false
                }.foregroundStyle(warning).frame(minHeight: 28).accessibilityIdentifier("style.reset.confirm")
            }
        } else {
            wardrobeControls(invested: invested)
        }
    }

    @ViewBuilder private func wardrobeControls(invested: Int) -> some View {
        scene {
            Text(companion.catName).font(.gardenSection)
                .lineLimit(1).help(companion.catName)
            Text(tr("累计 ", "Total ") + uiDuration(invested)).font(.gardenMeta).foregroundStyle(muted)
        }
        HStack(spacing: GardenSpace.label) {
            wardrobeTab(tr("外观", "Appearance"), index: 0)
            wardrobeTab(tr("饰品与布置", "Charms & desk"), index: 1)
        }.padding(GardenSpace.label).background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: GardenRadius.control))
        if wardrobeSection == 0 {
            appearance
        } else {
            accessories(invested: invested)
        }
    }

    private func wardrobeTab(_ title: String, index: Int) -> some View {
        let selected = wardrobeSection == index
        return Button { wardrobeSection = index } label: {
            Text(title).font(.gardenDetail.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(selected ? ink : muted)
                .background(selected ? paper : .clear, in: RoundedRectangle(cornerRadius: GardenRadius.small))
                .contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(index == 0 ? "style.appearance" : "style.accessories")
    }

    @ViewBuilder private var appearance: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                Text(tr("昵称", "Name"))
                GardenTextField(tr("留空跟随原名", "Leave blank for default"), text: Binding(
                    get: { style.nickname },
                    set: { style.nickname = String($0.prefix(12)) }
                ))
                .gardenField()
                .accessibilityLabel(tr("桌宠昵称，最多 12 个字符", "Nickname, up to 12 characters"))
                .help(tr("最多 12 个字符，留空跟随原名", "Up to 12 characters. Leave blank for the original name."))
            }
            GridRow {
                Text(tr("毛色", "Coat"))
                Picker(tr("毛色", "Coat"), selection: $style.coat) {
                    Text(tr("跟随", "Auto")).tag(nil as Coat?)
                    ForEach(Coat.allCases) { coat in
                        Text(uiCoat(coat)).tag(Optional(coat))
                    }
                }.pickerStyle(.segmented).labelsHidden().help(tr("跟随个人默认毛色", "Follow your default coat"))
                    .id("coat." + language.choice.rawValue)
            }
            GridRow {
                Text(tr("杯子", "Cup"))
                Picker(tr("杯子", "Cup"), selection: $style.cup) {
                    ForEach(BrewCup.allCases) { cup in
                        Text(cup.title).tag(cup)
                    }
                }.pickerStyle(.segmented).labelsHidden()
                    .id("cup." + language.choice.rawValue)
            }
        }
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            skyControls
        }
    }

    @ViewBuilder private func accessories(invested: Int) -> some View {
        HStack {
            Text(tr("成长饰品", "Charms")).font(.gardenSection)
            Spacer()
            Text(tr("按专注时长解锁", "Unlock with saved focus time")).font(.gardenMeta).foregroundStyle(muted)
        }
        VStack(spacing: GardenSpace.label) {
            ForEach(BrewCharm.allCases) { charm in
                charmRow(charm, invested: invested)
            }
        }
        Divider()
        HStack {
            Text(tr("桌面布置", "Desk")).font(.gardenSection)
            Spacer()
            Text(tr("可同时选择多件", "Mix and match")).font(.gardenMeta).foregroundStyle(muted)
        }
        HStack(spacing: GardenSpace.related) {
            ForEach(PawDecor.allCases) { item in
                let locked = invested < item.seconds
                let selected = style.unlocked(invested).contains(item)
                Button {
                    guard studio.growth.investedSeconds >= item.seconds else { return }
                    if selected { style.decorations.remove(item) } else { style.decorations.insert(item) }
                } label: {
                    VStack(spacing: GardenSpace.label) {
                        Label(item.title, systemImage: locked ? "lock" : selected ? "checkmark.circle.fill" : "circle")
                            .font(.gardenDetail.weight(.medium)).lineLimit(1).minimumScaleFactor(0.82)
                        Text(locked ? tr("还差 \(uiDuration(item.seconds - invested))", "\(uiDuration(item.seconds - invested)) left")
                                    : selected ? tr("已选", "Selected") : tr("可选", "Available"))
                            .font(.gardenMeta).lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity).padding(.vertical, GardenSpace.related)
                    .foregroundStyle(locked ? muted : tint)
                    .background(tint.opacity(selected ? 0.14 : 0.05), in: RoundedRectangle(cornerRadius: GardenRadius.small))
                }.buttonStyle(CharmAction()).disabled(locked)
                    .help(tr("累计专注 \(uiDuration(item.seconds)) 解锁", "Unlock at \(uiDuration(item.seconds))"))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("decor." + item.rawValue)
            }
        }
    }

    private func charmRow(_ charm: BrewCharm, invested: Int) -> some View {
        let equipped = charm == style.equipped(invested: invested)
        let locked = invested < charm.seconds
        let status = locked
            ? tr("还差 \(uiDuration(charm.seconds - invested))", "\(uiDuration(charm.seconds - invested)) left")
            : equipped ? tr("已选", "Selected") : tr("可选", "Available")
        return Button {
            guard studio.growth.investedSeconds >= charm.seconds else { return }
            style.charm = charm
        } label: {
            HStack(spacing: GardenSpace.related) {
                Image(systemName: locked ? "lock" : equipped ? "checkmark.circle.fill" : "circle")
                    .frame(width: 16)
                Text(charm.title)
                Spacer(minLength: 4)
                Text(status).font(.gardenMeta).foregroundStyle(equipped ? tint : muted)
            }
            .padding(.vertical, GardenSpace.related).padding(.horizontal, GardenSpace.related)
            .background(equipped ? tint.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: GardenRadius.small))
            .contentShape(Rectangle())
        }
        .buttonStyle(CharmAction())
        .foregroundStyle(equipped ? tint : ink)
        .accessibilityLabel(charm.title + tr("，", ", ") + status)
        .accessibilityAddTraits(equipped ? .isSelected : [])
        .disabled(locked)
    }
}

/// Keep the unlock criteria legible while the disabled button and lock
/// communicate availability to VoiceOver and sighted readers.
private struct CharmAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.76 : 1)
    }
}
#endif
