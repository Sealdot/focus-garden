#if os(macOS)
import Foundation
import CoreAudio

/// Only the user's choices are persistent. Audio activity belongs to this run.
struct PetAwareness: Codable, Equatable {
    var music = true
    var meetings = true
    var browserAudio = false
    var anyInput = false
    var extraPlayers: [String: String] = [:]
    var extraCallers: [String: String] = [:]

    private static let key = "shijing.pet.awareness"
    static func load(_ defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key),
              let options = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return options
    }
    func save(_ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}

struct AudioActivity: Sendable {
    let bundle: String
    let input: Bool
    let output: Bool
}

/// Core Audio HAL metadata only. No taps, I/O devices, Apple events or track information.
/// The nonisolated async read keeps synchronous HAL calls off the UI thread.
enum PetAudioSource {
    static func read() async -> [AudioActivity]? {
        var address = property(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &bytes) == noErr else { return nil }
        let width = UInt32(MemoryLayout<AudioObjectID>.stride)
        guard bytes > 0 else { return [] }
        guard bytes.isMultiple(of: width) else { return nil }
        var processes = [AudioObjectID](repeating: 0, count: Int(bytes / width))
        let status = processes.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(system, &address, 0, nil, &bytes, $0.baseAddress!)
        }
        guard status == noErr else { return nil }
        return processes.prefix(Int(bytes / width)).compactMap { id in
            let input = active(id, kAudioProcessPropertyIsRunningInput)
            let output = active(id, kAudioProcessPropertyIsRunningOutput)
            guard input || output else { return nil }
            var key = property(kAudioProcessPropertyBundleID)
            var name: Unmanaged<CFString>?
            var size = UInt32(MemoryLayout.size(ofValue: name))
            guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &name) == noErr,
                  let bundle = name?.takeRetainedValue() as String?, !bundle.isEmpty else {
                return input ? AudioActivity(bundle: "", input: true, output: output) : nil
            }
            return AudioActivity(bundle: bundle, input: input, output: output)
        }
    }

    private static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func active(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = property(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr && value != 0
    }
}

/// Match app families, including their audio helpers, without looking up windows or URLs.
enum AudioApps {
    static let players: Set<String> = [
        "com.apple.music", "com.spotify.client", "com.netease.163music", "com.tencent.qqmusicmac",
        "com.tencent.qqmusic", "com.kugou.mac", "com.kugou.kugoumac", "com.kuwo.kwmusic",
        "com.bytedance.sodamusic", "com.tidal.desktop", "com.amazon.music", "com.deezer.deezer",
        "com.vox.mac", "com.colliderli.iina", "org.videolan.vlc", "com.foobar2000.mac"
    ]
    static let browsers: Set<String> = [
        "com.apple.safari", "com.apple.webkit.gpu", "com.google.chrome", "org.chromium.chromium",
        "com.microsoft.edgemac", "org.mozilla.firefox", "com.brave.browser", "company.thebrowser.browser",
        "com.operasoftware.opera", "com.vivaldi.vivaldi"
    ]
    // These clients can join a call without opening an input stream.
    static let conference: Set<String> = [
        "us.zoom.xos", "us.zoom.caphost", "com.tencent.meeting", "com.tencent.tencentmeeting",
        "com.tencent.wemeet", "com.cisco.webexmeetingsapp", "com.cisco.webexmeetings",
        "com.apple.facetime", "com.apple.avconferenced"
    ]
    static let chat: Set<String> = [
        "com.microsoft.teams", "com.microsoft.teams2", "com.tinyspeck.slackmacgap", "com.hnc.discord",
        "com.tencent.qq", "com.tencent.xinwechat", "com.tencent.weworkmac", "com.alibaba.dingtalkmac",
        "com.electron.lark", "com.bytedance.lark", "com.bytedance.feishu", "com.bytedance.larkmeeting",
        "com.cisco.webex2", "com.skype.skype", "com.apple.messages", "ru.keepcoder.telegram",
        "net.whatsapp.whatsapp", "net.whatsapp.whatsappdesktop"
    ]

    static func family(_ id: String, in apps: Set<String>) -> String? {
        var key = id.lowercased()
        while !key.isEmpty {
            if apps.contains(key) { return key }
            guard let dot = key.lastIndex(of: ".") else { break }
            key.removeSubrange(dot...)
        }
        return nil
    }
}

/// Two observations for music, a longer threshold for listen-only calls. Mic activity
/// wins immediately. Short device changes and the gaps between tracks are ignored.
struct PetEnvironment {
    enum Mode { case normal, listening, meeting }
    private var playerSince: TimeInterval?
    private var lastMusic: TimeInterval?
    private var outputSince: [String: TimeInterval] = [:]
    private var calls: [String: TimeInterval] = [:]

    mutating func update(_ sample: [AudioActivity], options: PetAwareness, now: TimeInterval) -> Mode {
        let players = AudioApps.players.union(options.extraPlayers.keys.map { $0.lowercased() })
        let callers = AudioApps.chat.union(options.extraCallers.keys.map { $0.lowercased() })
        var playing = false
        var outputs = Set<String>()
        var inputs = Set<String>()
        for item in sample {
            let browser = AudioApps.family(item.bundle, in: AudioApps.browsers)
            if options.music && item.output && (AudioApps.family(item.bundle, in: players) != nil ||
                                                  (options.browserAudio && browser != nil)) {
                playing = true
            }
            guard options.meetings else { continue }
            let conference = AudioApps.family(item.bundle, in: AudioApps.conference)
            guard let app = conference ?? browser ?? AudioApps.family(item.bundle, in: callers) else {
                if options.anyInput && item.input { inputs.insert("*") }
                continue
            }
            if item.input { inputs.insert(app) }
            // Browser playback can continue in another tab after a call ends.
            if item.output && browser == nil { outputs.insert(app) }
        }

        if playing {
            let start = playerSince ?? now
            playerSince = start
            if now - start >= 1.5 { lastMusic = now }
        } else {
            playerSince = nil
        }
        if !options.music || now - (lastMusic ?? -.infinity) >= 4 { lastMusic = nil }

        calls = calls.filter { now - $0.value < 8 }
        outputSince = outputSince.filter { outputs.contains($0.key) }
        for app in inputs { calls[app] = now }
        for app in outputs {
            let start = outputSince[app] ?? now
            outputSince[app] = start
            if calls[app] != nil || (AudioApps.conference.contains(app) && now - start >= 3) {
                calls[app] = now
            }
        }
        if !options.meetings { calls.removeAll() }
        if !calls.isEmpty { return .meeting }
        return lastMusic == nil ? .normal : .listening
    }
}
#endif
