#if os(macOS)
import SwiftUI
import Combine

/// Use the same binding for the real status item and an offscreen AppKit button.
@MainActor func bindPawStatus(_ button: NSButton, studio: Studio) -> AnyCancellable {
    let paw = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: nil)
    button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    paw?.isTemplate = true

    // Published delivers before the setter returns. Always render the incoming
    // values, including the language change on a paused or idle timer.
    let clocks = Publishers.CombineLatest3(studio.$menuClockCaption,
                                        CoffeeBreak.shared.$remaining,
                                        AppLanguage.shared.$choice)
    return Publishers.CombineLatest4(clocks, studio.$paws, BrewStyle.shared.$iconOnly, FocusGuide.shared.$notice)
        .combineLatest(TaskDesk.shared.$pending, TaskDesk.shared.$round.map { $0 != nil }.removeDuplicates(),
                       TaskDesk.shared.$disconnected)
        .combineLatest(LiveInbox.shared.$badge.removeDuplicates())
        .combineLatest(ComputerCare.shared.$hasNotice.removeDuplicates())
        .sink { [weak button] taskState, careNotice in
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
            if waiting {
                let state = disconnected ? (english ? "• Offline" : "• 暂时连不上")
                    : pending ? (english ? "• Codex" : "• 有新消息") : (english ? "Waiting" : "等 AI")
                button.title = clock.isEmpty ? state : clock + " · " + state
                button.image = paw
                button.imagePosition = .imageLeading
                button.toolTip = clock.isEmpty ? state : state + " · " + clock
                button.setAccessibilityLabel(name + " · " + state)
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
    case home, more, duration, records, desktop, help, settings, preferences, care, quit

    var parent: Self {
        switch self {
        case .home, .duration, .more: return .home
        case .preferences, .quit: return .settings
        case .care: return .help
        case .records, .desktop, .help, .settings: return .more
        }
    }

    func title(pet: String) -> String {
        switch self {
        case .home: return pet
        case .more: return tr("更多", "More")
        case .duration: return tr("改时长", "Duration")
        case .records: return tr("我的记录", "My sessions")
        case .desktop: return tr("\(pet)和桌面", "\(pet) & desktop")
        case .help: return tr("\(pet)能帮你的事", "How \(pet) can help")
        case .settings: return tr("设置", "Settings")
        case .preferences: return tr("专注与陪伴设置", "Focus preferences")
        case .care: return tr("照看电脑", "Computer care")
        case .quit: return tr("退出时景", "Quit Focus Garden")
        }
    }
}

extension Notification.Name {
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
    @ObservedObject private var inbox = LiveInbox.shared
    @ObservedObject private var waiting = WaitingGuide.shared
    @ObservedObject private var startup = MacStartup.shared
    @ObservedObject private var care = ComputerCare.shared
    @State private var route = PawPage.home
    @State private var returnPage = PawPage.home
    @State private var draft = FocusDraft()
    @State private var dressing: Bool

    init(dressing: Bool = false, page: PawPage = .home) {
        _route = State(initialValue: page)
        _dressing = State(initialValue: dressing)
    }

    private var ink: Color { scheme == .dark ? Color(hex: 0xEEF2E7) : .ink }
    private var muted: Color { scheme == .dark ? Color(hex: 0xBDCCBF) : .muted }
    private var paper: Color { scheme == .dark ? Color(hex: 0x202E29) : Color(hex: 0xFBF3E3) }
    private var tint: Color { scheme == .dark ? Color(hex: 0xB2DEC0) : .moss }
    private var warning: Color { scheme == .dark ? Color(hex: 0xFFBD98) : .terra }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if startup.otherPet {
                Text(tr("另一版时景正在运行。退出它后，桌宠会自动回来。", "Another edition is running. The pet returns when it quits."))
                    .font(.caption).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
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
                CompanionPreferences { route = .settings }
            } else if route == .home {
                home
            } else {
                navigation
                pages
            }
        }
        .padding(15)
        .frame(width: 348)
        .background(paper)
        .background(MenuWindowProbe().allowsHitTesting(false))
        .environment(\.locale, language.locale)
        .foregroundStyle(ink)
        .tint(tint)
        .buttonStyle(.plain)
        .onAppear { rest.refresh(); coffee.refresh() }
        .onDisappear {
            dressing = false
            route = .home
            inbox.visible = false
            waiting.visible = false
        }
        .onChange(of: studio.focusDraftScope) { _, _ in draft = FocusDraft() }
        .onChange(of: studio.active?.id) { _, id in
            if id != nil && route == .duration { route = .home }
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
        dressing = false
        returnPage = .home
        route = page
    }

    private func back() {
        if waiting.visible { waiting.visible = false }
        else if inbox.visible { inbox.visible = false }
        else if desk.showsCard { desk.go(desk.page == .waiting ? .home : .waiting) }
        else if dressing { dressing = false }
        else if route == .home { MenuPresentation.shared.popover?.close() }
        else if route == .care && care.question.preview != nil { care.question.cancel() }
        else if route == .care && !care.question.answer.isEmpty { care.question.discard() }
        else if route == .records || route == .care { route = returnPage }
        else { route = route.parent }
    }

    private var collapse: some View {
        Button { MenuPresentation.shared.popover?.close() } label: {
            Image(systemName: "chevron.down").font(.callout.weight(.semibold)).frame(width: 27, height: 27)
        }.accessibilityLabel(tr("收起", "Close card")).accessibilityIdentifier("menu.close")
            .help(tr("收起小卡，计时照常", "Close card without changing the timer"))
    }

    private var navigation: some View {
        HStack(spacing: 10) {
            Button(action: back) {
                Label(tr("返回", "Back"), systemImage: "chevron.left")
            }.foregroundStyle(tint).accessibilityIdentifier("menu.back")
            Text(route.title(pet: companion.catName)).font(.headline).lineLimit(1)
            Spacer(minLength: 0)
            collapse
        }
        .frame(minHeight: 26)
    }

    private var headline: String {
        if desk.muted { return tr("提醒已暂停，有事留个点", "Bubbles paused · check the paw for updates") }
        if companion.meetingHidden { return tr("开会中，有事留个点", "In a call · updates stay on the paw") }
        if companion.petHidden { return tr("我在窝里，随时可以回来", "I'm tucked away. Call me back anytime.") }
        if companion.mouseThrough { return tr("现在可以点到我后面的窗口", "Clicks go to the window behind me") }
        if studio.active?.phase == .paused { return tr("已暂停", "Paused") }
        if studio.active != nil { return desk.isWaiting ? tr("专注和等待都在计时", "Focusing while you wait") : tr("专注中", "Focusing") }
        if rest.isRunning { return tr("歇一会儿吧", "Take a breather") }
        return desk.isWaiting ? tr("慢慢等，我陪你", "I'll keep you company") : tr("我在桌角，随时陪你", "Here whenever you need me.")
    }

    private var hasMessage: Bool { inbox.badge > 0 || desk.pending }

    private var todayText: String {
        let day = studio.paws.current
        return tr("今天已专注 \(day.seconds / 60) 分钟", "\(day.seconds / 60) min focused today")
    }

    @ViewBuilder private var home: some View {
        HStack(spacing: 10) {
            PawPortrait().frame(width: 48, height: 39)
            VStack(alignment: .leading, spacing: 2) {
                Text(companion.catName).font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1)
                Text(headline).font(.callout).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            collapse
        }
        if hasMessage {
            TaskSummary(desk: desk, inbox: inbox)
        }
        if care.hasNotice {
            Button { returnPage = .home; route = .care } label: {
                HStack {
                    Image(systemName: "desktopcomputer")
                    Text(care.headline).lineLimit(2)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    .background(warning.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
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
                }.font(.caption)
            }
            QuickFocus(draft: $draft, scope: studio.focusDraftScope, secondary: hasMessage) { route = .duration }
                .id(studio.focusDraftScope)
        }
        if desk.isWaiting {
            WaitProgress(desk: desk)
        }
        HStack(spacing: 5) {
            if !desk.isWaiting {
                Button(tr("等 AI 时陪我", "Wait for AI")) {
                    desk.begin(studio)
                    if studio.active != nil { desk.go(.home) }
                }
                    .accessibilityIdentifier("menu.wait")
            }
            Spacer(minLength: 2)
            Button(desk.muted ? tr("恢复提醒", "Resume alerts") : tr("暂停提醒", "Mute alerts")) { desk.muted.toggle() }
                .accessibilityIdentifier("menu.mute")
                .help(tr("只暂停气泡，爪印保留新消息", "Silence bubbles but keep updates in the paw"))
            Spacer(minLength: 2)
            petAction
        }.font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
            .padding(.horizontal, 4).frame(minHeight: 25)
        saveNotice
        Divider()
        HStack {
            Button { returnPage = .home; route = .records } label: {
                Label(todayText, systemImage: "clock")
                    .lineLimit(1).minimumScaleFactor(0.8)
            }.foregroundStyle(muted).accessibilityIdentifier("menu.today")
            Spacer()
            Button { route = .more } label: {
                HStack(spacing: 4) {
                    Text(tr("更多", "More")).fontWeight(.semibold)
                    Image(systemName: "chevron.right").font(.caption)
                }.frame(minHeight: 21).contentShape(Rectangle())
            }.accessibilityIdentifier("menu.more")
        }.font(.callout)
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
        row(page.title(pet: companion.catName), icon, hint, id: "menu." + page.rawValue) {
            returnPage = route
            route = page
        }
    }

    private func row(_ title: String, _ icon: String, _ hint: String?, id: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 20).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).fontWeight(.medium).lineLimit(1)
                    if let hint { Text(hint).foregroundStyle(muted).font(.caption).lineLimit(2) }
                }
                Spacer(minLength: 1)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(muted)
            }.frame(minHeight: 35).padding(.horizontal, 10).padding(.vertical, 6)
                .background(tint.opacity(0.065), in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
        }.accessibilityIdentifier(id)
    }

    @ViewBuilder private var pages: some View {
        switch route {
        case .more:
            entry(.records, "clock", tr("今日进度、项目和上次专注", "Today, projects and previous focus"))
            entry(.desktop, "pawprint", tr("换个样子、杯子和鼠标", "Appearance, cup and mouse"))
            entry(.help, "bell", tr("任务提醒、问 AI、照看电脑", "Task alerts, AI and computer care"))
            if studio.data.identity == nil {
                row(studio.data.nearby == nil ? tr("连接手机", "Connect iPhone") : tr("我的手机", "My iPhone"),
                    "iphone", tr("用 iPhone 接着专注", "Continue focusing on your iPhone"), id: "menu.nearby") {
                    companion.openNearby()
                }
            }
            entry(.settings, "gearshape", tr("语言、专注偏好和退出", "Language, preferences and quit"))
        case .records:
            records
        case .duration:
            FocusDuration(draft: $draft) { route = .home }
        case .desktop:
            BrewPreview(studio: studio).frame(width: 145, height: 84).frame(maxWidth: .infinity)
            Button { dressing = true } label: {
                Label(tr("换个样子", "Change appearance"), systemImage: "tshirt")
            }.accessibilityIdentifier("menu.style")
            Divider()
            interactions(invested: studio.growth.investedSeconds)
        case .help:
            Text(tr("每一项由你单独选择，随时能关。", "Choose each separately. Turn them off anytime."))
                .foregroundStyle(muted).font(.callout)
            row(tr("任务提醒", "Task alerts"), inbox.badge > 0 ? "envelope.badge" : "bell",
                inbox.any ? tr("已开启，查看进度或关闭", "On · check progress or turn off")
                          : tr("只看已允许的任务进度，不读聊天", "Check permitted task status only"),
                id: "alerts.open") { inbox.open() }
            row(tr("和\(companion.catName)聊聊", "Talk to \(companion.catName)"), "bubble.left.and.bubble.right",
                tr("问 AI 前，可以先看和修改要发的内容", "Review and edit before asking AI"),
                id: "waiting.open") { waiting.open(studio) }
            entry(.care, "desktopcomputer", care.enabled ? care.headline : tr("电脑忙时提醒我", "Tell me when my Mac is busy"))
        case .care:
            CarePanel(care: care)
        case .settings:
            HStack { Text(tr("语言", "Language")); Spacer(); LanguagePicker() }
            entry(.preferences, "slider.horizontal.3")
            Text(tr("点爪印收起或打开小卡。计时会继续。移动桌宠时按住拖动，点杯子看时间。", "Click the paw to show or hide this card. Timers continue. Drag the pet to move it. Click the cup for time."))
                .font(.callout).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            Divider()
            Button(tr("退出时景", "Quit Focus Garden")) { route = .quit }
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
                }.buttonStyle(.bordered).accessibilityIdentifier("quit.pause")
            }
            if desk.isWaiting || !draft.task.isEmpty || waiting.preview != nil || !waiting.reply.isEmpty ||
               care.question.preview != nil || !waiting.check.isEmpty {
                Text(tr("本轮等待、临时纸条和没发出的草稿会清除。AI 任务仍会继续。",
                        "Unsaved notes, drafts and this wait will be cleared. AI tasks keep running."))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("退出后桌宠和提醒会关闭。只想隐藏桌宠，可以在首页让它回窝。",
                    "Quitting turns off the pet and alerts. You can also hide the pet from the home page."))
                .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("取消", "Cancel"), action: back).accessibilityIdentifier("quit.cancel")
                Spacer()
                Button(tr("退出时景", "Quit Focus Garden")) { NSApp.terminate(nil) }
                    .foregroundStyle(warning).accessibilityIdentifier("quit.confirm")
            }
        case .preferences, .home:
            EmptyView()
        }
    }

    @ViewBuilder private var records: some View {
        let today = studio.paws.current
        HStack {
            Text(tr("今天已专注 ", "Today · ") + (today.seconds == 0 ? FocusDraft.label(0) : today.duration)).font(.headline)
            Spacer()
            PawMarks(day: today, tint: tint)
        }
        Text(today.nextText).font(.caption).foregroundStyle(muted)
        Text(tr("累计 ", "Total · ") + uiDuration(studio.growth.investedSeconds))
        if let project = studio.selected { Text(project.name).font(.headline).lineLimit(1) }
        if let previous = studio.records.first, previous.projectID == studio.selected?.id {
            Text((previous.task.isEmpty ? tr("上次专注", "Last focus") : previous.task) + " · " + uiDuration(previous.invested))
                .lineLimit(2).font(.callout)
            OutcomeButtons(record: previous).id(previous.id)
        }
        Divider()
        Button { companion.openPaws() } label: {
            Label(tr("爪印日历", "Paw calendar"), systemImage: "calendar")
        }.accessibilityIdentifier("menu.paws")
        Button(tr("打开工作室", "Open Studio")) { companion.openStudio() }
            .accessibilityIdentifier("menu.openStudio")
        if studio.active == nil && !rest.isRunning {
            Menu(tr("休息一下", "Take a break")) {
                ForEach([1, 5, 15], id: \.self) { minutes in
                    Button(FocusDraft.label(minutes * 60)) { rest.start(minutes: minutes, studio: studio); route = .home }
                }
            }.fixedSize()
        }
    }

    @ViewBuilder private var saveNotice: some View {
        let save = studio.saveStatus
        let alert = save.kind == .writeFailed || save.kind == .conflict || save.kind == .needsAttention
        if alert || save.kind == .offline || save.kind == .pending {
            Label(save.uiTitle, systemImage: save.icon)
                .foregroundStyle(alert ? warning : muted).font(.caption).lineLimit(2)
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
                .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
        }.padding(10).background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        RunningTask(session: session).id(session.id)
        FocusActions(session: session, scope: "menu").id(session.id)
        if remaining == 0, let message = studio.presentedNotice {
            Text(uiMessage(message)).lineLimit(2).font(.caption).foregroundStyle(warning).help(uiMessage(message))
        }
    }


    private func scene<Details: View>(@ViewBuilder details: () -> Details) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 5, content: details)
                .frame(maxWidth: .infinity, alignment: .leading)
            BrewPreview(studio: studio).frame(width: 145, height: 84)
        }
        .padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 8)
        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if coffee.hasCoffee {
                    Label(coffee.title, systemImage: "cup.and.saucer.fill")
                } else {
                    Button { _ = coffee.brew() } label: {
                        Label(coffee.title, systemImage: "cup.and.saucer")
                            .fontWeight(.semibold).padding(.horizontal, 9).padding(.vertical, 4)
                            .background(tint.opacity(0.1), in: Capsule())
                    }.accessibilityIdentifier("menu.brew")
                }
                Spacer(minLength: 2)
                Text(coffee.hasCoffee ? tr("下一杯", "Next cup") : tr("喝完时间", "Duration"))
                    .foregroundStyle(muted).font(.caption)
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
                    HStack(spacing: 4) {
                        Text(uiDuration(coffee.minutes * 60))
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(tint.opacity(0.08), in: Capsule())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(tr("喝完时间", "Coffee duration"))
                    .accessibilityValue(uiDuration(coffee.minutes * 60))
                    .accessibilityIdentifier("menu.coffeeDuration")
            }.font(.callout).foregroundStyle(tint)
            HStack(spacing: 9) {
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
            HStack(spacing: 6) {
                if companion.meetingHidden {
                    Button(companion.meetingOverrideTitle) { companion.setShowDuringMeeting(true) }
                        .foregroundStyle(tint).fontWeight(.semibold)
                    Spacer(minLength: 0)
                } else if let title = newlyUnlocked(invested: invested) {
                    Button(tr("新解锁 \(title) · 去装扮 ›", "New · \(title) ›")) { dressing = true }
                        .fontWeight(.semibold).foregroundStyle(tint)
                    Spacer(minLength: 0)
                } else {
                    Text(companion.petHidden || companion.mouseThrough
                         ? tr("点「看杯子」看时间 ·", "Check cup for time ·") : tr("点杯子看进度 ·", "Click cup for progress ·"))
                }
                Text(tr("快捷键仅限本页", "Shortcuts only here"))
            }
            .font(.caption).foregroundStyle(muted)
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
            Button(companion.visibilityTitle) {
                companion.setPetHidden(!companion.petHidden)
            }
            Button(companion.mouseThrough ? tr("恢复点击栗子", "Disable click-through") : tr("让鼠标点到后面的窗口", "Enable click-through")) {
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
                    Text(sky.phaseName).font(.caption).foregroundStyle(muted)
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
                    .font(.caption).foregroundStyle(muted)
            }
            HStack(spacing: 3) {
                Text(tr("仅在开启后发送大致位置给", "When on, send approx. location to"))
                Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
            }
            .font(.caption).foregroundStyle(muted)
        }
    }

    @ViewBuilder private func wardrobe(invested: Int) -> some View {
        HStack {
            Button { dressing = false } label: {
                Label(tr("返回", "Back"), systemImage: "chevron.left")
            }
            Spacer()
            Text(tr("装扮伙伴", "Style")).font(.headline)
            LanguagePicker()
            Spacer()
            Button(tr("恢复默认", "Reset")) {
                style.nickname = ""
                style.coat = nil
                style.cup = .clay
                style.charm = .none
                style.decorations = []
                style.showDayCycle = true
                weather.setEnabled(false)
            }.font(.callout).foregroundStyle(tint)
        }
        scene {
            Text(companion.catName).font(.title3.weight(.semibold))
                .lineLimit(1).help(companion.catName)
            Text(tr("累计 ", "Total ") + uiDuration(invested)).font(.caption).foregroundStyle(muted)
            Text(tr("仅改变本机桌宠", "On this Mac only")).font(.caption).foregroundStyle(muted)
        }
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                Text(tr("昵称", "Name"))
                TextField(tr("留空跟随原名", "Leave blank for default"), text: Binding(
                    get: { style.nickname },
                    set: { style.nickname = String($0.prefix(12)) }
                ))
                .textFieldStyle(.roundedBorder)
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
        VStack(alignment: .leading, spacing: 7) {
            skyControls
        }
        Divider()
        HStack {
            Text(tr("成长饰品", "Charms")).font(.headline)
            Spacer()
            Text(tr("专注结束后按实际投入解锁", "Unlock with saved focus time")).font(.caption).foregroundStyle(muted)
        }
        VStack(spacing: 3) {
            ForEach(BrewCharm.allCases) { charm in
                charmRow(charm, invested: invested)
            }
        }
        Divider()
        HStack {
            Text(tr("桌面布置", "Desk")).font(.headline)
            Spacer()
            Text(tr("可同时选择多件", "Mix and match")).font(.caption).foregroundStyle(muted)
        }
        HStack(spacing: 6) {
            ForEach(PawDecor.allCases) { item in
                let locked = invested < item.seconds
                let selected = style.unlocked(invested).contains(item)
                Button {
                    guard studio.growth.investedSeconds >= item.seconds else { return }
                    if selected { style.decorations.remove(item) } else { style.decorations.insert(item) }
                } label: {
                    VStack(spacing: 4) {
                        Label(item.title, systemImage: locked ? "lock" : selected ? "checkmark.circle.fill" : "circle")
                            .font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.82)
                        Text(locked ? tr("还差 \(uiDuration(item.seconds - invested))", "\(uiDuration(item.seconds - invested)) left")
                                    : selected ? tr("已选", "Selected") : tr("可选", "Available"))
                            .font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity).padding(.vertical, 7)
                    .foregroundStyle(locked ? muted : tint)
                    .background(tint.opacity(selected ? 0.14 : 0.05), in: RoundedRectangle(cornerRadius: 7))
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
            ? tr("累计 \(uiDuration(charm.seconds)) · 还差 \(uiDuration(charm.seconds - invested))",
                 "\(uiDuration(charm.seconds)) · \(uiDuration(charm.seconds - invested)) left")
            : equipped ? tr("已选", "Selected") : tr("可选", "Available")
        return Button {
            guard studio.growth.investedSeconds >= charm.seconds else { return }
            style.charm = charm
        } label: {
            HStack(spacing: 7) {
                Image(systemName: locked ? "lock" : equipped ? "checkmark.circle.fill" : "circle")
                    .frame(width: 16)
                Text(charm.title)
                Spacer(minLength: 4)
                Text(status).font(.caption).foregroundStyle(equipped ? tint : muted)
            }
            .padding(.vertical, 6).padding(.horizontal, 8)
            .background(equipped ? tint.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7))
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

struct BrewAction: ButtonStyle {
    var secondary = false
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let dark = scheme == .dark
        let fill: Color = secondary ? (dark ? Color(hex: 0x384B42) : Color(hex: 0xE4E9DE)) : Color(hex: 0xA94A26)
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 36)
            .foregroundStyle(secondary && !dark ? Color.ink : Color.white)
            .background(fill, in: RoundedRectangle(cornerRadius: 9))
            .opacity(configuration.isPressed ? 0.76 : 1)
            .contentShape(Rectangle())
    }
}
#endif
