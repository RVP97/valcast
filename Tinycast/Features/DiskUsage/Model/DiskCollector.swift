import Foundation

struct DiskCollectorEntry: Sendable, Equatable, Identifiable {
    var id: String { path }
    let nodeIndex: Int
    let name: String
    let path: String
    let allocatedSize: UInt64
    let logicalSize: UInt64
    let isDirectory: Bool

    func size(for metric: DiskSizeMetric) -> UInt64 {
        switch metric {
        case .allocated: return allocatedSize
        case .logical: return logicalSize
        }
    }
}

/// DaisyDisk-style staging tray with ancestor/descendant deduplication so bytes never double-count.
struct DiskCollector: Sendable, Equatable {
    private(set) var entries: [DiskCollectorEntry] = []

    var isEmpty: Bool { entries.isEmpty }
    var count: Int { entries.count }

    func totalBytes(metric: DiskSizeMetric) -> UInt64 {
        entries.reduce(0) { $0 &+ $1.size(for: metric) }
    }

    func contains(path: String) -> Bool {
        let normalized = Self.normalize(path)
        return entries.contains { $0.path == normalized }
    }

    /// True if `path` itself or any ancestor directory is already staged in the collector.
    func isCovered(path: String) -> Bool {
        let normalized = Self.normalize(path)
        return entries.contains { entry in
            entry.path == normalized || Self.isAncestorPath(entry.path, of: normalized)
        }
    }

    @discardableResult
    mutating func stage(_ entry: DiskCollectorEntry) -> Bool {
        let normalizedPath = Self.normalize(entry.path)
        if isCovered(path: normalizedPath) { return false }
        // Staging a parent directory supersedes any previously staged children inside it.
        entries.removeAll { Self.isAncestorPath(normalizedPath, of: $0.path) }
        let normalizedEntry = DiskCollectorEntry(
            nodeIndex: entry.nodeIndex, name: entry.name, path: normalizedPath,
            allocatedSize: entry.allocatedSize, logicalSize: entry.logicalSize,
            isDirectory: entry.isDirectory)
        entries.append(normalizedEntry)
        return true
    }

    @discardableResult
    mutating func stage(nodeIndex: Int, in tree: DiskScanTree) -> Bool {
        guard let node = tree.node(at: nodeIndex), !node.isRemoved, nodeIndex != tree.rootIndex else {
            return false
        }
        let entry = DiskCollectorEntry(
            nodeIndex: nodeIndex, name: node.name, path: tree.path(of: nodeIndex),
            allocatedSize: node.allocatedSize, logicalSize: node.logicalSize,
            isDirectory: node.isDirectory)
        return stage(entry)
    }

    mutating func remove(path: String) {
        let normalized = Self.normalize(path)
        entries.removeAll { $0.path == normalized }
    }

    mutating func clear() {
        entries.removeAll()
    }

    static func normalize(_ path: String) -> String {
        guard path.count > 1, path.hasSuffix("/") else { return path }
        return String(path.dropLast())
    }

    static func isAncestorPath(_ ancestor: String, of candidate: String) -> Bool {
        let cleanAncestor = normalize(ancestor)
        let cleanCandidate = normalize(candidate)
        if cleanAncestor == cleanCandidate { return false }
        if cleanAncestor == "/" { return cleanCandidate.hasPrefix("/") }
        return cleanCandidate.hasPrefix(cleanAncestor + "/")
    }
}
