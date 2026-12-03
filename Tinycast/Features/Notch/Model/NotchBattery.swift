import Foundation

struct NotchBatteryStatus: Equatable, Sendable {
    let hasBattery: Bool
    let percentage: Int
    let isCharging: Bool
    let isPluggedIn: Bool
    let isCharged: Bool
    let timeRemainingMinutes: Int?

    static let desktopAC = NotchBatteryStatus(
        hasBattery: false, percentage: 100, isCharging: false,
        isPluggedIn: true, isCharged: true, timeRemainingMinutes: nil)

    var statusLabel: String {
        guard hasBattery else { return String(localized: "AC Power") }
        if isCharged { return String(localized: "Fully Charged") }
        if isCharging { return String(localized: "Charging") }
        if isPluggedIn { return String(localized: "Plugged In") }
        return String(localized: "On Battery")
    }

    var timeRemainingLabel: String? {
        guard hasBattery, !isCharged, let minutes = timeRemainingMinutes, minutes > 0 else {
            return nil
        }
        let hours = minutes / 60
        let mins = minutes % 60
        let duration: String
        if hours > 0, mins > 0 {
            duration = "\(hours)h \(mins)m"
        } else if hours > 0 {
            duration = "\(hours)h"
        } else {
            duration = "\(mins)m"
        }
        return isCharging
            ? String(localized: "\(duration) until full")
            : String(localized: "\(duration) remaining")
    }

    var symbolName: String {
        guard hasBattery else { return "powerplug.fill" }
        if isCharging { return "battery.100percent.bolt" }
        switch percentage {
        case 88...100: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

/// Pure parser for IOKit power-source dictionaries and AC connection transitions.
enum NotchBatteryParser {
    struct RawSource: Sendable {
        let currentCapacity: Int
        let maxCapacity: Int
        let isCharging: Bool
        let isCharged: Bool
        let powerSourceState: String
        let timeToEmpty: Int?
        let timeToFullCharge: Int?
    }

    static func parse(_ source: RawSource?) -> NotchBatteryStatus {
        guard let source else { return .desktopAC }
        let clampedMax = max(1, source.maxCapacity)
        let pct = min(100, max(0, Int((Double(source.currentCapacity) / Double(clampedMax) * 100).rounded())))
        let plugged = source.powerSourceState == "AC Power" || source.isCharging
        let remaining: Int?
        if source.isCharging {
            remaining = validMinutes(source.timeToFullCharge)
        } else if !plugged {
            remaining = validMinutes(source.timeToEmpty)
        } else {
            remaining = nil
        }
        return NotchBatteryStatus(
            hasBattery: true,
            percentage: pct,
            isCharging: source.isCharging,
            isPluggedIn: plugged,
            isCharged: source.isCharged || (plugged && !source.isCharging && pct >= 100),
            timeRemainingMinutes: remaining)
    }

    /// Detects real AC connect/disconnect transitions while ignoring initial snapshot load.
    static func didPowerConnectionChange(
        from previous: NotchBatteryStatus?, to current: NotchBatteryStatus
    ) -> Bool {
        guard let previous, previous.hasBattery, current.hasBattery else { return false }
        return previous.isPluggedIn != current.isPluggedIn
    }

    private static func validMinutes(_ value: Int?) -> Int? {
        guard let value, value > 0, value < 60 * 48 else { return nil }
        return value
    }
}
