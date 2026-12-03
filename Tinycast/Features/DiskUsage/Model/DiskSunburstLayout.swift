import CoreGraphics
import Foundation

struct SunburstSlice: Sendable, Equatable, Identifiable {
    var id: Int { nodeIndex }
    let nodeIndex: Int
    let depth: Int
    let startAngle: Double
    let endAngle: Double
    let innerRadius: Double
    let outerRadius: Double
    let colorIndex: UInt8
    let isDirectory: Bool
    let fractionOfRoot: Double

    var sweepAngle: Double { endAngle - startAngle }
    var midAngle: Double { (startAngle + endAngle) * 0.5 }
}

enum SunburstHit: Sendable, Equatable {
    case center
    case slice(SunburstSlice)
    case outside
}

enum DiskSunburstLayout {
    static let defaultMaxDepth = 5
    static let defaultInnerRadiusRatio = 0.27
    static let defaultMinSweepRadians = 0.008
    private static let startOffset = -Double.pi / 2.0
    private static let fullCircle = Double.pi * 2.0

    /// Computes DaisyDisk-style concentric radial arcs around `rootIndex` with top-level color spread.
    static func compute(
        tree: DiskScanTree,
        rootIndex: Int,
        metric: DiskSizeMetric,
        treatPackagesAsFiles: Bool = false,
        maxDepth: Int = defaultMaxDepth,
        innerRadiusRatio: Double = defaultInnerRadiusRatio,
        minSweepRadians: Double = defaultMinSweepRadians
    ) -> [SunburstSlice] {
        guard let rootNode = tree.node(at: rootIndex), !rootNode.isRemoved else { return [] }
        let rootSize = rootNode.size(for: metric)
        guard rootSize > 0, maxDepth >= 1 else { return [] }

        let radialSpan = 1.0 - innerRadiusRatio
        let ringStep = radialSpan / Double(maxDepth)
        var slices: [SunburstSlice] = []
        slices.reserveCapacity(256)

        // Spread branch hues across the focused folder's direct children so every zoom level stays vivid.
        var nextBranchColor: UInt8 = 0

        func emitChildren(
            of parentIndex: Int, depth: Int, parentStart: Double, parentSweep: Double,
            inheritedColor: UInt8?
        ) {
            guard depth <= maxDepth else { return }
            let children = tree.directChildren(of: parentIndex, metric: metric, sort: .sizeDescending)
            guard !children.isEmpty else { return }

            let totalChildSize = children.reduce(UInt64(0)) { $0 &+ tree.size(of: $1, metric: metric) }
            guard totalChildSize > 0 else { return }

            let inner = innerRadiusRatio + ringStep * Double(depth - 1)
            let outer = innerRadiusRatio + ringStep * Double(depth)
            var cursor = parentStart

            for childIndex in children {
                let child = tree.nodes[childIndex]
                let childSize = child.size(for: metric)
                guard childSize > 0 else { continue }

                let sweep = parentSweep * (Double(childSize) / Double(totalChildSize))
                let sliceStart = cursor
                let sliceEnd = cursor + sweep
                cursor = sliceEnd

                guard sweep >= minSweepRadians else { continue }

                let isBranch = child.isDirectory && !(treatPackagesAsFiles && child.isPackage)
                let color: UInt8
                if !isBranch {
                    color = DiskNode.fileColorIndex
                } else if let inheritedColor {
                    color = inheritedColor
                } else {
                    color = nextBranchColor % DiskNode.paletteCount
                    nextBranchColor &+= 1
                }

                let fraction = Double(childSize) / Double(rootSize)
                slices.append(
                    SunburstSlice(
                        nodeIndex: childIndex, depth: depth, startAngle: sliceStart, endAngle: sliceEnd,
                        innerRadius: inner, outerRadius: outer, colorIndex: color,
                        isDirectory: isBranch, fractionOfRoot: fraction))

                if depth < maxDepth, child.isNavigableDirectory(treatPackagesAsFiles: treatPackagesAsFiles) {
                    emitChildren(
                        of: childIndex, depth: depth + 1, parentStart: sliceStart, parentSweep: sweep,
                        inheritedColor: color)
                }
            }
        }

        emitChildren(
            of: rootIndex, depth: 1, parentStart: startOffset, parentSweep: fullCircle,
            inheritedColor: nil)
        return slices
    }

    /// Maps a point in canvas coordinates to the center hub, a radial slice, or outside the chart.
    static func hitTest(
        point: CGPoint,
        center: CGPoint,
        radius: CGFloat,
        innerRadiusRatio: Double = defaultInnerRadiusRatio,
        slices: [SunburstSlice]
    ) -> SunburstHit {
        guard radius > 0 else { return .outside }
        let dx = Double(point.x - center.x)
        let dy = Double(point.y - center.y)
        let normalizedRadius = hypot(dx, dy) / Double(radius)
        if normalizedRadius > 1.0 { return .outside }
        if normalizedRadius < innerRadiusRatio { return .center }

        var angle = atan2(dy, dx)
        if angle < startOffset { angle += fullCircle }

        for slice in slices {
            if normalizedRadius >= slice.innerRadius && normalizedRadius <= slice.outerRadius
                && angle >= slice.startAngle && angle <= slice.endAngle
            {
                return .slice(slice)
            }
        }
        return .outside
    }
}
