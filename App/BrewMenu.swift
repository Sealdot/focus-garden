#if os(macOS)
import SwiftUI

/// The menu observes the same clock, pet and local break as the desktop panel.
/// Neither timing nor settlement depends on the menu remaining open.
struct MenuContent: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var companion = DesktopCompanion.shared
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
        .foregroundStyle(ink)
        .tint(tint)
        .buttonStyle(.plain)
        .onAppear { rest.refresh() }
    }

    private func header(_ growth: Studio.GrowthStats) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(companion.catName)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .lineLimit(1).help(companion.catName)
                Text("累计 \(investedText(growth.investedSeconds)) · \(growth.completedSessions) 张相片")
                    .font(.caption).foregroundStyle(muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { dressing = true } label: {
                Label("装扮", systemImage: "tshirt")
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
            .accessibilityLabel("剩余 " + investedText(seconds))
    }

    @ViewBuilder private func focus(_ session: FocusSession) -> some View {
        let remaining = session.remaining(at: studio.now)
        let paused = session.phase == .paused
        let progress = BrewProgress.read(studio, breakLeft: rest.remaining, at: Date()).level
        let task = session.task.isEmpty ? "自由专注" : session.task
        scene {
            Text(remaining == 0 ? "到时，等待保存" : paused ? "已暂停 · 杯量不变" : "专注中 · \(progress)/4 杯")
                .font(.callout.weight(.semibold)).foregroundStyle(tint)
            timeLeft(remaining)
            Text(task).lineLimit(1).help(task).font(.caption).foregroundStyle(muted)
        }
        HStack(spacing: 8) {
            if remaining > 0 {
                Button {
                    if paused { studio.resume(session.id) } else { studio.pause(session.id) }
                } label: {
                    Label(paused ? "继续" : "暂停", systemImage: paused ? "play.fill" : "pause.fill")
                }.buttonStyle(BrewAction())
            }
            Button(remaining > 0 ? "提前收工" : "收工并保存") { studio.finish(session.id) }
                .buttonStyle(BrewAction(secondary: remaining > 0))
        }
        if remaining == 0, let message = studio.presentedNotice {
            Text(message).lineLimit(2).font(.caption).foregroundStyle(warning).help(message)
        } else {
            Text("每完成四分之一，杯量增加一格。提前收工也算投入。")
                .font(.caption).foregroundStyle(muted)
        }
    }

    @ViewBuilder private var ready: some View {
        let previous = studio.records.first
        let project = studio.selected?.name ?? "日常"
        scene {
            if rest.isRunning {
                Text("咖啡时间").font(.callout.weight(.semibold)).foregroundStyle(tint)
                timeLeft(rest.remaining)
                Text("休息结束后手动开工").font(.caption).foregroundStyle(muted)
            } else {
                Text("一起冲杯咖啡").font(.system(size: 18, weight: .semibold, design: .serif))
                Text("开工项目 · \(project)").font(.caption).foregroundStyle(muted)
                    .lineLimit(1).help(project)
                if let previous {
                    Text((previous.phase == .completed ? "上次完成 " : "上次提前收工 ") + investedText(previous.invested))
                        .font(.caption).lineLimit(2).foregroundStyle(tint)
                } else {
                    Text("专注越久，杯子越满。").font(.caption).foregroundStyle(tint)
                }
            }
        }
        HStack(spacing: 8) {
            Button { start(1500) } label: {
                Label(previous?.phase == .completed && previous?.duration == 1500 ? "再来 · 25 分钟" : "开工 · 25 分钟",
                      systemImage: "play.fill")
            }.buttonStyle(BrewAction())
            Menu("其他时长") {
                ForEach(DesktopCompanion.durations.indices, id: \.self) { index in
                    let item = DesktopCompanion.durations[index]
                    if item.1 != 1500 {
                        Button(item.0) { start(item.1) }
                    }
                }
            }.fixedSize().help("选择后立即开工")
        }
        HStack(spacing: 8) {
            if rest.isRunning {
                Button("跳过休息") { rest.skip() }
                    .help("停止休息计时，回到空闲")
            } else {
                Button { rest.start(minutes: 5, studio: studio) } label: {
                    Label("休息 5 分钟", systemImage: "cup.and.saucer")
                }
                Menu {
                    ForEach([1, 5, 15], id: \.self) { minutes in
                        Button("\(minutes) 分钟") { rest.start(minutes: minutes, studio: studio) }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .fixedSize().accessibilityLabel("选择休息时长").help("选择休息时长")
            }
            Spacer(minLength: 0)
            if let previous, previous.phase == .completed, previous.duration != 1500 {
                Button("再来 \(investedText(previous.duration))") { start(previous.duration) }
                    .lineLimit(1).help("在「\(project)」开始同样时长的自由专注")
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
            HStack(spacing: 12) {
                Button { companion.pet() } label: {
                    Label("抚摸 ⌘P", systemImage: "heart")
                }
                .keyboardShortcut("p", modifiers: .command)
                .accessibilityLabel("抚摸 " + companion.catName)
                Button { companion.peek() } label: {
                    Label("看杯子 ⌘I", systemImage: "cup.and.saucer")
                }
                .keyboardShortcut("i", modifiers: .command)
                .accessibilityLabel("看杯子")
                Spacer(minLength: 0)
                desktopMenu
            }
            HStack(spacing: 6) {
                if let charm = newlyUnlocked(invested: invested) {
                    Button("新解锁 \(charm.title) · 去装扮 ›") { dressing = true }
                        .fontWeight(.semibold).foregroundStyle(tint)
                    Spacer(minLength: 0)
                } else {
                    Text(companion.petHidden || companion.mouseThrough
                         ? "点「看杯子」看时间 ·" : "点桌面杯子看时间 ·")
                }
                Text("快捷键仅限本页")
            }
            .font(.caption).foregroundStyle(muted)
        }
    }

    private var desktopMenu: some View {
        Menu {
            Button(companion.petHidden ? "显示桌面伙伴" : "隐藏桌面伙伴") {
                companion.setPetHidden(!companion.petHidden)
            }
            Button(companion.mouseThrough ? "关闭鼠标穿透" : "整宠鼠标穿透") {
                companion.setMouseThrough(!companion.mouseThrough)
            }
            Menu("伙伴大小") {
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
            Text(companion.petHidden ? "已隐藏" : companion.mouseThrough ? "穿透中" : "桌面")
        }
        .fixedSize().help("显示、鼠标穿透与伙伴大小")
    }

    private var footer: some View {
        let save = studio.saveStatus
        let alert = save.kind == .writeFailed || save.kind == .conflict || save.kind == .needsAttention
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Button("打开工作室") { companion.openStudio() }
                Spacer()
                Button("退出时景") { NSApp.terminate(nil) }.foregroundStyle(muted)
            }
            Label(save.title, systemImage: save.icon)
                .foregroundStyle(alert ? warning : muted).font(.caption).lineLimit(2)
                .help(save.detail).accessibilityHint(save.detail)
        }
    }

    @ViewBuilder private func wardrobe(invested: Int) -> some View {
        HStack {
            Button { dressing = false } label: {
                Label("返回", systemImage: "chevron.left")
            }
            Spacer()
            Text("装扮伙伴").font(.headline)
            Spacer()
            Button("恢复默认") {
                style.nickname = ""
                style.coat = nil
                style.cup = .clay
                style.charm = .none
            }.font(.callout).foregroundStyle(tint)
        }
        scene {
            Text(companion.catName).font(.title3.weight(.semibold))
                .lineLimit(1).help(companion.catName)
            Text("累计 \(investedText(invested))").font(.caption).foregroundStyle(muted)
            Text("仅改变本机桌宠").font(.caption).foregroundStyle(muted)
        }
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                Text("昵称")
                TextField("留空跟随原名", text: Binding(
                    get: { style.nickname },
                    set: { style.nickname = String($0.prefix(12)) }
                ))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("桌宠昵称，最多 12 个字符")
                .help("最多 12 个字符，留空跟随原名")
            }
            GridRow {
                Text("毛色")
                Picker("毛色", selection: $style.coat) {
                    Text("跟随").tag(nil as Coat?)
                    ForEach(Coat.allCases) { coat in
                        Text(coat.title).tag(Optional(coat))
                    }
                }.pickerStyle(.segmented).labelsHidden().help("跟随个人默认毛色")
            }
            GridRow {
                Text("杯子")
                Picker("杯子", selection: $style.cup) {
                    ForEach(BrewCup.allCases) { cup in
                        Text(cup.title).tag(cup)
                    }
                }.pickerStyle(.segmented).labelsHidden()
            }
        }
        Divider()
        HStack {
            Text("成长饰品").font(.headline)
            Spacer()
            Text("收工后按实际投入解锁").font(.caption).foregroundStyle(muted)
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
            ? "累计 \(investedText(charm.seconds)) · 还差 \(investedText(charm.seconds - invested))"
            : equipped ? "已选" : "可选"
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
        .accessibilityLabel(charm.title + "，" + status)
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
