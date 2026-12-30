#if os(macOS)
import SwiftUI

struct CompanionPreferences: View {
    @ObservedObject private var guide = FocusGuide.shared
    @EnvironmentObject private var studio: Studio
    @State private var minutes = ""
    @State private var error = false
    @State private var websites = false
    @State private var awareness = false
    @State private var showScope = false
    @ObservedObject private var pet = DesktopCompanion.shared
    @Environment(\.colorScheme) private var scheme
    let close: () -> Void

    private var apps: [String: String] {
        var result = [String: String]()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier, let name = app.localizedName else { continue }
            result[id] = name
        }
        return result
    }

    private func appPicker(_ names: [String: String], action: @escaping (String, String) -> Void) -> some View {
        ForEach(names.keys.sorted { (names[$0] ?? "") < (names[$1] ?? "") }, id: \.self) { id in
            Button(names[id] ?? id) { action(id, names[id] ?? id) }
        }
    }

    var body: some View {
        if awareness {
            AwarenessSettings { awareness = false }.onExitCommand { awareness = false }
        } else if websites {
            WebsitePreferences { websites = false }.onExitCommand { websites = false }
        } else {
            primary
        }
    }

    @ViewBuilder private var primary: some View {
        PawHeader(title: tr("专注与陪伴", "Focus & companion"), identifier: "guide.back", back: close) { }
        PawList {
            HStack {
                Text(tr("默认时长", "Default"))
                GardenTextField("1–1440", text: $minutes).gardenField().frame(width: 72)
                Text(tr("分钟", "min"))
                Spacer()
                Button(tr("保存", "Save")) {
                    if let n = Int(minutes.trimmed), (1...1440).contains(n) {
                        error = !studio.savePersonalTime(n * 60)
                        if !error { close() }
                    }
                }.buttonStyle(ActionStyle(secondary: true, compact: true)).disabled(!(1...1440).contains(Int(minutes.trimmed) ?? 0))
            }
            if error { Text(tr("保存失败，请重试", "Could not save. Try again.")).foregroundStyle(Color.terra) }
            if let n = studio.selected?.preset?.seconds {
                Text(tr("当前项目优先使用 ", "This project's override · ") + uiDuration(n))
                    .foregroundStyle(.secondary).font(.gardenMeta)
            }
            Toggle(tr("点杯子时显示任务", "Show task on cup tap"), isOn: $guide.options.showGoal)
            Divider()
            Button { awareness = true } label: {
                HStack {
                    Label(tr("环境感知", "Environment"), systemImage: "headphones")
                        .labelStyle(PawRowLabelStyle())
                    Spacer()
                    Text(tr("听歌与会议", "Music & calls")).foregroundStyle(GardenPalette(scheme).muted)
                    Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(GardenPalette(scheme).muted)
                }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
            }
            .accessibilityIdentifier("preferences.awareness")
            Button { showScope.toggle() } label: {
                HStack {
                    Label(tr("显示范围", "Display scope"), systemImage: "display")
                        .labelStyle(PawRowLabelStyle())
                    Spacer()
                    Text(pet.displayScope.title).foregroundStyle(GardenPalette(scheme).muted)
                    Image(systemName: showScope ? "chevron.down" : "chevron.right").font(.gardenMeta).foregroundStyle(GardenPalette(scheme).muted)
                }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
            }.accessibilityIdentifier("preferences.display")
            if showScope { PetScopeSettings() }
            Divider()
            Toggle(tr("分心应用提醒", "App reminders"), isOn: $guide.options.reminders)
                .accessibilityIdentifier("guide.detours")
            if guide.options.reminders {
                HStack {
                    Menu(tr("选择应用", "Choose apps")) {
                        appPicker(apps) { id, name in guide.options.applications[id] = name }
                        if !guide.options.applications.isEmpty {
                            Divider()
                            ForEach(guide.options.applications.keys.sorted(), id: \.self) { id in
                                Button(tr("移除 ", "Remove ") + (guide.options.applications[id] ?? id)) {
                                    guide.options.applications.removeValue(forKey: id)
                                }
                            }
                        }
                    }
                    Picker(tr("连续停留", "After"), selection: $guide.options.dwell) {
                        ForEach([30, 60, 90, 180, 300], id: \.self) { n in Text(uiDuration(n)).tag(n) }
                    }
                }
                Text(guide.options.applications.isEmpty
                     ? tr("请从正在运行的应用中选择。", "Choose from running apps.")
                     : guide.options.applications.values.sorted().joined(separator: " · "))
                    .lineLimit(2).font(.gardenMeta).foregroundStyle(.secondary)
                Button { websites = true } label: {
                    HStack {
                        Label(tr("网站与本机判断", "Website rules"), systemImage: "globe")
                            .labelStyle(PawRowLabelStyle())
                        Spacer()
                        Text(guide.options.sites ? tr("已开启", "On") : tr("关闭", "Off")).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.gardenMeta).foregroundStyle(GardenPalette(scheme).muted)
                    }.frame(minHeight: PawLayout.rowHeight).contentShape(Rectangle())
                }
                HStack {
                    Text(tr("返回应用", "Return app"))
                    let choices = apps
                    Menu(guide.options.target.map { choices[$0] ?? $0 } ?? tr("只收起提醒", "Dismiss only")) {
                        Button(tr("只收起提醒", "Dismiss only")) { guide.options.target = nil }
                        appPicker(choices.filter { guide.options.applications[$0.key] == nil }) { id, _ in guide.options.target = id }
                    }
                }.lineLimit(1)
            }
            Toggle(tr("离开后回来时询问", "Check in on return"), isOn: $guide.options.away)
            if guide.options.away {
                Picker(tr("离开多久后询问", "Idle threshold"), selection: $guide.options.absence) {
                    ForEach([180, 300, 600, 900], id: \.self) { n in Text(uiDuration(n)).tag(n) }
                }
            }
            Divider()
            Text(tr("每轮最多提醒一次。只在本机判断，不记录使用轨迹。",
                    "At most once per session. Checked locally with no activity log."))
                .font(.gardenDetail).foregroundStyle(GardenPalette(scheme).muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.switch).controlSize(.small)
        .onAppear { if minutes.isEmpty { minutes = String((studio.personalPreset.seconds ?? 1500) / 60) } }
    }
}

struct AwarenessSettings: View {
    @ObservedObject private var companion = DesktopCompanion.shared
    @Environment(\.colorScheme) private var scheme
    let close: () -> Void

    var body: some View {
        PawHeader(title: tr("环境感知", "Environment"), identifier: "awareness.back", back: close) { }
        PawList {
            Toggle(isOn: $companion.awareness.music) {
                HStack {
                    Label(tr("听歌时戴上耳机", "Headphones while listening"), systemImage: "headphones")
                        .labelStyle(PawRowLabelStyle())
                    Spacer()
                }
            }
            .accessibilityIdentifier("awareness.music")
            if companion.awareness.music {
                hint(tr("跟随音乐播放器的音频状态。",
                        "Follows music app playback."))
                Toggle(tr("也跟随浏览器音频（含视频）", "Include browser audio and video"),
                       isOn: $companion.awareness.browserAudio).toggleStyle(.checkbox)
                extraApps(tr("添加播放器", "Add a player"), selected: $companion.awareness.extraPlayers,
                          builtIn: AudioApps.players.union(AudioApps.browsers))
            }
            Divider()
            Toggle(isOn: $companion.awareness.meetings) {
                HStack {
                    Label(tr("开会时自动隐藏", "Hide during calls"), systemImage: "video")
                        .labelStyle(PawRowLabelStyle())
                    Spacer()
                }
            }
            .accessibilityIdentifier("awareness.meetings")
            if companion.awareness.meetings {
                hint(tr("通话应用或浏览器用麦克风时隐藏，计时继续。部分应用仅收听也能识别。",
                        "When a calling app or browser uses the mic, the cat hides. Focus continues. Some meeting apps also support listen-only calls."))
                Toggle(tr("任何应用使用麦克风时都隐藏", "Hide for any microphone use"),
                       isOn: $companion.awareness.anyInput).toggleStyle(.checkbox)
                if !companion.awareness.anyInput {
                    extraApps(tr("添加通话应用", "Add a calling app"), selected: $companion.awareness.extraCallers,
                              builtIn: AudioApps.conference.union(AudioApps.chat).union(AudioApps.browsers))
                }
            }
            Divider()
            if companion.audioUnavailable {
                hint(tr("当前无法获取音频状态，桌宠照常显示。", "Audio status unavailable. The cat will appear as usual."))
            } else if companion.environment == .meeting {
                Button(companion.meetingOverrideTitle) {
                    companion.setShowDuringMeeting(!companion.showDuringMeeting)
                }.buttonStyle(ActionStyle(secondary: true, compact: true))
            }
            hint(tr("只在本机判断应用的音频活动。不录音，不读歌名或网页，不保存活动记录。",
                    "Audio activity is checked on this Mac. No recording, track titles, web pages or activity history."))
        }
        .toggleStyle(.switch).controlSize(.small)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.gardenMeta)
            .foregroundStyle(GardenPalette(scheme).muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func extraApps(_ label: String, selected: Binding<[String: String]>, builtIn: Set<String>) -> some View {
        Menu {
            ForEach(selected.wrappedValue.keys.sorted(), id: \.self) { id in
                Button(tr("移除 ", "Remove ") + (selected.wrappedValue[id] ?? id)) {
                    selected.wrappedValue.removeValue(forKey: id)
                }
            }
            if !selected.wrappedValue.isEmpty { Divider() }
            Text(tr("从正在运行的应用中选择", "Choose a running app"))
            let choices = NSWorkspace.shared.runningApplications.filter { app in
                guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return false }
                return id != Bundle.main.bundleIdentifier && selected.wrappedValue[id] == nil &&
                    AudioApps.family(id, in: builtIn) == nil
            }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
            ForEach(choices, id: \.processIdentifier) { app in
                if let id = app.bundleIdentifier, let name = app.localizedName {
                    Button(name) { selected.wrappedValue[id] = name }
                }
            }
        } label: {
            HStack {
                Label(label, systemImage: "plus.circle")
                    .labelStyle(PawRowLabelStyle())
                Spacer()
                Text(selected.wrappedValue.values.sorted().joined(separator: " · "))
                    .foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "chevron.down").font(.gardenMeta)
            }
        }
        .menuIndicator(.hidden)
    }
}

private struct PetScopeSettings: View {
    @ObservedObject private var companion = DesktopCompanion.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = GardenPalette(scheme).accent
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            ForEach(PetDisplayScope.allCases) { scope in
                let selected = scope == companion.displayScope
                Button { companion.setDisplayScope(scope) } label: {
                    HStack(spacing: GardenSpace.related) {
                        PawRowIcon(symbol: scope.symbol)
                        Text(scope.title)
                        Spacer()
                        if selected { Image(systemName: "checkmark.circle.fill") }
                    }
                    .padding(.horizontal, GardenSpace.related).padding(.vertical, GardenSpace.label)
                    .foregroundStyle(selected ? tint : Color.primary)
                    .background(tint.opacity(selected ? 0.12 : 0), in: RoundedRectangle(cornerRadius: GardenRadius.small))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(scope.title)
                .accessibilityIdentifier("scope." + scope.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(scope.detail)
            }
            Text(companion.displayScope.detail)
                .font(.gardenMeta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
