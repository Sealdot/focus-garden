import SwiftUI

/// The three surfaces differ in density, not in the meaning of controls.
/// See docs/design-system.md. The app keeps its studio on light paper.
enum GardenSurface {
    case menu, studio, phone

    var controlHeight: CGFloat {
        switch self {
        case .menu: return 36
        case .studio: return 40
        case .phone: return 44
        }
    }
    var pageInset: CGFloat { self == .studio ? 24 : 16 }
    var tapHeight: CGFloat { self == .phone ? 44 : 28 }

    #if os(iOS)
    static let standard = Self.phone
    #else
    static let standard = Self.studio
    #endif
}

private struct SurfaceKey: EnvironmentKey {
    static let defaultValue = GardenSurface.standard
}

extension EnvironmentValues {
    var gardenSurface: GardenSurface {
        get { self[SurfaceKey.self] }
        set { self[SurfaceKey.self] = newValue }
    }
}

enum GardenSpace {
    static let label: CGFloat = 4
    static let related: CGFloat = 8
    static let group: CGFloat = 12
    static let section: CGFloat = 16
    static let page: CGFloat = 24
    static let major: CGFloat = 32
}

enum GardenRadius {
    static let small: CGFloat = 8
    static let control: CGFloat = 10
    static let card: CGFloat = 12
}

extension Font {
    #if os(iOS)
    static let gardenTitle = Font.title2.weight(.semibold)
    static let gardenQuestion = Font.title3.weight(.semibold)
    static let gardenSection = Font.headline
    static let gardenInput = Font.body
    static let gardenBody = Font.body
    static let gardenDetail = Font.callout
    static let gardenMeta = Font.caption
    static let gardenCode = Font.system(.title2, design: .monospaced).weight(.medium)
    static let gardenCodeDisplay = Font.system(.largeTitle, design: .rounded).weight(.semibold)
    #else
    static let gardenTitle = Font.system(size: 20, weight: .semibold)
    static let gardenQuestion = Font.system(size: 18, weight: .semibold)
    static let gardenSection = Font.system(size: 14, weight: .semibold)
    static let gardenInput = Font.system(size: 14)
    static let gardenBody = Font.system(size: 13)
    static let gardenDetail = Font.system(size: 12)
    static let gardenMeta = Font.system(size: 11)
    static let gardenCode = Font.system(size: 20, weight: .medium, design: .monospaced)
    static let gardenCodeDisplay = Font.system(size: 32, weight: .semibold, design: .rounded)
    static let gardenClock = Font.system(size: 24, weight: .medium, design: .rounded).monospacedDigit()
    static let studioClock = Font.system(size: 72, weight: .medium, design: .rounded).monospacedDigit()
    #endif
    static let gardenAction = gardenInput.weight(.semibold)
    static let gardenLink = gardenBody.weight(.medium)
}

struct GardenPalette {
    private let dark: Bool
    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    var paper: Color { dark ? Color(hex: 0x202E29) : .paper }
    var ink: Color { dark ? Color(hex: 0xEEF2E7) : .ink }
    var muted: Color { dark ? Color(hex: 0xBDCCBF) : .muted }
    var accent: Color { dark ? Color(hex: 0xB2DEC0) : .moss }
    var onAccent: Color { dark ? .ink : .white }
    var secondary: Color { dark ? Color(hex: 0x384B42) : Color(hex: 0xE4E9DE) }
    var warning: Color { dark ? Color(hex: 0xFFBD98) : .terra }
    var field: Color { dark ? Color(hex: 0x17241F) : .white }
    var rule: Color { dark ? Color(hex: 0x42564B) : .rule }
    var disabledText: Color { dark ? Color(hex: 0xABB7B0) : Color(hex: 0x536159) }
    var disabledFill: Color { dark ? Color(hex: 0x36423D) : Color(hex: 0xDFE3DE) }
    var fieldEdge: Color { dark ? Color(hex: 0x698578) : Color(hex: 0x819287) }
}

// The studio and phone use light paper even when the status panel is dark.
extension Color {
    static let gardenCard = Color(hex: 0xFDFCF7)
    static let gardenSoft = Color(hex: 0xE8EADF)
    static let gardenDone = Color(hex: 0xE5ECD9)
    static let gardenEarly = Color(hex: 0xF4E5D9)
}

struct ActionStyle: ButtonStyle {
    var secondary = false
    var destructive = false
    var compact = false
    @Environment(\.gardenSurface) private var surface
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let colors = GardenPalette(scheme)
        let height = compact ? surface.tapHeight : surface.controlHeight
        let isDestructive = destructive || configuration.role == .destructive
        let text = isDestructive ? colors.warning : (secondary ? colors.ink : colors.onAccent)
        let fill = isDestructive ? colors.warning.opacity(0.09) : (secondary ? colors.secondary : colors.accent)
        return configuration.label
            .font(compact ? .gardenLink : .gardenAction)
            .multilineTextAlignment(.center)
            .padding(.horizontal, compact || surface == .menu ? GardenSpace.related : GardenSpace.group)
            .padding(.vertical, surface == .phone ? 10 : 4)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: height)
            .foregroundStyle(enabled ? text : colors.disabledText)
            .background(enabled ? fill : colors.disabledFill, in: RoundedRectangle(cornerRadius: compact ? GardenRadius.small : GardenRadius.control))
            .opacity(enabled && configuration.isPressed ? 0.76 : 1)
            .contentShape(Rectangle())
    }
}

/// Also used for compound editors with a trailing task picker and for TextEditor.
/// Keep focus ownership, secure entry, keyboard and input limits on each real field.
private struct GardenFieldBox: ViewModifier {
    @Environment(\.gardenSurface) private var surface
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    var compound: Bool

    func body(content: Content) -> some View {
        let colors = GardenPalette(scheme)
        let shape = RoundedRectangle(cornerRadius: GardenRadius.control)
        content
            .textFieldStyle(.plain)
            .font(.gardenInput)
            .padding(.horizontal, GardenSpace.group)
            .padding(.vertical, compound ? 4 : 8)
            .frame(minHeight: surface.controlHeight)
            .background(colors.field, in: shape)
            .overlay(shape.strokeBorder(focused ? colors.accent : colors.fieldEdge, lineWidth: focused ? 2 : 1)
                .allowsHitTesting(false))
            .opacity(enabled ? 1 : 0.6)
    }
}

extension View {
    func gardenField(compound: Bool = false) -> some View {
        modifier(GardenFieldBox(compound: compound))
    }
}

/// Preserve the native editor and provide the same prompt color for single-line
/// and vertically expanding fields. The outer box may also contain a picker.
struct GardenTextField: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    @Binding var text: String
    let axis: Axis

    init(_ title: String, text: Binding<String>, axis: Axis = .horizontal) {
        self.title = title
        _text = text
        self.axis = axis
    }

    var body: some View {
        TextField(title, text: $text, prompt: Text(verbatim: title).foregroundColor(GardenPalette(scheme).muted), axis: axis)
    }
}
