import Foundation

enum KeepAwakeMenuBarVisibility: String, CaseIterable, Identifiable, Codable, Sendable {
    case always
    case whenActive
    case never

    var id: Self { self }
}

enum KeepAwakeClickAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case toggle
    case menu

    var id: Self { self }
}

enum KeepAwakePresets {
    static let defaults: [Int] = [15 * 60, 30 * 60, 3600, 2 * 3600, 5 * 3600]
    static let warningLeadOptions: [Int] = [0, 1, 2, 5, 10, 15]
    static let batteryThresholdRange = 5...50

    /// Drops non-positive or duplicate entries and keeps presets sorted shortest-first.
    static func sanitized(_ durations: [Int]) -> [Int] {
        var seen: Set<Int> = []
        let valid = durations.filter { $0 >= 60 && $0 <= 24 * 3600 && seen.insert($0).inserted }
        return valid.isEmpty ? defaults : valid.sorted()
    }

    static func clampedBatteryThreshold(_ percent: Int) -> Int {
        min(max(percent, batteryThresholdRange.lowerBound), batteryThresholdRange.upperBound)
    }

    static func clampedWarningMinutes(_ minutes: Int) -> Int {
        max(0, min(minutes, 60))
    }
}
