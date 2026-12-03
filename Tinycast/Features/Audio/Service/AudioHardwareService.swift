import AppKit
import AudioToolbox
import CoreAudio
import Foundation

/// Stateless 100% public CoreAudio & AudioToolbox operations for audio devices, volume and mute.
enum AudioHardwareService {
    static func readSnapshot() -> AudioSnapshot {
        let ids = readDeviceIDs()
        let defaultOutputID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
        let defaultAlertID = readDefaultDeviceID(
            selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
        let defaultInputID = readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice)

        var devices: [AudioDevice] = []
        devices.reserveCapacity(ids.count)
        var defaultOutputUID: String?
        var defaultAlertUID: String?
        var defaultInputUID: String?

        for id in ids {
            guard let device = readDevice(id) else { continue }
            devices.append(device)
            if id == defaultOutputID { defaultOutputUID = device.id }
            if id == defaultAlertID { defaultAlertUID = device.id }
            if id == defaultInputID { defaultInputUID = device.id }
        }

        return AudioSnapshot(
            devices: devices,
            defaultOutputUID: defaultOutputUID,
            defaultSystemAlertUID: defaultAlertUID,
            defaultInputUID: defaultInputUID)
    }

    static func readDefaultDeviceID(selector: AudioObjectPropertySelector) -> AudioDeviceID {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr ? device : AudioDeviceID(kAudioObjectUnknown)
    }

    @discardableResult
    static func setDefaultDevice(_ hardwareID: AudioDeviceID, direction: AudioDirection) -> Bool {
        let selector: AudioObjectPropertySelector
        switch direction {
        case .output: selector = kAudioHardwarePropertyDefaultOutputDevice
        case .systemAlert: selector = kAudioHardwarePropertyDefaultSystemOutputDevice
        case .input: selector = kAudioHardwarePropertyDefaultInputDevice
        }
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value = hardwareID
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &value)
        return status == noErr
    }

    @discardableResult
    static func setVolume(_ level: Double, for hardwareID: AudioDeviceID, scope: AudioObjectPropertyScope)
        -> Bool
    {
        var scalar = Float32(min(max(level, 0), 1))
        let size = UInt32(MemoryLayout<Float32>.size)

        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        if isSettable(objectID: hardwareID, address: &virtualAddress) {
            return AudioObjectSetPropertyData(hardwareID, &virtualAddress, 0, nil, size, &scalar) == noErr
        }

        var mainAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        if isSettable(objectID: hardwareID, address: &mainAddress) {
            return AudioObjectSetPropertyData(hardwareID, &mainAddress, 0, nil, size, &scalar) == noErr
        }

        let channels = max(channelCount(device: hardwareID, scope: scope), 2)
        var succeeded = false
        for channel in 1...channels {
            var chAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: AudioObjectPropertyElement(channel))
            if isSettable(objectID: hardwareID, address: &chAddress) {
                if AudioObjectSetPropertyData(hardwareID, &chAddress, 0, nil, size, &scalar) == noErr {
                    succeeded = true
                }
            }
        }
        return succeeded
    }

    @discardableResult
    static func setMute(_ muted: Bool, for hardwareID: AudioDeviceID, scope: AudioObjectPropertyScope)
        -> Bool
    {
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)

        var mainAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        if isSettable(objectID: hardwareID, address: &mainAddress) {
            return AudioObjectSetPropertyData(hardwareID, &mainAddress, 0, nil, size, &value) == noErr
        }

        let channels = channelCount(device: hardwareID, scope: scope)
        guard channels > 0 else { return false }
        var addresses: [AudioObjectPropertyAddress] = []
        addresses.reserveCapacity(channels)
        for channel in 1...channels {
            var chAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: AudioObjectPropertyElement(channel))
            guard isSettable(objectID: hardwareID, address: &chAddress) else { return false }
            addresses.append(chAddress)
        }
        for var chAddress in addresses {
            guard AudioObjectSetPropertyData(hardwareID, &chAddress, 0, nil, size, &value) == noErr
            else { return false }
        }
        return true
    }

    @MainActor
    static func playMuteCue(muted: Bool) {
        let soundName = NSSound.Name(muted ? "Tink" : "Pop")
        guard let sound = NSSound(named: soundName)?.copy() as? NSSound else { return }
        sound.volume = 0.25
        sound.play()
    }

    // MARK: - Reading

    private static func readDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard
            AudioObjectGetPropertyDataSize(
                AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
            size > 0
        else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = Array(repeating: AudioDeviceID(kAudioObjectUnknown), count: count)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids)
        return status == noErr ? ids : []
    }

    private static func readDevice(_ id: AudioDeviceID) -> AudioDevice? {
        guard let uid = readStringProperty(objectID: id, selector: kAudioDevicePropertyDeviceUID),
            !uid.isEmpty
        else { return nil }
        let name = readStringProperty(objectID: id, selector: kAudioObjectPropertyName) ?? uid
        let manufacturer =
            readStringProperty(objectID: id, selector: kAudioObjectPropertyManufacturer) ?? ""
        let outChannels = channelCount(device: id, scope: kAudioDevicePropertyScopeOutput)
        let inChannels = channelCount(device: id, scope: kAudioDevicePropertyScopeInput)
        guard outChannels > 0 || inChannels > 0 else { return nil }

        let transportRaw = readUInt32Property(objectID: id, selector: kAudioDevicePropertyTransportType) ?? 0
        let transport = AudioTransportType.fromCoreAudioRaw(transportRaw)

        let outputVolume =
            outChannels > 0 ? readVolume(device: id, scope: kAudioDevicePropertyScopeOutput) : nil
        let outputMute =
            outChannels > 0
            ? readMuteInfo(device: id, scope: kAudioDevicePropertyScopeOutput)
            : (muted: false, settable: false)

        let inputVolume =
            inChannels > 0 ? readVolume(device: id, scope: kAudioDevicePropertyScopeInput) : nil
        let inputMute =
            inChannels > 0
            ? readMuteInfo(device: id, scope: kAudioDevicePropertyScopeInput)
            : (muted: false, settable: false)

        let sampleRate = readDoubleProperty(
            objectID: id, selector: kAudioDevicePropertyNominalSampleRate)

        return AudioDevice(
            id: uid,
            hardwareID: id,
            name: name,
            manufacturer: manufacturer,
            transport: transport,
            hasOutput: outChannels > 0,
            hasInput: inChannels > 0,
            outputVolume: outputVolume,
            isOutputMuted: outputMute.muted,
            hasOutputMuteControl: outputMute.settable,
            inputVolume: inputVolume,
            isInputMuted: inputMute.muted,
            hasInputMuteControl: inputMute.settable,
            sampleRate: sampleRate)
    }

    private static func channelCount(device: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0
        else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else {
            return 0
        }
        let bufferList = UnsafeMutableAudioBufferListPointer(
            raw.assumingMemoryBound(to: AudioBufferList.self))
        return bufferList.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func readVolume(device: AudioDeviceID, scope: AudioObjectPropertyScope) -> Double? {
        if let virtual = readFloatProperty(
            objectID: device,
            selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: scope,
            element: kAudioObjectPropertyElementMain)
        {
            return Double(min(max(virtual, 0), 1))
        }
        if let main = readFloatProperty(
            objectID: device,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: kAudioObjectPropertyElementMain)
        {
            return Double(min(max(main, 0), 1))
        }
        if let ch1 = readFloatProperty(
            objectID: device,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: 1)
        {
            return Double(min(max(ch1, 0), 1))
        }
        return nil
    }

    private static func readMuteInfo(
        device: AudioDeviceID, scope: AudioObjectPropertyScope
    ) -> (muted: Bool, settable: Bool) {
        var mainAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(device, &mainAddress) {
            let value = readUInt32Property(objectID: device, address: &mainAddress) ?? 0
            return (value != 0, isSettable(objectID: device, address: &mainAddress))
        }
        let channels = channelCount(device: device, scope: scope)
        guard channels > 0 else { return (false, false) }
        var allMuted = true
        var allSettable = true
        for channel in 1...channels {
            var chAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: AudioObjectPropertyElement(channel))
            guard AudioObjectHasProperty(device, &chAddress) else {
                return (false, false)
            }
            let value = readUInt32Property(objectID: device, address: &chAddress) ?? 0
            if value == 0 { allMuted = false }
            if !isSettable(objectID: device, address: &chAddress) { allSettable = false }
        }
        return (allMuted, allSettable)
    }

    private static func isSettable(
        objectID: AudioObjectID, address: inout AudioObjectPropertyAddress
    ) -> Bool {
        guard AudioObjectHasProperty(objectID, &address) else { return false }
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(objectID, &address, &settable) == noErr
            && settable.boolValue
    }

    private static func readStringProperty(
        objectID: AudioObjectID, selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(objectID, &address) else { return nil }
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
        guard status == noErr, let cfString = value?.takeRetainedValue() else { return nil }
        return cfString as String
    }

    private static func readUInt32Property(
        objectID: AudioObjectID, selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(objectID, &address) else { return nil }
        return readUInt32Property(objectID: objectID, address: &address)
    }

    private static func readUInt32Property(
        objectID: AudioObjectID, address: inout AudioObjectPropertyAddress
    ) -> UInt32? {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func readFloatProperty(
        objectID: AudioObjectID, selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope, element: AudioObjectPropertyElement
    ) -> Float32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element)
        guard AudioObjectHasProperty(objectID, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func readDoubleProperty(
        objectID: AudioObjectID, selector: AudioObjectPropertySelector
    ) -> Double? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(objectID, &address) else { return nil }
        var value: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
        return status == noErr ? Double(value) : nil
    }
}
