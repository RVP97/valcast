import Foundation

enum KeyboardCleanFormatting {
    static func countdown(remainingSeconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(remainingSeconds)))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    static func durationPresetLabel(_ seconds: Int) -> String {
        guard seconds > 0 else { return String(localized: "Off (Manual Unlock)") }
        if seconds < 60 {
            return String(localized: "\(seconds) seconds")
        }
        let minutes = seconds / 60
        return String(localized: "\(minutes) minutes")
    }

    static func blockedCountLabel(_ count: Int) -> String {
        String(localized: "\(count) inputs blocked")
    }

    static func unlockedMessage(blockedTotal: Int) -> String {
        guard blockedTotal > 0 else {
            return String(localized: "Keyboard unlocked")
        }
        return String(localized: "Keyboard unlocked — \(blockedTotal) inputs blocked")
    }
}
