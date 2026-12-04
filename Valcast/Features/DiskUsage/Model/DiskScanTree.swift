import Foundation

/// Immutable flat-array scan result: dropping it releases the entire tree in one deallocation.
struct DiskScanTree: Sendable {
    let rootPath: String
    let rootName: String
    private(set) var nodes: [DiskNode]
    let scannedAt: Date
    let duration: TimeInterval
    let totalFiles: UInt64
    let totalDirectories: UInt64
    let permissionDeniedCount: UInt64
    let permissionDeniedPaths: [String]
    let hardLinkDuplicateCount: UInt64
    let hardLinkDuplicateBytesSaved: UInt64
    let volumeSummary: DiskVolumeInfo?
    /// Blocks APFS clones share, counted once rather than per copy.
    var cloneSharedBytesSaved: UInt64 = 0

    var isEmpty: Bool { nodes.isEmpty }
    var rootIndex: Int { 0 }

    func node(at index: Int) -> DiskNode? {
        guard nodes.indices.contains(index) else { return nil }
        return nodes[index]
    }

    func size(of index: Int, metric: DiskSizeMetric) -> UInt64 {
        guard nodes.indices.contains(index) else { return 0 }
        return nodes[index].size(for: metric)
    }

    func childRange(of index: Int) -> Range<Int> {
        guard nodes.indices.contains(index) else { return 0..<0 }
        let node = nodes[index]
        guard node.firstChildIndex >= 0, node.childCount > 0 else { return 0..<0 }
        let start = Int(node.firstChildIndex)
        let end = min(nodes.count, start + Int(node.childCount))
        return start..<end
    }

    /// Reconstructed on demand from parent links so nodes never store duplicate path prefixes.
    func path(of index: Int) -> String {
        guard nodes.indices.contains(index) else { return rootPath }
        if index == 0 { return rootPath }
        var components: [String] = []
        var current = index
        while current > 0 && nodes.indices.contains(current) {
            components.append(nodes[current].name)
            let parent = Int(nodes[current].parentIndex)
            guard parent >= 0, parent != current else { break }
            current = parent
        }
        components.reverse()
        if rootPath == "/" {
            return "/" + components.joined(separator: "/")
        }
        let base = rootPath.hasSuffix("/") ? String(rootPath.dropLast()) : rootPath
        return base + "/" + components.joined(separator: "/")
    }

    func relativePath(of index: Int, from ancestorIndex: Int) -> String {
        guard nodes.indices.contains(index) else { return "" }
        if index == ancestorIndex { return nodes[index].name }
        var components: [String] = []
        var current = index
        while current != ancestorIndex && current >= 0 && nodes.indices.contains(current) {
            components.append(nodes[current].name)
            let parent = Int(nodes[current].parentIndex)
            if parent < 0 || parent == current { break }
            current = parent
        }
        components.reverse()
        return components.joined(separator: "/")
    }

    func breadcrumbs(for index: Int) -> [Int] {
        guard nodes.indices.contains(index) else { return [] }
        var chain: [Int] = []
        var current = index
        while current >= 0 && nodes.indices.contains(current) {
            chain.append(current)
            let parent = Int(nodes[current].parentIndex)
            if parent < 0 || parent == current { break }
            current = parent
        }
        chain.reverse()
        return chain
    }

    func isAncestor(_ ancestor: Int, of descendant: Int) -> Bool {
        guard nodes.indices.contains(ancestor), nodes.indices.contains(descendant) else { return false }
        var current = descendant
        while current >= 0 && nodes.indices.contains(current) {
            if current == ancestor { return true }
            let parent = Int(nodes[current].parentIndex)
            if parent < 0 || parent == current { break }
            current = parent
        }
        return false
    }

    func directChildren(
        of index: Int, metric: DiskSizeMetric, sort: DiskSortOrder
    ) -> [Int] {
        let indices = childRange(of: index).filter { !nodes[$0].isRemoved }
        return sortIndices(indices, metric: metric, sort: sort)
    }

    /// Searches recursively inside the focused subtree when a query is present.
    func visibleItems(
        under index: Int, metric: DiskSizeMetric, sort: DiskSortOrder, query: String,
        treatPackagesAsFiles: Bool, searchLimit: Int = 300
    ) -> [Int] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return directChildren(of: index, metric: metric, sort: sort)
        }
        let needle = trimmed.lowercased()
        var matches: [Int] = []
        var stack: [Int] = [index]
        while let current = stack.popLast() {
            for child in childRange(of: current) {
                let node = nodes[child]
                if node.isRemoved { continue }
                if node.name.lowercased().contains(needle) {
                    matches.append(child)
                }
                if node.isNavigableDirectory(treatPackagesAsFiles: treatPackagesAsFiles) {
                    stack.append(child)
                }
            }
        }
        let sorted = sortIndices(matches, metric: metric, sort: sort)
        if sorted.count > searchLimit {
            return Array(sorted.prefix(searchLimit))
        }
        return sorted
    }

    /// Immediately subtracts trashed items from ancestor totals so UI stays accurate before rescan.
    mutating func markRemoved(indices: Set<Int>) {
        // Skip nodes whose ancestor is also in `indices` so ancestor sizes are never subtracted twice.
        let canonical = indices.filter { idx in
            guard nodes.indices.contains(idx), !nodes[idx].isRemoved else { return false }
            var parent = Int(nodes[idx].parentIndex)
            while parent >= 0 && nodes.indices.contains(parent) {
                if indices.contains(parent) || nodes[parent].isRemoved { return false }
                parent = Int(nodes[parent].parentIndex)
            }
            return true
        }
        for idx in canonical {
            let allocDelta = nodes[idx].allocatedSize
            let logicalDelta = nodes[idx].logicalSize
            let itemDelta = nodes[idx].itemCount
            markSubtreeRemoved(idx)
            var parent = Int(nodes[idx].parentIndex)
            while parent >= 0 && nodes.indices.contains(parent) {
                nodes[parent].allocatedSize =
                    nodes[parent].allocatedSize > allocDelta ? nodes[parent].allocatedSize - allocDelta : 0
                nodes[parent].logicalSize =
                    nodes[parent].logicalSize > logicalDelta ? nodes[parent].logicalSize - logicalDelta : 0
                nodes[parent].itemCount =
                    nodes[parent].itemCount > itemDelta ? nodes[parent].itemCount - itemDelta : 0
                parent = Int(nodes[parent].parentIndex)
            }
        }
    }

    private mutating func markSubtreeRemoved(_ root: Int) {
        var stack: [Int] = [root]
        while let current = stack.popLast() {
            nodes[current].flags.insert(.isRemoved)
            nodes[current].allocatedSize = 0
            nodes[current].logicalSize = 0
            nodes[current].itemCount = 0
            for child in childRange(of: current) where !nodes[child].isRemoved {
                stack.append(child)
            }
        }
    }

    private func sortIndices(_ indices: [Int], metric: DiskSizeMetric, sort: DiskSortOrder) -> [Int] {
        switch sort {
        case .sizeDescending:
            return indices.sorted { lhs, rhs in
                let leftSize = nodes[lhs].size(for: metric)
                let rightSize = nodes[rhs].size(for: metric)
                if leftSize != rightSize { return leftSize > rightSize }
                return nodes[lhs].name.localizedCaseInsensitiveCompare(nodes[rhs].name) == .orderedAscending
            }
        case .nameAscending:
            return indices.sorted { lhs, rhs in
                nodes[lhs].name.localizedCaseInsensitiveCompare(nodes[rhs].name) == .orderedAscending
            }
        case .itemCountDescending:
            return indices.sorted { lhs, rhs in
                if nodes[lhs].itemCount != nodes[rhs].itemCount {
                    return nodes[lhs].itemCount > nodes[rhs].itemCount
                }
                return nodes[lhs].size(for: metric) > nodes[rhs].size(for: metric)
            }
        }
    }
}

/// Intermediate directory node used during scanning before flattening into contiguous `[DiskNode]`.
final class DiskRawNode {
    let name: String
    var allocatedSize: UInt64
    var logicalSize: UInt64
    var flags: DiskNodeFlags
    var children: [DiskRawNode]
    var itemCount: UInt32
    var deniedCount: UInt32

    init(
        name: String, allocatedSize: UInt64 = 0, logicalSize: UInt64 = 0,
        flags: DiskNodeFlags = [], children: [DiskRawNode] = []
    ) {
        self.name = name
        self.allocatedSize = allocatedSize
        self.logicalSize = logicalSize
        self.flags = flags
        self.children = children
        self.itemCount = flags.contains(.isDirectory) ? 0 : 1
        self.deniedCount = flags.contains(.isPermissionDenied) ? 1 : 0
    }
}

enum DiskScanTreeBuilder {
    /// Rolls up sizes bottom-up, sorts children largest-first, and flattens into BFS-contiguous ranges.
    static func build(
        rootPath: String, root: DiskRawNode, scannedAt: Date, duration: TimeInterval,
        totalFiles: UInt64, totalDirectories: UInt64, permissionDeniedCount: UInt64,
        permissionDeniedPaths: [String], hardLinkDuplicateCount: UInt64,
        hardLinkDuplicateBytesSaved: UInt64, volumeSummary: DiskVolumeInfo?,
        cloneSharedBytesSaved: UInt64 = 0
    ) -> DiskScanTree {
        aggregate(root)

        var flat: [DiskNode] = []
        flat.reserveCapacity(Int(min(totalFiles + totalDirectories + 1, 2_000_000)))
        flat.append(makeNode(from: root, parentIndex: DiskNode.noIndex, colorIndex: 0))

        var queue: [(raw: DiskRawNode, flatIndex: Int, branchColor: UInt8?)] = [(root, 0, nil)]
        var head = 0
        var nextBranchColor: UInt8 = 0

        while head < queue.count {
            let (rawParent, parentFlatIndex, inheritedColor) = queue[head]
            head += 1
            guard !rawParent.children.isEmpty else { continue }

            let firstChild = Int32(flat.count)
            let count = Int32(rawParent.children.count)
            flat[parentFlatIndex].firstChildIndex = firstChild
            flat[parentFlatIndex].childCount = count

            for rawChild in rawParent.children {
                let color: UInt8
                if !rawChild.flags.contains(.isDirectory) {
                    color = DiskNode.fileColorIndex
                } else if let inheritedColor {
                    color = inheritedColor
                } else {
                    color = nextBranchColor % DiskNode.paletteCount
                    nextBranchColor &+= 1
                }
                let childIndex = flat.count
                flat.append(makeNode(from: rawChild, parentIndex: Int32(parentFlatIndex), colorIndex: color))
                if !rawChild.children.isEmpty {
                    queue.append((rawChild, childIndex, color))
                }
            }
            // Drop raw references as soon as flattened so peak RAM stays minimal during construction.
            rawParent.children.removeAll(keepingCapacity: false)
        }

        return DiskScanTree(
            rootPath: rootPath, rootName: root.name, nodes: flat, scannedAt: scannedAt,
            duration: duration, totalFiles: totalFiles, totalDirectories: totalDirectories,
            permissionDeniedCount: permissionDeniedCount, permissionDeniedPaths: permissionDeniedPaths,
            hardLinkDuplicateCount: hardLinkDuplicateCount,
            hardLinkDuplicateBytesSaved: hardLinkDuplicateBytesSaved, volumeSummary: volumeSummary,
            cloneSharedBytesSaved: cloneSharedBytesSaved)
    }

    private static func aggregate(_ root: DiskRawNode) {
        // Explicit post-order stack avoids recursion stack overflow on deeply nested folders.
        var stack: [(node: DiskRawNode, expanded: Bool)] = [(root, false)]
        while let current = stack.popLast() {
            let node = current.node
            if !current.expanded {
                if node.children.isEmpty { continue }
                stack.append((node, true))
                for child in node.children where !child.children.isEmpty {
                    stack.append((child, false))
                }
            } else {
                var allocTotal: UInt64 = 0
                var logicalTotal: UInt64 = 0
                var items: UInt32 = 0
                var denied: UInt32 = node.flags.contains(.isPermissionDenied) ? 1 : 0
                for child in node.children {
                    allocTotal &+= child.allocatedSize
                    logicalTotal &+= child.logicalSize
                    items = items.addingReportingOverflow(child.itemCount).partialValue
                    if child.flags.contains(.isDirectory) {
                        items = items.addingReportingOverflow(1).partialValue
                    }
                    denied = denied.addingReportingOverflow(child.deniedCount).partialValue
                }
                node.allocatedSize = allocTotal
                node.logicalSize = logicalTotal
                node.itemCount = items
                node.deniedCount = denied
                node.children.sort { lhs, rhs in
                    if lhs.allocatedSize != rhs.allocatedSize {
                        return lhs.allocatedSize > rhs.allocatedSize
                    }
                    if lhs.logicalSize != rhs.logicalSize {
                        return lhs.logicalSize > rhs.logicalSize
                    }
                    return lhs.name < rhs.name
                }
            }
        }
    }

    private static func makeNode(from raw: DiskRawNode, parentIndex: Int32, colorIndex: UInt8) -> DiskNode {
        DiskNode(
            name: raw.name, parentIndex: parentIndex, firstChildIndex: DiskNode.noIndex, childCount: 0,
            allocatedSize: raw.allocatedSize, logicalSize: raw.logicalSize, itemCount: raw.itemCount,
            deniedCount: raw.deniedCount, flags: raw.flags, colorIndex: colorIndex)
    }
}
