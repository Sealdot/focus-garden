// Adapted from VolumeGuard 024fa4e. See VolumeGuard-LICENSE.txt.
import AudioToolbox
import CoreAudio
import Foundation

struct AudioDeviceSnapshot: Equatable {
    let deviceID: AudioObjectID
    let deviceIdentifier: String
    let deviceName: String
    let category: AudioDeviceCategory
    let volume: Double?
    let canSetVolume: Bool
    let isMuted: Bool?
    let canSetMute: Bool
}

enum AudioControllerError: Error {
    case noOutputDevice, volumeUnavailable, volumeReadOnly, muteReadOnly, outputChanged
    case coreAudio(operation: String, status: OSStatus)
}

protocol VolumeOutput: AnyObject {
    func snapshot() -> AudioDeviceSnapshot
    func lower(to target: Double, on expected: AudioDeviceSnapshot) throws
    func mute(on expected: AudioDeviceSnapshot) throws
}

protocol MonitoredOutput: VolumeOutput {
    func startMonitoring(changeHandler: @escaping () -> Void)
    func stopMonitoring()
    func rebindMonitoring()
}

// A device's selected data sources are an array, even when only one is active.
// Keep the buffers alive for exactly one synchronous Core Audio call.
enum AudioRouteProperty {
    static func sourceIDs(byteCount: UInt32,
                          read: (inout UInt32, UnsafeMutableRawPointer) -> OSStatus) -> [UInt32] {
        let stride = UInt32(MemoryLayout<UInt32>.stride)
        guard byteCount > 0, byteCount % stride == 0, byteCount / stride <= 1024 else { return [] }
        var values = [UInt32](repeating: 0, count: Int(byteCount / stride))
        var size = byteCount
        let status = values.withUnsafeMutableBytes { read(&size, $0.baseAddress!) }
        // A route may have changed since the size query. Don't use partial IDs.
        guard status == noErr, size == byteCount else { return [] }
        return values.sorted()
    }

    static func sourceName(_ id: UInt32,
                           read: (inout UInt32, inout AudioValueTranslation) -> OSStatus) -> String? {
        var source = id
        var result: Unmanaged<CFString>?
        let inputSize = UInt32(MemoryLayout<UInt32>.size)
        let outputSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let translationSize = UInt32(MemoryLayout<AudioValueTranslation>.size)
        return withUnsafeMutablePointer(to: &source) { input in
            withUnsafeMutablePointer(to: &result) { output in
                var translation = AudioValueTranslation(
                    mInputData: input, mInputDataSize: inputSize,
                    mOutputData: output, mOutputDataSize: outputSize
                )
                var size = translationSize
                guard read(&size, &translation) == noErr,
                      let name = output.pointee?.takeRetainedValue() as String?,
                      size == translationSize, translation.mOutputDataSize == outputSize,
                      !name.isEmpty else { return nil }
                return name
            }
        }
    }
}

/// Reads and writes only the default output device's scalar volume. It does not
/// open an audio stream, record audio, or install a virtual audio driver.
// Installation, removal, reads, writes and callbacks all run on the same serial queue.
final class SystemAudioController: MonitoredOutput {
    typealias ChangeHandler = () -> Void

    private struct DeviceMetadata {
        let deviceID: AudioObjectID
        let identifier: String
        let name: String
        let category: AudioDeviceCategory
        let canSetVolume: Bool
        let canSetMute: Bool
        let outputChannelCount: UInt32
    }

    private let listenerQueue: DispatchQueue
    private var cachedMetadata: DeviceMetadata?
    private var handler: ChangeHandler?
    private var systemListener: AudioObjectPropertyListenerBlock?
    private var observedSystemAddresses: [AudioObjectPropertyAddress] = []
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var observedDeviceID = AudioObjectID(kAudioObjectUnknown)
    private var observedAddresses: [AudioObjectPropertyAddress] = []

    init(queue: DispatchQueue) { listenerQueue = queue }

    func startMonitoring(changeHandler: @escaping ChangeHandler) {
        guard handler == nil else { return }
        handler = changeHandler

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.handler != nil else { return }
            self.bindToCurrentDevice()
            self.handler?()
        }
        systemListener = block
        let systemID = AudioObjectID(kAudioObjectSystemObject)
        let addresses = [
            Self.defaultOutputAddress,
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
        ]
        for var address in addresses {
            let status = AudioObjectAddPropertyListenerBlock(
                systemID,
                &address,
                listenerQueue,
                block
            )
            if status == noErr { observedSystemAddresses.append(address) }
        }
        bindToCurrentDevice()
    }

    func stopMonitoring() {
        handler = nil
        if let block = systemListener {
            for var address in observedSystemAddresses {
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject),
                    &address,
                    listenerQueue,
                    block
                )
            }
        }
        observedSystemAddresses.removeAll()
        systemListener = nil
        removeDeviceListeners()
    }

    func rebindMonitoring() { bindToCurrentDevice() }

    func snapshot() -> AudioDeviceSnapshot {
        guard let deviceID = try? defaultOutputDevice() else {
            return AudioDeviceSnapshot(
                deviceID: AudioObjectID(kAudioObjectUnknown),
                deviceIdentifier: "no-output-device",
                deviceName: "",
                category: .other,
                volume: nil,
                canSetVolume: false,
                isMuted: nil,
                canSetMute: false
            )
        }

        let metadata = metadataForDevice(deviceID)
        let volume = try? currentVolume(
            deviceID: deviceID,
            channelCount: metadata.outputChannelCount
        )
        return AudioDeviceSnapshot(
            deviceID: deviceID,
            deviceIdentifier: metadata.identifier,
            deviceName: metadata.name,
            category: metadata.category,
            volume: volume,
            canSetVolume: metadata.canSetVolume && volume != nil,
            isMuted: currentMute(deviceID: deviceID, channelCount: metadata.outputChannelCount),
            canSetMute: metadata.canSetMute
        )
    }

    // An output change can be queued while evaluating. Reject a stale device
    // (including a new data source on the same jack), and re-read before lowering.
    private func validate(_ expected: AudioDeviceSnapshot) throws {
        guard try defaultOutputDevice() == expected.deviceID,
              outputIdentifier(expected.deviceID, sources: dataSourceIDs(deviceID: expected.deviceID)) == expected.deviceIdentifier
        else { throw AudioControllerError.outputChanged }
    }

    #if ACCEPTANCE
    // No physical setter exists in an acceptance build. Tests can observe the
    // exact final property request after reading a real device's capabilities.
    var interceptWrite: ((AudioObjectPropertyAddress, UInt32) -> OSStatus)?
    #endif

    private func write(_ bits: UInt32, to address: inout AudioObjectPropertyAddress,
                       on expected: AudioDeviceSnapshot, operation: String) throws {
        // Checking the property and reading channels can race with a route
        // change, including one that keeps the same physical device ID.
        try validate(expected)
        #if ACCEPTANCE
        let status = interceptWrite?(address, bits) ?? kAudioHardwareIllegalOperationError
        #else
        var value = bits
        let status = AudioObjectSetPropertyData(expected.deviceID, &address, 0, nil,
                                                UInt32(MemoryLayout.size(ofValue: value)), &value)
        #endif
        guard status == noErr else { throw AudioControllerError.coreAudio(operation: operation, status: status) }
    }

    func lower(to requestedVolume: Double, on expected: AudioDeviceSnapshot) throws {
        try validate(expected)
        let deviceID = expected.deviceID
        let metadata = metadataForDevice(deviceID)
        let target = Float32(min(max(requestedVolume, 0), 1))

        var virtualMasterAddress = Self.virtualMasterVolumeAddress
        if isSettable(deviceID: deviceID, address: &virtualMasterAddress) {
            guard let current = readScalar(deviceID: deviceID, address: &virtualMasterAddress) else { throw AudioControllerError.volumeUnavailable }
            guard current > target else { return }
            try write(target.bitPattern, to: &virtualMasterAddress, on: expected, operation: "设置虚拟主音量")
            return
        }

        var masterAddress = Self.volumeAddress(element: kAudioObjectPropertyElementMain)
        if isSettable(deviceID: deviceID, address: &masterAddress) {
            guard let current = readScalar(deviceID: deviceID, address: &masterAddress) else { throw AudioControllerError.volumeUnavailable }
            guard current > target else { return }
            try write(target.bitPattern, to: &masterAddress, on: expected, operation: "设置主音量")
            return
        }

        let channels = readableChannelVolumes(
            deviceID: deviceID,
            channelCount: metadata.outputChannelCount
        ).filter { channel, _ in
            var address = Self.volumeAddress(element: channel)
            return isSettable(deviceID: deviceID, address: &address)
        }
        guard !channels.isEmpty, channels.count == Int(metadata.outputChannelCount) else {
            throw AudioControllerError.volumeReadOnly
        }

        // Scale each channel by the same ratio so existing left/right balance is
        // preserved. The loudest channel lands on the requested ceiling.
        let loudest = channels.map { $0.value }.max() ?? 0
        let ratio: Float32 = loudest > 0 ? min(1, target / loudest) : 0
        guard ratio < 1 else { return }
        for (channel, oldVolume) in channels {
            try validate(expected)
            var address = Self.volumeAddress(element: channel)
            guard let current = readScalar(deviceID: deviceID, address: &address) else { throw AudioControllerError.volumeUnavailable }
            let value = min(target, oldVolume * ratio)
            if current <= value { continue }
            try write(value.bitPattern, to: &address, on: expected, operation: "设置声道音量")
        }
    }

    func mute(on expected: AudioDeviceSnapshot) throws {
        try validate(expected)
        let deviceID = expected.deviceID
        let metadata = metadataForDevice(deviceID)
        let muteValue: UInt32 = 1

        var masterAddress = Self.muteAddress(element: kAudioObjectPropertyElementMain)
        if isSettable(deviceID: deviceID, address: &masterAddress) {
            try write(muteValue, to: &masterAddress, on: expected, operation: "设置静音")
            return
        }

        guard metadata.outputChannelCount > 0 else { throw AudioControllerError.muteReadOnly }
        for channel in UInt32(1)...metadata.outputChannelCount {
            try validate(expected)
            var address = Self.muteAddress(element: channel)
            guard isSettable(deviceID: deviceID, address: &address) else { throw AudioControllerError.muteReadOnly }
            try write(muteValue, to: &address, on: expected, operation: "设置声道静音")
        }
    }

    private func defaultOutputDevice() throws -> AudioObjectID {
        var address = Self.defaultOutputAddress
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr else {
            throw AudioControllerError.coreAudio(operation: "读取默认输出设备", status: status)
        }
        guard size == MemoryLayout<AudioObjectID>.size, deviceID != AudioObjectID(kAudioObjectUnknown) else {
            throw AudioControllerError.noOutputDevice
        }
        return deviceID
    }

    private func currentVolume(deviceID: AudioObjectID, channelCount: UInt32) throws -> Double {
        var virtualMasterAddress = Self.virtualMasterVolumeAddress
        if let value = readScalar(deviceID: deviceID, address: &virtualMasterAddress) {
            return Double(value)
        }

        var masterAddress = Self.volumeAddress(element: kAudioObjectPropertyElementMain)
        if let value = readScalar(deviceID: deviceID, address: &masterAddress) {
            return Double(value)
        }

        let channelVolumes = readableChannelVolumes(
            deviceID: deviceID,
            channelCount: channelCount
        ).map { $0.value }
        guard channelVolumes.count == Int(channelCount), let loudest = channelVolumes.max() else {
            throw AudioControllerError.volumeUnavailable
        }
        return Double(loudest)
    }

    private func readableChannelVolumes(
        deviceID: AudioObjectID,
        channelCount: UInt32
    ) -> [(channel: UInt32, value: Float32)] {
        var volumes: [(channel: UInt32, value: Float32)] = []
        guard channelCount > 0 else { return [] }
        for channel in UInt32(1)...channelCount {
            var address = Self.volumeAddress(element: channel)
            if let value = readScalar(deviceID: deviceID, address: &address) {
                volumes.append((channel, value))
            }
        }
        return volumes
    }

    private func readScalar(
        deviceID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) -> Float32? {
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &size,
            &value
        )
        return status == noErr && size == MemoryLayout<Float32>.size && value.isFinite && (0...1).contains(value) ? value : nil
    }

    private func readUInt32(
        deviceID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) -> UInt32? {
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size == MemoryLayout<UInt32>.size else { return nil }
        var value = UInt32(0)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return status == noErr && size == MemoryLayout<UInt32>.size ? value : nil
    }

    private func currentMute(deviceID: AudioObjectID, channelCount: UInt32) -> Bool? {
        var masterAddress = Self.muteAddress(element: kAudioObjectPropertyElementMain)
        if let value = readUInt32(deviceID: deviceID, address: &masterAddress) {
            return value != 0
        }
        guard channelCount > 0 else { return nil }
        var values: [UInt32] = []
        for channel in UInt32(1)...channelCount {
            var address = Self.muteAddress(element: channel)
            if let value = readUInt32(deviceID: deviceID, address: &address) {
                values.append(value)
            }
        }
        guard !values.isEmpty, values.count == Int(channelCount) else { return nil }
        return values.allSatisfy { $0 != 0 }
    }

    private func hasWritableVolume(deviceID: AudioObjectID, channelCount: UInt32) -> Bool {
        var virtualMasterAddress = Self.virtualMasterVolumeAddress
        if isSettable(deviceID: deviceID, address: &virtualMasterAddress) { return true }

        var masterAddress = Self.volumeAddress(element: kAudioObjectPropertyElementMain)
        if isSettable(deviceID: deviceID, address: &masterAddress) { return true }

        guard channelCount > 0 else { return false }
        return (UInt32(1)...channelCount).allSatisfy { channel in
            var address = Self.volumeAddress(element: channel)
            return isSettable(deviceID: deviceID, address: &address)
        }
    }

    private func hasWritableMute(deviceID: AudioObjectID, channelCount: UInt32) -> Bool {
        var masterAddress = Self.muteAddress(element: kAudioObjectPropertyElementMain)
        if isSettable(deviceID: deviceID, address: &masterAddress) { return true }
        guard channelCount > 0 else { return false }
        return (UInt32(1)...channelCount).allSatisfy { channel in
            var address = Self.muteAddress(element: channel)
            return isSettable(deviceID: deviceID, address: &address)
        }
    }

    private func isSettable(
        deviceID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) -> Bool {
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var settable = DarwinBoolean(false)
        let status = AudioObjectIsPropertySettable(deviceID, &address, &settable)
        return status == noErr && settable.boolValue
    }

    private func stringProperty(_ selector: AudioObjectPropertySelector, on deviceID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: name))
        let status = withUnsafeMutablePointer(to: &name) { pointer in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value = name?.takeRetainedValue() as String?,
              size == MemoryLayout.size(ofValue: name), !value.isEmpty else { return nil }
        return value
    }

    private func dataSourceIDs(deviceID: AudioObjectID) -> [UInt32] {
        var sourceAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectHasProperty(deviceID, &sourceAddress),
              AudioObjectGetPropertyDataSize(deviceID, &sourceAddress, 0, nil, &size) == noErr else { return [] }
        return AudioRouteProperty.sourceIDs(byteCount: size) { length, buffer in
            AudioObjectGetPropertyData(deviceID, &sourceAddress, 0, nil, &length, buffer)
        }
    }

    private func dataSourceName(_ sourceID: UInt32, deviceID: AudioObjectID) -> String? {
        var nameAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSourceNameForIDCFString,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &nameAddress) else { return nil }
        return AudioRouteProperty.sourceName(sourceID) { size, translation in
            AudioObjectGetPropertyData(deviceID, &nameAddress, 0, nil, &size, &translation)
        }
    }

    private func deviceCategory(deviceID: AudioObjectID, name: String, sources: [UInt32]) -> AudioDeviceCategory {
        let sourceNames = sources.compactMap { dataSourceName($0, deviceID: deviceID) }
        let normalizedName = ([name] + sourceNames).joined(separator: " ").lowercased()
        let headphoneHints = [
            "headphone", "headset", "earphone", "airpods", "earbuds", "buds",
            "耳机", "耳麥", "耳機", "beats", "wh-", "wf-"
        ]
        let looksLikeHeadphones = headphoneHints.contains { normalizedName.contains($0) }
        var transportAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let transport = readUInt32(deviceID: deviceID, address: &transportAddress)

        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            return looksLikeHeadphones ? .wiredHeadphones : .builtInSpeakers
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return looksLikeHeadphones ? .wirelessHeadphones : .externalSpeakers
        case kAudioDeviceTransportTypeAirPlay:
            return .airPlay
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return .display
        case kAudioDeviceTransportTypeUSB:
            return looksLikeHeadphones ? .wiredHeadphones : .usbAudio
        default:
            if looksLikeHeadphones { return .wiredHeadphones }
            if normalizedName.contains("display") || normalizedName.contains("monitor") {
                return .display
            }
            if normalizedName.contains("speaker") || normalizedName.contains("扬声器") {
                return .externalSpeakers
            }
            return .other
        }
    }

    private func outputChannelCount(deviceID: AudioObjectID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<AudioBufferList>.size) else { return 0 }

        let rawPointer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPointer.deallocate() }
        let audioBufferList = rawPointer.bindMemory(to: AudioBufferList.self, capacity: 1)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, audioBufferList) == noErr else {
            return 0
        }

        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        let count = buffers.reduce(UInt32(0)) { $0 + $1.mNumberChannels }
        return min(count, 64)
    }

    private func outputIdentifier(_ deviceID: AudioObjectID, sources: [UInt32]) -> String {
        let base = stringProperty(kAudioDevicePropertyDeviceUID, on: deviceID) ?? "audio-object-\(deviceID)"
        return base + sources.map { "#source-\($0)" }.joined()
    }

    private func metadataForDevice(_ deviceID: AudioObjectID) -> DeviceMetadata {
        // Built-in speakers and a wired jack may share an object. A scalar callback
        // can arrive before the data-source callback, so verify the route here too.
        let sources = dataSourceIDs(deviceID: deviceID)
        let identifier = outputIdentifier(deviceID, sources: sources)
        if let cached = cachedMetadata, cached.deviceID == deviceID, cached.identifier == identifier {
            return cached
        }

        let channelCount = outputChannelCount(deviceID: deviceID)
        let name = stringProperty(kAudioObjectPropertyName, on: deviceID) ?? "未知设备"
        let metadata = DeviceMetadata(
            deviceID: deviceID,
            identifier: identifier,
            name: name,
            category: deviceCategory(deviceID: deviceID, name: name, sources: sources),
            canSetVolume: hasWritableVolume(deviceID: deviceID, channelCount: channelCount),
            canSetMute: hasWritableMute(deviceID: deviceID, channelCount: channelCount),
            outputChannelCount: channelCount
        )
        cachedMetadata = metadata
        return metadata
    }

    private func invalidateDeviceMetadata() {
        cachedMetadata = nil
    }

    private func bindToCurrentDevice() {
        removeDeviceListeners()
        guard let deviceID = try? defaultOutputDevice() else { return }
        observedDeviceID = deviceID

        let block: AudioObjectPropertyListenerBlock = { [weak self] count, addresses in
            guard let self, self.observedDeviceID == deviceID else { return }
            for index in 0..<Int(count) {
                switch addresses[index].mSelector {
                case kAudioDevicePropertyDeviceIsAlive, kAudioDevicePropertyDataSource:
                    self.invalidateDeviceMetadata()
                default:
                    break
                }
            }
            self.handler?()
        }
        deviceListener = block

        let addresses = [
            Self.virtualMasterVolumeAddress,
            Self.volumeAddress(element: kAudioObjectPropertyElementWildcard),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementWildcard
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsAlive,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDataSource,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
        ]

        for var address in addresses {
            let status = AudioObjectAddPropertyListenerBlock(
                deviceID,
                &address,
                listenerQueue,
                block
            )
            if status == noErr {
                observedAddresses.append(address)
            }
        }
    }

    private func removeDeviceListeners() {
        if let block = deviceListener,
           observedDeviceID != AudioObjectID(kAudioObjectUnknown) {
            for var address in observedAddresses {
                AudioObjectRemovePropertyListenerBlock(
                    observedDeviceID,
                    &address,
                    listenerQueue,
                    block
                )
            }
        }
        observedAddresses.removeAll()
        observedDeviceID = AudioObjectID(kAudioObjectUnknown)
        deviceListener = nil
        invalidateDeviceMetadata()
    }

    private static var defaultOutputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func volumeAddress(element: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
    }

    private static func muteAddress(element: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
    }

    private static var virtualMasterVolumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}
