import SwiftUI

enum LanguageChoice: String, CaseIterable, Identifiable {
    case system, zhHans, english

    var id: Self { self }

    var usesEnglish: Bool {
        #if os(macOS)
        switch self {
        case .system:
            let preferred = Locale.preferredLanguages.first ?? Locale.current.identifier
            return Locale(identifier: preferred).language.languageCode?.identifier != "zh"
        case .zhHans: return false
        case .english: return true
        }
        #else
        return false
        #endif
    }
}

/// Presentation only. A choice belongs to this local profile and never
/// changes session text, project names, the sync protocol or another app.
final class AppLanguage: ObservableObject {
    static let shared = AppLanguage()
    private static let key = "shijing.language"
    private let defaults: UserDefaults

    @Published var choice: LanguageChoice {
        didSet { defaults.set(choice.rawValue, forKey: Self.key) }
    }

    init(defaults: UserDefaults = LibraryProfile.defaults) {
        self.defaults = defaults
        choice = defaults.string(forKey: Self.key).flatMap(LanguageChoice.init(rawValue:)) ?? .system
    }

    var locale: Locale {
        Locale(identifier: choice.usesEnglish ? "en" : "zh-Hans")
    }
}

var uiEnglish: Bool { AppLanguage.shared.choice.usesEnglish }

func tr(_ zh: String, _ en: String) -> String {
    uiEnglish ? en : zh
}

func uiDuration(_ seconds: Int) -> String {
    guard uiEnglish else { return investedText(seconds) }
    if seconds < 60 { return "\(seconds)s" }
    let minutes = seconds / 60
    return seconds.isMultiple(of: 60) ? "\(minutes) min" : "\(minutes)m \(seconds % 60)s"
}

func uiCoat(_ coat: Coat) -> String {
    switch coat {
    case .honey: return tr(coat.title, "Honey")
    case .smoke: return tr(coat.title, "Smoke")
    case .calico: return tr(coat.title, "Calico")
    }
}

#if os(macOS)
struct LanguagePicker: View {
    @ObservedObject private var language = AppLanguage.shared

    var body: some View {
        Menu {
            Picker(tr("语言", "Language"), selection: $language.choice) {
                Text(tr("跟随系统", "System")).tag(LanguageChoice.system)
                Text(verbatim: "简体中文").tag(LanguageChoice.zhHans)
                Text(verbatim: "English").tag(LanguageChoice.english)
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "globe").font(.system(size: 15)).frame(width: 28, height: 28).contentShape(Rectangle())
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(tr("语言", "Language"))
        .help(tr("选择语言", "Choose language"))
    }
}
#endif

extension FocusOutcome {
    var title: String {
        switch self {
        case .done: return tr("完成了", "Done")
        case .progress: return tr("有进展", "Progress")
        case .interrupted: return tr("被打断", "Interrupted")
        }
    }
}
