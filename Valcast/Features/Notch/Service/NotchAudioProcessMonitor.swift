import CoreAudio
import Foundation

/// Watches which processes play audio and where the default output goes; no polling.
@MainActor
final class NotchAudioProcessMonitor {
    var onChange: (() -> Void)?

    private(set) var processes: [NotchAudioProcess] = []
    private(set) var outputDeviceUID: String?

    private var isRunning = false
    private var generation: UInt64 = 0
    private var refreshQueued = false
    private var systemListener: AudioObjectPropertyListenerBlock?
    private var processListener: AudioObjectPropertyListenerBlock?
    private var observedProcessIDs: Set<AudioObjectID> = []

    private static let systemAddresses = [
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain),
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    ]

    private static let runningOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioProcessPropertyIsRunningOutput,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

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
        systemListener = block
        processListener = block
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
        if let block = systemListener {
            for var address in Self.systemAddresses {
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
            }
        }
        if let block = processListener {
            for id in observedProcessIDs { removeProcessListener(id, block: block) }
        }
        systemListener = nil
        processListener = nil
        observedProcessIDs = []
        processes = []
        outputDeviceUID = nil
    }

    /// Coalesces a burst of HAL notifications, as an app launch fires several, into one read.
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
        var next: [NotchAudioProcess] = []
        next.reserveCapacity(objects.count)
        for object in objects {
            guard let bundleID = try? object.bundleID, let pid = try? object.pid else { continue }
            next.append(
                NotchAudioProcess(
                    objectID: object.id, pid: pid, bundleID: bundleID,
                    isRunningOutput: (try? object.isRunningOutput) ?? false))
        }
        reconcileProcessListeners(Set(objects.map(\.id)))
        let uid = try? system.defaultOutputDevice?.uid
        guard next != processes || uid != outputDeviceUID else { return }
        processes = next
        outputDeviceUID = uid
        onChange?()
    }

    private func reconcileProcessListeners(_ ids: Set<AudioObjectID>) {
        guard let block = processListener else { return }
        for id in observedProcessIDs.subtracting(ids) { removeProcessListener(id, block: block) }
        for id in ids.subtracting(observedProcessIDs) {
            var address = Self.runningOutputAddress
            AudioObjectAddPropertyListenerBlock(id, &address, DispatchQueue.main, block)
        }
        observedProcessIDs = ids
    }

    private func removeProcessListener(_ id: AudioObjectID, block: @escaping AudioObjectPropertyListenerBlock) {
        var address = Self.runningOutputAddress
        AudioObjectRemovePropertyListenerBlock(id, &address, DispatchQueue.main, block)
    }
}
