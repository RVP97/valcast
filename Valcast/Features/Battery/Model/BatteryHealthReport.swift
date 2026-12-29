import Foundation

enum BatteryHealthCondition: Equatable, Sendable {
    case good
    case fair
    case serviceRecommended
    case unknown

    var title: String {
        switch self {
        case .good: String(localized: "Good")
        case .fair: String(localized: "Fair")
        case .serviceRecommended: String(localized: "Service Recommended")
        case .unknown: String(localized: "Unknown")
        }
    }

    init(healthPercent: Double?) {
        guard let healthPercent else {
            self = .unknown
            return
        }
        if healthPercent >= 85 {
            self = .good
        } else if healthPercent >= 80 {
            self = .fair
        } else {
            self = .serviceRecommended
        }
    }
}

enum BatteryChargeGuardTarget: Int, CaseIterable, Identifiable, Sendable {
    case off = 0
    case seventyFive = 75
    case eighty = 80
    case eightyFive = 85
    case ninety = 90

    var id: Int { rawValue }

    var label: String {
        self == .off ? String(localized: "Off") : "\(rawValue)%"
    }
}

/// Pure alert policy: fires once when charging crosses target, resets once unplugged or cooled down.
enum BatteryChargeGuardPolicy {
    static func evaluate(
        snapshot: SystemStatsBatterySnapshot,
        target: BatteryChargeGuardTarget,
        alreadyNotified: Bool
    ) -> (shouldNotify: Bool, nextNotified: Bool) {
        guard snapshot.hasBattery, target != .off else { return (false, false) }
        guard snapshot.powerState != .discharging, snapshot.powerState != .desktopAC else {
            return (false, false)
        }
        if snapshot.powerState == .charging || snapshot.powerState == .charged {
            if snapshot.chargePercent >= target.rawValue {
                return (!alreadyNotified, true)
            }
        }
        let resetThreshold = max(0, target.rawValue - 3)
        let keepNotified = alreadyNotified && snapshot.chargePercent > resetThreshold
        return (false, keepNotified)
    }
}

struct BatteryHealthReport: Equatable, Sendable {
    let snapshot: SystemStatsBatterySnapshot
    let nominalMaxCapacity: Int?
    let designCapacity: Int?

    var condition: BatteryHealthCondition {
        BatteryHealthCondition(healthPercent: snapshot.healthPercent)
    }

    var formattedHealth: String {
        guard let pct = snapshot.healthPercent else { return "–" }
        return String(format: "%.1f%%", pct)
    }

    var formattedCapacityDetail: String? {
        guard let max = nominalMaxCapacity, let design = designCapacity, design > 0 else {
            return nil
        }
        return "\(max) / \(design) mAh"
    }

    var formattedWatts: String {
        guard let watts = snapshot.watts else { return "–" }
        let sign = watts > 0.05 ? "+" : ""
        return String(format: "%@%.1f W", sign, watts)
    }

    var formattedTemperature: String {
        guard let celsius = snapshot.temperatureCelsius else { return "–" }
        return String(format: "%.1f °C", celsius)
    }

    var formattedTimeRemaining: String? {
        guard let minutes = snapshot.timeRemainingMinutes, minutes > 0 else { return nil }
        let hours = minutes / 60
        let mins = minutes % 60
        return hours > 0 ? "\(hours)h \(mins)m" : "\(mins)m"
    }

    var formattedAdapter: String {
        if let watts = snapshot.adapterWatts, watts > 0 {
            if let name = snapshot.adapterName, !name.isEmpty {
                return "\(watts) W · \(name)"
            }
            return "\(watts) W"
        }
        return snapshot.powerState.title
    }

    var summaryText: String {
        guard snapshot.hasBattery else {
            return String(localized: "No internal battery (\(snapshot.powerState.title))")
        }
        var parts = [
            "\(snapshot.chargePercent)% (\(snapshot.powerState.title))",
            String(localized: "Health \(formattedHealth)")
        ]
        if let cycles = snapshot.cycleCount {
            parts.append(String(localized: "\(cycles) cycles"))
        }
        if snapshot.temperatureCelsius != nil {
            parts.append(formattedTemperature)
        }
        if snapshot.watts != nil {
            parts.append(formattedWatts)
        }
        return parts.joined(separator: " · ")
    }
}
