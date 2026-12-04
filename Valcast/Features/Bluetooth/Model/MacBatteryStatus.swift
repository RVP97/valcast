import Foundation

struct MacBatteryStatus: Equatable, Sendable {
    let percentage: Int
    let isCharging: Bool
    let isPluggedIn: Bool
    let timeRemainingMinutes: Int?
    let deviceName: String

    init(
        percentage: Int,
        isCharging: Bool,
        isPluggedIn: Bool,
        timeRemainingMinutes: Int? = nil,
        deviceName: String
    ) {
        self.percentage = max(0, min(100, percentage))
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.timeRemainingMinutes = timeRemainingMinutes.flatMap { $0 > 0 ? $0 : nil }
        self.deviceName = deviceName
    }

    var symbolName: String {
        if isCharging { return "battery.100percent.bolt" }
        switch percentage {
        case 88...100: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    var statusDescription: String {
        if isCharging {
            if let formatted = formattedTimeRemaining {
                return String(localized: "Charging · \(formatted) until full")
            }
            return String(localized: "Charging")
        }
        if isPluggedIn {
            return percentage >= 99
                ? String(localized: "Fully Charged")
                : String(localized: "Power Adapter")
        }
        if let formatted = formattedTimeRemaining {
            return String(localized: "\(formatted) remaining")
        }
        return String(localized: "On Battery")
    }

    private var formattedTimeRemaining: String? {
        guard let minutes = timeRemainingMinutes, minutes > 0 else { return nil }
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours > 0, remainder > 0 { return "\(hours)h \(remainder)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(remainder)m"
    }
}
