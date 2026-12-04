import CoreGraphics
import Foundation

/// Transient state for an open Disk Usage window; cleared completely on window close for zero idle RAM.
@MainActor
@Observable
final class DiskUsageSession {
    enum Phase: Equatable {
        case home
        case scanning(targetName: String, targetPath: String)
        case ready
        case failed(message: String)
    }

    var phase: Phase = .home
    var volumes: [DiskVolumeInfo] = []
    var quickLocations: [DiskQuickLocation] = []
    var hasFullDiskAccess = false

    var progress: DiskScanProgress?
    var tree: DiskScanTree?
    var focusedNodeIndex: Int = 0
    var selectedNodeIndex: Int?
    var hoveredNodeIndex: Int?
    var isHoveringCenterHub = false

    var visualizationMode: DiskVisualizationMode = .sunburst
    var sizeMetric: DiskSizeMetric = .allocated
    var sortOrder: DiskSortOrder = .sizeDescending
    var treatPackagesAsFiles = false
    var searchQuery = ""
    var isSearchFocused = false
    var showDeniedList = false
    var isTrashing = false

    var collector = DiskCollector()

    /// Incremented whenever the focused subtree or display options mutate so layouts stay in sync.
    var layoutRevision: Int = 0
    /// Set only by a user zoom, so a rescan or trash that moves the focus never plays one.
    @ObservationIgnored private(set) var lastZoom: (from: Int, to: Int)?
    @ObservationIgnored private(set) var zoomSourceSlices: [SunburstSlice] = []
    @ObservationIgnored private var cachedSunburstKey: SunburstCacheKey?
    @ObservationIgnored private var cachedSunburstSlices: [SunburstSlice] = []
    @ObservationIgnored private var cachedTreemapKey: TreemapCacheKey?
    @ObservationIgnored private var cachedTreemapTiles: [TreemapTile] = []

    private struct SunburstCacheKey: Equatable {
        let revision: Int
        let rootIndex: Int
        let metric: DiskSizeMetric
        let treatPackagesAsFiles: Bool
    }

    private struct TreemapCacheKey: Equatable {
        let revision: Int
        let rootIndex: Int
        let metric: DiskSizeMetric
        let treatPackagesAsFiles: Bool
        let widthBucket: Int
        let heightBucket: Int
    }

    func refreshEnvironment() {
        volumes = DiskVolumeProvider.mountedVolumes()
        quickLocations = DiskVolumeProvider.quickLocations()
        hasFullDiskAccess = Permissions.hasFullDiskAccess()
    }

    func applyScanTree(_ newTree: DiskScanTree) {
        tree = newTree
        focusedNodeIndex = newTree.rootIndex
        selectedNodeIndex = nil
        hoveredNodeIndex = nil
        isHoveringCenterHub = false
        searchQuery = ""
        showDeniedList = false
        progress = nil
        collector.clear()
        phase = .ready
        invalidateLayouts()
    }

    func focus(nodeIndex: Int) {
        guard let tree, let node = tree.node(at: nodeIndex),
            node.isNavigableDirectory(treatPackagesAsFiles: treatPackagesAsFiles) || nodeIndex == tree.rootIndex
        else { return }
        let previous = focusedNodeIndex
        focusedNodeIndex = nodeIndex
        selectedNodeIndex = nil
        hoveredNodeIndex = nil
        isHoveringCenterHub = false
        let leaving = cachedSlices(of: previous)
        invalidateLayouts()
        zoomSourceSlices = leaving
        lastZoom = (previous, focusedNodeIndex)
    }

    func zoomOut() {
        guard let tree, focusedNodeIndex != tree.rootIndex,
            let node = tree.node(at: focusedNodeIndex),
            node.parentIndex >= 0
        else { return }
        let previous = focusedNodeIndex
        focusedNodeIndex = Int(node.parentIndex)
        selectedNodeIndex = nil
        hoveredNodeIndex = nil
        isHoveringCenterHub = false
        let leaving = cachedSlices(of: previous)
        invalidateLayouts()
        zoomSourceSlices = leaving
        lastZoom = (previous, focusedNodeIndex)
    }

    func returnHome() {
        tree = nil
        progress = nil
        focusedNodeIndex = 0
        selectedNodeIndex = nil
        hoveredNodeIndex = nil
        isHoveringCenterHub = false
        searchQuery = ""
        showDeniedList = false
        collector.clear()
        phase = .home
        invalidateLayouts()
        refreshEnvironment()
    }

    /// Drops every scan buffer and layout cache immediately when the window closes.
    func releaseAllMemory() {
        tree = nil
        progress = nil
        volumes = []
        quickLocations = []
        focusedNodeIndex = 0
        selectedNodeIndex = nil
        hoveredNodeIndex = nil
        isHoveringCenterHub = false
        searchQuery = ""
        isSearchFocused = false
        showDeniedList = false
        isTrashing = false
        collector.clear()
        phase = .home
        invalidateLayouts()
    }

    func invalidateLayouts() {
        layoutRevision &+= 1
        lastZoom = nil
        zoomSourceSlices = []
        cachedSunburstKey = nil
        cachedSunburstSlices.removeAll(keepingCapacity: false)
        cachedTreemapKey = nil
        cachedTreemapTiles.removeAll(keepingCapacity: false)
    }

    /// The ring a zoom leaves, kept so its first frame never recomputes the layout on main.
    private func cachedSlices(of root: Int) -> [SunburstSlice] {
        cachedSunburstKey?.rootIndex == root ? cachedSunburstSlices : []
    }

    func sunburstSlices() -> [SunburstSlice] {
        guard let tree else { return [] }
        let key = SunburstCacheKey(
            revision: layoutRevision, rootIndex: focusedNodeIndex, metric: sizeMetric,
            treatPackagesAsFiles: treatPackagesAsFiles)
        if cachedSunburstKey == key { return cachedSunburstSlices }
        let computed = DiskSunburstLayout.compute(
            tree: tree, rootIndex: focusedNodeIndex, metric: sizeMetric,
            treatPackagesAsFiles: treatPackagesAsFiles)
        cachedSunburstKey = key
        cachedSunburstSlices = computed
        return computed
    }

    func treemapTiles(in size: CGSize) -> [TreemapTile] {
        guard let tree, size.width >= 16, size.height >= 16 else { return [] }
        let key = TreemapCacheKey(
            revision: layoutRevision, rootIndex: focusedNodeIndex, metric: sizeMetric,
            treatPackagesAsFiles: treatPackagesAsFiles,
            widthBucket: Int(size.width.rounded()), heightBucket: Int(size.height.rounded()))
        if cachedTreemapKey == key { return cachedTreemapTiles }
        let bounds = CGRect(origin: .zero, size: size)
        let computed = DiskTreemapLayout.compute(
            tree: tree, rootIndex: focusedNodeIndex, metric: sizeMetric, bounds: bounds,
            treatPackagesAsFiles: treatPackagesAsFiles)
        cachedTreemapKey = key
        cachedTreemapTiles = computed
        return computed
    }

    func activeTargetNodeIndex() -> Int? {
        if let hoveredNodeIndex { return hoveredNodeIndex }
        return selectedNodeIndex
    }

    func applyTrashedEntries(_ trashed: [DiskCollectorEntry]) {
        guard !trashed.isEmpty else { return }
        var removedIndices = Set<Int>()
        for entry in trashed {
            collector.remove(path: entry.path)
            removedIndices.insert(entry.nodeIndex)
        }
        tree?.markRemoved(indices: removedIndices)
        if let tree, let focused = tree.node(at: focusedNodeIndex), focused.isRemoved {
            focusedNodeIndex = tree.rootIndex
        }
        if let selectedNodeIndex, tree?.node(at: selectedNodeIndex)?.isRemoved == true {
            self.selectedNodeIndex = nil
        }
        if let hoveredNodeIndex, tree?.node(at: hoveredNodeIndex)?.isRemoved == true {
            self.hoveredNodeIndex = nil
        }
        invalidateLayouts()
    }
}
