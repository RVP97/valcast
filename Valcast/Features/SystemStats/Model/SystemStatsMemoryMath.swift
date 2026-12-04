import Foundation

enum SystemStatsMemoryPressure: String, Equatable, Sendable {
    case normal
    case warning
    case critical

    var title: String {
        switch self {
        case .normal: String(localized: "Normal")
        case .warning: String(localized: "Warning")
        case .critical: String(localized: "Critical")
        }
    }

    /// Maps `kern.memorystatus_vm_pressure_level` (1 = normal, 2 = warn, 4 = critical).
    init(kernelLevel: Int32) {
        switch kernelLevel {
        case 4...: self = .critical
        case 2...3: self = .warning
        default: self = .normal
        }
    }
}

struct SystemStatsRawMemory: Equatable, Sendable {
    let totalBytes: UInt64
    let pageSize: UInt64
    let activePages: UInt64
    let inactivePages: UInt64
    let wiredPages: UInt64
    let compressedPages: UInt64
    let speculativePages: UInt64
    let purgeablePages: UInt64
    let externalPages: UInt64
    let internalPages: UInt64
    let swapTotalBytes: UInt64
    let swapUsedBytes: UInt64
    let pressureLevelRaw: Int32
}

struct SystemStatsMemorySnapshot: Equatable, Sendable {
    let totalBytes: UInt64
    let usedBytes: UInt64
    let appBytes: UInt64
    let wiredBytes: UInt64
    let compressedBytes: UInt64
    let cachedBytes: UInt64
    let freeBytes: UInt64
    let usedPercent: Double
    let pressure: SystemStatsMemoryPressure
    let pressurePercent: Double
    let swapTotalBytes: UInt64
    let swapUsedBytes: UInt64
}

enum SystemStatsMemoryMath {
    /// Matches Activity Monitor's breakdown: Memory Used = App + Wired + Compressed.
    static func compute(_ raw: SystemStatsRawMemory) -> SystemStatsMemorySnapshot {
        let page = raw.pageSize
        let wired = raw.wiredPages.multipliedReportingOverflow(by: page).partialValue
        let compressed = raw.compressedPages.multipliedReportingOverflow(by: page).partialValue
        let purgeable = raw.purgeablePages.multipliedReportingOverflow(by: page).partialValue
        let external = raw.externalPages.multipliedReportingOverflow(by: page).partialValue
        let internalBytes = raw.internalPages.multipliedReportingOverflow(by: page).partialValue

        let app = internalBytes >= purgeable ? internalBytes - purgeable : 0
        let cached = external + purgeable
        let usedUnclamped = app + wired + compressed
        let total = max(raw.totalBytes, 1)
        let used = min(usedUnclamped, raw.totalBytes)
        let free = raw.totalBytes >= used ? raw.totalBytes - used : 0
        let usedPercent = min(max(Double(used) / Double(total) * 100, 0), 100)

        let pressure = SystemStatsMemoryPressure(kernelLevel: raw.pressureLevelRaw)
        let pressureNumerator = Double(wired + compressed) + Double(app) * 0.6
        let pressurePercent = min(max(pressureNumerator / Double(total) * 100, 0), 100)

        return SystemStatsMemorySnapshot(
            totalBytes: raw.totalBytes,
            usedBytes: used,
            appBytes: app,
            wiredBytes: wired,
            compressedBytes: compressed,
            cachedBytes: cached,
            freeBytes: free,
            usedPercent: usedPercent,
            pressure: pressure,
            pressurePercent: pressurePercent,
            swapTotalBytes: raw.swapTotalBytes,
            swapUsedBytes: min(raw.swapUsedBytes, raw.swapTotalBytes))
    }
}
