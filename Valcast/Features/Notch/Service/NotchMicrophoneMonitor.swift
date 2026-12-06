import CoreAudio
import Foundation

/// Reports which apps record from any input through Core Audio property listeners; no polling.
@MainActor
final class NotchMicrophoneMonitor {
    var onChange: (([String]) -> Void)?

    private(set) var users: [String] = []

    private var isRunning = false
    private var generation: UInt64 = 0
    private var refreshQueued = false
    private var listener: AudioObjectPropertyListenerBlock?
    private var observedProcessIDs: Set<AudioObjectID> = []
    private var observedInputDevice: AudioObjectID = kAudioObjectUnknown
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private let ownBundleID = Bundle.main.bundleIdentifier

    private static let systemAddresses = [
        address(kAudioHardwarePropertyProcessObjectList),
        address(kAudioHardwarePropertyDefaultInputDevice)
    ]
    private static let processInputAddress = address(kAudioProcessPropertyIsRunningInput)
    private static let deviceRunningAddress = address(kAudioDevicePropertyDeviceIsRunningSomewhere)

    isolated deinit {
        stop()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        generation &+= 1
        let activeGeneration = generation
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.queueRefresh(generation: activeGeneration) }
        }
        listener = block
        for var address in Self.systemAddresses {
            AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
        }
        refresh()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        generation &+= 1
        if let block = listener {
            for var address in Self.systemAddresses {
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
            }
            for id in observedProcessIDs {
                Self.removeListener(id, Self.processInputAddress, block)
            }
            if observedInputDevice != kAudioObjectUnknown {
                Self.removeListener(observedInputDevice, Self.deviceRunningAddress, block)
            }
        }
        listener = nil
        observedProcessIDs = []
        observedInputDevice = kAudioObjectUnknown
        users = []
    }

    /// A call starting fires several HAL notifications at once; they collapse into one read.
    private func queueRefresh(generation expected: UInt64) {
        guard isRunning, generation == expected, !refreshQueued else { return }
        refreshQueued = true
        Task { @MainActor [weak self] in
            guard let self, self.isRunning, self.generation == expected else { return }
            self.refreshQueued = false
            self.refresh()
        }
    }

    private func refresh() {
        guard isRunning else { return }
        let system = AudioHardwareSystem.shared
        let objects = (try? system.processes) ?? []
        let processes = objects.compactMap { object -> NotchAudioInputProcess? in
            guard let pid = try? object.pid else { return nil }
            return NotchAudioInputProcess(
                pid: pid, bundleID: try? object.bundleID,
                isRunningInput: (try? object.isRunningInput) ?? false)
        }
        reconcileProcessListeners(Set(objects.map(\.id)))
        let inputDevice = (try? system.defaultInputDevice)?.id ?? kAudioObjectUnknown
        reconcileDeviceListener(inputDevice)
        let next = NotchMicrophonePolicy.users(
            processes: processes,
            deviceRunningSomewhere: Self.isRunningSomewhere(inputDevice),
            ownPID: ownPID,
            ownBundleID: ownBundleID)
        guard next != users else { return }
        users = next
        onChange?(next)
    }

    private func reconcileProcessListeners(_ ids: Set<AudioObjectID>) {
        guard let block = listener else { return }
        for id in observedProcessIDs.subtracting(ids) {
            Self.removeListener(id, Self.processInputAddress, block)
        }
        for id in ids.subtracting(observedProcessIDs) {
            var address = Self.processInputAddress
            AudioObjectAddPropertyListenerBlock(id, &address, DispatchQueue.main, block)
        }
        observedProcessIDs = ids
    }

    private func reconcileDeviceListener(_ device: AudioObjectID) {
        guard let block = listener, device != observedInputDevice else { return }
        if observedInputDevice != kAudioObjectUnknown {
            Self.removeListener(observedInputDevice, Self.deviceRunningAddress, block)
        }
        if device != kAudioObjectUnknown {
            var address = Self.deviceRunningAddress
            AudioObjectAddPropertyListenerBlock(device, &address, DispatchQueue.main, block)
        }
        observedInputDevice = device
    }

    private static func isRunningSomewhere(_ device: AudioObjectID) -> Bool {
        guard device != kAudioObjectUnknown else { return false }
        var address = deviceRunningAddress
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running)
        return status == noErr && running != 0
    }

    private static func removeListener(
        _ id: AudioObjectID, _ address: AudioObjectPropertyAddress,
        _ block: @escaping AudioObjectPropertyListenerBlock
    ) {
        var address = address
        AudioObjectRemovePropertyListenerBlock(id, &address, DispatchQueue.main, block)
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    }
}
