import SwiftUI
import UniformTypeIdentifiers

extension AudioDeviceCategory {
    var title: String {
        switch self {
        case .builtInSpeakers: return tr("内置扬声器", "Built-in speakers")
        case .wiredHeadphones: return tr("有线耳机", "Wired headphones")
        case .wirelessHeadphones: return tr("无线耳机", "Wireless headphones")
        case .externalSpeakers: return tr("外接扬声器", "External speakers")
        case .display: return tr("显示器音频", "Display audio")
        case .airPlay: return "AirPlay"
        case .usbAudio: return tr("USB 音频", "USB audio")
        case .other: return tr("其他设备", "Other outputs")
        }
    }
}

extension VolumeRule {
    var title: String {
        if case .type(let category) = id { return category.title }
        return name
    }
}

private func percent(_ volume: Double) -> String { "\(Int((volume * 100).rounded()))%" }

extension VolumeEvent {
    var caption: String? {
        if muted { return tr("已静音外放", "Speakers muted") }
        guard let current else { return nil }
        return tr("已调低至 ", "Lowered to ") + percent(current)
    }
}

extension VolumeCare {
    var headline: String {
        guard report?.state == .active, settings.enabled, settings.pauseUntil == nil, !otherGuard else { return status }
        return settings.mode == .smart ? tr("智能保护中", "Smart protection") : tr("严格保护中", "Strict protection")
    }

    var status: String {
        if !settings.enabled { return tr("已关闭", "Off") }
        if let until = settings.pauseUntil {
            if until == .distantFuture { return tr("已暂停", "Paused") }
            let time = until.formatted(date: .omitted, time: .shortened)
            return tr("暂停至 \(time)", "Paused until \(time)")
        }
        if otherGuard { return tr("音量卫士正在运行", "VolumeGuard is running") }
        guard let report else { return tr("正在检查输出设备", "Checking output") }
        switch report.state {
        case .unavailable:
            if report.output.deviceID == 0 { return tr("未连接输出设备", "No audio output") }
            return tr("设备不支持调音量", "Volume unavailable")
        case .failed: return tr("未能确认调整结果", "Adjustment not verified")
        case .mutedOnly: return tr("已静音，无法调音量", "Muted · no volume control")
        case .manual: return tr("已保留手动音量", "Manual volume kept")
        case .active:
            return settings.mode == .smart ? tr("智能保护 · \(report.limit)%", "Smart · \(report.limit)%")
                                           : tr("严格上限 · \(report.limit)%", "Strict · \(report.limit)%")
        }
    }
}

/// A drag previews the chosen limit. Only the release should lower system volume.
/// Keyboard changes can arrive without the start of a drag.
private struct VolumeSlider: View {
    let label: String
    @Binding var value: Int
    @State private var draft: Int?

    var body: some View {
        let number = draft ?? value
        VStack(spacing: GardenSpace.label) {
            HStack {
                Text(label).lineLimit(1).truncationMode(.middle).help(label)
                Spacer()
                Text("\(number)%").monospacedDigit().fontWeight(.medium)
            }.accessibilityHidden(true)
            Slider(value: Binding(get: { Double(draft ?? value) }, set: { next in
                if draft == nil { value = Int(next.rounded()) } else { draft = Int(next.rounded()) }
            }), in: 0...100, onEditingChanged: { editing in
                if editing { draft = value }
                else if let final = draft { draft = nil; value = final }
            })
            .accessibilityLabel(label).accessibilityValue("\(number)%")
        }
    }
}

struct VolumePanel: View {
    @ObservedObject var care: VolumeCare
    let page: PawPage
    @Environment(\.colorScheme) private var scheme
    private var muted: Color { GardenPalette(scheme).muted }
    private var tint: Color { GardenPalette(scheme).accent }
    private var warning: Color { GardenPalette(scheme).warning }
    let go: (PawPage) -> Void
    @State private var pickingApp = false
    @State private var pickerError = false
    private var settings: VolumeSettings { care.settings }

    private func binding<T>(_ path: WritableKeyPath<VolumeSettings, T>) -> Binding<T> {
        Binding(get: { care.settings[keyPath: path] }, set: { value in care.change { $0[keyPath: path] = value } })
    }

    var body: some View {
        PawList {
            switch page {
            case .volumeRules: rules
            case .volumeHistory: history
            default: controls
            }
        }
        .id(page)
        .fileImporter(isPresented: $pickingApp, allowedContentTypes: [.applicationBundle]) { result in
            guard case let .success(url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, id != Bundle.main.bundleIdentifier else {
                pickerError = true
                return
            }
            add(.app(id), name: url.deletingPathExtension().lastPathComponent)
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.gardenDetail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
    }

    private var activeRule: VolumeRule? {
        guard settings.enabled, settings.pauseUntil == nil, let report = care.report,
              report.state == .active || report.state == .manual, let id = report.rule?.id else { return nil }
        return settings.rules.first { $0.id == id && $0.enabled }
    }

    private func ruleSlider(_ rule: VolumeRule, title: String) -> some View {
        VolumeSlider(label: title, value: Binding(get: { rule.percent },
            set: { value in update(rule) { $0.percent = value } })).id(rule.id)
    }

    @ViewBuilder private var controls: some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            HStack(spacing: GardenSpace.related) {
                PawRowIcon(symbol: icon).foregroundStyle(tint)
                Text(care.headline).font(.gardenSection).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if settings.enabled {
                    if settings.pauseUntil != nil {
                        Button(tr("恢复保护", "Resume")) { care.resume() }
                            .foregroundStyle(tint).accessibilityIdentifier("volume.resume")
                    } else if !care.otherGuard {
                        Menu(tr("暂停", "Pause")) {
                            Button(tr("15 分钟", "15 minutes")) { care.pause(minutes: 15) }
                            Button(tr("1 小时", "1 hour")) { care.pause(minutes: 60) }
                            Button(tr("直到手动恢复", "Until resumed")) { care.pause(minutes: nil) }
                        }.menuStyle(.borderlessButton).fixedSize().accessibilityIdentifier("volume.pause")
                    }
                }
            }.frame(minHeight: GardenSurface.menu.tapHeight)
            detail(tr("按前台应用或设备调整整台 Mac 的输出音量。",
                      "App and device rules control the output volume of the whole Mac."))
                .accessibilityIdentifier("volume.scope")
            if !settings.enabled {
                detail(tr("开启后才会调低音量或静音，不录音。", "Enable to lower or mute output. No audio is recorded."))
            } else if settings.pauseUntil != nil {
                detail(tr("暂停期间不调音量，保留调整记录。恢复时重新检查。", "Pausing keeps history and stops adjustments. Volume is checked on resume."))
            } else if care.otherGuard {
                detail(tr("时景已让出控制。退出音量卫士后自动接手。", "Focus Garden waits until you quit VolumeGuard."))
            } else if let report = care.report {
                output(report)
            }
        }

        Divider()
        if let rule = activeRule {
            ruleSlider(rule, title: ruleKind(rule) + " · " + rule.title)
        } else {
            VolumeSlider(label: tr("默认音量上限", "Default limit"), value: binding(\.limit))
        }
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            HStack {
                Text(tr("保护模式", "Mode"))
                Spacer()
                Picker(tr("保护模式", "Protection mode"), selection: binding(\.mode)) {
                    Text(tr("智能", "Smart")).tag(VolumeSettings.Mode.smart)
                    Text(tr("严格", "Strict")).tag(VolumeSettings.Mode.strict)
                }.labelsHidden().pickerStyle(.segmented).accessibilityIdentifier("volume.mode")
            }
            detail(settings.mode == .smart
                   ? tr("手动调高后暂时保留。切换应用或设备、唤醒 Mac 或修改规则时重新检查。", "Manual increases last until the next check on app, output or rule changes, or wake.")
                   : tr("手动调高超过上限时，也会自动调低。", "Lowers volume above the limit even after a manual change."))
        }
        VStack(alignment: .leading, spacing: GardenSpace.related) {
            HStack {
                Text(tr("从耳机切到外放", "Leaving headphones"))
                Spacer(minLength: 0)
                Menu {
                    Picker(tr("从耳机切到外放", "Leaving headphones"), selection: binding(\.exit)) {
                        ForEach([VolumeSettings.Exit.mute, .lower, .normal], id: \.self) { action in
                            Text(exitLabel(action)).tag(action)
                        }
                    }.pickerStyle(.inline)
                } label: { Text(exitLabel(settings.exit)) }
                .menuStyle(.borderlessButton).fixedSize().accessibilityIdentifier("volume.headphones")
            }
            if settings.exit == .lower {
                VolumeSlider(label: tr("外放上限", "Speaker limit"), value: binding(\.exitLimit))
                detail(tr("与当前规则相比，取较低的上限。", "Uses the lower of this and the current limit."))
            } else if settings.exit == .mute {
                detail(tr("不支持静音时，尽量降到 \(settings.exitLimit)% 或更低。", "If mute is unavailable, tries to lower to \(settings.exitLimit)% or less."))
            }
        }
        Divider()
        link(.volumeRules, "slider.horizontal.3", count: settings.rules.filter(\.enabled).count)
        if settings.enabled || !care.history.isEmpty { link(.volumeHistory, "clock.arrow.circlepath", count: care.history.count) }
    }

    private func exitLabel(_ action: VolumeSettings.Exit) -> String {
        switch action {
        case .mute: return tr("立即静音", "Mute")
        case .lower: return tr("调低音量", "Lower")
        case .normal: return tr("沿用上限", "Usual limit")
        }
    }

    private var icon: String {
        if settings.pauseUntil != nil { return "pause.circle" }
        if !settings.enabled { return "speaker.wave.2" }
        if care.report?.output.isMuted == true { return "speaker.slash" }
        return care.report?.output.category.headphones == true ? "headphones" : "speaker.wave.2"
    }

    @ViewBuilder private func output(_ report: VolumeReport) -> some View {
        let device = report.output
        if device.deviceID != 0 {
            HStack {
                Text(verbatim: device.deviceName).lineLimit(1).truncationMode(.middle).help(device.deviceName)
                Spacer(minLength: 0)
                if device.isMuted == true { Text(tr("已静音", "Muted")).fixedSize() }
                else if let value = device.volume { Text(tr("当前 ", "Now ") + percent(value)).monospacedDigit().fixedSize() }
            }.font(.gardenDetail).foregroundStyle(muted)
        }
        if device.isMuted == true {
            detail(tr("要恢复声音，请在 Mac 控制中心取消静音。", "To restore sound, unmute in Mac Control Center."))
        }
        if report.state == .failed || report.state == .unavailable || report.state == .mutedOnly {
            Text(tr("请在输出设备上检查音量。", "Check the output device’s own volume."))
                .foregroundStyle(warning).font(.gardenDetail)
        }
    }

    private func link(_ target: PawPage, _ symbol: String, count: Int) -> some View {
        Button { go(target) } label: {
            HStack(spacing: GardenSpace.related) {
                PawRowIcon(symbol: symbol).foregroundStyle(tint)
                Text(target.title)
                Spacer()
                if count > 0 { Text("\(count)").monospacedDigit().foregroundStyle(muted) }
                Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(muted)
            }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
        }.accessibilityIdentifier("menu." + target.rawValue)
    }

    private func add(_ id: VolumeRule.Target, name: String) {
        pickerError = false
        care.change { settings in
            if let index = settings.rules.firstIndex(where: { $0.id == id }) {
                settings.rules[index].enabled = true
            } else {
                settings.rules.append(VolumeRule(id: id, name: name, percent: settings.limit))
            }
        }
    }

    private var running: [String: String] {
        var apps = [String: String]()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier {
                apps[id] = app.localizedName ?? id
            }
        }
        return apps
    }

    @ViewBuilder private var rules: some View {
        detail(tr("依次使用前台应用、当前设备、设备类型、默认上限。每次只用一条规则，调整的是整台 Mac 的音量。",
                  "First match wins — front app, output, device type, then default. Each adjusts the whole Mac."))
        if activeRule != nil {
            VolumeSlider(label: tr("默认音量上限", "Default limit"), value: binding(\.limit))
        }
        if let output = care.report?.output, output.deviceID != 0 {
            HStack {
                PawRowIcon(symbol: icon).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    Text(verbatim: output.deviceName).lineLimit(1).truncationMode(.middle)
                    detail(output.category.title)
                }
                Spacer()
                let id = VolumeRule.Target.device(output.deviceIdentifier)
                if !output.canSetVolume {
                    Text(tr("无法调节", "Read only")).foregroundStyle(warning).fixedSize()
                } else if !settings.rules.contains(where: { $0.id == id }) {
                    Button(tr("添加此设备", "Add output")) { add(id, name: output.deviceName) }
                        .fixedSize().foregroundStyle(tint).frame(minHeight: GardenSurface.menu.tapHeight)
                }
            }
        } else {
            detail(tr("开启保护并连接设备后，可以为它单独设置上限。", "Enable protection with an output connected to set its limit."))
        }
        HStack(spacing: GardenSpace.group) {
            Menu {
                let apps = running
                ForEach(apps.keys.sorted { (apps[$0] ?? "") < (apps[$1] ?? "") }, id: \.self) { id in
                    Button(apps[id] ?? id) { add(.app(id), name: apps[id] ?? id) }
                }
                Divider()
                Button(tr("选择其他应用…", "Choose another app…")) { pickingApp = true }
            } label: { Label(tr("添加应用", "Add app"), systemImage: "plus") }
            .menuStyle(.borderlessButton).fixedSize().accessibilityIdentifier("volume.addApp")
            Spacer(minLength: 0)
            Menu {
                ForEach(AudioDeviceCategory.allCases, id: \.self) { type in
                    Button(type.title) { add(.type(type), name: type.rawValue) }
                }
            } label: { Label(tr("添加设备类型", "Device type"), systemImage: "plus") }
            .menuStyle(.borderlessButton).fixedSize().accessibilityIdentifier("volume.addType")
        }
        if pickerError { detail(tr("请选择其他 Mac 应用。", "Choose another Mac app.")) }
        if settings.rules.isEmpty {
            detail(tr("还没有单独的规则，所有应用和设备都用默认上限。", "All apps and outputs currently use the default."))
        }
        ForEach(settings.rules.reversed()) { rule in
            Divider()
            VStack(alignment: .leading, spacing: GardenSpace.label) {
                HStack {
                    Toggle(isOn: Binding(get: { rule.enabled }, set: { on in update(rule) { $0.enabled = on } })) {
                        Text(verbatim: rule.title).lineLimit(1).truncationMode(.middle)
                    }.toggleStyle(.checkbox).help(rule.title)
                    Spacer(minLength: 4)
                    Button {
                        care.change { $0.rules.removeAll { $0.id == rule.id } }
                    } label: {
                        Image(systemName: "trash").frame(width: 28, height: 28).contentShape(Rectangle())
                    }.foregroundStyle(muted).accessibilityLabel(tr("移除 ", "Remove ") + rule.title)
                }
                if rule.enabled {
                    ruleSlider(rule, title: ruleKind(rule))
                }
            }
        }
        detail(tr("规则只存这台 Mac。不录音，也不保存应用切换记录。", "Rules stay on this Mac. No audio recording or app activity log."))
    }

    private func ruleKind(_ rule: VolumeRule) -> String {
        switch rule.id {
        case .app: return tr("前台应用上限", "Front app limit")
        case .device: return tr("设备上限", "Output limit")
        case .type: return tr("设备类型上限", "Device type limit")
        }
    }

    private func update(_ rule: VolumeRule, _ edit: (inout VolumeRule) -> Void) {
        care.change { settings in
            if let i = settings.rules.firstIndex(where: { $0.id == rule.id }) { edit(&settings.rules[i]) }
        }
    }

    @ViewBuilder private var history: some View {
        Toggle(isOn: binding(\.showNotice)) {
            Text(tr("调整时让桌宠提示", "Show changes on the pet")).frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).accessibilityIdentifier("volume.notice")
        Divider()
        if care.history.isEmpty {
            detail(tr("还没有调整过音量。只有实际调低或静音才会记在这里。", "Nothing yet. Only reductions and mutes appear here."))
        } else {
            ForEach(care.history) { event in
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    HStack {
                        Text(verbatim: event.device).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if event.muted { Text(tr("已静音", "Muted")).fixedSize() }
                        else if let from = event.previous, let to = event.current {
                            Text("\(percent(from)) → \(percent(to))").monospacedDigit().fixedSize()
                        }
                    }
                    let reason = event.headphoneExit ? tr("耳机切到外放", "Left headphones")
                        : event.rule.map { ruleKind($0) + ($0.title == event.device ? "" : " · " + $0.title) } ?? tr("默认上限", "Default limit")
                    detail(event.date.formatted(date: .omitted, time: .standard) + " · " + reason)
                }
            }
            Button(tr("清空记录", "Clear history")) { care.clearHistory() }.foregroundStyle(warning).frame(minHeight: GardenSurface.menu.tapHeight)
        }
        detail(tr("本次运行最多保留 20 条。暂停时保留，关闭保护或退出时清空。", "Last 20 this run. Pausing keeps history. Turning protection off or quitting clears it."))
    }
}
