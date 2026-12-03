import Foundation

/// Virtual key codes for emergency unlock shortcuts, matching Carbon's HIToolbox constants.
enum KeyboardCleanKeyCode {
    static let escape: Int64 = 53
    static let ansiU: Int64 = 32
}

struct KeyboardCleanModifiers: OptionSet, Hashable, Sendable {
    let rawValue: UInt8

    static let command = Self(rawValue: 1 << 0)
    static let option = Self(rawValue: 1 << 1)
    static let control = Self(rawValue: 1 << 2)
    static let shift = Self(rawValue: 1 << 3)
}

enum KeyboardCleanUnlockOutcome: Equatable, Sendable {
    case none
    case progress(count: Int, required: Int)
    case unlock
}

/// Evaluates intercepted key-down events before swallowing them so unlock chords always work.
struct KeyboardCleanUnlockDetector: Equatable, Sendable {
    static let rapidEscapeRequiredCount = 5
    static let rapidEscapeWindow: TimeInterval = 2.0

    let shortcut: KeyboardCleanUnlockShortcut
    private var escapeTimestamps: [TimeInterval] = []

    init(shortcut: KeyboardCleanUnlockShortcut) {
        self.shortcut = shortcut
    }

    var rapidEscapeCount: Int { escapeTimestamps.count }

    mutating func reset() {
        escapeTimestamps.removeAll()
    }

    mutating func processKeyDown(
        keyCode: Int64,
        modifiers: KeyboardCleanModifiers,
        isAutoRepeat: Bool,
        timestamp: TimeInterval
    ) -> KeyboardCleanUnlockOutcome {
        guard !isAutoRepeat else { return .none }

        switch shortcut {
        case .commandOptionControlEscape:
            if keyCode == KeyboardCleanKeyCode.escape,
                modifiers == [.command, .option, .control]
            {
                return .unlock
            }
            return .none

        case .commandOptionControlU:
            if keyCode == KeyboardCleanKeyCode.ansiU,
                modifiers == [.command, .option, .control]
            {
                return .unlock
            }
            return .none

        case .rapidEscape:
            guard keyCode == KeyboardCleanKeyCode.escape, modifiers.isEmpty else {
                escapeTimestamps.removeAll()
                return .none
            }
            let cutoff = timestamp - Self.rapidEscapeWindow
            // Non-monotonic timestamps clear history so a clock step cannot extend the window.
            if let last = escapeTimestamps.last, timestamp < last {
                escapeTimestamps.removeAll()
            } else {
                escapeTimestamps.removeAll { $0 < cutoff }
            }
            escapeTimestamps.append(timestamp)
            if escapeTimestamps.count >= Self.rapidEscapeRequiredCount {
                escapeTimestamps.removeAll()
                return .unlock
            }
            return .progress(
                count: escapeTimestamps.count,
                required: Self.rapidEscapeRequiredCount)
        }
    }
}
