import Foundation
import IOKit

enum SystemStatsDiskReader {
    nonisolated static func readCounters() -> SystemStatsDiskCounters {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else { return .zero }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return .zero
        }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        var totalReadOps: UInt64 = 0
        var totalWriteOps: UInt64 = 0

        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }

            guard
                let statsRef = IORegistryEntryCreateCFProperty(
                    service, "Statistics" as CFString, kCFAllocatorDefault, 0),
                let stats = statsRef.takeRetainedValue() as? [String: Any]
            else { continue }

            totalRead &+= uint64(stats["Bytes (Read)"])
            totalWrite &+= uint64(stats["Bytes (Write)"])
            totalReadOps &+= uint64(stats["Operations (Read)"])
            totalWriteOps &+= uint64(stats["Operations (Write)"])
        }

        return SystemStatsDiskCounters(
            bytesRead: totalRead,
            bytesWritten: totalWrite,
            operationsRead: totalReadOps,
            operationsWritten: totalWriteOps)
    }

    nonisolated static func readVolumes() -> [SystemStatsVolume] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeIsInternalKey,
            .volumeIsReadOnlyKey
        ]
        guard
            let urls = FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: keys,
                options: [.skipHiddenVolumes])
        else { return [] }

        let volumes: [SystemStatsVolume] = urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                let total = values.volumeTotalCapacity, total > 0
            else { return nil }
            let availableInt64 =
                values.volumeAvailableCapacityForImportantUsage
                ?? values.volumeAvailableCapacity.map(Int64.init)
                ?? 0
            let name = values.volumeName ?? url.lastPathComponent
            return SystemStatsVolume(
                id: url.path,
                name: name.isEmpty ? url.path : name,
                totalBytes: UInt64(total),
                availableBytes: UInt64(max(0, availableInt64)),
                isInternal: values.volumeIsInternal ?? false,
                isReadOnly: values.volumeIsReadOnly ?? false)
        }
        return SystemStatsDiskMath.filterVolumes(volumes)
    }

    nonisolated private static func uint64(_ value: Any?) -> UInt64 {
        if let number = value as? NSNumber {
            return number.uint64Value
        }
        return 0
    }
}
