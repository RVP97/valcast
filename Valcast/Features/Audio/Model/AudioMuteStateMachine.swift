import Foundation

/// Pure state machine for hardware mic mute, gain-zero fallback mute, push modes and quit restore.
struct AudioMuteStateMachine: Equatable, Sendable {
    struct PersistedState: Codable, Equatable, Sendable {
        var savedInputGains: [String: Double]
        var mutedByAppUIDs: Set<String>

        var isEmpty: Bool { savedInputGains.isEmpty && mutedByAppUIDs.isEmpty }
    }

    enum Action: Equatable, Sendable {
        case setHardwareMute(deviceUID: String, muted: Bool)
        case setFallbackGain(deviceUID: String, gain: Double, isMuted: Bool)
        case unsupported
    }

    static let mutedGainThreshold: Double = 0.005
    static let defaultRestoreGain: Double = 0.75

    private(set) var savedInputGains: [String: Double] = [:]
    private(set) var mutedByAppUIDs: Set<String> = []
    private(set) var isPushSessionActive = false

    func effectiveInputMuted(for device: AudioDevice) -> Bool {
        if device.hasInputMuteControl {
            return device.isInputMuted
        }
        if let volume = device.inputVolume {
            return volume <= Self.mutedGainThreshold
        }
        return false
    }

    mutating func observeExternalState(for device: AudioDevice) {
        if !effectiveInputMuted(for: device) {
            mutedByAppUIDs.remove(device.id)
            if let gain = device.inputVolume, gain > Self.mutedGainThreshold {
                savedInputGains[device.id] = gain
            }
        }
    }

    mutating func planToggle(for device: AudioDevice, byApp: Bool = true) -> Action {
        let targetMuted = !effectiveInputMuted(for: device)
        return planTransition(for: device, targetMuted: targetMuted, byApp: byApp)
    }

    mutating func planTransition(
        for device: AudioDevice, targetMuted: Bool, byApp: Bool = true
    ) -> Action {
        if device.hasInputMuteControl {
            recordOwnership(deviceUID: device.id, targetMuted: targetMuted, byApp: byApp)
            return .setHardwareMute(deviceUID: device.id, muted: targetMuted)
        }
        guard device.canFallbackInputMute else {
            return .unsupported
        }
        if targetMuted {
            if let current = device.inputVolume, current > Self.mutedGainThreshold {
                savedInputGains[device.id] = current
            }
            recordOwnership(deviceUID: device.id, targetMuted: true, byApp: byApp)
            return .setFallbackGain(deviceUID: device.id, gain: 0, isMuted: true)
        }
        let restored = restoreGain(for: device.id)
        recordOwnership(deviceUID: device.id, targetMuted: false, byApp: byApp)
        return .setFallbackGain(deviceUID: device.id, gain: restored, isMuted: false)
    }

    mutating func planPushPress(for device: AudioDevice, mode: AudioMicMuteMode) -> Action? {
        switch mode {
        case .toggle:
            return planToggle(for: device, byApp: true)
        case .pushToTalk:
            guard !isPushSessionActive else { return nil }
            isPushSessionActive = true
            return planTransition(for: device, targetMuted: false, byApp: true)
        case .pushToMute:
            guard !isPushSessionActive else { return nil }
            isPushSessionActive = true
            return planTransition(for: device, targetMuted: true, byApp: true)
        }
    }

    mutating func planPushRelease(for device: AudioDevice, mode: AudioMicMuteMode) -> Action? {
        guard isPushSessionActive else { return nil }
        isPushSessionActive = false
        switch mode {
        case .toggle:
            return nil
        case .pushToTalk:
            return planTransition(for: device, targetMuted: true, byApp: true)
        case .pushToMute:
            return planTransition(for: device, targetMuted: false, byApp: true)
        }
    }

    mutating func planQuitRestore(
        for device: AudioDevice?, unmuteOnQuit: Bool
    ) -> Action? {
        isPushSessionActive = false
        guard unmuteOnQuit, let device, mutedByAppUIDs.contains(device.id),
            effectiveInputMuted(for: device)
        else { return nil }
        return planTransition(for: device, targetMuted: false, byApp: false)
    }

    var persistedState: PersistedState {
        PersistedState(savedInputGains: savedInputGains, mutedByAppUIDs: mutedByAppUIDs)
    }

    mutating func restore(_ state: PersistedState) {
        savedInputGains = state.savedInputGains
        mutedByAppUIDs = state.mutedByAppUIDs
    }

    mutating func reset() {
        savedInputGains.removeAll()
        mutedByAppUIDs.removeAll()
        isPushSessionActive = false
    }

    private func restoreGain(for deviceUID: String) -> Double {
        if let saved = savedInputGains[deviceUID], saved > Self.mutedGainThreshold {
            return min(max(saved, 0.1), 1.0)
        }
        return Self.defaultRestoreGain
    }

    private mutating func recordOwnership(deviceUID: String, targetMuted: Bool, byApp: Bool) {
        if targetMuted, byApp {
            mutedByAppUIDs.insert(deviceUID)
        } else if !targetMuted {
            mutedByAppUIDs.remove(deviceUID)
        }
    }
}
