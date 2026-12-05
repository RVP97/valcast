import AppKit
import CoreAudio

/// Watches CoreAudio's active output process list so browser and app audio appears in the Notch with zero idle polling.
@MainActor
final class NotchAudioProcessMonitor {
    struct ActiveProcess: Equatable, Sendable {
        let bundleID: String
        let pid: pid_t
        let appName: String
    }

    var onChange: (([ActiveProcess]) -> Void)?

    private var isStarted = false
    private var processListListener: AudioObjectPropertyListenerBlock?
    private var watchedProcessObjects: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var lastReported: [ActiveProcess] = []

    deinit {
        // Explicit stop() is always called from NotchNowPlayingService.stop(); guard in case of abrupt dealloc.
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        installProcessListListener()
        reconcileWatchedProcesses(notifyIfChanged: true)
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        removeProcessListListener()
        removeAllProcessListeners()
        lastReported = []
    }

    func activeOutputProcesses() -> [ActiveProcess] {
        readActiveProcesses()
    }

    private func installProcessListListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.reconcileWatchedProcesses(notifyIfChanged: true)
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
        if status == noErr {
            processListListener = block
        }
    }

    private func removeProcessListListener() {
        guard let listener = processListListener else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, listener)
        processListListener = nil
    }

    private func reconcileWatchedProcesses(notifyIfChanged: Bool) {
        guard isStarted else { return }
        let currentObjects = Set(readProcessObjectIDs())

        for (objectID, listener) in watchedProcessObjects where !currentObjects.contains(objectID) {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListenerBlock(objectID, &address, DispatchQueue.main, listener)
            watchedProcessObjects.removeValue(forKey: objectID)
        }

        for objectID in currentObjects where watchedProcessObjects[objectID] == nil {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.emitCurrentActiveIfChanged()
                }
            }
            if AudioObjectAddPropertyListenerBlock(objectID, &address, DispatchQueue.main, block)
                == noErr
            {
                watchedProcessObjects[objectID] = block
            }
        }

        if notifyIfChanged {
            emitCurrentActiveIfChanged()
        }
    }

    private func removeAllProcessListeners() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        for (objectID, listener) in watchedProcessObjects {
            AudioObjectRemovePropertyListenerBlock(objectID, &address, DispatchQueue.main, listener)
        }
        watchedProcessObjects.removeAll()
    }

    private func emitCurrentActiveIfChanged() {
        guard isStarted else { return }
        let active = readActiveProcesses()
        guard active != lastReported else { return }
        lastReported = active
        onChange?(active)
    }

    private func readProcessObjectIDs() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard
            AudioObjectGetPropertyDataSize(
                AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
            size > 0
        else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects) == noErr
        else { return [] }
        return objects
    }

    private func readActiveProcesses() -> [ActiveProcess] {
        var seenBundleIDs: Set<String> = []
        var active: [ActiveProcess] = []
        for objectID in readProcessObjectIDs() {
            guard isRunningOutput(objectID) else { continue }
            let rawBundleID = bundleID(of: objectID)
            let pid = processID(of: objectID)
            let resolvedBundleID =
                rawBundleID.flatMap(NotchBrowserMedia.normalizeAudioBundleID)
                ?? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.flatMap(
                    NotchBrowserMedia.normalizeAudioBundleID)
            guard let normalized = resolvedBundleID, !seenBundleIDs.contains(normalized) else {
                continue
            }
            seenBundleIDs.insert(normalized)
            let runningApp =
                NSRunningApplication.runningApplications(withBundleIdentifier: normalized).first
                ?? NSRunningApplication(processIdentifier: pid)
            let appName = runningApp?.localizedName ?? normalized
            active.append(
                ActiveProcess(
                    bundleID: normalized,
                    pid: runningApp?.processIdentifier ?? pid,
                    appName: appName))
        }
        return active
    }

    private func isRunningOutput(_ objectID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &running) == noErr
        else { return false }
        return running != 0
    }

    private func processID(of objectID: AudioObjectID) -> pid_t {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &pid) == noErr
        else { return 0 }
        return pid
    }

    private func bundleID(of objectID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr,
            let cfString = value?.takeRetainedValue()
        else { return nil }
        return cfString as String
    }
}
