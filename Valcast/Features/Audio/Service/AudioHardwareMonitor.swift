import AudioToolbox
import CoreAudio
import Foundation

/// Event-driven CoreAudio listener for device list, defaults, volume and mute — zero polling.
@MainActor
final class AudioHardwareMonitor {
    var onSnapshotChange: ((_ previous: AudioSnapshot?, _ current: AudioSnapshot) -> Void)?

    private struct AttachedDevice {
        let deviceID: AudioDeviceID
        let addresses: [AudioObjectPropertyAddress]
        let block: AudioObjectPropertyListenerBlock
    }

    private var isRunning = false
    private var generation: UInt64 = 0
    private var pendingReattach = false
    private var systemBlock: AudioObjectPropertyListenerBlock?
    private var systemAddresses: [AudioObjectPropertyAddress] = []
    private var attachedOutput: AttachedDevice?
    private var attachedInput: AttachedDevice?
    private var lastSnapshot: AudioSnapshot?
    private var coalesceTask: Task<Void, Never>?

    isolated deinit {
        stop()
    }

    @discardableResult
    func start() -> AudioSnapshot {
        if isRunning, let lastSnapshot { return lastSnapshot }
        isRunning = true
        generation &+= 1
        let activeGeneration = generation

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.scheduleRefresh(reattachDevices: true, generation: activeGeneration)
            }
        }
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultSystemOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice
        ]
        var installed: [AudioObjectPropertyAddress] = []
        for selector in selectors {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            if AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block) == noErr
            {
                installed.append(address)
            }
        }
        if !installed.isEmpty {
            systemBlock = block
            systemAddresses = installed
        }

        let snapshot = AudioHardwareService.readSnapshot()
        lastSnapshot = snapshot
        reattachActiveDevices(from: snapshot)
        return snapshot
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        generation &+= 1
        pendingReattach = false
        coalesceTask?.cancel()
        coalesceTask = nil
        detach(&attachedOutput)
        detach(&attachedInput)
        if let block = systemBlock {
            for var address in systemAddresses {
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
            }
            systemBlock = nil
            systemAddresses = []
        }
        lastSnapshot = nil
    }

    func refreshNow() {
        guard isRunning else { return }
        pendingReattach = false
        coalesceTask?.cancel()
        coalesceTask = nil
        performRefresh(reattachDevices: true)
    }

    private func scheduleRefresh(reattachDevices: Bool, generation expectedGeneration: UInt64) {
        guard isRunning, generation == expectedGeneration else { return }
        pendingReattach = pendingReattach || reattachDevices
        coalesceTask?.cancel()
        coalesceTask = Task { [weak self] in
            // Coalesce bursty Bluetooth/USB connect callbacks without polling.
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled, let self, self.isRunning, self.generation == expectedGeneration
            else { return }
            let shouldReattach = self.pendingReattach
            self.pendingReattach = false
            self.coalesceTask = nil
            self.performRefresh(reattachDevices: shouldReattach)
        }
    }

    private func performRefresh(reattachDevices: Bool) {
        let previous = lastSnapshot
        let current = AudioHardwareService.readSnapshot()
        lastSnapshot = current
        if reattachDevices {
            reattachActiveDevices(from: current)
        }
        guard previous != current else { return }
        onSnapshotChange?(previous, current)
    }

    private func reattachActiveDevices(from snapshot: AudioSnapshot) {
        let outputID = snapshot.defaultOutput?.hardwareID ?? AudioDeviceID(kAudioObjectUnknown)
        let inputID = snapshot.defaultInput?.hardwareID ?? AudioDeviceID(kAudioObjectUnknown)

        if attachedOutput?.deviceID != outputID {
            detach(&attachedOutput)
            attachedOutput = attach(deviceID: outputID, scope: kAudioDevicePropertyScopeOutput)
        }
        if attachedInput?.deviceID != inputID {
            detach(&attachedInput)
            attachedInput = attach(deviceID: inputID, scope: kAudioDevicePropertyScopeInput)
        }
    }

    private func attach(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> AttachedDevice? {
        guard deviceID != kAudioObjectUnknown else { return nil }
        let activeGeneration = generation
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.scheduleRefresh(reattachDevices: false, generation: activeGeneration)
            }
        }
        let candidates: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: scope,
                mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: 1),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: 1)
        ]
        var installed: [AudioObjectPropertyAddress] = []
        for var address in candidates where AudioObjectHasProperty(deviceID, &address) {
            if AudioObjectAddPropertyListenerBlock(deviceID, &address, DispatchQueue.main, block) == noErr
            {
                installed.append(address)
            }
        }
        guard !installed.isEmpty else { return nil }
        return AttachedDevice(deviceID: deviceID, addresses: installed, block: block)
    }

    private func detach(_ attached: inout AttachedDevice?) {
        guard let existing = attached else { return }
        for var address in existing.addresses {
            AudioObjectRemovePropertyListenerBlock(
                existing.deviceID, &address, DispatchQueue.main, existing.block)
        }
        attached = nil
    }
}
