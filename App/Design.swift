import SwiftUI

struct ActionStyle: ButtonStyle {
    var secondary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold))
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
        Text(title).font(.system(size: 23, weight: .semibold, design: .serif)).foregroundStyle(Color.ink)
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
                    Button { if let onClose { onClose() } else { dismiss() } } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                        .buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(tr("关闭", "Close"))
                }
                content
            }.padding(24)
        }.frame(maxWidth: .infinity).background(Color.paper).foregroundStyle(Color.ink)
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

