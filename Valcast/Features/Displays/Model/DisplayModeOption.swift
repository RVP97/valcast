import Foundation

struct DisplayModeOption: Equatable, Identifiable, Sendable {
    let displayID: UInt32
    let modeID: Int32
    let displayName: String
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Int
    let isCurrent: Bool

    var isHiDPI: Bool { pixelWidth > width && pixelHeight > height }

    var id: String { "\(displayID):\(modeID)" }

    var resolutionText: String { "\(width) × \(height)" }

    var title: String {
        var parts = [resolutionText]
        if isHiDPI { parts.append("HiDPI") }
        if refreshRate > 0 { parts.append("\(refreshRate) Hz") }
        return parts.joined(separator: " · ")
    }

    var detail: String {
        isCurrent ? "\(displayName) · \(String(localized: "Current"))" : displayName
    }
}

enum DisplayModeCatalog {
    /// Deduplicates by display + logical dimensions + HiDPI, keeping current or highest refresh rate.
    static func deduplicated(_ raw: [DisplayModeOption]) -> [DisplayModeOption] {
        var bestByKey: [String: DisplayModeOption] = [:]
        for mode in raw where mode.width >= 800 && mode.height >= 600 {
            let key = "\(mode.displayID):\(mode.width)x\(mode.height):\(mode.isHiDPI)"
            if let existing = bestByKey[key] {
                if mode.isCurrent && !existing.isCurrent {
                    bestByKey[key] = mode
                } else if !existing.isCurrent && mode.refreshRate > existing.refreshRate {
                    bestByKey[key] = mode
                }
            } else {
                bestByKey[key] = mode
            }
        }
        return bestByKey.values.sorted { lhs, rhs in
            if lhs.displayID != rhs.displayID { return lhs.displayID < rhs.displayID }
            if lhs.width != rhs.width { return lhs.width > rhs.width }
            if lhs.height != rhs.height { return lhs.height > rhs.height }
            if lhs.isHiDPI != rhs.isHiDPI { return lhs.isHiDPI }
            return lhs.refreshRate > rhs.refreshRate
        }
    }

    static func filtered(_ modes: [DisplayModeOption], query: String) -> [DisplayModeOption] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return modes }
        return modes.filter { mode in
            mode.title.localizedStandardContains(trimmed)
                || mode.displayName.localizedStandardContains(trimmed)
                || "\(mode.width)x\(mode.height)".localizedStandardContains(trimmed)
        }
    }
}
