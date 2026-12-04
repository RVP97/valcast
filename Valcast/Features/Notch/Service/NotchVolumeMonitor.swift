import AudioToolbox
import CoreAudio
import Foundation

/// Event-driven CoreAudio output volume and mute monitor; attaches zero polling timers.
@MainActor
final class NotchVolumeMonitor {
    var onChange: ((Double, Bool) -> Void)?

    private var isRunning = false
    private var generation: UInt64 = 0
    private var defaultDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var systemListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var observedDeviceAddresses: [AudioObjectPropertyAddress] = []
    private var lastLevel: Double?
    private var lastMuted: Bool?

    isolated deinit {
        stop()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        generation &+= 1
        let activeGeneration = generation

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.reattachDefaultDevice(notifyChange: false, generation: activeGeneration)
            }
        }
        if AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block) == noErr
        {
            systemListener = block
        }
        reattachDefaultDevice(notifyChange: false, generation: activeGeneration)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        generation &+= 1
        detachDeviceListeners()
        if let block = systemListener {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
            systemListener = nil
        }
        lastLevel = nil
        lastMuted = nil
    }

    private func reattachDefaultDevice(notifyChange: Bool, generation expectedGeneration: UInt64) {
        guard isRunning, generation == expectedGeneration else { return }
        detachDeviceListeners()
        let device = Self.readDefaultOutputDevice()
        defaultDeviceID = device
        guard device != kAudioObjectUnknown else { return }

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.handleDeviceChange(generation: expectedGeneration) }
        }
        let candidates: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 1),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain)
        ]
        var installed: [AudioObjectPropertyAddress] = []
        for var address in candidates where AudioObjectHasProperty(device, &address) {
            if AudioObjectAddPropertyListenerBlock(device, &address, DispatchQueue.main, block)
                == noErr
            {
                installed.append(address)
            }
        }
        if !installed.isEmpty {
            deviceListener = block
            observedDeviceAddresses = installed
        }

        if let reading = Self.readVolumeAndMute(for: device) {
            if notifyChange {
                publishIfChanged(level: reading.level, isMuted: reading.isMuted)
            } else {
                lastLevel = reading.level
                lastMuted = reading.isMuted
            }
        }
    }

    private func detachDeviceListeners() {
        guard defaultDeviceID != kAudioObjectUnknown, let block = deviceListener else {
            deviceListener = nil
            observedDeviceAddresses = []
            defaultDeviceID = kAudioObjectUnknown
            return
        }
        for var address in observedDeviceAddresses {
            AudioObjectRemovePropertyListenerBlock(
                defaultDeviceID, &address, DispatchQueue.main, block)
        }
        deviceListener = nil
        observedDeviceAddresses = []
        defaultDeviceID = kAudioObjectUnknown
    }

    private func handleDeviceChange(generation expectedGeneration: UInt64) {
        guard isRunning, generation == expectedGeneration, defaultDeviceID != kAudioObjectUnknown,
            let reading = Self.readVolumeAndMute(for: defaultDeviceID)
        else { return }
        publishIfChanged(level: reading.level, isMuted: reading.isMuted)
    }

    private func publishIfChanged(level: Double, isMuted: Bool) {
        let levelMoved = lastLevel.map { abs($0 - level) >= 0.004 } ?? true
        let muteMoved = lastMuted.map { $0 != isMuted } ?? true
        guard levelMoved || muteMoved else { return }
        lastLevel = level
        lastMuted = isMuted
        onChange?(level, isMuted)
    }

    private static func readDefaultOutputDevice() -> AudioDeviceID {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr ? device : AudioDeviceID(kAudioObjectUnknown)
    }

    private static func readVolumeAndMute(
        for device: AudioDeviceID
    ) -> (level: Double, isMuted: Bool)? {
        let volume =
            readFloatProperty(
                device: device,
                selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                element: kAudioObjectPropertyElementMain)
            ?? readFloatProperty(
                device: device,
                selector: kAudioDevicePropertyVolumeScalar,
                element: 1)
        guard let volume else { return nil }
        let muted = readUInt32Property(
            device: device,
            selector: kAudioDevicePropertyMute,
            element: kAudioObjectPropertyElementMain) == 1
        return (min(1, max(0, Double(volume))), muted)
    }

    private static func readFloatProperty(
        device: AudioDeviceID,
        selector: AudioObjectPropertySelector,
        element: AudioObjectPropertyElement
    ) -> Float32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value
    }

    private static func readUInt32Property(
        device: AudioDeviceID,
        selector: AudioObjectPropertySelector,
        element: AudioObjectPropertyElement
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value
    }
}
