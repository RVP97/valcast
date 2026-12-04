import Foundation

enum DiskSizeMetric: String, CaseIterable, Codable, Sendable, Identifiable {
    case allocated
    case logical

    var id: Self { self }

    var title: String {
        switch self {
        case .allocated: return String(localized: "Allocated Size")
        case .logical: return String(localized: "Logical Size")
        }
    }

    var shortTitle: String {
        switch self {
        case .allocated: return String(localized: "Allocated")
        case .logical: return String(localized: "Logical")
        }
    }
}

enum DiskVisualizationMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case sunburst
    case treemap

    var id: Self { self }

    var title: String {
        switch self {
        case .sunburst: return String(localized: "Sunburst")
        case .treemap: return String(localized: "Treemap")
        }
    }

    var systemImage: String {
        switch self {
        case .sunburst: return "chart.pie.fill"
        case .treemap: return "rectangle.split.3x3.fill"
        }
    }
}

enum DiskSortOrder: String, CaseIterable, Codable, Sendable, Identifiable {
    case sizeDescending
    case nameAscending
    case itemCountDescending

    var id: Self { self }

    var title: String {
        switch self {
        case .sizeDescending: return String(localized: "Largest First")
        case .nameAscending: return String(localized: "Name")
        case .itemCountDescending: return String(localized: "Most Items")
        }
    }
}

struct DiskNodeFlags: OptionSet, Sendable, Equatable, Hashable {
    let rawValue: UInt8

    static let isDirectory = Self(rawValue: 1 << 0)
    static let isPackage = Self(rawValue: 1 << 1)
    static let isSymlink = Self(rawValue: 1 << 2)
    static let isHidden = Self(rawValue: 1 << 3)
    static let isPermissionDenied = Self(rawValue: 1 << 4)
    static let isDuplicateHardLink = Self(rawValue: 1 << 5)
    static let isRemoved = Self(rawValue: 1 << 6)
}

/// Compact flat-pool node: zero per-node heap allocations so 500k+ entries stay light and free at once.
struct DiskNode: Sendable, Equatable {
    static let noIndex: Int32 = -1
    static let fileColorIndex: UInt8 = 255
    static let paletteCount: UInt8 = 12

    var name: String
    var parentIndex: Int32
    var firstChildIndex: Int32
    var childCount: Int32
    var allocatedSize: UInt64
    var logicalSize: UInt64
    var itemCount: UInt32
    var deniedCount: UInt32
    var flags: DiskNodeFlags
    var colorIndex: UInt8

    var isDirectory: Bool { flags.contains(.isDirectory) }
    var isPackage: Bool { flags.contains(.isPackage) }
    var isSymlink: Bool { flags.contains(.isSymlink) }
    var isHidden: Bool { flags.contains(.isHidden) }
    var isPermissionDenied: Bool { flags.contains(.isPermissionDenied) }
    var isDuplicateHardLink: Bool { flags.contains(.isDuplicateHardLink) }
    var isRemoved: Bool { flags.contains(.isRemoved) }

    func size(for metric: DiskSizeMetric) -> UInt64 {
        switch metric {
        case .allocated: return allocatedSize
        case .logical: return logicalSize
        }
    }

    func isNavigableDirectory(treatPackagesAsFiles: Bool) -> Bool {
        guard isDirectory, !isRemoved else { return false }
        if treatPackagesAsFiles && isPackage { return false }
        return childCount > 0
    }
}

struct DiskVolumeInfo: Sendable, Equatable, Identifiable {
    let id: String
    let name: String
    let mountPath: String
    let totalBytes: UInt64
    let availableBytes: UInt64
    let importantAvailableBytes: UInt64
    let isInternal: Bool
    let isRemovable: Bool
    let isRootVolume: Bool

    /// APFS purgeable space is the delta between important-usage capacity and strictly free blocks.
    var purgeableBytes: UInt64 {
        importantAvailableBytes > availableBytes ? importantAvailableBytes - availableBytes : 0
    }

    var usedBytes: UInt64 {
        totalBytes > availableBytes ? totalBytes - availableBytes : 0
    }

    var nonPurgeableUsedBytes: UInt64 {
        totalBytes > importantAvailableBytes ? totalBytes - importantAvailableBytes : 0
    }

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(nonPurgeableUsedBytes) / Double(totalBytes)))
    }

    var purgeableFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1 - usedFraction, max(0, Double(purgeableBytes) / Double(totalBytes)))
    }

    var freeFraction: Double {
        max(0, 1 - usedFraction - purgeableFraction)
    }

    /// Unaccounted used space (snapshots, system volumes, restricted folders) when scanning volume root.
    func hiddenSpaceBytes(scannedBytes: UInt64) -> UInt64 {
        usedBytes > scannedBytes ? usedBytes - scannedBytes : 0
    }
}

struct DiskScanProgress: Sendable, Equatable {
    let filesScanned: UInt64
    let directoriesScanned: UInt64
    let bytesCounted: UInt64
    let permissionDeniedCount: UInt64
    let currentPath: String
    let elapsedSeconds: TimeInterval

    var totalItems: UInt64 { filesScanned + directoriesScanned }
}

/// Fast extension-only macOS package check so the scanner never touches LaunchServices off-main.
enum DiskPackageExtensions {
    static let known: Set<String> = [
        "app", "appex", "bundle", "framework", "kext", "plugin", "prefpane", "qlgenerator",
        "saver", "screensaver", "mdimporter", "xpc", "xcodeproj", "xcworkspace", "xcarchive",
        "playground", "rtfd", "pages", "numbers", "key", "photoslibrary", "fcpbundle",
        "logicx", "band", "vmwarevm", "parallels", "sparsebundle", "sparseimage", "pkg", "mpkg",
        "docset", "xcodeproj", "lproj", "dSYM".lowercased()
    ]

    static func isPackageName(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: ".") else { return false }
        let ext = name[name.index(after: dot)...].lowercased()
        guard !ext.isEmpty else { return false }
        return known.contains(ext)
    }
}
