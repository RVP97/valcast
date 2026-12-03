import Foundation

enum DiskSizeFormat {
    private static let units = ["B", "KB", "MB", "GB", "TB", "PB"]

    /// Finder-style base-10 formatting without allocating a `ByteCountFormatter` per frame.
    static func bytes(_ count: UInt64) -> String {
        if count < 1000 { return "\(count) B" }
        var value = Double(count)
        var unitIndex = 0
        while value >= 1000 && unitIndex < units.count - 1 {
            value /= 1000
            unitIndex += 1
        }
        let formatted: String
        if value >= 100 {
            formatted = String(format: "%.0f", value)
        } else if value >= 10 {
            formatted = String(format: "%.1f", value)
        } else {
            formatted = String(format: "%.2f", value)
        }
        return "\(formatted) \(units[unitIndex])"
    }

    static func percentage(_ fraction: Double) -> String {
        let clamped = min(1, max(0, fraction))
        let pct = clamped * 100
        if pct == 0 { return "0%" }
        if pct < 0.1 { return "<0.1%" }
        if pct >= 10 { return String(format: "%.0f%%", pct) }
        return String(format: "%.1f%%", pct)
    }

    static func itemCount(_ count: UInt64) -> String {
        count.formatted(.number)
    }
}

struct DiskFileIdentity: Hashable, Sendable {
    let deviceID: UInt64
    let inode: UInt64
}

/// APFS clones share blocks: a clone group's data counts once, each later copy only its own edits.
struct DiskCloneAccounting: Sendable {
    private var seen: Set<DiskFileIdentity> = []
    private(set) var bytesSaved: UInt64 = 0

    /// `privateSize` is what only this file holds; nil when the volume does not track clones.
    mutating func countedSize(
        deviceID: UInt64, cloneID: UInt64, cloneRefCount: UInt32, allocatedSize: UInt64,
        privateSize: UInt64?
    ) -> UInt64 {
        guard cloneRefCount > 1, cloneID != 0, let privateSize else { return allocatedSize }
        if seen.insert(DiskFileIdentity(deviceID: deviceID, inode: cloneID)).inserted {
            return allocatedSize
        }
        let counted = min(privateSize, allocatedSize)
        bytesSaved &+= allocatedSize - counted
        return counted
    }
}

/// Tracks multi-link files by `(dev, ino)` so hard links are only counted once per scan.
struct DiskHardLinkAccounting: Sendable {
    private var seen: Set<DiskFileIdentity> = []
    private(set) var duplicateCount: UInt64 = 0
    private(set) var duplicateAllocatedBytesSaved: UInt64 = 0
    private(set) var duplicateLogicalBytesSaved: UInt64 = 0

    /// Returns `true` if this inode was already counted and should contribute zero bytes.
    mutating func recordIfDuplicate(
        deviceID: UInt64, inode: UInt64, linkCount: UInt32, allocatedSize: UInt64, logicalSize: UInt64
    ) -> Bool {
        guard linkCount > 1, inode != 0 else { return false }
        let identity = DiskFileIdentity(deviceID: deviceID, inode: inode)
        if seen.insert(identity).inserted {
            return false
        }
        duplicateCount += 1
        duplicateAllocatedBytesSaved &+= allocatedSize
        duplicateLogicalBytesSaved &+= logicalSize
        return true
    }
}
