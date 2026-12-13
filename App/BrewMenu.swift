#if os(macOS)
import SwiftUI

/// Dismiss the actual popover first. A standalone host can also mount
/// the same controls without creating a status item.
@MainActor final class MenuPresentation {
    static let shared = MenuPresentation()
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
    @ObservedObject private var rest = CoffeeBreak.shared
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
            if dressing {
                wardrobe(invested: growth.investedSeconds)
            } else {
                header(growth)
                if let session = studio.active {
                    focus(session)
                } else {
                    ready
                }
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
        .onAppear { rest.refresh() }
        .onDisappear { dressing = false }
    }

    private func header(_ growth: Studio.GrowthStats) -> some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 3) {
                Text(companion.catName)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .lineLimit(1).help(companion.catName)
                Text(tr("累计 ", "Total ") + uiDuration(growth.investedSeconds))
                    .font(.caption).foregroundStyle(muted).lineLimit(1)
            }
            Spacer(minLength: 0)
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

    private func timeLeft(_ seconds: Int) -> some View {
        Text(verbatim: clockText(seconds))
            .font(.system(size: 32, weight: .medium, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
            .accessibilityLabel(tr("剩余 ", "Remaining ") + uiDuration(seconds))
    }

    @ViewBuilder private func focus(_ session: FocusSession) -> some View {
        let remaining = session.remaining(at: studio.now)
        let paused = session.phase == .paused
        let progress = BrewProgress.read(studio, breakLeft: rest.remaining, at: Date()).level
        let task = session.task.isEmpty ? tr("自由专注", "Free focus") : session.task
        let caption = remaining == 0 ? tr("到时，等待保存", "Saving…")
            : paused ? tr("已暂停", "Paused") : tr("专注中 · \(progress)/4 杯", "Focus · \(progress)/4 cup")
        scene {
            Text(caption)
                .font(.callout.weight(.semibold)).foregroundStyle(tint)
            timeLeft(remaining)
            Text(task).lineLimit(1).help(task).font(.caption).foregroundStyle(muted)
        }
        HStack(spacing: 8) {
            if remaining > 0 {
                Button {
                    if paused { studio.resume(session.id) } else { studio.pause(session.id) }
                } label: {
                    Label(paused ? tr("继续", "Resume") : tr("暂停", "Pause"), systemImage: paused ? "play.fill" : "pause.fill")
                }.buttonStyle(BrewAction())
            }
            Button(remaining > 0 ? tr("提前结束", "End early") : tr("保存记录", "Save session")) { studio.finish(session.id) }
                .buttonStyle(BrewAction(secondary: remaining > 0))
        }
        if remaining == 0, let message = studio.presentedNotice {
            Text(uiMessage(message)).lineLimit(2).font(.caption).foregroundStyle(warning).help(uiMessage(message))
        }
    }

    @ViewBuilder private var ready: some View {
        let previous = studio.records.first
        let project = studio.selected?.name ?? tr("日常", "Everyday")
        scene {
            if rest.isRunning {
                Text(tr("咖啡时间", "Coffee break")).font(.callout.weight(.semibold)).foregroundStyle(tint)
                timeLeft(rest.remaining)
                Text(tr("休息后手动开始专注", "Start when ready")).font(.caption).foregroundStyle(muted)
            } else {
                Text(tr("一起冲杯咖啡", "Brew together")).font(.system(size: 18, weight: .semibold, design: .serif))
                Text(project).font(.callout).foregroundStyle(muted)
                    .accessibilityLabel(tr("专注项目 · ", "Project · ") + project)
                    .lineLimit(1).help(project)
                if let previous {
                    Text((previous.phase == .completed ? tr("上次完成 ", "Last focus · ") : tr("上次提前结束 ", "Ended early · ")) + uiDuration(previous.invested))
                        .font(.caption).lineLimit(2).foregroundStyle(tint)
                }
            }
        }
        HStack(spacing: 8) {
            Button { start(1500) } label: {
                Label(previous?.phase == .completed && previous?.duration == 1500 ? tr("再来 · 25 分钟", "Repeat · 25 min") : tr("开始专注 · 25 分钟", "Start focus · 25 min"),
                      systemImage: "play.fill")
            }.buttonStyle(BrewAction())
            Menu(tr("其他时长", "Duration")) {
                ForEach(DesktopCompanion.durations.indices, id: \.self) { index in
                    let item = DesktopCompanion.durations[index]
                    if item.1 != 1500 {
                        Button(item.0) { start(item.1) }
                    }
                }
            }.fixedSize().help(tr("选择后立即开始专注", "Select a duration to start"))
        }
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
            if let previous, previous.phase == .completed, previous.duration != 1500 {
                Button(tr("再来 ", "Repeat ") + uiDuration(previous.duration)) { start(previous.duration) }
                    .lineLimit(1).help(tr("在「\(project)」开始同样时长的自由专注", "Repeat this duration in \(project)"))
            }
        }.foregroundStyle(tint).font(.callout.weight(.medium)).frame(minHeight: 22)
    }

    private func start(_ seconds: Int) {
        // A failed write leaves the current break intact. Never copy a task
        // from an unrelated project when repeating the previous duration.
        if studio.quickStart(seconds: seconds), rest.isRunning { rest.skip() }
    }

    // Offer the highest threshold crossed by this save. Old history alone
    // should never produce a "new" announcement at launch.
    private func newlyUnlocked(invested: Int) -> BrewCharm? {
        guard studio.active == nil, let response = studio.response,
              let last = studio.records.first, last.id == response.session else { return nil }
        let before = invested - last.invested
        let highest = BrewCharm.allCases
            .filter { $0 != .none && before < $0.seconds && $0.seconds <= invested }
            .max { $0.seconds < $1.seconds }
        guard let highest, highest != style.equipped(invested: invested) else { return nil }
        return highest
    }

    private func interactions(invested: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Button { companion.pet() } label: {
                    Label(tr("抚摸 ⌘P", "Pet ⌘P"), systemImage: "heart")
                }
                .keyboardShortcut("p", modifiers: .command)
                .accessibilityLabel(tr("抚摸 ", "Pet ") + companion.catName)
                Button { companion.peek() } label: {
                    Label(tr("看杯子 ⌘I", "Check cup ⌘I"), systemImage: "cup.and.saucer")
                }
                .keyboardShortcut("i", modifiers: .command)
                .accessibilityLabel(tr("看杯子", "Check cup"))
                Spacer(minLength: 0)
                desktopMenu
            }
            HStack(spacing: 6) {
                if let charm = newlyUnlocked(invested: invested) {
                    Button(tr("新解锁 \(charm.title) · 去装扮 ›", "New · \(charm.title) ›")) { dressing = true }
                        .fontWeight(.semibold).foregroundStyle(tint)
                    Spacer(minLength: 0)
                } else {
                    Text(companion.petHidden || companion.mouseThrough
                         ? tr("点「看杯子」看时间 ·", "Check cup for time ·") : tr("点桌面杯子看时间 ·", "Click the cup for time ·"))
                }
                Text(tr("快捷键仅限本页", "Shortcuts only here"))
            }
            .font(.caption).foregroundStyle(muted)
        }
    }

    private var desktopMenu: some View {
        Menu {
            Button(companion.petHidden ? tr("显示桌面伙伴", "Show companion") : tr("隐藏桌面伙伴", "Hide companion")) {
                companion.setPetHidden(!companion.petHidden)
            }
            Button(companion.mouseThrough ? tr("关闭鼠标穿透", "Disable click-through") : tr("整宠鼠标穿透", "Enable click-through")) {
                companion.setMouseThrough(!companion.mouseThrough)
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
            Text(companion.petHidden ? tr("已隐藏", "Hidden") : companion.mouseThrough ? tr("穿透中", "Click-through") : tr("桌面", "Desktop"))
        }
        .fixedSize().help(tr("显示、鼠标穿透与伙伴大小", "Visibility, click-through and size"))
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
                Button(tr("退出时景", "Quit Focus Garden")) { NSApp.terminate(nil) }.foregroundStyle(muted)
            }
            if alert || save.kind == .offline || save.kind == .pending {
                Label(save.uiTitle, systemImage: save.icon)
                    .foregroundStyle(alert ? warning : muted).font(.caption).lineLimit(2)
                    .help(save.uiDetail).accessibilityHint(save.uiDetail)
            }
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
            }
            GridRow {
                Text(tr("杯子", "Cup"))
                Picker(tr("杯子", "Cup"), selection: $style.cup) {
                    ForEach(BrewCup.allCases) { cup in
                        Text(cup.title).tag(cup)
                    }
                }.pickerStyle(.segmented).labelsHidden()
            }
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

private struct BrewAction: ButtonStyle {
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
