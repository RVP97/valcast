import AppKit
import ApplicationServices
import CoreAudio

/// On-demand safety checks (active audio output and fullscreen windows) using only public APIs.
@MainActor
enum IdleAppSafetyInspector {
    /// Checks whether any running instance of `bundleID` is protected by active audio or fullscreen.
    static func protectionReason(
        forBundleID bundleID: String,
        skipAudio: Bool,
        skipFullscreen: Bool
    ) -> IdleAppProtectionReason? {
        guard skipAudio || skipFullscreen else { return nil }
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard !instances.isEmpty else { return nil }

        if skipAudio {
            let pids = Set(instances.map(\.processIdentifier))
            if isPlayingAudio(pids: pids, bundleID: bundleID) {
                return .playingAudio
            }
        }

        if skipFullscreen, AXIsProcessTrusted() {
            for app in instances where hasFullscreenWindow(pid: app.processIdentifier) {
                return .fullscreenWindow
            }
        }

        return nil
    }

    // MARK: - CoreAudio active output check

    private static func isPlayingAudio(pids: Set<pid_t>, bundleID: String) -> Bool {
        let normalizedBundleID = IdleAppRule.normalizeBundleID(bundleID)
        let processObjects = readAudioProcessObjects()
        guard !processObjects.isEmpty else { return false }

        for objectID in processObjects {
            guard isRunningOutput(processObjectID: objectID) else { continue }
            if let pid = readProcessPID(objectID), pids.contains(pid) {
                return true
            }
            // Electron and browser audio helpers often report the parent app's bundle ID prefix.
            if let audioBundleID = readProcessBundleID(objectID) {
                let normalized = IdleAppRule.normalizeBundleID(audioBundleID)
                if normalized == normalizedBundleID || normalized.hasPrefix(normalizedBundleID + ".") {
                    return true
                }
            }
        }
        return false
    }

    private static func readAudioProcessObjects() -> [AudioObjectID] {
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
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects)
        return status == noErr ? objects : []
    }

    private static func isRunningOutput(processObjectID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(processObjectID, &address) else { return false }
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(processObjectID, &address, 0, nil, &size, &running)
        return status == noErr && running != 0
    }

    private static func readProcessPID(_ processObjectID: AudioObjectID) -> pid_t? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(processObjectID, &address) else { return nil }
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        let status = AudioObjectGetPropertyData(processObjectID, &address, 0, nil, &size, &pid)
        return status == noErr ? pid : nil
    }

    private static func readProcessBundleID(_ processObjectID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(processObjectID, &address) else { return nil }
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(processObjectID, &address, 0, nil, &size, &value)
        guard status == noErr, let cfString = value?.takeRetainedValue() else { return nil }
        return cfString as String
    }

    // MARK: - Accessibility fullscreen check

    private static func hasFullscreenWindow(pid: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)
                == .success,
            let windows = windowsRef as? [AXUIElement]
        else { return false }

        let fullScreenKey = "AXFullScreen" as CFString
        for window in windows {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, fullScreenKey, &value) == .success,
                let isFullScreen = value as? Bool,
                isFullScreen
            {
                return true
            }
        }
        return false
    }
}
