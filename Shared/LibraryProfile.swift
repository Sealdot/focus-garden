import Foundation

/// Optional named data profile for a normal install: `--library <name>` opens an
/// independent store inside a same-container subdirectory. With no flag the app keeps
/// upgrading and using the original "Shijing" library (the 2.x default). The profile only
/// isolates data, preferences and keychain items; it adds no test or settlement hooks.
///
/// Data-protection boundary: a malformed `--library` argument is a hard failure, never a
/// silent fallback — opening the original library when the caller asked for an isolated
/// one would write into a live 2.x install.
enum LibraryProfile {
    enum Request: Equatable {
        case standard           // no flag: upgrade path keeps the original library
        case named(String)      // validated single plain directory name
        case invalid(String)    // explicit but malformed — must fail before opening the store
    }

    static let request: Request = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--library") else { return .standard }
        guard i + 1 < args.count else { return .invalid("--library 需要跟一个资料档案名") }
        let raw = args[i + 1]
        let charsetOK = raw.utf8.count <= 48 && raw.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) ||
            $0 == 45 || $0 == 95 || $0 == 46
        }
        // One plain directory name: no separators, never "." / ".." / a hidden name.
        guard charsetOK, !raw.isEmpty, !raw.hasPrefix("."), raw != "." && raw != ".." else {
            return .invalid("--library 值须是单个普通目录名（字母数字._-，≤48 字符）")
        }
        return .named(raw)
    }()

    /// Validated profile name; nil for the standard library. Callers must check
    /// `request` first — a `.invalid` value may not reach this point.
    static var name: String? {
        if case .named(let n) = request { return n }
        return nil
    }

    /// Failure reason when the flag was given but malformed; checked before the store opens.
    static var failure: String? {
        if case .invalid(let why) = request { return why }
        return nil
    }

    static func directory(in base: URL) -> URL {
        guard let name else { return base.appendingPathComponent("Shijing", isDirectory: true) }
        return base.appendingPathComponent("Shijing-Libraries/" + name, isDirectory: true)
    }

    /// Pet geometry/preference keys live in a per-profile defaults suite so a named
    /// profile never reads or writes the original install's preferences.
    static var defaults: UserDefaults {
        guard let name, let suite = UserDefaults(suiteName: "studio.profile." + name) else { return .standard }
        return suite
    }

    /// Keychain item domain: named profiles share no pairing secrets with the old library.
    static var keychainDomain: String { name.map { ".lib-" + $0 } ?? "" }

    /// Suffix applied to window-frame autosave names so profiles remember their own pet spot.
    static var suffix: String { name.map { "-" + $0 } ?? "" }
}
