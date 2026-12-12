import Foundation

enum RoomTheme: String, Codable, CaseIterable, Identifiable {
    case daylight, dusk, night
    var id: Self { self }
    var title: String {
        switch self {
        case .daylight: return "午后"
        case .dusk: return "落日"
        case .night: return "灯下"
        }
    }
}

/// Nil fields inherit from the next broader scope.
struct StudioPreset: Codable, Equatable {
    var theme: RoomTheme?
    var seconds: Int?
    var motion: Bool?
    var sound: Bool?

    static let standard = StudioPreset(theme: .daylight, seconds: 1500, motion: true, sound: false)

    func overlay(_ narrower: StudioPreset?) -> StudioPreset {
        StudioPreset(theme: narrower?.theme ?? theme, seconds: narrower?.seconds ?? seconds,
                     motion: narrower?.motion ?? motion, sound: narrower?.sound ?? sound)
    }
}

/// Copied at the start of a session. Later project edits cannot recolour a keepsake.
struct SessionScene: Codable, Equatable {
    var projectName: String
    var cat: String
    var coat: Coat
    var theme: RoomTheme
    var previousPhotos: Int
    var projectRevision: Int
    var personalRevision: Int
}

enum PreferenceChoice: String, Codable { case local, remote }

/// The settings form and HTTP version-conflict rebase compare the same stored values.
enum PreferenceField: String, CaseIterable, Codable {
    case name, cat, coat, theme, seconds, motion, sound

    var title: String {
        switch self {
        case .name: return "项目名"
        case .cat: return "伙伴名字"
        case .coat: return "花色"
        case .theme: return "场景"
        case .seconds: return "默认时长"
        case .motion: return "伙伴动效"
        case .sound: return "收工音效"
        }
    }

    func value(in p: Project) -> String? {
        switch self {
        case .name: return p.name
        case .cat: return p.cat
        case .coat: return p.coat.rawValue
        case .theme: return p.preset?.theme?.rawValue
        case .seconds: return p.preset?.seconds.map(String.init)
        case .motion: return p.preset?.motion.map { $0 ? "true" : "false" }
        case .sound: return p.preset?.sound.map { $0 ? "true" : "false" }
        }
    }

    func display(_ raw: String?) -> String {
        guard let raw else { return "沿用上一级默认" }
        switch self {
        case .theme: return RoomTheme(rawValue: raw)?.title ?? raw
        case .coat: return Coat(rawValue: raw)?.title ?? raw
        case .motion, .sound: return raw == "true" ? "开启" : "关闭"
        case .seconds: return raw + " 秒"
        default: return raw
        }
    }

    func automaticChoice(base: Project, local: Project, remote: Project) -> PreferenceChoice? {
        let mine = value(in: local), theirs = value(in: remote), initial = value(in: base)
        if mine == initial || mine == theirs { return .remote }
        if theirs == initial { return .local }
        return nil
    }

    func copy(from source: Project, into result: inout Project) {
        switch self {
        case .name: result.name = source.name
        case .cat: result.cat = source.cat
        case .coat: result.coat = source.coat
        case .theme, .seconds, .motion, .sound:
            var preset = result.preset ?? StudioPreset()
            switch self {
            case .theme: preset.theme = source.preset?.theme
            case .seconds: preset.seconds = source.preset?.seconds
            case .motion: preset.motion = source.preset?.motion
            case .sound: preset.sound = source.preset?.sound
            default: break
            }
            result.preset = preset == StudioPreset() ? nil : preset
        }
    }
}
