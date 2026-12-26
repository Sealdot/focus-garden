import AppIntents
import SwiftUI
import WidgetKit

enum GardenWidgetMode: String, AppEnum {
    case time, task, progress
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "小组件内容"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .time: "专注时间", .task: "当前任务", .progress: "最近进展"
    ]
}

struct GardenWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "工作室"
    static var description = IntentDescription("选择看专注时间、任务或最近一条手记。")
    @Parameter(title: "显示", default: .time) var mode: GardenWidgetMode
}

struct GardenWidgetEntry: TimelineEntry {
    let date: Date
    let mode: GardenWidgetMode
    let state: SystemSnapshot?
}

struct GardenWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GardenWidgetEntry {
        GardenWidgetEntry(date: .now, mode: .time, state: nil)
    }
    func snapshot(for configuration: GardenWidgetConfiguration, in context: Context) async -> GardenWidgetEntry {
        GardenWidgetEntry(date: .now, mode: configuration.mode, state: try? SystemFiles.installed?.snapshot())
    }
    func timeline(for configuration: GardenWidgetConfiguration, in context: Context) async -> Timeline<GardenWidgetEntry> {
        let current = await snapshot(for: configuration, in: context)
        let dates = current.state?.boundaries(after: current.date) ?? []
        let entries = [current] + dates.map { GardenWidgetEntry(date: $0, mode: current.mode, state: current.state) }
        return Timeline(entries: entries, policy: .never)
    }
}

struct GardenWidgetView: View {
    let entry: GardenWidgetEntry
    private let ink = Color(red: 36/255, green: 60/255, blue: 53/255)
    private let secondary = Color(red: 89/255, green: 107/255, blue: 96/255)

    var body: some View {
        // WidgetKit can deliver a previously requested entry after its deadline.
        let displayDate = max(entry.date, Date.now)
        VStack(alignment: .leading, spacing: 4) {
            if let state = entry.state, state.projectID != nil {
                Label(state.projectName, systemImage: "sun.and.horizon").font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                switch entry.mode {
                case .time:
                    if state.phase == .idle {
                        Text("待开工").font(.title2.weight(.semibold))
                    } else if let start = state.countUpStart, state.phase == .running,
                              let end = state.deadline, end > displayDate {
                        Text(timerInterval: min(start, end)...end, pauseTime: end, countsDown: false)
                            .font(.system(.title, design: .rounded).weight(.medium)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.65)
                    } else if state.phase == .running, let end = state.deadline, end > displayDate {
                        Text(timerInterval: min(end, max(state.savedAt, displayDate))...end, pauseTime: end, countsDown: true)
                            .font(.system(.title, design: .rounded).weight(.medium)).monospacedDigit()
                    } else {
                        let n = state.displaySeconds(at: displayDate)
                        Text(n < 3600 ? String(format: "%02d:%02d", n / 60, n % 60)
                             : String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60))
                            .font(.system(.title, design: .rounded).weight(.medium)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.65)
                    }
                    if state.phase != .idle { Text(state.phaseLabel(at: displayDate)).font(.caption) }
                case .task:
                    Text(state.phase == .idle ? "待开工" : state.phaseLabel(at: displayDate)).font(.caption)
                    Text(state.task.isEmpty ? "自由专注" : state.task).font(.headline).lineLimit(2)
                case .progress:
                    Text("上次的进展").font(.caption)
                    Text(state.latestNote.isEmpty ? (state.latestId == nil ? "还没有手记" : "这场尚未写进展") : state.latestNote)
                        .font(.headline).lineLimit(2)
                }
                Spacer(minLength: 1)
                Group {
                    if state.pending { Text("本机已存 · 待同步") }
                    else if state.isStale(at: displayDate) { Text("最近记录 · 点开更新") }
                    if state.pending || state.isStale(at: displayDate) {
                        if let stamp = state.lastSyncedAt {
                            Text("同步于 \(stamp.formatted(.dateTime.month().day().hour().minute()))")
                        } else if state.localOnly != true { Text("尚未收到同步确认") }
                    } else if let summary = state.dailyText(at: displayDate) {
                        Label(summary, systemImage: "pawprint.fill").minimumScaleFactor(0.85)
                    }
                }.font(.caption2).foregroundStyle(secondary).lineLimit(1)
            } else {
                Label("时景", systemImage: "sun.and.horizon").font(.headline)
                Spacer()
                Text("打开工作室").font(.headline)
                Text("进入项目后在这里查看最近状态。").font(.caption).foregroundStyle(secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(ink)
        .privacySensitive()
        .containerBackground(Color(red: 247/255, green: 245/255, blue: 238/255), for: .widget)
        .widgetURL(entry.state.flatMap { state in state.link(forProgress: entry.mode == .progress)?.url(scope: state.scope) })
    }
}

#if !WIDGET_RENDER_CHECK
@main
#endif
struct GardenWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: SystemSnapshot.kind, intent: GardenWidgetConfiguration.self, provider: GardenWidgetProvider()) { entry in
            GardenWidgetView(entry: entry)
        }
        .configurationDisplayName("时景工作室")
        .description("看专注时间、当前任务或最近进展，点开接续。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
