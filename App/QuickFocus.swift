#if os(macOS)
import SwiftUI

extension Studio {
    var defaultTime: Int { selected.flatMap { effectivePreset(for: $0).seconds } ?? personalPreset.seconds ?? 1500 }

    var repeatTime: Int? {
        guard let last = records.first, !last.stopwatch, last.duration > 60 else { return nil }
        return last.duration
    }

    func savePersonalTime(_ seconds: Int) -> Bool {
        let original = personalProject
        var preset = original?.preset ?? StudioPreset()
        preset.seconds = seconds
        return savePreferences(projectID: nil, name: "", cat: original?.cat ?? tr("栗子", "Chestnut"),
                               coat: original?.coat ?? .honey, preset: preset)
    }

    var taskChoices: [String] {
        guard let project = selected else { return [] }
        var choices = [String]()
        func add(_ text: String?) {
            guard let value = text?.trimmed, !value.isEmpty, !choices.contains(value) else { return }
            choices.append(value)
        }
        if let last = continuation(for: project) {
            add(last.nextStep)
            add(last.task)
        }
        for item in records where item.projectID == project.id {
            add(item.task)
            if choices.count >= 5 { break }
        }
        return choices
    }
}

extension FocusOutcome {
    var title: String {
        switch self {
        case .done: return tr("完成了", "Done")
        case .progress: return tr("有进展", "Progress")
        case .interrupted: return tr("被打断", "Interrupted")
        }
    }
}

struct OutcomeButtons: View {
    @EnvironmentObject private var studio: Studio
    let record: FocusSession
    var inDetail = false
    @State private var editing = false
    @State private var next = ""
    @State private var error = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(inDetail ? tr("进展", "Result") : tr("上轮", "Last")).foregroundStyle(.secondary)
                    .help(record.task.isEmpty ? uiDuration(record.invested) : record.task)
                ForEach(FocusOutcome.allCases, id: \.self) { value in
                    Button {
                        error = !studio.changeSession(record.id) {
                            guard !$0.active else { return false }
                            $0.outcome = $0.outcome == value ? nil : value
                            return true
                        }
                    } label: {
                        Text(value.title).lineLimit(1).padding(.horizontal, 6).padding(.vertical, 4)
                            .foregroundStyle(record.outcome == value ? Color.white : Color.primary)
                            .background(record.outcome == value ? Color.moss : Color.secondary.opacity(0.1), in: Capsule())
                    }
                    .accessibilityIdentifier("outcome." + value.rawValue)
                    .accessibilityValue(record.outcome == value ? tr("已选择", "Selected") : "")
                }
                Spacer(minLength: 0)
                Button {
                    next = record.nextStep ?? ""
                    editing.toggle()
                } label: {
                    Label(tr("下一步", "Next"), systemImage: "pencil").labelStyle(.iconOnly)
                        .frame(width: 22, height: 22)
                }.help(tr("记下下一步", "Write the next step")).accessibilityIdentifier("outcome.next")
            }.font(.caption).buttonStyle(.plain)
            if editing {
                HStack {
                    TextField(tr("下次从哪里继续？", "Next step"), text: $next)
                        .textFieldStyle(.roundedBorder).onSubmit(save)
                    Button(tr("保存", "Save"), action: save).buttonStyle(.bordered)
                }
            }
            if error { Text(tr("未能保存，请重试", "Couldn't save. Try again.")).font(.caption).foregroundStyle(Color.terra) }
        }
    }

    private func save() {
        error = !studio.changeSession(record.id) {
            guard !$0.active else { return false }
            $0.nextStep = next.trimmed.isEmpty ? nil : next.trimmed
            return true
        }
        if !error { editing = false }
    }
}

struct RunningTask: View {
    @EnvironmentObject private var studio: Studio
    let session: FocusSession
    @State private var editing = false
    @State private var text = ""
    var body: some View {
        if editing {
            HStack {
                TextField(tr("本轮任务", "Task"), text: $text).textFieldStyle(.roundedBorder).onSubmit(save)
                Button(tr("保存", "Save"), action: save)
                Button(tr("取消", "Cancel")) { editing = false }
            }
        } else {
            Button { text = session.task; editing = true } label: {
                Label(session.task.isEmpty ? tr("补写本轮任务", "Add a task") : session.task, systemImage: "pencil")
                    .font(.callout.weight(.medium)).lineLimit(2)
            }.help(session.task).accessibilityIdentifier("menu.editTask")
        }
    }

    private func save() {
        if studio.changeSession(session.id, { item in
            guard item.active else { return false }
            item.task = text.trimmed
            return true
        }) { editing = false }
    }
}

struct QuickFocus: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject private var rest = CoffeeBreak.shared
    @State private var task = ""
    @State private var custom = false
    @State private var minutes = ""
    @State private var failed = false
    let projectID: String?
    let scope: String

    private var customValue: Int? {
        guard let value = Int(minutes.trimmed), (1...1440).contains(value) else { return nil }
        return value * 60
    }

    var body: some View {
        let choices = studio.taskChoices
        let normal = studio.defaultTime
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField(tr("这次想做什么？（选填）", "Task (optional)"), text: $task)
                    .textFieldStyle(.plain).accessibilityIdentifier("menu.task")
                    .onSubmit { start(custom ? customValue : normal) }
                if !task.isEmpty {
                    Button { task = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(tr("清空任务", "Clear task")).foregroundStyle(.secondary)
                }
                if let first = choices.first {
                    Button(tr("接着做", "Continue")) { task = first }.fixedSize()
                        .help(first).accessibilityIdentifier("menu.continue")
                    Menu {
                        ForEach(choices, id: \.self) { value in
                            Button(String(value.prefix(50))) { task = value }
                        }
                    } label: { Image(systemName: "chevron.down") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(tr("最近任务", "Recent tasks"))
                }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            if custom {
                HStack {
                    TextField("1–1440", text: $minutes).textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("menu.minutes").onSubmit { start(customValue) }
                    Text(tr("分钟", "min"))
                    Button(tr("开始", "Start")) { start(customValue) }.buttonStyle(BrewAction()).disabled(customValue == nil)
                        .accessibilityIdentifier("menu.customStart")
                    Button(tr("取消", "Cancel")) { custom = false }
                }
            } else {
                HStack(spacing: 8) {
                    Button { start(normal) } label: {
                        Label(tr("开始专注 · ", "Start · ") + uiDuration(normal), systemImage: "play.fill")
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }.buttonStyle(BrewAction()).accessibilityIdentifier("menu.start")
                    Menu(tr("其他时长", "Duration")) {
                        ForEach(FocusSession.presets.filter { $0 != normal }, id: \.self) { n in
                            Button(uiDuration(n)) { start(n) }
                        }
                        Divider()
                        Button(tr("自定义…", "Custom…")) { custom = true }
                        Button(tr("正计时 · 最长 24 小时", "Count up · 24 h max")) { start(normal, up: true) }
                    }.fixedSize().help(tr("选择后立即开始专注", "Select a duration to start"))
                }
            }
            if failed { Text(tr("启动失败，任务已保留", "Could not start. Your task was kept.")).foregroundStyle(Color.terra) }
            if !custom {
                HStack {
                    Button { start(normal, up: true) } label: {
                        Label(tr("正计时", "Count up"), systemImage: "stopwatch")
                    }.help(tr("从零开始，最长 24 小时", "Start from zero, up to 24 hours"))
                        .accessibilityIdentifier("menu.countUp")
                    Spacer()
                    if let last = studio.repeatTime, last != normal {
                        Button(tr("上次 · ", "Last · ") + uiDuration(last)) { start(last) }
                            .accessibilityIdentifier("menu.repeat")
                    }
                }.font(.callout.weight(.medium))
            }
        }.onReceive(NotificationCenter.default.publisher(for: .customFocus)) { _ in custom = true }
    }

    private func start(_ seconds: Int?, up: Bool = false) {
        guard let seconds, projectID == studio.selected?.id,
              scope == (studio.data.spaceID ?? studio.systemLibraryID) else { return }
        failed = !studio.quickStart(seconds: seconds, task: task, countUp: up)
        if !failed && rest.isRunning { rest.skip() }
    }
}

extension Notification.Name {
    static let customFocus = Notification.Name("studio.shijing.customFocus")
}
#endif
