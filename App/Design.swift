import SwiftUI

struct Heading: View {
    var title: String
    var body: some View {
        Text(title)
            .font(.gardenTitle)
            .foregroundStyle(Color.ink)
    }
}

struct Separator: View {
    var body: some View { Rectangle().fill(Color.rule).frame(height: 1) }
}

struct StudioField: View {
    let label: String
    let prompt: String
    @Binding var value: String
    var axis: Axis = .horizontal
    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            Text(label).font(.gardenMeta.weight(.medium)).foregroundStyle(Color.muted)
                .accessibilityHidden(true)
            GardenTextField(prompt, text: $value, axis: axis).gardenField()
                .lineLimit(axis == .vertical ? 4 : 1)
                .accessibilityLabel(label)
        }
    }
}

struct FormPanel<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let onClose: (() -> Void)?
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, onClose: nil, content: content)
    }

    init(title: String, onClose: (() -> Void)?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GardenSpace.section) {
                HStack {
                    Heading(title: title)
                    Spacer()
                    Button {
                        if let onClose { onClose() } else { dismiss() }
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3)
                            .frame(minWidth: GardenSurface.standard.tapHeight, minHeight: GardenSurface.standard.tapHeight)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(tr("关闭", "Close"))
                }
                content
            }.padding(GardenSurface.standard.pageInset)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity).background(Color.paper).foregroundStyle(Color.ink)
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 430, maxWidth: 530, minHeight: 420, idealHeight: 550, maxHeight: 650)
        #else
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        #endif
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: GardenSpace.related) {
            Image(systemName: "sun.and.horizon.fill").font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color(hex: 0xF3DCAC)).frame(width: 30, height: 30)
                .background(Color.moss, in: RoundedRectangle(cornerRadius: GardenRadius.small))
            Text(tr("时景", "Focus Garden")).font(.system(size: 22, weight: .semibold, design: .serif)).tracking(2)
        }
    }
}

struct ProjectForm: View {
    @Environment(\.dynamicTypeSize) private var size
    @EnvironmentObject var studio: Studio
    @State private var name = ""
    @State private var cat = tr("栗子", "Chestnut")
    @Binding var coat: Coat
    var saved: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            StudioField(label: tr("项目名", "Project name"), prompt: tr("例如，开发见想", "For example, Reading"), value: $name)
            StudioField(label: tr("猫咪名字", "Cat name"), prompt: tr("给伙伴起个名字", "Name your cat"), value: $cat)
            VStack(alignment: .leading, spacing: GardenSpace.related) {
                Text(tr("花色", "Coat")).font(.gardenMeta.weight(.medium)).foregroundStyle(Color.muted)
                let choices = size.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: GardenSpace.related))
                    : AnyLayout(HStackLayout(spacing: GardenSpace.related))
                choices {
                    ForEach(Coat.allCases) { item in
                        Button { coat = item } label: {
                            HStack(spacing: GardenSpace.label) {
                                Circle().fill(item == .honey ? Color(hex: 0xD4A16A) : item == .smoke ? Color(hex: 0x879A9D) : Color(hex: 0xAC886C))
                                    .frame(width: 10,height: 10)
                                if coat == item { Image(systemName: "checkmark").font(.gardenMeta) }
                                Text(uiCoat(item)).font(.gardenDetail)
                            }.padding(.horizontal, GardenSpace.group).frame(minHeight: GardenSurface.standard.tapHeight)
                                .background(coat == item ? Color.gardenSoft : Color.clear, in: Capsule())
                                .overlay(Capsule().stroke(coat == item ? Color.moss : Color.rule))
                        }.buttonStyle(.plain).accessibilityAddTraits(coat == item ? .isSelected : [])
                    }
                }
            }
            Button { if studio.create(name: name, cat: cat, coat: coat) { saved() } }
            label: { Label(tr("进入工作室", "Create project"), systemImage: "arrow.right") }
                .buttonStyle(ActionStyle()).disabled(name.trimmed.isEmpty || cat.trimmed.isEmpty)
        }
        .onAppear {
            cat = studio.personalProject?.cat ?? tr("栗子", "Chestnut")
            coat = studio.personalProject?.coat ?? .honey
        }
    }
}


/// Keep a running session alive until the user explicitly confirms ending it early.
/// A new session (including a replacement from sync) must never inherit confirmation.
struct FocusActions: View {
    @EnvironmentObject private var studio: Studio
    let session: FocusSession
    let scope: String
    #if os(iOS)
    @Binding var confirming: Bool
    #else
    // A paused timer stops publishing ticks. Redraw its controls on a
    // language change without resetting the pending end confirmation.
    @ObservedObject private var language = AppLanguage.shared
    var editingTask = false
    @State private var confirming = false
    #endif
    var didFinish: (String) -> Void = { _ in }

    var body: some View {
        let remaining = session.remaining(at: studio.now)
        let paused = session.phase == .paused
        let early = remaining > 0 && !session.stopwatch
        VStack(spacing: GardenSpace.related) {
            if confirming && early {
                #if os(iOS)
                let state = paused ? "仍在暂停。" : "计时继续。"
                let warning = state + (size.isAccessibilitySize ? "保留用时，不生成相片。" : "提前结束只保留实际用时，不生成相片。")
                #else
                let warning = tr("提前结束会保留实际专注时间，但不会生成相片。", "Keep your focus time and end without a photo?")
                #endif
                Text(warning)
                    .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(scope + ".finishWarning")
                    #if os(iOS)
                    // Even if the text fits one line, clear the old End button's tap area.
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .preference(key: FinishConfirmationVisible.self, value: true)
                    #endif
            }
            buttons {
                if confirming && early {
                    #if os(iOS)
                    // After the scroll, keep the lower tap target safe for a repeated tap.
                    if size.isAccessibilitySize { confirmEnd }
                    Button("取消") { confirming = false }
                        .buttonStyle(ActionStyle()).accessibilityIdentifier(scope + ".cancelFinish")
                    if !size.isAccessibilitySize { confirmEnd }
                    #else
                    Button(tr("确认结束", "Confirm end")) { finish() }
                        .buttonStyle(ActionStyle(destructive: true)).disabled(editingTask)
                        .accessibilityIdentifier(scope + ".confirmFinish")
                    Button(tr("取消", "Cancel")) { confirming = false }
                        .buttonStyle(ActionStyle()).accessibilityIdentifier(scope + ".cancelFinish")
                    #endif
                } else {
                    if remaining > 0 {
                        Button {
                            if paused { studio.resume(session.id) } else { studio.pause(session.id) }
                        } label: {
                            Label(paused ? tr("继续", "Resume") : tr("暂停", "Pause"),
                                  systemImage: paused ? "play.fill" : "pause.fill")
                        }.buttonStyle(ActionStyle()).accessibilityIdentifier(scope + ".pause")
                    }
                    Button(early ? (scope == "menu" ? tr("结束", "End") : tr("提前结束", "End early"))
                           : session.stopwatch ? tr("结束并保存", "End & save") : tr("保存记录", "Save session")) {
                        if early { confirming = true } else { finish() }
                    }.buttonStyle(ActionStyle(secondary: remaining > 0))
                        #if os(macOS)
                        .disabled(editingTask)
                        #endif
                        .accessibilityIdentifier(scope + ".finish")
                }
            }
        }
        .onDisappear { confirming = false }
    }

    @Environment(\.dynamicTypeSize) private var size
    private func buttons<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: GardenSpace.related)) : AnyLayout(HStackLayout(spacing: GardenSpace.related))
        return layout { content() }
    }

    #if os(iOS)
    private var confirmEnd: some View {
        ConfirmEarlyEnd(action: finish).accessibilityIdentifier(scope + ".confirmFinish")
    }
    #endif

    private func finish() {
        guard studio.active?.id == session.id, studio.finish(session.id) else { return }
        didFinish(session.id)
    }
}

#if os(iOS)
/// This view is created for each new confirmation. Cancelling removes its delay task.
private struct ConfirmEarlyEnd: View {
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    @State private var ready = false

    var body: some View {
        Button(role: .destructive) {
            guard ready else { return }
            action()
        } label: {
            Text("确认结束")
        }
        .buttonStyle(ActionStyle(destructive: true))
        .disabled(!ready)
        .task {
            // With large text, scrolling before End can put Confirm under the same finger
            // when the clock scrolls back into view. Allow time for that movement too.
            let delay: Duration = .milliseconds(size.isAccessibilitySize ? 900 : 650)
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            ready = true
        }
    }
}
#endif
