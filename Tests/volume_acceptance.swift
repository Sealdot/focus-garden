import SwiftUI
import CoreAudio
@testable import FocusGarden

// No connection between VolumePolicy and real audio hardware in this executable.
private final class FixtureOutput: MonitoredOutput {
    var handler: (() -> Void)?
    func startMonitoring(changeHandler: @escaping () -> Void) { handler = changeHandler }
    func stopMonitoring() { handler = nil }
    func rebindMonitoring() {}
    var id: UInt32 = 1
    var name = "MacBook Pro 扬声器"
    var type = AudioDeviceCategory.builtInSpeakers
    var level: Double? = 0.83
    var writable = true
    var muteable = true
    var muted = false
    var staleRoute = false
    var refuseMute = false
    var refuseVolume = false
    var lowerCount = 0
    var muteCount = 0

    func snapshot() -> AudioDeviceSnapshot {
        AudioDeviceSnapshot(deviceID: id, deviceIdentifier: "output-\(id)", deviceName: name, category: type,
                            volume: level, canSetVolume: writable && level != nil,
                            isMuted: muted, canSetMute: muteable)
    }

    func lower(to target: Double, on expected: AudioDeviceSnapshot) throws {
        precondition(expected.deviceID == id && writable && target >= 0 && target < level!)
        lowerCount += 1
        if refuseVolume { throw AudioControllerError.volumeReadOnly }
        level = target
    }

    func mute(on expected: AudioDeviceSnapshot) throws {
        precondition(expected.deviceID == id && muteable)
        if staleRoute { throw AudioControllerError.outputChanged }
        muteCount += 1
        if refuseMute { throw AudioControllerError.muteReadOnly }
        muted = true
    }
}

@main @MainActor enum VolumeAcceptance {
    private static func routePropertyChecks() {
        let word = UInt32(MemoryLayout<UInt32>.stride)
        let pair = AudioRouteProperty.sourceIDs(byteCount: word * 2) { size, buffer in
            precondition(size == word * 2)
            let ids = buffer.assumingMemoryBound(to: UInt32.self)
            ids[0] = 17
            ids[1] = 4
            return noErr
        }
        precondition(pair == [4, 17])
        for count in [0, word - 1, UInt32.max] {
            precondition(AudioRouteProperty.sourceIDs(byteCount: count) { _, _ in
                preconditionFailure("Invalid size should not start a read")
            }.isEmpty)
        }
        precondition(AudioRouteProperty.sourceIDs(byteCount: word) { size, _ in
            size = 0
            return noErr
        }.isEmpty)
        precondition(AudioRouteProperty.sourceIDs(byteCount: word) { _, _ in
            kAudioHardwareBadDeviceError
        }.isEmpty)

        let name = AudioRouteProperty.sourceName(17) { size, translation in
            precondition(size == MemoryLayout<AudioValueTranslation>.size)
            precondition(translation.mInputDataSize == word)
            precondition(translation.mInputData.load(as: UInt32.self) == 17)
            precondition(translation.mOutputDataSize == MemoryLayout<CFString?>.size)
            let output = translation.mOutputData.assumingMemoryBound(to: Unmanaged<CFString>?.self)
            precondition(output.pointee == nil)
            output.pointee = .passRetained("耳机" as CFString)
            return noErr
        }
        precondition(name == "耳机")
        precondition(AudioRouteProperty.sourceName(17) { _, _ in noErr } == nil)
        precondition(AudioRouteProperty.sourceName(17) { _, _ in kAudioHardwareBadDeviceError } == nil)
        precondition(AudioRouteProperty.sourceName(17) { size, translation in
            size = word
            translation.mOutputData.assumingMemoryBound(to: Unmanaged<CFString>?.self).pointee =
                .passRetained("partial" as CFString)
            return noErr
        } == nil)
        print("PASS Core Audio source array, translation, missing value, size change and unavailable route")
    }

    private static func policyChecks() {
        var policy = VolumePolicy()
        var settings = VolumeSettings()
        let device = FixtureOutput()
        var app = "example.music"
        func check(force: Bool = false) -> (VolumeReport, VolumeEvent?)? {
            policy.check(device, settings: settings, app: app, force: force)
        }
        precondition(check(force: true) == nil && device.lowerCount == 0 && device.muteCount == 0)
        settings.enabled = true
        precondition(check()?.1?.current == 0.2 && device.level == 0.2)
        device.level = 0.204
        precondition(check(force: true)?.1 == nil && device.level == 0.204)
        precondition(settings.showNotice && settings.mode == .smart)
        device.level = 0.50
        precondition(check()?.0.state == .manual && check()?.1 == nil && device.level == 0.50)
        app = "example.work"
        precondition(check()?.1?.current == 0.2)
        device.level = 0.12
        precondition(check(force: true)?.1 == nil && device.level == 0.12)
        device.level = 0.44
        precondition(check(force: true)?.1?.current == 0.2)
        device.level = 0.77
        settings.mode = .strict
        precondition(check()?.1?.current == 0.2)
        settings.pauseUntil = .distantFuture
        device.level = 0.65
        precondition(check(force: true) == nil && device.level == 0.65)
        settings.pauseUntil = nil
        precondition(check(force: true)?.1?.current == 0.2)
        device.level = 0.73
        precondition(policy.check(device, settings: settings, app: app, force: true, valid: { false }) == nil)
        precondition(device.level == 0.73)
        print("PASS opt-in, smart manual change + duplicate, app switch, wake, strict, pause, resume, stale callback")

        settings.rules = [
            VolumeRule(id: .type(.builtInSpeakers), name: "speakers", percent: 33),
            VolumeRule(id: .device("output-1"), name: "desk", percent: 25),
            VolumeRule(id: .app(app), name: "work", percent: 45)
        ]
        precondition(check(force: true)?.1?.current == 0.45)
        settings.rules[2].enabled = false
        precondition(check(force: true)?.1?.current == 0.25)
        settings.rules[1].enabled = false
        precondition(check(force: true)?.0.limit == 33 && device.level == 0.25)
        settings.rules.removeAll()
        precondition(check(force: true)?.1?.current == 0.2)
        settings.rules = [VolumeRule(id: .app("x"), name: "wrong", percent: -1),
                          VolumeRule(id: .app("x"), name: "new", percent: 150)]
        settings.normalize()
        precondition(settings.rules.count == 1 && settings.rules[0].percent == 100)
        print("PASS app > device > type > default, disabled rule, no raising, normalized duplicates")

        settings.mode = .smart
        settings.exitLimit = 10
        func headphones() {
            device.type = .wirelessHeadphones
            device.id = 3
            device.level = 0.18
            device.muted = false
            device.muteable = true
            device.writable = true
            device.refuseMute = false
            _ = check()
        }
        func leave(_ volume: Double = 0.88) {
            device.type = .builtInSpeakers
            device.id = 1
            device.level = volume
        }
        headphones()
        device.type = .builtInSpeakers
        device.level = 0.5
        precondition(check()?.1?.muted == true && device.muted, "Jack change with same object ID")
        headphones()
        device.id = 0
        device.type = .other
        device.level = nil
        device.writable = false
        precondition(check()?.0.state == .unavailable)
        device.writable = true
        leave()
        precondition(check()?.1?.muted == true && device.muted && device.level == 0.2)
        precondition(check()?.1 == nil && device.muteCount == 2)
        headphones()
        leave()
        device.staleRoute = true
        precondition(check() == nil && !device.muted)
        device.staleRoute = false
        device.id = 9
        precondition(check()?.1?.muted == true && device.muted)
        headphones()
        device.type = .wiredHeadphones
        precondition(check()?.1 == nil && !device.muted)
        leave()
        device.muteable = false
        precondition(check()?.1?.current == 0.1 && !device.muted)
        headphones()
        leave()
        device.refuseMute = true
        precondition(check()?.1?.current == 0.1)
        headphones()
        leave()
        device.writable = false
        device.level = nil
        precondition(check()?.0.state == .mutedOnly && device.muted)
        headphones()
        settings.exit = .lower
        leave(0.06)
        precondition(check()?.1 == nil && device.level == 0.06 && !device.muted)
        headphones()
        leave()
        precondition(check()?.1?.current == 0.1)
        headphones()
        settings.exit = .normal
        leave()
        precondition(check()?.1?.current == 0.2 && !device.muted)
        print("PASS headphone exit across no output, same route, mute, fallback, mute-only, reduce, ordinary limit")
        device.level = 0.87
        device.writable = false
        precondition(check(force: true)?.0.state == .unavailable && device.level == 0.87)
        device.writable = true
        device.refuseVolume = true
        settings.mode = .strict
        let count = device.lowerCount
        precondition(check(force: true)?.0.state == .failed && check()?.1 == nil && device.lowerCount == count + 1)
        print("PASS read-only device and write failure with no retry loop or invented history")
    }

    // Exercise the production serial monitor, app lifecycle and timer without
    // installing a real setter or reading or writing the active profile.
    private static func lifecycleChecks() {
        let suite = "studio.profile.qa-volume-" + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        var queue: DispatchQueue?
        let output = FixtureOutput()
        var standalone = true
        let events = NotificationCenter()
        let session = VolumeCare(defaults: prefs, events: events, makeAudio: { queue = $0; return output },
                                 standaloneRunning: { standalone })
        defer { session.stop() }
        func waitFor(_ condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(4)
            while !condition() && Date() < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.025))
            }
            precondition(condition())
        }
        session.start()
        precondition(queue == nil)
        session.change { $0.enabled = true }
        precondition(queue == nil && session.otherGuard)
        standalone = false
        session.change { $0.limit = 21 }
        waitFor { session.report?.output.volume == 0.21 }
        queue!.sync {
            output.level = 0.7
            output.handler?()
        }
        waitFor { session.report?.state == .manual }
        session.change { $0.showNotice = false }
        queue!.sync { precondition(output.level == 0.7) }
        events.post(name: NSWorkspace.didWakeNotification, object: nil)
        waitFor { session.report?.output.volume == 0.21 && session.history.count == 2 }
        session.change { $0.mode = .strict }
        queue!.sync { output.level = 0.64; output.handler?() }
        waitFor { session.report?.state == .active && session.history.count == 3 }
        session.change { $0.pauseUntil = Date().addingTimeInterval(0.35) }
        queue!.sync {
            precondition(output.handler == nil)
            output.level = 0.76
        }
        waitFor { session.settings.pauseUntil == nil && session.history.count == 4 }
        session.change { $0.enabled = false }
        queue!.sync { precondition(output.handler == nil && output.lowerCount == 4) }
        precondition(session.history.isEmpty && session.report == nil)
        print("PASS disabled idle, standalone yields, serial callbacks, smart and strict, timed auto-resume, teardown")
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, args[1] == "--profile", args[3] == "--library",
              let name = LibraryProfile.name, name.hasPrefix("qa-") else { fatalError("Use isolated --profile DIR --library qa-UUID") }
        let root = URL(fileURLWithPath: args[2], isDirectory: true)
        precondition(!FileManager.default.fileExists(atPath: root.path))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        defer { LibraryProfile.defaults.removePersistentDomain(forName: "studio.profile." + name) }

        precondition(MacStartup.hasOtherPet(own: "studio.shijing.focusgarden.volumepreview",
                                            running: ["studio.shijing.focusgarden.waitpreview"]))
        routePropertyChecks()
        policyChecks()
        lifecycleChecks()
        let studio = Studio(directory: root.appendingPathComponent("store"))
        studio.networkUp = false
        precondition(studio.quickStart(seconds: 1500))
        let sessionID = studio.active?.id
        let care = VolumeCare.shared  // Deliberately never call start() on this fixture.
        let device = FixtureOutput()
        let language = AppLanguage.shared
        language.choice = .zhHans
        func render(_ page: PawPage, _ title: String, dark: Bool = false) throws {
            let content = MenuContent(page: page).environmentObject(studio)
                .environment(\.colorScheme, dark ? .dark : .light)
                .fixedSize(horizontal: true, vertical: true)
            let host = NSHostingView(rootView: content)
            let panel = CompanionWindow(contentRect: NSRect(x: 0, y: 0, width: 348, height: 500),
                                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            defer { panel.close() }
            panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            panel.contentView = host
            for _ in 0..<3 {
                host.layoutSubtreeIfNeeded()
                let size = host.fittingSize
                panel.setContentSize(NSSize(width: size.width, height: ceil(size.height)))
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
            }
            let size = host.fittingSize
            precondition(!panel.isVisible && !panel.isKeyWindow && size.width == 348 && (100...510).contains(size.height), "\(title) \(size)")
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = bitmap.representation(using: .png, properties: [:])!
            precondition(data.count > 4096)
            try data.write(to: root.appendingPathComponent(title + ".png"))
            print("PASS hidden native menu", title, size)
        }
        func pet(_ title: String) throws {
            let panel = CompanionWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 162),
                                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            defer { panel.close() }
            let host = PetHost(rootView: DesktopPetView().environmentObject(studio).defaultAppStorage(LibraryProfile.defaults))
            panel.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.18))
            host.layoutSubtreeIfNeeded()
            precondition(!panel.isVisible && !panel.isKeyWindow && !panel.canBecomeKey)
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = bitmap.representation(using: .png, properties: [:])!
            try data.write(to: root.appendingPathComponent(title + ".png"))
            print("PASS hidden pet with volume notice", title)
        }
        func shortcut(_ title: String?) {
            let menu = DesktopCompanion.shared.pawMenu(for: studio)
            let index = menu.items.firstIndex { $0.identifier?.rawValue == "volume.shortcut" }
            guard let title else { precondition(index == nil); return }
            precondition(menu.items[index!].title == title)
            menu.performActionForItem(at: index!)
        }
        precondition(!care.settings.enabled && care.report == nil && care.history.isEmpty)
        precondition(PawPage.volume.parent == .more && PawPage.volumeRules.parent == .volume && PawPage.volumeHistory.parent == .volume)
        shortcut(nil)
        try render(.volume, "off")
        care.change { $0.enabled = true }
        var policy = VolumePolicy()
        func observe(force: Bool = false) {
            let result = policy.check(device, settings: care.settings, app: nil, force: force)!
            care.receive(result.0, event: result.1)
        }
        observe()
        precondition(care.hint == "已调低至 20%")
        try render(.more, "more")
        try render(.volume, "active")
        device.level = 0.46
        observe()
        try render(.volume, "manual", dark: true)
        shortcut("暂停音量保护 15 分钟")
        precondition((890...900).contains(care.settings.pauseUntil!.timeIntervalSinceNow))
        precondition(VolumeCare(defaults: LibraryProfile.defaults).settings == care.settings)
        try render(.volume, "pause")
        shortcut("恢复音量保护")
        precondition(care.settings.pauseUntil == nil)
        care.pause(minutes: nil)
        precondition(VolumeCare(defaults: LibraryProfile.defaults).settings.pauseUntil == .distantFuture)
        care.resume()
        device.id = 2
        device.type = .wirelessHeadphones
        device.name = "外置耳机"
        device.level = 0.13
        observe()
        try render(.volume, "headset-default")
        try render(.volume, "headset-default-dark", dark: true)
        language.choice = .english
        try render(.volume, "headset-default-en")
        try render(.volume, "headset-default-en-dark", dark: true)
        language.choice = .zhHans
        device.name = "AirPods Pro"
        device.level = 0.46
        care.change {
            $0.rules = [VolumeRule(id: .app("example"), name: "音乐", percent: 30),
                        VolumeRule(id: .device("output-2"), name: "AirPods Pro", percent: 16)]
        }
        observe()
        try render(.volumeRules, "rules")
        try render(.volume, "headphones")
        device.id = 1
        device.type = .builtInSpeakers
        device.name = "MacBook Pro 扬声器"
        device.level = 0.8
        observe()
        precondition(care.hint == "已静音外放")
        try pet("pet-mute")
        try render(.volume, "muted")
        try render(.volumeHistory, "history")
        care.change { $0.showNotice = false }
        precondition(care.hint == nil)
        language.choice = .english
        care.change { $0.mode = .strict; $0.exit = .lower }
        device.writable = false
        device.muted = false
        device.name = "Studio Display · External HDMI Monitor (conference room)"
        device.type = .display
        observe(force: true)
        try render(.volume, "unsupported-en", dark: true)
        try render(.volumeRules, "rules-en", dark: true)
        care.change { $0.mode = .smart; $0.exit = .mute }
        device.writable = true
        for _ in 0..<25 { device.level = 0.84; observe(force: true) }
        precondition(care.history.count == 20 && care.hint == nil)
        care.clearHistory()
        precondition(care.history.isEmpty)
        device.level = 0.62
        observe(force: true)
        care.change { $0.enabled = false }
        precondition(care.history.isEmpty && care.settings.rules.count == 2)
        shortcut(nil)
        precondition(studio.active?.id == sessionID && studio.active?.phase == .running)
        print("PASS profile reload, right-click pause/resume, session unaffected, 20-event bound and clearing")

        // The Acceptance target cannot call AudioObjectSetPropertyData.
        // Exercise the actual routing code with simulated OS failures at its final boundary.
        let queue = DispatchQueue(label: "studio.shijing.check-output")
        queue.sync {
            let reader = SystemAudioController(queue: queue)
            reader.startMonitoring {}
            let info = reader.snapshot()
            reader.rebindMonitoring()
            reader.stopMonitoring()
            precondition(info.volume.map { (0...1).contains($0) } ?? true)
            guard info.deviceID != 0 else { print("SKIP real route probe, no output"); return }
            var attempted = 0
            reader.interceptWrite = { address, bits in
                if address.mSelector == kAudioDevicePropertyMute { precondition(bits == 1) }
                else { precondition(Float32(bitPattern: bits) == 0) }
                attempted += 1
                return kAudioHardwareIllegalOperationError
            }
            let stale = AudioDeviceSnapshot(deviceID: info.deviceID, deviceIdentifier: info.deviceIdentifier + "-old",
                                            deviceName: "", category: info.category, volume: info.volume,
                                            canSetVolume: true, isMuted: false, canSetMute: true)
            do {
                try reader.mute(on: stale)
                preconditionFailure("Route changed on same ID")
            } catch AudioControllerError.outputChanged {} catch { preconditionFailure("Unexpected route error") }
            precondition(attempted == 0)
            func denied(_ attempt: () throws -> Void) {
                let before = attempted
                do {
                    try attempt()
                    preconditionFailure("Driver error disappeared")
                } catch AudioControllerError.coreAudio(_, let status) {
                    precondition(status == kAudioHardwareIllegalOperationError && attempted == before + 1)
                } catch { preconditionFailure("Unexpected write path") }
            }
            if info.canSetMute { denied { try reader.mute(on: info) } }
            if info.canSetVolume, let level = info.volume, level > 0 {
                denied { try reader.lower(to: 0, on: info) }
            }
            print("PASS stale same-ID route rejected, simulated driver refusals on real route", attempted)
            print("PASS Core Audio read-only bind/read/rebind/stop. Connected", info.deviceID != 0,
                  "volume readable", info.volume != nil, "reports writable", info.canSetVolume, "mute available", info.canSetMute)
        }
    }
}
