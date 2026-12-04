import Foundation

enum MouseScrollPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case crisp
    case balanced
    case fluid
    case custom

    var id: Self { self }

    var defaultStepSize: Int {
        switch self {
        case .crisp: 36
        case .balanced: 48
        case .fluid: 64
        case .custom: 48
        }
    }

    var defaultDurationMs: Int {
        switch self {
        case .crisp: 200
        case .balanced: 320
        case .fluid: 460
        case .custom: 320
        }
    }

    var defaultAccelerationPercent: Int {
        switch self {
        case .crisp: 180
        case .balanced: 240
        case .fluid: 300
        case .custom: 240
        }
    }
}

enum MouseScrollModifier: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case shift
    case option
    case control
    case command

    var id: Self { self }

    // Matches CoreGraphics CGEventFlags raw bit positions without importing CoreGraphics.
    var eventFlagMask: UInt64 {
        switch self {
        case .none: 0
        case .shift: 0x0002_0000
        case .control: 0x0004_0000
        case .option: 0x0008_0000
        case .command: 0x0010_0000
        }
    }

    func matches(_ flags: UInt64) -> Bool {
        let mask = eventFlagMask
        return mask != 0 && (flags & mask) != 0
    }
}

enum MouseScrollExceptionMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case blocklist
    case allowlist

    var id: Self { self }
}

enum MouseScrollExceptionScope: String, CaseIterable, Identifiable, Codable, Sendable {
    case all
    case smoothOnly
    case reverseOnly

    var id: Self { self }
}

struct MouseScrollAppRule: Identifiable, Codable, Equatable, Hashable, Sendable {
    var bundleID: String
    var scope: MouseScrollExceptionScope

    var id: String { bundleID }

    init(bundleID: String, scope: MouseScrollExceptionScope = .all) {
        self.bundleID = bundleID
        self.scope = scope
    }
}

enum MouseScrollSideButtonMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case disabled
    case standard
    case swapped

    var id: Self { self }
}

enum MouseScrollMiddleClickAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case native
    case closeTab
    case newTab
    case navigateBack

    var id: Self { self }
}

enum MouseScrollBounds {
    static let stepSizeRange = 16...120
    static let durationMsRange = 100...700
    static let accelerationPercentRange = 100...400
    static let boostMultiplierRange = 2...5

    static func clampedStepSize(_ value: Int) -> Int {
        min(max(value, stepSizeRange.lowerBound), stepSizeRange.upperBound)
    }

    static func clampedDurationMs(_ value: Int) -> Int {
        min(max(value, durationMsRange.lowerBound), durationMsRange.upperBound)
    }

    static func clampedAccelerationPercent(_ value: Int) -> Int {
        min(max(value, accelerationPercentRange.lowerBound), accelerationPercentRange.upperBound)
    }

    static func clampedBoostMultiplier(_ value: Int) -> Int {
        min(max(value, boostMultiplierRange.lowerBound), boostMultiplierRange.upperBound)
    }

    /// Deduplicates by case-insensitive bundle identifier, keeping the first valid entry.
    static func sanitizedRules(_ rules: [MouseScrollAppRule]) -> [MouseScrollAppRule] {
        var seen: Set<String> = []
        var result: [MouseScrollAppRule] = []
        for rule in rules {
            let trimmed = rule.bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(MouseScrollAppRule(bundleID: trimmed, scope: rule.scope))
        }
        return result
    }
}

struct MouseScrollConfig: Equatable, Sendable {
    var smoothEnabled: Bool = true
    var reverseVertical: Bool = true
    var reverseHorizontal: Bool = false
    var preset: MouseScrollPreset = .balanced
    var stepSize: Int = MouseScrollPreset.balanced.defaultStepSize
    var durationMs: Int = MouseScrollPreset.balanced.defaultDurationMs
    var accelerationPercent: Int = MouseScrollPreset.balanced.defaultAccelerationPercent
    var horizontalModifier: MouseScrollModifier = .shift
    var boostModifier: MouseScrollModifier = .option
    var boostMultiplier: Int = 3
    var bypassModifier: MouseScrollModifier = .command
    var sideButtons: MouseScrollSideButtonMode = .disabled
    var middleClickAction: MouseScrollMiddleClickAction = .native
    var exceptionMode: MouseScrollExceptionMode = .blocklist
    var appRules: [MouseScrollAppRule] = []

    var effectiveStepSize: Double {
        let raw = preset == .custom ? stepSize : preset.defaultStepSize
        return Double(MouseScrollBounds.clampedStepSize(raw))
    }

    var effectiveDurationSeconds: Double {
        let raw = preset == .custom ? durationMs : preset.defaultDurationMs
        return Double(MouseScrollBounds.clampedDurationMs(raw)) / 1000.0
    }

    var effectiveAccelerationMax: Double {
        let raw = preset == .custom ? accelerationPercent : preset.defaultAccelerationPercent
        return Double(MouseScrollBounds.clampedAccelerationPercent(raw)) / 100.0
    }

    var effectiveBoostMultiplier: Double {
        Double(MouseScrollBounds.clampedBoostMultiplier(boostMultiplier))
    }
}
