import Foundation

struct AudioPriorityRules: Equatable, Sendable {
    var outputPriorityUIDs: [String] = []
    var inputPriorityUIDs: [String] = []
    var autoSwitchOutput = false
    var autoSwitchInput = false
    var preventBluetoothMicHijack = true
    var pinSystemAlertsToBuiltIn = false
    var pinnedSystemAlertUID: String?
    var hiddenDeviceUIDs: Set<String> = []
}

struct AudioPriorityDecision: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case preferredOutput(deviceName: String)
        case preferredInput(deviceName: String)
        case preventedBluetoothMicHijack(restoredName: String, blockedName: String)
        case pinnedSystemAlerts(deviceName: String)
    }

    let newDefaultOutputUID: String?
    let newDefaultInputUID: String?
    let newSystemAlertUID: String?
    let reasons: [Reason]

    var isEmpty: Bool {
        newDefaultOutputUID == nil && newDefaultInputUID == nil && newSystemAlertUID == nil
    }

    static let none = AudioPriorityDecision(
        newDefaultOutputUID: nil, newDefaultInputUID: nil, newSystemAlertUID: nil, reasons: [])
}

/// Evaluates audio routing rules on topology changes while respecting manual overrides.
enum AudioPriorityPolicy {
    static func evaluate(
        previous: AudioSnapshot?, current: AudioSnapshot, rules: AudioPriorityRules
    ) -> AudioPriorityDecision {
        let previousUIDs = Set(previous?.devices.map(\.id) ?? [])
        let currentUIDs = Set(current.devices.map(\.id))
        let topologyChanged = previous == nil || previousUIDs != currentUIDs
        let addedUIDs = currentUIDs.subtracting(previousUIDs)

        var newOutputUID: String?
        var newInputUID: String?
        var newAlertUID: String?
        var reasons: [AudioPriorityDecision.Reason] = []

        if topologyChanged, rules.autoSwitchOutput {
            if let preferred = highestRanked(
                in: current.outputDevices, priority: rules.outputPriorityUIDs,
                hidden: rules.hiddenDeviceUIDs),
                preferred.id != current.defaultOutputUID
            {
                newOutputUID = preferred.id
                reasons.append(.preferredOutput(deviceName: preferred.name))
            }
        }

        if let hijackFix = evaluateBluetoothMicHijack(
            previous: previous, current: current, addedUIDs: addedUIDs, rules: rules)
        {
            newInputUID = hijackFix.restored.id
            reasons.append(
                .preventedBluetoothMicHijack(
                    restoredName: hijackFix.restored.name, blockedName: hijackFix.blocked.name))
        } else if topologyChanged, rules.autoSwitchInput {
            if let preferred = highestRanked(
                in: current.inputDevices, priority: rules.inputPriorityUIDs,
                hidden: rules.hiddenDeviceUIDs),
                preferred.id != current.defaultInputUID
            {
                newInputUID = preferred.id
                reasons.append(.preferredInput(deviceName: preferred.name))
            }
        }

        if let alertTarget = evaluateSystemAlertPin(
            previous: previous, current: current, topologyChanged: topologyChanged, rules: rules)
        {
            newAlertUID = alertTarget.id
            reasons.append(.pinnedSystemAlerts(deviceName: alertTarget.name))
        }

        return AudioPriorityDecision(
            newDefaultOutputUID: newOutputUID,
            newDefaultInputUID: newInputUID,
            newSystemAlertUID: newAlertUID,
            reasons: reasons)
    }

    private static func evaluateBluetoothMicHijack(
        previous: AudioSnapshot?, current: AudioSnapshot, addedUIDs: Set<String>,
        rules: AudioPriorityRules
    ) -> (restored: AudioDevice, blocked: AudioDevice)? {
        guard rules.preventBluetoothMicHijack,
            let currentInput = current.defaultInput,
            currentInput.transport.isBluetooth
        else { return nil }

        // Only intervene on connect or macOS hijack, never when the user manually picks a BT mic.
        let bluetoothJustConnected = addedUIDs.contains(currentInput.id)
        let switchedFromNonBluetooth =
            previous?.defaultInput.map { !$0.transport.isBluetooth } ?? false
        guard bluetoothJustConnected || (previous == nil) || (switchedFromNonBluetooth && !addedUIDs.isEmpty)
        else { return nil }

        // Respect an explicit user ranking that deliberately puts this Bluetooth mic first.
        if let ranked = highestRanked(
            in: current.inputDevices, priority: rules.inputPriorityUIDs,
            hidden: rules.hiddenDeviceUIDs),
            ranked.id == currentInput.id
        {
            return nil
        }

        let nonBluetoothInputs = current.inputDevices.filter {
            !$0.transport.isBluetooth && !rules.hiddenDeviceUIDs.contains($0.id)
        }
        guard !nonBluetoothInputs.isEmpty else { return nil }

        if let preferredNonBT = highestRanked(
            in: nonBluetoothInputs, priority: rules.inputPriorityUIDs, hidden: rules.hiddenDeviceUIDs)
        {
            return (preferredNonBT, currentInput)
        }
        if let previousInputUID = previous?.defaultInputUID,
            let previousInput = nonBluetoothInputs.first(where: { $0.id == previousInputUID })
        {
            return (previousInput, currentInput)
        }
        if let builtIn = nonBluetoothInputs.first(where: { $0.transport.isBuiltIn }) {
            return (builtIn, currentInput)
        }
        return (nonBluetoothInputs[0], currentInput)
    }

    private static func evaluateSystemAlertPin(
        previous: AudioSnapshot?, current: AudioSnapshot, topologyChanged: Bool,
        rules: AudioPriorityRules
    ) -> AudioDevice? {
        guard rules.pinSystemAlertsToBuiltIn || rules.pinnedSystemAlertUID != nil else { return nil }
        let defaultOutputChanged = previous?.defaultOutputUID != current.defaultOutputUID
        guard topologyChanged || defaultOutputChanged else { return nil }

        let target: AudioDevice?
        if let pinnedUID = rules.pinnedSystemAlertUID {
            target = current.outputDevices.first { $0.id == pinnedUID }
        } else {
            target = current.outputDevices.first { $0.transport.isBuiltIn }
        }
        guard let target, target.id != current.defaultSystemAlertUID else { return nil }
        return target
    }

    private static func highestRanked(
        in devices: [AudioDevice], priority: [String], hidden: Set<String>
    ) -> AudioDevice? {
        let byUID = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0) })
        for uid in priority where !hidden.contains(uid) {
            if let device = byUID[uid] { return device }
        }
        return nil
    }
}
