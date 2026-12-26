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

/// One draft per popover. Navigating to another page must never submit it.
/// Changing the library/project invalidates the draft before it can be reused.
struct FocusDraft {
    var task = ""
    var seconds: Int?
    var countUp = false

    mutating func select(_ duration: Int?, up: Bool = false) {
        seconds = duration
        countUp = up
    }

    static func duration(_ input: String) -> Int? {
        guard let value = Int(input.trimmed), (1...1440).contains(value) else { return nil }
        return value * 60
    }

    static func label(_ seconds: Int) -> String {
        seconds % 60 == 0 ? "\(seconds / 60)" + tr(" 分钟", " min") : uiDuration(seconds)
    }
}

struct QuickFocus: View {
    @EnvironmentObject private var studio: Studio
    @Binding var draft: FocusDraft
    let scope: String
    var secondary: Bool
    let duration: () -> Void
    @State private var failed = false
    @FocusState private var editing: Bool
    @State private var recent = false

    var body: some View {
        let choices = studio.taskChoices.prefix(3)
        let normal = draft.seconds ?? studio.defaultTime
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TextField(tr("这一轮做什么？（选填）", "What will you focus on? (optional)"), text: $draft.task)
                    .textFieldStyle(.plain).focused($editing)
                    .accessibilityIdentifier("menu.task").onSubmit(start)
                if !draft.task.isEmpty {
                    Button { draft.task = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(tr("清空任务", "Clear task")).foregroundStyle(.secondary)
                } else if !choices.isEmpty {
                    Button { recent.toggle(); editing = false } label: {
                        Image(systemName: "clock.arrow.circlepath").frame(width: 20, height: 22)
                    }.foregroundStyle(.secondary).help(tr("最近任务", "Recent tasks"))
                        .accessibilityIdentifier("menu.recent")
                }
            }
            .padding(.horizontal, 10).frame(height: 36)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)).allowsHitTesting(false))
            if (editing || recent) && draft.task.isEmpty && !choices.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("接着做", "Recent tasks")).font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(choices.enumerated()), id: \.element) { index, value in
                        Button {
                            draft.task = value
                            editing = false
                            recent = false
                        } label: {
                            Text(value).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.help(value).accessibilityIdentifier(index == 0 ? "menu.continue" : "menu.recent.\(index)")
                    }
                }.padding(.horizontal, 8)
            }
            HStack(spacing: 9) {
                Button(action: start) {
                    Text(draft.countUp ? tr("开始计时，手动结束", "Start stopwatch") :
                         tr("开始专注 ", "Focus for ") + FocusDraft.label(normal))
                        .lineLimit(1).minimumScaleFactor(0.8)
                }.buttonStyle(BrewAction(secondary: secondary)).accessibilityIdentifier("menu.start")
                Button(action: duration) {
                    Text(tr("改时长", "Duration")).fontWeight(.medium).padding(.horizontal, 12)
                        .frame(minHeight: 36).overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.secondary.opacity(0.4)))
                        .contentShape(Rectangle())
                }.fixedSize().accessibilityIdentifier("menu.duration")
            }
            if failed { Text(tr("没有开始，任务已保留。请再试一次。", "Couldn't start. Your task was kept. Try again.")).foregroundStyle(Color.terra) }
        }
    }

    private func start() {
        guard studio.active == nil, scope == studio.focusDraftScope else { return }
        failed = !studio.quickStart(seconds: draft.seconds ?? studio.defaultTime, task: draft.task, countUp: draft.countUp)
        if !failed {
            draft = FocusDraft()
            if CoffeeBreak.shared.isRunning { CoffeeBreak.shared.skip() }
        }
    }
}

extension Studio {
    var focusDraftScope: String {
        [systemLibraryID, data.identity?.key ?? "", data.spaceID ?? "", selected?.id ?? ""].joined(separator: "/")
    }
}

struct FocusDuration: View {
    @EnvironmentObject private var studio: Studio
    @Binding var draft: FocusDraft
    var close: () -> Void
    @State private var minutes = ""
    @State private var invalid = false
    @State private var expanded = false

    var body: some View {
        let current = draft.seconds ?? studio.defaultTime
        let common = Array(Set([300, 1500, 3000, current])).sorted()
        let all = Set(FocusSession.presets + [60, current, studio.defaultTime])
        let other = all.subtracting(common).sorted()
        HStack(spacing: 7) {
            ForEach(common, id: \.self) { value in preset(value) }
        }
        if expanded {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 7) {
                ForEach(other, id: \.self) { value in preset(value) }
            }
        }
        Button { expanded.toggle() } label: {
            Label(expanded ? tr("收起", "Show less") : tr("其他时长", "Other durations"),
                  systemImage: expanded ? "chevron.up" : "chevron.down").frame(minHeight: 24)
        }.font(.callout).accessibilityIdentifier("menu.otherTimes")
        HStack {
            TextField(tr("自定分钟数（1–1440）", "Minutes (1–1440)"), text: $minutes).textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("menu.minutes").onSubmit(apply)
            Button(tr("确定", "Apply"), action: apply).buttonStyle(.bordered)
                .accessibilityIdentifier("menu.customStart")
        }
        if invalid {
            Text(tr("请填 1 到 1440 的整数。", "Enter a whole number from 1 to 1440."))
                .font(.caption).foregroundStyle(Color.terra)
        }
        if let last = studio.repeatTime, last != studio.defaultTime, !common.contains(last), !expanded || !other.contains(last) {
            Button(tr("和上次一样 · ", "Repeat · ") + FocusDraft.label(last)) { choose(last) }
                .accessibilityIdentifier("menu.repeat")
        }
        Button {
            draft.select(nil, up: true)
            close()
        } label: {
            Label(tr("正计时 · 最长 24 小时", "Stopwatch · 24 h max"), systemImage: "stopwatch")
        }.accessibilityIdentifier("menu.countUp")
    }

    private func preset(_ value: Int) -> some View {
        let selected = !draft.countUp && value == (draft.seconds ?? studio.defaultTime)
        return Button { choose(value) } label: {
            Text(FocusDraft.label(value)).lineLimit(1).minimumScaleFactor(0.8)
        }.buttonStyle(BrewAction(secondary: !selected))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("menu.time.\(value)")
    }

    private func apply() {
        guard let seconds = FocusDraft.duration(minutes) else { invalid = true; return }
        choose(seconds)
    }

    private func choose(_ seconds: Int) {
        draft.select(seconds)
        close()
    }
}

extension Notification.Name {
    static let customFocus = Notification.Name("studio.shijing.customFocus")
}
#endif
