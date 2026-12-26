// Scene and headphone rules adapted from VolumeGuard 024fa4e. See VolumeGuard-LICENSE.txt.
import Foundation

enum AudioDeviceCategory: String, Codable, CaseIterable {
    case builtInSpeakers, wiredHeadphones, wirelessHeadphones, externalSpeakers
    case display, airPlay, usbAudio, other

    var headphones: Bool { self == .wiredHeadphones || self == .wirelessHeadphones }
}

struct VolumeRule: Codable, Identifiable, Equatable {
    enum Target: Codable, Hashable {
        case app(String)
        case device(String)
        case type(AudioDeviceCategory)
    }

    let id: Target
    let name: String
    var percent: Int
    var enabled = true
}

struct VolumeSettings: Codable, Equatable {
    enum Mode: String, Codable { case smart, strict }
    enum Exit: String, Codable { case mute, lower, normal }

    var enabled = false
    var showNotice = true
    var pauseUntil: Date?
    var mode = Mode.smart
    var limit = 20
    var exit = Exit.mute
    var exitLimit = 20
    var rules = [VolumeRule]()

    mutating func normalize() {
        if !enabled { pauseUntil = nil }
        limit = min(100, max(0, limit))
        exitLimit = min(100, max(0, exitLimit))
        var seen = Set<VolumeRule.Target>()
        rules = rules.reversed().compactMap { rule -> VolumeRule? in
            guard seen.insert(rule.id).inserted else { return nil }
            var rule = rule
            rule.percent = min(100, max(0, rule.percent))
            return rule
        }.reversed()
    }

    func rule(for output: AudioDeviceSnapshot, app: String?) -> VolumeRule? {
        let order = [app.map(VolumeRule.Target.app), .device(output.deviceIdentifier), .type(output.category)]
        for case let id? in order {
            if let rule = rules.first(where: { $0.id == id && $0.enabled }) { return rule }
        }
        return nil
    }
}

struct VolumeReport: Equatable {
    enum State { case active, manual, unavailable, failed, mutedOnly }
    var output: AudioDeviceSnapshot
    let rule: VolumeRule?
    let limit: Int
    var state: State
}

// Only actual interventions are shown, in memory for this run. No app switch log.
struct VolumeEvent: Identifiable {
    let id = UUID()
    let date = Date()
    let device: String
    let previous: Double?
    let current: Double?
    let muted: Bool
    let headphoneExit: Bool
    let rule: VolumeRule?
}

struct VolumePolicy {
    private var lastOutput: AudioDeviceSnapshot?
    private var lastApp: String?
    private var failedOutput: AudioDeviceSnapshot?

    // An empty route often occurs between headphones and speakers. Remember the
    // last real route for exit protection, but treat a reconnect as a fresh scene.
    private var disconnected = false

    mutating func check(_ audio: VolumeOutput, settings: VolumeSettings, app: String?,
                        force: Bool, valid: () -> Bool = { true }) -> (VolumeReport, VolumeEvent?)? {
        guard settings.enabled, settings.pauseUntil == nil, valid() else { return nil }
        let output = audio.snapshot()
        let rule = settings.rule(for: output, app: app)
        let percent = rule?.percent ?? settings.limit
        let limit = Double(percent) / 100
        var report = VolumeReport(output: output, rule: rule, limit: percent,
                                  state: output.canSetVolume && output.volume != nil ? .active : .unavailable)
        guard output.deviceID != 0 else {
            disconnected = true
            return (report, nil)
        }

        let previous = lastOutput
        let changed = lastOutput?.deviceIdentifier != output.deviceIdentifier || lastOutput?.category != output.category
        let exit = changed && lastOutput?.category.headphones == true && !output.category.headphones && settings.exit != .normal
        let check = force || changed || disconnected || lastApp != app
        lastApp = app
        lastOutput = output
        disconnected = false
        // Never start a write/retry loop on an uncooperative driver.
        if !check, failedOutput == output {
            report.state = .failed
            return (report, nil)
        }
        failedOutput = nil
        if !check && settings.mode == .smart {
            if report.state == .active, let volume = output.volume, volume > limit + 0.005 {
                report.state = .manual
            }
            return (report, nil)
        }

        var target = limit
        var muted = false
        if exit {
            if settings.exit == .mute && output.canSetMute {
                guard valid() else { return nil }
                do {
                    if output.isMuted != true { try audio.mute(on: output) }
                    muted = true
                } catch AudioControllerError.outputChanged {
                    lastOutput = previous
                    disconnected = true
                    return nil
                } catch {
                    // A device may advertise mute but reject it. Try the configured fallback.
                }
            }
            if !muted { target = min(target, Double(settings.exitLimit) / 100) }
        }
        var attempted = false
        if output.canSetVolume, let current = output.volume, current > target + 0.005 {
            guard valid() else { return nil }
            attempted = true
            do {
                try audio.lower(to: target, on: output)
            } catch AudioControllerError.outputChanged {
                lastOutput = previous
                disconnected = true
                return nil
            } catch {
                report.state = .failed
            }
        }
        guard attempted || muted else { return (report, nil) }
        let actual = audio.snapshot()
        guard valid(), actual.deviceIdentifier == output.deviceIdentifier else {
            lastOutput = previous
            disconnected = true
            return nil
        }
        report.output = actual
        if attempted && (actual.volume.map { $0 > target + 0.005 } ?? true) { report.state = .failed }
        if muted && actual.isMuted != true { report.state = .failed }
        if report.state == .failed { failedOutput = actual }
        if report.state == .unavailable && muted && actual.isMuted == true { report.state = .mutedOnly }
        let didMute = muted && actual.isMuted == true && output.isMuted != true
        let lowered = attempted && (actual.volume ?? 1) < (output.volume ?? 0) - 0.005
        guard didMute || lowered else { return (report, nil) }
        let event = VolumeEvent(device: output.deviceName, previous: output.volume, current: actual.volume,
                                muted: didMute, headphoneExit: exit, rule: rule)
        return (report, event)
    }
}
