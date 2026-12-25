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
        .sink { [weak button] deskState, count in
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
            if waiting {
                let state = disconnected ? (english ? "• Offline" : "• 已断开")
                    : pending ? (english ? "• Codex" : "• 有回执") : (english ? "Waiting" : "陪等中")
                button.title = state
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
    @State private var settings = false
    @State private var dressing: Bool

    init(dressing: Bool = false) {
        _dressing = State(initialValue: dressing)
    }

    private var ink: Color { scheme == .dark ? Color(hex: 0xEEF2E7) : .ink }
    private var muted: Color { scheme == .dark ? Color(hex: 0xBDCCBF) : .muted }
    private var paper: Color { scheme == .dark ? Color(hex: 0x202E29) : .paper }
    private var tint: Color { scheme == .dark ? Color(hex: 0xB2DEC0) : .moss }
    private var warning: Color { scheme == .dark ? Color(hex: 0xFFBD98) : .terra }

    var body: some View {
        let growth = studio.growth
        VStack(alignment: .leading, spacing: 12) {
            if startup.otherPet {
                Label(tr("另一版时景正在运行。退出它后，桌宠会自动回来。", "Another edition is running. The pet returns when it quits."),
                      systemImage: "pawprint").font(.caption).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            if waiting.visible {
                WaitingCard(guide: waiting)
            } else if inbox.visible {
                InboxCard(inbox: inbox, desk: desk)
            } else if settings {
                CompanionPreferences { settings = false }
            } else if desk.showsCard {
                TaskCard(desk: desk)
            } else if dressing {
                wardrobe(invested: growth.investedSeconds)
            } else {
                header(growth)
                GuidePrompt()
                if let session = studio.active {
                    focus(session)
                } else {
                    ready
                }
                TaskEntry(desk: desk)
                Divider()
                interactions(invested: growth.investedSeconds)
                footer
            }
        }
        .padding(16)
        .frame(width: 348)
        .background(paper)
        .background(MenuWindowProbe().allowsHitTesting(false))
        .environment(\.locale, language.locale)
        .foregroundStyle(ink)
        .tint(tint)
        .buttonStyle(.plain)
        .onAppear { rest.refresh(); coffee.refresh() }
        .onDisappear { dressing = false; settings = false; inbox.visible = false; waiting.visible = false }
        .onExitCommand { MenuPresentation.shared.popover?.close() }
        .onReceive(NotificationCenter.default.publisher(for: .customFocus)) { _ in
            dressing = false
            settings = false
        }
    }

    private func header(_ growth: Studio.GrowthStats) -> some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 3) {
                Text(companion.catName)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .lineLimit(1).help(companion.catName)
                Text(studio.active != nil || rest.isRunning
                     ? tr("今日专注 ", "Today ") + studio.paws.current.duration
                     : tr("累计 ", "Total ") + uiDuration(growth.investedSeconds))
                    .font(.caption).foregroundStyle(muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { settings = true } label: {
                Image(systemName: "gearshape").frame(width: 25, height: 25)
            }.help(tr("专注陪伴设置", "Focus settings")).accessibilityIdentifier("menu.preferences")
            LanguagePicker()
            Button { dressing = true } label: {
                Label(tr("装扮", "Style"), systemImage: "tshirt")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(tint.opacity(0.10), in: Capsule())
            }.fixedSize().foregroundStyle(tint)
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

    private func timeLeft(_ seconds: Int, up: Bool = false) -> some View {
        Text(verbatim: clockText(seconds))
            .font(.system(size: 32, weight: .medium, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
            .accessibilityLabel((up ? tr("已专注 ", "Elapsed ") : tr("剩余 ", "Remaining ")) + uiDuration(seconds))
    }

    @ViewBuilder private func focus(_ session: FocusSession) -> some View {
        let remaining = session.remaining(at: studio.now)
        let paused = session.phase == .paused
        let progress = BrewProgress.read(studio, breakLeft: rest.remaining, at: Date()).level
        let caption = remaining == 0 ? tr("到时，等待保存", "Saving…")
            : paused ? tr("已暂停", "Paused") : session.stopwatch ? tr("正计时 ↑", "Count up ↑") : tr("专注中 · 杯碟 \(progress)/4", "Focus · \(progress)/4")
        scene {
            Text(caption)
                .font(.callout.weight(.semibold)).foregroundStyle(tint)
            timeLeft(session.displaySeconds(at: studio.now), up: session.stopwatch)
        }
        RunningTask(session: session).id(session.id)
        FocusActions(session: session, scope: "menu").id(session.id)
        if remaining == 0, let message = studio.presentedNotice {
            Text(uiMessage(message)).lineLimit(2).font(.caption).foregroundStyle(warning).help(uiMessage(message))
        }
    }

    @ViewBuilder private var ready: some View {
        let previous = studio.records.first
        let project = studio.selected?.name ?? tr("日常", "Everyday")
        scene {
            if rest.isRunning {
                Text(tr("休息中", "Break")).font(.callout.weight(.semibold)).foregroundStyle(tint)
                timeLeft(rest.remaining)
                Text(tr("休息后手动开始专注", "Start when ready")).font(.caption).foregroundStyle(muted)
            } else {
                let today = studio.paws.current
                if today.seconds > 0 {
                    Text(tr("今日专注", "Today")).font(.callout.weight(.medium)).foregroundStyle(tint)
                    Text(today.duration).font(.system(size: 24, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.75).monospacedDigit()
                    PawMarks(day: today, tint: tint)
                    Text(today.nextText).font(.caption).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.82)
                } else {
                    Text(tr("一起开工吧", "Ready to focus")).font(.system(size: 18, weight: .semibold, design: .serif))
                    PawMarks(day: today, tint: tint)
                    Text(today.nextText).font(.caption).foregroundStyle(muted)
                }
            }
        }
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(project).font(.callout.weight(.medium))
                    .accessibilityLabel(tr("专注项目 · ", "Project · ") + project)
                    .lineLimit(1).truncationMode(.middle).help(project)
                if let previous, previous.projectID == studio.selected?.id, previous.invested > 0 {
                    let time = PawDay(seconds: previous.invested).duration
                    let label = previous.task.isEmpty ? tr("上次专注", "Last focus") : previous.task
                    Text(label + " · " + time)
                        .font(.caption).foregroundStyle(muted).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Button { companion.openPaws() } label: {
                Label(tr("爪印日历", "Paw calendar"), systemImage: "calendar")
                    .font(.callout.weight(.medium)).foregroundStyle(tint)
            }.fixedSize().accessibilityIdentifier("menu.paws")
        }
        let scope = studio.data.spaceID ?? studio.systemLibraryID
        QuickFocus(projectID: studio.selected?.id, scope: scope)
            .id(scope + "/" + (studio.selected?.id ?? ""))
        HStack(spacing: 8) {
            if rest.isRunning {
                Button(tr("结束休息", "End break")) { rest.skip() }
                    .help(tr("停止休息计时，回到空闲", "Stop the break timer"))
            } else {
                Button { rest.start(minutes: 5, studio: studio) } label: {
                    Label(tr("休息 5 分钟", "5 min break"), systemImage: "cup.and.saucer")
                }
                Menu {
                    ForEach([1, 5, 15], id: \.self) { minutes in
                        Button(uiDuration(minutes * 60)) { rest.start(minutes: minutes, studio: studio) }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .fixedSize().accessibilityLabel(tr("选择休息时长", "Break duration")).help(tr("选择休息时长", "Break duration"))
            }
            Spacer(minLength: 0)
        }.foregroundStyle(tint).font(.callout.weight(.medium)).frame(minHeight: 22)
        if !rest.isRunning, let previous, previous.projectID == studio.selected?.id {
            OutcomeButtons(record: previous).id(previous.id)
        }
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
            Toggle(tr("空闲时仅显示爪印", "Icon only when idle"), isOn: $style.iconOnly)
            Divider()
            if companion.environment == .meeting {
                Button(companion.meetingOverrideTitle) {
                    companion.setShowDuringMeeting(!companion.showDuringMeeting)
                }
            }
            Button(companion.visibilityTitle) {
                companion.setPetHidden(!companion.petHidden)
            }
            Button(companion.mouseThrough ? tr("关闭鼠标穿透", "Disable click-through") : tr("整宠鼠标穿透", "Enable click-through")) {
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
            Text(companion.meetingHidden ? tr("会议中", "In a call") : companion.petHidden ? tr("已隐藏", "Hidden") : companion.mouseThrough ? tr("穿透中", "Click-through") : tr("桌面", "Desktop"))
        }
        .fixedSize().help(tr("显示范围、鼠标穿透与伙伴大小", "Display scope, click-through and size"))
    }

    private var footer: some View {
        let save = studio.saveStatus
        let alert = save.kind == .writeFailed || save.kind == .conflict || save.kind == .needsAttention
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Button(tr("打开工作室", "Open Studio")) { companion.openStudio() }
                    .accessibilityIdentifier("menu.openStudio")
                Spacer()
                if studio.data.identity == nil {
                    Button(studio.data.nearby == nil ? tr("连接手机", "Connect iPhone") : tr("我的手机", "My iPhone")) {
                        companion.openNearby()
                    }.accessibilityIdentifier("menu.nearby")
                    Spacer()
                }
                Button(tr("退出时景", "Quit Focus Garden")) { NSApp.terminate(nil) }.foregroundStyle(muted)
            }
            if alert || save.kind == .offline || save.kind == .pending {
                Label(save.uiTitle, systemImage: save.icon)
                    .foregroundStyle(alert ? warning : muted).font(.caption).lineLimit(2)
                    .help(save.uiDetail).accessibilityHint(save.uiDetail)
            }
        }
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
        let fill: Color = secondary ? (dark ? Color(hex: 0x384B42) : Color(hex: 0xE4E9DE)) : .moss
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
