import CoreGraphics
import Foundation

struct TreemapTile: Sendable, Equatable, Identifiable {
    var id: Int { nodeIndex }
    let nodeIndex: Int
    let rect: CGRect
    let depth: Int
    let colorIndex: UInt8
    let isDirectory: Bool
    let isContainer: Bool
    let fractionOfRoot: Double
}

/// Bruls-Huizing-van Wijk squarified treemap layout keeping tiles as close to square as possible.
enum DiskTreemapLayout {
    static let defaultMaxDepth = 3
    static let defaultMinTileSide: CGFloat = 4.0

    static func compute(
        tree: DiskScanTree,
        rootIndex: Int,
        metric: DiskSizeMetric,
        bounds: CGRect,
        treatPackagesAsFiles: Bool = false,
        maxDepth: Int = defaultMaxDepth,
        minTileSide: CGFloat = defaultMinTileSide
    ) -> [TreemapTile] {
        guard bounds.width >= minTileSide, bounds.height >= minTileSide,
            let rootNode = tree.node(at: rootIndex), !rootNode.isRemoved
        else { return [] }
        let rootSize = rootNode.size(for: metric)
        guard rootSize > 0 else { return [] }

        var tiles: [TreemapTile] = []
        tiles.reserveCapacity(256)
        var nextBranchColor: UInt8 = 0

        func layoutChildren(
            of parentIndex: Int, in rect: CGRect, depth: Int, inheritedColor: UInt8?
        ) {
            guard depth <= maxDepth, rect.width >= minTileSide, rect.height >= minTileSide else { return }
            let children = tree.directChildren(of: parentIndex, metric: metric, sort: .sizeDescending)
                .filter { tree.size(of: $0, metric: metric) > 0 }
            guard !children.isEmpty else { return }

            let totalSize = children.reduce(UInt64(0)) { $0 &+ tree.size(of: $1, metric: metric) }
            guard totalSize > 0 else { return }

            let items = children.map { idx in
                WeightedItem(index: idx, weight: Double(tree.size(of: idx, metric: metric)))
            }
            let rects = squarify(items: items, in: rect, totalWeight: Double(totalSize))

            for (item, rawRect) in rects {
                let inset: CGFloat = depth == 1 ? 1.5 : 1.0
                let tileRect = rawRect.insetBy(dx: inset, dy: inset)
                guard tileRect.width >= minTileSide, tileRect.height >= minTileSide else { continue }

                let node = tree.nodes[item.index]
                let isBranch = node.isDirectory && !(treatPackagesAsFiles && node.isPackage)
                let color: UInt8
                if !isBranch {
                    color = DiskNode.fileColorIndex
                } else if let inheritedColor {
                    color = inheritedColor
                } else {
                    color = nextBranchColor % DiskNode.paletteCount
                    nextBranchColor &+= 1
                }

                let fraction = Double(node.size(for: metric)) / Double(rootSize)
                let canRecurse =
                    depth < maxDepth
                    && node.isNavigableDirectory(treatPackagesAsFiles: treatPackagesAsFiles)
                    && tileRect.width >= 36 && tileRect.height >= 28

                tiles.append(
                    TreemapTile(
                        nodeIndex: item.index, rect: tileRect, depth: depth, colorIndex: color,
                        isDirectory: isBranch, isContainer: canRecurse, fractionOfRoot: fraction))

                if canRecurse {
                    let headerHeight: CGFloat = tileRect.height >= 46 ? 18 : 2
                    let innerRect = CGRect(
                        x: tileRect.minX + 2,
                        y: tileRect.minY + headerHeight,
                        width: max(0, tileRect.width - 4),
                        height: max(0, tileRect.height - headerHeight - 2))
                    layoutChildren(
                        of: item.index, in: innerRect, depth: depth + 1, inheritedColor: color)
                }
            }
        }

        layoutChildren(of: rootIndex, in: bounds, depth: 1, inheritedColor: nil)
        return tiles
    }

    /// Returns the deepest tile containing `point` so nested files take priority over container frames.
    static func hitTest(point: CGPoint, tiles: [TreemapTile]) -> TreemapTile? {
        var best: TreemapTile?
        for tile in tiles where tile.rect.contains(point) {
            if let current = best {
                if tile.depth >= current.depth { best = tile }
            } else {
                best = tile
            }
        }
        return best
    }

    private struct WeightedItem {
        let index: Int
        let weight: Double
    }

    private static func squarify(
        items: [WeightedItem], in bounds: CGRect, totalWeight: Double
    ) -> [(WeightedItem, CGRect)] {
        guard !items.isEmpty, totalWeight > 0, bounds.width > 0, bounds.height > 0 else { return [] }
        let areaScale = Double(bounds.width * bounds.height) / totalWeight
        let areas = items.map { $0.weight * areaScale }

        var output: [(WeightedItem, CGRect)] = []
        output.reserveCapacity(items.count)
        var remaining = bounds
        var cursor = 0

        while cursor < items.count {
            let shortSide = Double(min(remaining.width, remaining.height))
            guard shortSide > 0 else { break }

            var rowEnd = cursor + 1
            var rowSum = areas[cursor]
            var bestWorst = worstAspectRatio(
                areas: areas[cursor..<rowEnd], sum: rowSum, shortSide: shortSide)

            while rowEnd < items.count {
                let candidateSum = rowSum + areas[rowEnd]
                let candidateWorst = worstAspectRatio(
                    areas: areas[cursor..<(rowEnd + 1)], sum: candidateSum, shortSide: shortSide)
                if candidateWorst <= bestWorst {
                    rowSum = candidateSum
                    bestWorst = candidateWorst
                    rowEnd += 1
                } else {
                    break
                }
            }

            let layoutHorizontal = remaining.width >= remaining.height
            let stripThickness = CGFloat(rowSum / shortSide)

            if layoutHorizontal {
                var y = remaining.minY
                for idx in cursor..<rowEnd {
                    let h = stripThickness > 0 ? CGFloat(areas[idx]) / stripThickness : 0
                    output.append((
                        items[idx],
                        CGRect(x: remaining.minX, y: y, width: stripThickness, height: h)))
                    y += h
                }
                remaining = CGRect(
                    x: remaining.minX + stripThickness, y: remaining.minY,
                    width: max(0, remaining.width - stripThickness), height: remaining.height)
            } else {
                var x = remaining.minX
                for idx in cursor..<rowEnd {
                    let w = stripThickness > 0 ? CGFloat(areas[idx]) / stripThickness : 0
                    output.append((
                        items[idx],
                        CGRect(x: x, y: remaining.minY, width: w, height: stripThickness)))
                    x += w
                }
                remaining = CGRect(
                    x: remaining.minX, y: remaining.minY + stripThickness,
                    width: remaining.width, height: max(0, remaining.height - stripThickness))
            }
            cursor = rowEnd
        }

        return output
    }

    private static func worstAspectRatio(
        areas: ArraySlice<Double>, sum: Double, shortSide: Double
    ) -> Double {
        guard sum > 0, shortSide > 0 else { return .infinity }
        let sideSquared = shortSide * shortSide
        let sumSquared = sum * sum
        var worst = 0.0
        for area in areas where area > 0 {
            let ratio = max((sideSquared * area) / sumSquared, sumSquared / (sideSquared * area))
            if ratio > worst { worst = ratio }
        }
        return worst
    }
}
