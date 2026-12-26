import SwiftUI

struct ActionStyle: ButtonStyle {
    var secondary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            #if os(iOS)
            .font(.body.weight(.semibold))
            #else
            .font(.system(size: 14, weight: .semibold))
            #endif
            .frame(maxWidth: .infinity).padding(.vertical, 10).frame(minHeight: 44)
            .foregroundStyle(secondary ? Color.ink : Color.white)
            .background(secondary ? Color(hex: 0xE7EADF) : Color.moss, in: RoundedRectangle(cornerRadius: 9))
            .opacity(configuration.isPressed ? 0.74 : 1)
            .contentShape(Rectangle())
    }
}

struct Heading: View {
    var title: String
    var body: some View {
        Text(title)
            #if os(iOS)
            .font(.system(.title2, design: .serif).weight(.semibold))
            #else
            .font(.system(size: 23, weight: .semibold, design: .serif))
            #endif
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
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                .accessibilityHidden(true)
            TextField(prompt, text: $value, axis: axis).textFieldStyle(.plain).font(.body)
                .lineLimit(axis == .vertical ? 4 : 1)
                .padding(.horizontal, 11).padding(.vertical, 9)
                .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.rule))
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
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Heading(title: title)
                    Spacer()
                    Button {
                        if let onClose { onClose() } else { dismiss() }
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3)
                            #if os(iOS)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            #endif
                    }.buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(tr("关闭", "Close"))
                }
                content
            }.padding(24)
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
        HStack(spacing: 8) {
            Image(systemName: "sun.and.horizon.fill").font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color(hex: 0xF3DCAC)).frame(width: 30, height: 30)
                .background(Color.moss, in: RoundedRectangle(cornerRadius: 8))
            Text(tr("时景", "Focus Garden")).font(.system(size: 22, weight: .semibold, design: .serif)).tracking(2)
        }
    }
}

struct ProjectForm: View {
    @EnvironmentObject var studio: Studio
    @State private var name = ""
    @State private var cat = tr("栗子", "Chestnut")
    @Binding var coat: Coat
    var saved: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioField(label: tr("项目名", "Project name"), prompt: tr("例如，开发见想", "For example, Reading"), value: $name)
            StudioField(label: tr("猫咪名字", "Cat name"), prompt: tr("给伙伴起个名字", "Name your cat"), value: $cat)
            VStack(alignment: .leading, spacing: 7) {
                Text(tr("花色", "Coat")).font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                HStack(spacing: 7) {
                    ForEach(Coat.allCases) { item in
                        Button { coat = item } label: {
                            HStack(spacing: 5) {
                                Circle().fill(item == .honey ? Color(hex: 0xD4A16A) : item == .smoke ? Color(hex: 0x879A9D) : Color(hex: 0xAC886C))
                                    .frame(width: 10,height: 10)
                                Text(uiCoat(item)).font(.callout)
                            }.padding(.horizontal, 9).padding(.vertical, 7)
                                .background(coat == item ? Color(hex: 0xDFE7D8) : Color.clear, in: Capsule())
                                .overlay(Capsule().stroke(coat == item ? Color.moss : Color.rule))
                        }.buttonStyle(.plain).accessibilityAddTraits(coat == item ? .isSelected : [])
                    }
                }
            }
            Button { if studio.create(name: name, cat: cat, coat: coat) { saved() } }
            label: { Label(tr("进入工作室", "Create project"), systemImage: "arrow.right") }
                .buttonStyle(ActionStyle()).disabled(name.trimmed.isEmpty || cat.trimmed.isEmpty)
                .opacity(name.trimmed.isEmpty || cat.trimmed.isEmpty ? 0.55 : 1)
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
    @State private var confirming = false
    #endif
    var didFinish: (String) -> Void = { _ in }

    var body: some View {
        let remaining = session.remaining(at: studio.now)
        let paused = session.phase == .paused
        let early = remaining > 0 && !session.stopwatch
        VStack(spacing: 8) {
            if confirming && early {
                #if os(iOS)
                let state = paused ? "仍在暂停。" : "计时继续。"
                let warning = state + (size.isAccessibilitySize ? "保留用时，不生成相片。" : "提前结束只保留实际用时，不生成相片。")
                #else
                let warning = tr("提前结束会保留实际专注时间，但不会生成相片。", "Keep your focus time and end without a photo?")
                #endif
                Text(warning)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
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
                        .buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier(scope + ".confirmFinish")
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
                    Button(early ? (scope == "menu" ? tr("结束", "End") : tr("提前结束", "End early")) : tr("保存记录", "Save session")) {
                        if early { confirming = true } else { finish() }
                    }.buttonStyle(ActionStyle(secondary: remaining > 0))
                        .accessibilityIdentifier(scope + ".finish")
                }
            }
        }
        .onDisappear { confirming = false }
    }

    @Environment(\.dynamicTypeSize) private var size
    private func buttons<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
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
            Text("确认结束").font(.body.weight(.semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 10).frame(minHeight: 44)
                .foregroundStyle(Color(hex: 0x9C372A))
                .background(Color(hex: 0xF9E9E2), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .opacity(ready ? 1 : 0.7)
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
