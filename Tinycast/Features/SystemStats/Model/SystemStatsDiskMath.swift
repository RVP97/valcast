import Foundation

struct SystemStatsDiskCounters: Equatable, Sendable {
    let bytesRead: UInt64
    let bytesWritten: UInt64
    let operationsRead: UInt64
    let operationsWritten: UInt64

    static let zero = Self(bytesRead: 0, bytesWritten: 0, operationsRead: 0, operationsWritten: 0)
}

struct SystemStatsVolume: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let totalBytes: UInt64
    let availableBytes: UInt64
    let isInternal: Bool
    let isReadOnly: Bool

    var usedBytes: UInt64 {
        totalBytes >= availableBytes ? totalBytes - availableBytes : 0
    }

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    var usedPercent: Double {
        usedFraction * 100
    }
}

struct SystemStatsDiskSnapshot: Equatable, Sendable {
    let readBytesPerSec: Double
    let writeBytesPerSec: Double
    let volumes: [SystemStatsVolume]

    var totalThroughputBytesPerSec: Double {
        readBytesPerSec + writeBytesPerSec
    }
}

enum SystemStatsDiskMath {
    static func compute(
        previous: SystemStatsDiskCounters?,
        current: SystemStatsDiskCounters,
        elapsedSeconds: TimeInterval,
        volumes: [SystemStatsVolume]
    ) -> SystemStatsDiskSnapshot {
        guard let previous, elapsedSeconds > 0 else {
            return SystemStatsDiskSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, volumes: volumes)
        }
        let readDelta = current.bytesRead >= previous.bytesRead
            ? current.bytesRead - previous.bytesRead : 0
        let writeDelta = current.bytesWritten >= previous.bytesWritten
            ? current.bytesWritten - previous.bytesWritten : 0
        return SystemStatsDiskSnapshot(
            readBytesPerSec: Double(readDelta) / elapsedSeconds,
            writeBytesPerSec: Double(writeDelta) / elapsedSeconds,
            volumes: volumes)
    }

    /// Skips macOS sealed system subvolumes so APFS containers appear once per mounted volume.
    static func filterVolumes(_ volumes: [SystemStatsVolume]) -> [SystemStatsVolume] {
        var seen: Set<String> = []
        return volumes
            .filter { volume in
                guard volume.totalBytes > 0 else { return false }
                if volume.id.hasPrefix("/System/Volumes/") { return false }
                return seen.insert(volume.id).inserted
            }
            .sorted { lhs, rhs in
                if lhs.id == "/" { return true }
                if rhs.id == "/" { return false }
                if lhs.isInternal != rhs.isInternal { return lhs.isInternal }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }
}
