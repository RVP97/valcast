import AppKit
import Foundation

struct DiskQuickLocation: Sendable, Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let path: String
    let symbol: String
    let tint: IconTint
}

/// Reads mounted volumes and curated shortcut paths on demand with zero background polling.
enum DiskVolumeProvider {
    private static let resourceKeys: Set<URLResourceKey> = [
        .volumeNameKey,
        .volumeTotalCapacityKey,
        .volumeAvailableCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeIsInternalKey,
        .volumeIsRemovableKey,
        .volumeIsRootFileSystemKey
    ]

    static func mountedVolumes() -> [DiskVolumeInfo] {
        guard
            let urls = FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: Array(resourceKeys),
                options: [.skipHiddenVolumes])
        else { return [] }

        var volumes: [DiskVolumeInfo] = []
        for url in urls {
            guard let info = volumeInfo(for: url) else { continue }
            volumes.append(info)
        }
        return volumes.sorted { lhs, rhs in
            if lhs.isRootVolume != rhs.isRootVolume { return lhs.isRootVolume }
            if lhs.isInternal != rhs.isInternal { return lhs.isInternal }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func volumeInfo(for url: URL) -> DiskVolumeInfo? {
        guard let values = try? url.resourceValues(forKeys: resourceKeys) else { return nil }
        let total = max(0, values.volumeTotalCapacity ?? 0)
        guard total > 0 else { return nil }
        let available = max(0, values.volumeAvailableCapacity ?? 0)
        let important = max(Int64(available), values.volumeAvailableCapacityForImportantUsage ?? Int64(available))
        let mountPath = url.path
        let name = values.volumeName ?? (mountPath == "/" ? String(localized: "Macintosh HD") : url.lastPathComponent)
        return DiskVolumeInfo(
            id: mountPath,
            name: name,
            mountPath: mountPath,
            totalBytes: UInt64(total),
            availableBytes: UInt64(available),
            importantAvailableBytes: UInt64(important),
            isInternal: values.volumeIsInternal ?? false,
            isRemovable: values.volumeIsRemovable ?? false,
            isRootVolume: values.volumeIsRootFileSystem ?? (mountPath == "/"))
    }

    static func volumeInfo(matchingPath path: String) -> DiskVolumeInfo? {
        let normalized = DiskCollector.normalize(path)
        let url = URL(fileURLWithPath: normalized)
        guard let info = volumeInfo(for: url) else { return nil }
        // Only attach volume-level used/purgeable comparisons when scanning the actual mount point.
        guard DiskCollector.normalize(info.mountPath) == normalized else { return nil }
        return info
    }

    static func quickLocations() -> [DiskQuickLocation] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let downloads = (home as NSString).appendingPathComponent("Downloads")
        let applications = "/Applications"
        let derivedData = (home as NSString).appendingPathComponent("Library/Developer/Xcode/DerivedData")
        let developerRoot = (home as NSString).appendingPathComponent("Library/Developer")

        var items: [DiskQuickLocation] = [
            DiskQuickLocation(
                id: "home", title: String(localized: "Home"),
                subtitle: String(localized: "Your user folder and libraries"),
                path: home, symbol: "house.fill", tint: .blue),
            DiskQuickLocation(
                id: "downloads", title: String(localized: "Downloads"),
                subtitle: String(localized: "Installers, archives and media"),
                path: downloads, symbol: "arrow.down.circle.fill", tint: .cyan),
            DiskQuickLocation(
                id: "applications", title: String(localized: "Applications"),
                subtitle: String(localized: "Installed apps and bundles"),
                path: applications, symbol: "square.grid.2x2.fill", tint: .indigo)
        ]

        if fm.fileExists(atPath: developerRoot) {
            items.append(
                DiskQuickLocation(
                    id: "developer", title: String(localized: "Developer"),
                    subtitle: String(localized: "Xcode caches and simulators"),
                    path: developerRoot, symbol: "hammer.fill", tint: .orange))
        } else if fm.fileExists(atPath: derivedData) {
            items.append(
                DiskQuickLocation(
                    id: "derivedData", title: String(localized: "DerivedData"),
                    subtitle: String(localized: "Xcode build caches and intermediates"),
                    path: derivedData, symbol: "hammer.fill", tint: .orange))
        }
        return items
    }

    @MainActor
    static func icon(forPath path: String) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        return icon
    }
}
