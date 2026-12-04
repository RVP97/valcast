import CoreGraphics
import Foundation

enum WindowGestureModifier: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case shift
    case option
    case control
    case command
    case shiftOption = "shift-option"

    var id: Self { self }

    var title: String {
        switch self {
        case .none: return String(localized: "Off")
        case .shift: return String(localized: "Shift (⇧)")
        case .option: return String(localized: "Option (⌥)")
        case .control: return String(localized: "Control (⌃)")
        case .command: return String(localized: "Command (⌘)")
        case .shiftOption: return String(localized: "Shift + Option (⇧⌥)")
        }
    }

    var shortSymbol: String {
        switch self {
        case .none: return ""
        case .shift: return "⇧"
        case .option: return "⌥"
        case .control: return "⌃"
        case .command: return "⌘"
        case .shiftOption: return "⇧⌥"
        }
    }

    private var requiredMask: UInt64 {
        switch self {
        case .none: return 0
        case .shift: return CGEventFlags.maskShift.rawValue
        case .option: return CGEventFlags.maskAlternate.rawValue
        case .control: return CGEventFlags.maskControl.rawValue
        case .command: return CGEventFlags.maskCommand.rawValue
        case .shiftOption: return CGEventFlags.maskShift.rawValue | CGEventFlags.maskAlternate.rawValue
        }
    }

    private static let relevantModifierMask: UInt64 =
        CGEventFlags.maskShift.rawValue
        | CGEventFlags.maskControl.rawValue
        | CGEventFlags.maskAlternate.rawValue
        | CGEventFlags.maskCommand.rawValue

    /// Subset match so Supercharge (⌥) combines freely with Secondary (⇧), General (⌃), and Screen (⌘).
    func matches(rawFlags: UInt64) -> Bool {
        guard self != .none else { return false }
        let held = rawFlags & Self.relevantModifierMask
        return (held & requiredMask) == requiredMask
    }
}

enum WindowGestureSensitivity: String, CaseIterable, Codable, Sendable, Identifiable {
    case compact
    case normal
    case relaxed

    var id: Self { self }

    var title: String {
        switch self {
        case .compact: return String(localized: "Compact")
        case .normal: return String(localized: "Normal")
        case .relaxed: return String(localized: "Relaxed")
        }
    }

    var deadzoneDistance: CGFloat {
        switch self {
        case .compact: return 20
        case .normal: return 32
        case .relaxed: return 48
        }
    }

    var strongSwipeDistance: CGFloat {
        switch self {
        case .compact: return 95
        case .normal: return 140
        case .relaxed: return 195
        }
    }

    var pinchInThreshold: CGFloat {
        switch self {
        case .compact: return -0.14
        case .normal: return -0.20
        case .relaxed: return -0.28
        }
    }

    var strongPinchInThreshold: CGFloat {
        switch self {
        case .compact: return -0.34
        case .normal: return -0.46
        case .relaxed: return -0.60
        }
    }

    var pinchOutThreshold: CGFloat {
        switch self {
        case .compact: return 0.14
        case .normal: return 0.20
        case .relaxed: return 0.28
        }
    }

    var hysteresisDegrees: Double { 8.0 }

    var cancelReturnRatio: CGFloat { 0.60 }
}

struct WindowGestureMappings: Codable, Equatable, Sendable {
    var overrides: [String: String]

    static let `default` = WindowGestureMappings(overrides: [:])

    init(overrides: [String: String] = [:]) {
        self.overrides = Self.sanitized(overrides)
    }

    func action(for trigger: WindowGestureTrigger) -> WindowGestureAction {
        guard let raw = overrides[trigger.rawValue],
            let parsed = WindowGestureAction(rawValue: raw)
        else {
            return trigger.defaultAction
        }
        return parsed
    }

    mutating func setAction(_ action: WindowGestureAction, for trigger: WindowGestureTrigger) {
        if action == trigger.defaultAction {
            overrides.removeValue(forKey: trigger.rawValue)
        } else {
            overrides[trigger.rawValue] = action.rawValue
        }
    }

    var isDefault: Bool { overrides.isEmpty }

    var strongPinchQuitsApp: Bool {
        action(for: .strongPinchIn) == .quitApp
    }

    static func sanitized(_ dictionary: [String: String]) -> [String: String] {
        var clean: [String: String] = [:]
        for trigger in WindowGestureTrigger.allCases {
            guard let raw = dictionary[trigger.rawValue],
                let parsed = WindowGestureAction(rawValue: raw),
                parsed != trigger.defaultAction
            else { continue }
            clean[trigger.rawValue] = parsed.rawValue
        }
        return clean
    }
}

enum WindowGestureExclusionPolicy {
    static func sanitizedBundleIDs(_ bundleIDs: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in bundleIDs {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    static func isExcluded(bundleID: String?, excludedBundleIDs: [String]) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        let normalized = bundleID.lowercased()
        return excludedBundleIDs.contains { $0.lowercased() == normalized }
    }
}

struct WindowGestureConfig: Equatable, Sendable {
    var titlebarEnabled: Bool
    var menuBarEnabled: Bool
    var dockEnabled: Bool
    var superchargeModifier: WindowGestureModifier
    var displaySwipeModifier: WindowGestureModifier
    var sensitivity: WindowGestureSensitivity
    var diagonalsEnabled: Bool
    var hapticsEnabled: Bool
    var previewEnabled: Bool
    var mappings: WindowGestureMappings
    var excludedBundleIDs: [String]

    static let `default` = WindowGestureConfig(
        titlebarEnabled: true,
        menuBarEnabled: true,
        dockEnabled: true,
        superchargeModifier: .option,
        displaySwipeModifier: .command,
        sensitivity: .normal,
        diagonalsEnabled: true,
        hapticsEnabled: true,
        previewEnabled: true,
        mappings: .default,
        excludedBundleIDs: []
    )
}
