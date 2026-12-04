import Foundation

struct BluetoothBattery: Equatable, Hashable, Codable, Sendable {
    enum Tier: Equatable, Sendable {
        case critical
        case low
        case normal
    }

    let single: Int?
    let left: Int?
    let right: Int?
    let caseLevel: Int?
    let isCharging: Bool

    init(
        single: Int? = nil,
        left: Int? = nil,
        right: Int? = nil,
        caseLevel: Int? = nil,
        isCharging: Bool = false
    ) {
        self.single = Self.validPercent(single)
        self.left = Self.validPercent(left)
        self.right = Self.validPercent(right)
        self.caseLevel = Self.validPercent(caseLevel)
        self.isCharging = isCharging
    }

    var hasAnyLevel: Bool {
        single != nil || left != nil || right != nil || caseLevel != nil
    }

    var isSplit: Bool {
        left != nil || right != nil
    }

    /// Uses the lowest active earbud when split so warnings and badges never hide a dying bud.
    var primaryLevel: Int? {
        if let left, let right { return min(left, right) }
        if let left { return left }
        if let right { return right }
        if let single { return single }
        return caseLevel
    }

    var menuBarBadge: String? {
        primaryLevel.map { "\($0)%" }
    }

    var compactLabel: String? {
        if isSplit {
            var parts: [String] = []
            if let left { parts.append(String(localized: "L \(left)%")) }
            if let right { parts.append(String(localized: "R \(right)%")) }
            if let caseLevel { parts.append(String(localized: "Case \(caseLevel)%")) }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        if let single { return "\(single)%" }
        if let caseLevel { return String(localized: "Case \(caseLevel)%") }
        return nil
    }

    var detailLabel: String? {
        if isSplit {
            var parts: [String] = []
            if let left { parts.append(String(localized: "Left \(left)%")) }
            if let right { parts.append(String(localized: "Right \(right)%")) }
            if let caseLevel { parts.append(String(localized: "Case \(caseLevel)%")) }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        if let single { return "\(single)%" }
        if let caseLevel { return String(localized: "Case \(caseLevel)%") }
        return nil
    }

    func tier(lowThreshold: Int) -> Tier {
        guard let level = primaryLevel else { return .normal }
        if level <= 10 { return .critical }
        if level <= lowThreshold { return .low }
        return .normal
    }

    func merged(with other: BluetoothBattery) -> BluetoothBattery {
        BluetoothBattery(
            single: single ?? other.single,
            left: left ?? other.left,
            right: right ?? other.right,
            caseLevel: caseLevel ?? other.caseLevel,
            isCharging: isCharging || other.isCharging
        )
    }

    /// Parses standard IORegistry Bluetooth / HID battery keys, ignoring sentinel values.
    static func parse(properties: [String: Int], isCharging: Bool = false) -> BluetoothBattery? {
        let left = validPercent(properties["BatteryPercentLeft"])
        let right = validPercent(properties["BatteryPercentRight"])
        let caseLevel = validPercent(properties["BatteryPercentCase"])
        let single =
            validPercent(properties["BatteryPercentSingle"])
            ?? validPercent(properties["BatteryPercentMain"])
            ?? validPercent(properties["BatteryPercentCombined"])
            ?? validPercent(properties["BatteryPercent"])
        let parsed = BluetoothBattery(
            single: single,
            left: left,
            right: right,
            caseLevel: caseLevel,
            isCharging: isCharging
        )
        return parsed.hasAnyLevel ? parsed : nil
    }

    /// Normalizes MAC addresses across IOBluetooth (`aa-bb-...`) and IORegistry (`AA:BB:...`).
    static func normalizeAddress(_ raw: String) -> String {
        let hex = raw.uppercased().filter(\.isHexDigit)
        guard hex.count == 12 else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
                .replacingOccurrences(of: ":", with: "-")
        }
        var pairs: [Substring] = []
        pairs.reserveCapacity(6)
        var cursor = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(cursor, offsetBy: 2)
            pairs.append(hex[cursor..<next])
            cursor = next
        }
        return pairs.joined(separator: "-")
    }

    private static func validPercent(_ value: Int?) -> Int? {
        guard let value, (0...100).contains(value) else { return nil }
        return value
    }
}
