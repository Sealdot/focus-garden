#if os(macOS)
import SwiftUI

/// One local to-do per turn, regardless of which result card is opened first.
/// Only the visible check or a newly entered title crosses into the to-do list.
struct TodoCheck: View {
    let sourceID: String
    let check: String
    let identifier: String

    @EnvironmentObject private var studio: Studio
    @Environment(\.colorScheme) private var scheme
    @State private var editing = false
    @State private var draft = ""
    @State private var failed = false
    @FocusState private var focused: Bool

    private var accent: Color { GardenPalette(scheme).accent }

    // Match LocalTurn.id and WaitingGuide.pins without putting a session link,
    // turn ID, project or message into the local record.
    static func turnKey(_ turn: CodexTurn) -> String {
        WatchSource.codex.rawValue + "/" + turn.thread.uuidString.lowercased() + "/" + turn.id.uuidString.lowercased()
    }

    private static func fingerprint(_ key: String) -> String {
        digest(Data(("garden.todo.wait.v1/" + key).utf8))
    }

    static func sourceID(for round: TaskDesk.Round) -> String {
        if let turn = round.turn { return fingerprint(turnKey(turn).lowercased()) }
        return fingerprint("timer/" + String(round.started.timeIntervalSinceReferenceDate.bitPattern))
    }

    static func sourceID(for alert: TaskAlert) -> String? {
        guard alert.session != nil else { return nil }
        switch alert.kind {
        case .completion, .routine, .problem:
            return fingerprint(alert.source == .codex ? alert.id.lowercased() : alert.id)
        case .decision, .low, .exhausted, .reset:
            return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            if let todo = studio.todos.first(where: { $0.sourceID == sourceID }) {
                Label(todo.completedAt == nil ? tr("已加入待办", "Added to My to-dos") : tr("待办已完成", "To-do completed"),
                      systemImage: "checkmark.circle")
                    .foregroundStyle(accent).accessibilityIdentifier(identifier + ".saved")
            } else {
                if editing {
                    HStack(spacing: GardenSpace.related) {
                        GardenTextField(tr("写下待办", "To-do title"), text: $draft)
                            .gardenField().focused($focused)
                            .onAppear { focused = true }
                            .onSubmit { save(draft) }
                            .onExitCommand(perform: cancel)
                            .accessibilityIdentifier(identifier + ".title")
                        Button(tr("添加", "Add")) { save(draft) }
                            .foregroundStyle(accent).disabled(draft.trimmed.isEmpty)
                            .accessibilityIdentifier(identifier + ".add")
                        Button(tr("取消", "Cancel"), action: cancel)
                            .accessibilityIdentifier(identifier + ".cancel")
                    }
                } else {
                    Button {
                        if check.trimmed.isEmpty { editing = true }
                        else { save(check) }
                    } label: {
                        Label(check.trimmed.isEmpty ? tr("写条待办…", "New to-do…") : tr("加入待办", "Add to my to-dos"),
                              systemImage: "plus.circle")
                            .frame(minHeight: 23).contentShape(Rectangle())
                    }.foregroundStyle(accent).accessibilityIdentifier(identifier)
                        .help(tr("保存在本机的「我的待办」中，专注计时照常。", "Save to My to-dos on this Mac. The timer stays as it is."))
                }
                if failed {
                    Text(tr("待办未保存，请重试。", "Couldn’t save this to-do. Try again."))
                        .foregroundStyle(GardenPalette(scheme).warning)
                        .accessibilityIdentifier(identifier + ".error")
                }
            }
        }.font(.gardenDetail)
            .onChange(of: studio.systemLibraryID) { _, _ in cancel() }
            .onChange(of: sourceID) { _, _ in cancel() }
    }

    private func save(_ text: String) {
        guard !text.trimmed.isEmpty else { return }
        guard studio.addTodo(text.trimmed, sourceID: sourceID, unassigned: true) != nil else {
            failed = true
            return
        }
        cancel()
    }

    private func cancel() {
        focused = false
        editing = false
        draft = ""
        failed = false
    }
}
#endif
