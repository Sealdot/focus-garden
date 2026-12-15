#if os(macOS)
import SwiftUI

struct CompanionPreferences: View {
    @ObservedObject private var guide = FocusGuide.shared
    @EnvironmentObject private var studio: Studio
    @State private var minutes = ""
    @State private var error = false
    @State private var websites = false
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
        if websites {
            WebsitePreferences { websites = false }
        } else {
            primary
        }
    }

    private var primary: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(tr("专注陪伴", "Focus companion")).font(.headline)
                Spacer()
                Button(tr("返回", "Back"), action: close).buttonStyle(.bordered)
                    .accessibilityIdentifier("guide.back")
            }
            HStack {
                Text(tr("个人默认", "Default"))
                TextField("1–1440", text: $minutes).textFieldStyle(.roundedBorder).frame(width: 72)
                Text(tr("分钟", "min"))
                Spacer()
                Button(tr("保存", "Save")) {
                    if let n = Int(minutes.trimmed), (1...1440).contains(n) {
                        error = !studio.savePersonalTime(n * 60)
                        if !error { close() }
                    }
                }.buttonStyle(.bordered).disabled(!(1...1440).contains(Int(minutes.trimmed) ?? 0))
            }
            if error { Text(tr("保存失败，请重试", "Could not save. Try again.")).foregroundStyle(Color.terra) }
            if let n = studio.selected?.preset?.seconds {
                Text(tr("当前项目优先使用 ", "This project's override · ") + uiDuration(n))
                    .foregroundStyle(.secondary).font(.caption)
            }
            Toggle(tr("点杯子时显示任务", "Show task on cup tap"), isOn: $guide.options.showGoal)
            Divider()
            PetScopeSettings()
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
                    .lineLimit(2).font(.caption).foregroundStyle(.secondary)
                Button { websites = true } label: {
                    HStack {
                        Label(tr("网站与本机判断", "Website rules"), systemImage: "globe")
                        Spacer()
                        Text(guide.options.sites ? tr("已开启", "On") : tr("关闭", "Off")).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                    }.contentShape(Rectangle())
                }
                HStack {
                    Text(tr("点「回到任务」时", "On Refocus"))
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
            Text(tr("每轮最多主动提醒一次。只在本机匹配所选规则和无操作时长，不保存使用轨迹。离开时长由你确认，默认保留。", "One nudge per round. Selected rules and idle time are checked locally. No activity log. Away time is kept unless you exclude it."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.switch).controlSize(.small)
        .onAppear { minutes = String((studio.personalPreset.seconds ?? 1500) / 60) }
    }
}

private struct PetScopeSettings: View {
    @ObservedObject private var companion = DesktopCompanion.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = scheme == .dark ? Color(hex: 0xB2DEC0) : .moss
        VStack(alignment: .leading, spacing: 5) {
            Text(tr("显示范围", "Display scope")).font(.headline)
            ForEach(PetDisplayScope.allCases) { scope in
                let selected = scope == companion.displayScope
                Button { companion.setDisplayScope(scope) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: scope.symbol).frame(width: 16)
                        Text(scope.title)
                        Spacer()
                        if selected { Image(systemName: "checkmark.circle.fill") }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(selected ? tint : Color.primary)
                    .background(tint.opacity(selected ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(scope.title)
                .accessibilityIdentifier("scope." + scope.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(scope.detail)
            }
            Text(companion.displayScope.detail)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
