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

/// One focus change, keyed on the folder's slice in whichever of the two layouts is wider.
struct SunburstZoom: Sendable, Equatable {
    enum Direction: Sendable, Equatable {
        case zoomIn
        case zoomOut
    }

    let direction: Direction
    let anchor: SunburstSlice
    /// Old slices with no counterpart in the new layout, drawn only while the zoom runs.
    let outgoing: [SunburstSlice]
}

/// DaisyDisk-style zoom geometry: the focused wedge sweeps open into the full ring, or folds back.
enum DiskSunburstZoomMath {
    private static let startOffset = -Double.pi / 2.0
    private static let fullCircle = Double.pi * 2.0
    private static let angleTolerance = 1e-9

    /// `previous` is the layout on screen before the focus changed; nil when the two are unrelated.
    static func zoom(
        from previousFocus: Int,
        to newFocus: Int,
        previous: [SunburstSlice],
        current: [SunburstSlice],
        maxDepth: Int = DiskSunburstLayout.defaultMaxDepth
    ) -> SunburstZoom? {
        if let anchor = previous.first(where: { $0.nodeIndex == newFocus }) {
            let outgoing = previous.filter { !isDescendant($0, of: anchor) }
            return SunburstZoom(direction: .zoomIn, anchor: anchor, outgoing: outgoing)
        }
        if let anchor = current.first(where: { $0.nodeIndex == previousFocus }) {
            let outgoing = previous.filter { $0.depth + anchor.depth > maxDepth }
            return SunburstZoom(direction: .zoomOut, anchor: anchor, outgoing: outgoing)
        }
        return nil
    }

    /// Where a slice of the new layout sits at `progress` (0 = the old view, 1 = settled).
    static func incoming(
        _ slice: SunburstSlice,
        zoom: SunburstZoom,
        progress: Double,
        innerRadiusRatio: Double = DiskSunburstLayout.defaultInnerRadiusRatio,
        maxDepth: Int = DiskSunburstLayout.defaultMaxDepth
    ) -> (slice: SunburstSlice, opacity: Double) {
        let step = ringStep(innerRadiusRatio: innerRadiusRatio, maxDepth: maxDepth)
        let anchor = zoom.anchor
        let origin: SunburstSlice
        let opacity: Double
        switch zoom.direction {
        case .zoomIn:
            origin = squeeze(slice, into: anchor, radialShift: step * Double(anchor.depth))
            opacity = slice.depth + anchor.depth > maxDepth ? progress : 1
        case .zoomOut:
            if isDescendant(slice, of: anchor) {
                origin = unfold(slice, from: anchor, radialShift: -step * Double(anchor.depth))
                opacity = 1
            } else if slice.nodeIndex == anchor.nodeIndex {
                origin = unfold(slice, from: anchor, radialShift: -step * Double(anchor.depth))
                opacity = progress
            } else {
                origin = slice
                opacity = progress
            }
        }
        return (interpolate(from: origin, to: slice, progress: progress), opacity)
    }

    /// Where a slice of the old layout sits at `progress` as it leaves.
    static func outgoing(
        _ slice: SunburstSlice,
        zoom: SunburstZoom,
        progress: Double,
        innerRadiusRatio: Double = DiskSunburstLayout.defaultInnerRadiusRatio,
        maxDepth: Int = DiskSunburstLayout.defaultMaxDepth
    ) -> (slice: SunburstSlice, opacity: Double) {
        switch zoom.direction {
        case .zoomIn:
            // Leaves faster than the incoming wedge grows, so the two never read as one smear.
            return (slice, max(0, 1 - progress * 2))
        case .zoomOut:
            let step = ringStep(innerRadiusRatio: innerRadiusRatio, maxDepth: maxDepth)
            let target = squeeze(slice, into: zoom.anchor, radialShift: step * Double(zoom.anchor.depth))
            return (interpolate(from: slice, to: target, progress: progress), 1 - progress)
        }
    }

    static func isDescendant(_ slice: SunburstSlice, of anchor: SunburstSlice) -> Bool {
        slice.depth > anchor.depth
            && slice.startAngle >= anchor.startAngle - angleTolerance
            && slice.endAngle <= anchor.endAngle + angleTolerance
    }

    private static func ringStep(innerRadiusRatio: Double, maxDepth: Int) -> Double {
        (1.0 - innerRadiusRatio) / Double(max(maxDepth, 1))
    }

    /// Maps a full-ring slice into `anchor`'s wedge: how the zoomed view looked from outside.
    private static func squeeze(
        _ slice: SunburstSlice, into anchor: SunburstSlice, radialShift: Double
    ) -> SunburstSlice {
        let scale = anchor.sweepAngle / fullCircle
        return reshaped(
            slice,
            start: anchor.startAngle + (slice.startAngle - startOffset) * scale,
            end: anchor.startAngle + (slice.endAngle - startOffset) * scale,
            radialShift: radialShift)
    }

    /// Maps a slice inside `anchor`'s wedge out to the full ring: how it looked zoomed in.
    private static func unfold(
        _ slice: SunburstSlice, from anchor: SunburstSlice, radialShift: Double
    ) -> SunburstSlice {
        let sweep = max(anchor.sweepAngle, angleTolerance)
        return reshaped(
            slice,
            start: startOffset + (slice.startAngle - anchor.startAngle) / sweep * fullCircle,
            end: startOffset + (slice.endAngle - anchor.startAngle) / sweep * fullCircle,
            radialShift: radialShift)
    }

    private static func interpolate(
        from origin: SunburstSlice, to target: SunburstSlice, progress: Double
    ) -> SunburstSlice {
        let t = min(max(progress, 0), 1)
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        return SunburstSlice(
            nodeIndex: target.nodeIndex, depth: target.depth,
            startAngle: lerp(origin.startAngle, target.startAngle),
            endAngle: lerp(origin.endAngle, target.endAngle),
            innerRadius: max(0, lerp(origin.innerRadius, target.innerRadius)),
            outerRadius: max(0, lerp(origin.outerRadius, target.outerRadius)),
            colorIndex: target.colorIndex, isDirectory: target.isDirectory,
            fractionOfRoot: target.fractionOfRoot)
    }

    private static func reshaped(
        _ slice: SunburstSlice, start: Double, end: Double, radialShift: Double
    ) -> SunburstSlice {
        SunburstSlice(
            nodeIndex: slice.nodeIndex, depth: slice.depth,
            startAngle: start, endAngle: end,
            innerRadius: slice.innerRadius + radialShift,
            outerRadius: slice.outerRadius + radialShift,
            colorIndex: slice.colorIndex, isDirectory: slice.isDirectory,
            fractionOfRoot: slice.fractionOfRoot)
    }
}
