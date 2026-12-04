import SwiftUI

struct DiskSunburstCanvasView: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hoverPoint: CGPoint?
    @State private var zoom: SunburstZoom?
    @State private var zoomCount = 0

    private var session: DiskUsageSession { coordinator.session }

    var body: some View {
        let isDark = colorScheme == .dark
        let slices = session.sunburstSlices()
        let hoveredIndex = session.hoveredNodeIndex
        let selectedIndex = session.selectedNodeIndex
        let hoveringHub = session.isHoveringCenterHub
        let hoveredSlice = hoveredIndex.flatMap { target in
            slices.first { $0.nodeIndex == target }
        }
        let hoveredAccent = hoveredSlice.map {
            DiskUsagePalette.color(index: $0.colorIndex, depth: 1, isDark: isDark)
        }

        GeometryReader { proxy in
            let size = proxy.size
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = max(10, min(size.width, size.height) * 0.45)
            let hubDiameter = radius * CGFloat(DiskSunburstLayout.defaultInnerRadiusRatio) * 1.88

            ZStack(alignment: .topLeading) {
                KeyframeAnimator(initialValue: 1.0, trigger: zoomCount) { progress in
                    Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { context, canvasSize in
                        let canvasCenter = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                        let canvasRadius = max(10, min(canvasSize.width, canvasSize.height) * 0.45)
                        let separator = DiskUsagePalette.separatorStroke(isDark: isDark)
                        let highlightBevel = DiskUsagePalette.hoverBevelStroke(isDark: isDark)
                        let highlightSheen = DiskUsagePalette.hoverInnerSheen(isDark: isDark)
                        var highlightedSlices: [SunburstSlice] = []

                        if let zoom, progress < 1 {
                            drawZoom(
                                zoom, progress: progress, slices: slices, in: context,
                                center: canvasCenter, radius: canvasRadius, isDark: isDark)
                        } else {
                            for slice in slices {
                                let isHighlighted = slice.nodeIndex == hoveredIndex || slice.nodeIndex == selectedIndex
                                if isHighlighted {
                                    highlightedSlices.append(slice)
                                    continue
                                }
                                let isDimmed = hoveredIndex != nil
                                drawSlice(
                                    slice, in: &context, center: canvasCenter, radius: canvasRadius,
                                    isDark: isDark, highlighted: false, dimmed: isDimmed,
                                    separator: separator, bevel: highlightBevel, sheen: highlightSheen)
                            }

                            // Draw highlighted slices last so their bevel strokes sit cleanly above neighbors.
                            for slice in highlightedSlices {
                                drawSlice(
                                    slice, in: &context, center: canvasCenter, radius: canvasRadius,
                                    isDark: isDark, highlighted: true, dimmed: false,
                                    separator: separator, bevel: highlightBevel, sheen: highlightSheen)
                            }
                        }

                        let hubR = canvasRadius * CGFloat(DiskSunburstLayout.defaultInnerRadiusRatio) - 2
                        if hubR > 4 {
                            let haloOuterR = hubR + 10
                            let haloColor = DiskUsagePalette.hubHaloColor(
                                isDark: isDark, accentColor: hoveredAccent, hoveringHub: hoveringHub)
                            let haloRect = CGRect(
                                x: canvasCenter.x - haloOuterR, y: canvasCenter.y - haloOuterR,
                                width: haloOuterR * 2, height: haloOuterR * 2)
                            context.fill(
                                Path(ellipseIn: haloRect),
                                with: .radialGradient(
                                    Gradient(stops: [
                                        .init(color: haloColor, location: 0.0),
                                        .init(color: haloColor.opacity(0.45), location: 0.55),
                                        .init(color: .clear, location: 1.0)
                                    ]),
                                    center: canvasCenter,
                                    startRadius: max(1, hubR - 1),
                                    endRadius: haloOuterR))

                            let hubRect = CGRect(
                                x: canvasCenter.x - hubR, y: canvasCenter.y - hubR,
                                width: hubR * 2, height: hubR * 2)
                            let hubPath = Path(ellipseIn: hubRect)
                            let hubColors = DiskUsagePalette.hubGradientColors(
                                isDark: isDark, hovering: hoveringHub)
                            context.fill(
                                hubPath,
                                with: .radialGradient(
                                    Gradient(colors: hubColors),
                                    center: CGPoint(x: canvasCenter.x, y: canvasCenter.y - hubR * 0.25),
                                    startRadius: 0,
                                    endRadius: hubR * 1.2))
                            let rimColor = hoveredAccent?.opacity(isDark ? 0.65 : 0.55)
                                ?? (hoveringHub ? Color.accentColor.opacity(0.7) : Theme.Colors.border)
                            context.stroke(hubPath, with: .color(rimColor), lineWidth: hoveredAccent != nil ? 1.5 : 1)
                        }
                    }
                } keyframes: { _ in
                    MoveKeyframe(0.0)
                    SpringKeyframe(1.0, duration: Self.zoomDuration, spring: .smooth)
                }
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let point):
                        hoverPoint = point
                        updateHover(point: point, center: center, radius: radius, slices: slices)
                    case .ended:
                        hoverPoint = nil
                        session.hoveredNodeIndex = nil
                        session.isHoveringCenterHub = false
                    }
                }
                .simultaneousGesture(
                    SpatialTapGesture(coordinateSpace: .local).onEnded { value in
                        handleTap(at: value.location, center: center, radius: radius, slices: slices)
                    }
                )
                .contextMenu {
                    if let target = hoveredIndex ?? selectedIndex,
                        let tree = session.tree, let node = tree.node(at: target)
                    {
                        DiskUsageNodeContextMenu(nodeIndex: target, node: node)
                    }
                }

                centerHubLabel(diameter: hubDiameter)
                    .position(center)
                    .allowsHitTesting(false)

                if let hoveredIndex, let tree = session.tree, let node = tree.node(at: hoveredIndex) {
                    let callout = DiskUsageHoverTooltip(
                        nodeIndex: hoveredIndex, node: node, tree: tree,
                        rootIndex: session.focusedNodeIndex, metric: session.sizeMetric,
                        isStaged: session.collector.isCovered(path: tree.path(of: hoveredIndex)),
                        swatchColor: hoveredAccent)
                    if let anchor = hoverPoint, size.width >= 360, size.height >= 260 {
                        let pos = calloutPosition(for: anchor, center: center, canvasSize: size)
                        callout
                            .position(pos)
                            .allowsHitTesting(false)
                    } else {
                        callout
                            .padding(Theme.Spacing.xl)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .onChange(of: session.focusedNodeIndex) { previous, current in
            beginZoom(from: previous, to: current)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Sunburst disk usage chart"))
    }

    private static let zoomDuration: TimeInterval = 0.38

    private func beginZoom(from previous: Int, to current: Int) {
        guard Motion.isEnabled, !reduceMotion, let tree = session.tree,
            let last = session.lastZoom, last.from == previous, last.to == current
        else {
            zoom = nil
            return
        }
        let kept = session.zoomSourceSlices
        let before = kept.isEmpty
            ? DiskSunburstLayout.compute(
                tree: tree, rootIndex: previous, metric: session.sizeMetric,
                treatPackagesAsFiles: session.treatPackagesAsFiles)
            : kept
        zoom = DiskSunburstZoomMath.zoom(
            from: previous, to: current, previous: before, current: session.sunburstSlices())
        if zoom != nil { zoomCount &+= 1 }
    }

    private func drawZoom(
        _ zoom: SunburstZoom,
        progress: Double,
        slices: [SunburstSlice],
        in context: GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        isDark: Bool
    ) {
        let separator = DiskUsagePalette.separatorStroke(isDark: isDark)
        let bevel = DiskUsagePalette.hoverBevelStroke(isDark: isDark)
        let sheen = DiskUsagePalette.hoverInnerSheen(isDark: isDark)
        func paint(_ frame: (slice: SunburstSlice, opacity: Double)) {
            guard frame.opacity > 0.01, frame.slice.sweepAngle > 0 else { return }
            var layer = context
            layer.opacity = frame.opacity
            drawSlice(
                frame.slice, in: &layer, center: center, radius: radius, isDark: isDark,
                highlighted: false, dimmed: false, separator: separator, bevel: bevel, sheen: sheen)
        }
        for slice in zoom.outgoing {
            paint(DiskSunburstZoomMath.outgoing(slice, zoom: zoom, progress: progress))
        }
        for slice in slices {
            paint(DiskSunburstZoomMath.incoming(slice, zoom: zoom, progress: progress))
        }
    }

    private func drawSlice(
        _ slice: SunburstSlice,
        in context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        isDark: Bool,
        highlighted: Bool,
        dimmed: Bool,
        separator: Color,
        bevel: Color,
        sheen: Color
    ) {
        let innerR = radius * CGFloat(slice.innerRadius)
        let outerR = radius * CGFloat(slice.outerRadius) + (highlighted ? 2.5 : 0)
        let colors = DiskUsagePalette.sliceRadialColors(
            index: slice.colorIndex, depth: slice.depth, isDark: isDark,
            highlighted: highlighted, dimmed: dimmed)
        let path = wedgePath(
            center: center, innerRadius: innerR, outerRadius: outerR,
            startAngle: slice.startAngle, endAngle: slice.endAngle)

        context.fill(
            path,
            with: .radialGradient(
                Gradient(colors: [colors.inner, colors.outer]),
                center: center,
                startRadius: innerR,
                endRadius: outerR))

        if highlighted {
            var innerArc = Path()
            innerArc.addArc(
                center: center, radius: innerR + 1.2,
                startAngle: Angle(radians: slice.startAngle),
                endAngle: Angle(radians: slice.endAngle), clockwise: false)
            context.stroke(innerArc, with: .color(sheen), lineWidth: 1.5)
            context.stroke(path, with: .color(bevel), lineWidth: 1.75)
        } else {
            context.stroke(path, with: .color(separator), lineWidth: 0.9)
        }
    }

    private func calloutPosition(for point: CGPoint, center: CGPoint, canvasSize: CGSize) -> CGPoint {
        let badgeHalfW: CGFloat = 148
        let badgeHalfH: CGFloat = 46
        let margin: CGFloat = 14
        let placeLeft = point.x > center.x
        let placeAbove = point.y > center.y
        let rawX = point.x + (placeLeft ? -(badgeHalfW + 18) : (badgeHalfW + 18))
        let rawY = point.y + (placeAbove ? -(badgeHalfH + 16) : (badgeHalfH + 16))
        let clampedX = min(max(rawX, badgeHalfW + margin), canvasSize.width - badgeHalfW - margin)
        let clampedY = min(max(rawY, badgeHalfH + margin), canvasSize.height - badgeHalfH - margin)
        return CGPoint(x: clampedX, y: clampedY)
    }

    @ViewBuilder
    private func centerHubLabel(diameter: CGFloat) -> some View {
        if let tree = session.tree {
            let activeIndex = session.hoveredNodeIndex ?? session.focusedNodeIndex
            let node = tree.node(at: activeIndex)
            let canZoomOut = session.focusedNodeIndex != tree.rootIndex
            let sizeText = DiskSizeFormat.bytes(node?.size(for: session.sizeMetric) ?? 0)

            VStack(spacing: Theme.Spacing.xxs) {
                if session.isHoveringCenterHub && canZoomOut {
                    SymbolImage(name: "arrow.uturn.backward.circle.fill", size: 18)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Text(node?.name ?? tree.rootName)
                    .font(.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .truncationMode(.middle)
                Text(sizeText)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
                if let node {
                    if node.isDirectory {
                        Text("\(Int(node.itemCount)) items")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    } else {
                        let rootBytes = max(1, tree.size(of: session.focusedNodeIndex, metric: session.sizeMetric))
                        let pct = Double(node.size(for: session.sizeMetric)) / Double(rootBytes)
                        Text(DiskSizeFormat.percentage(pct))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                if canZoomOut && session.hoveredNodeIndex == nil {
                    Text(session.isHoveringCenterHub ? "Click to zoom out" : "Zoom out")
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .padding(.top, Theme.Spacing.xxs)
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .frame(width: max(60, diameter), height: max(60, diameter))
        }
    }

    private func updateHover(point: CGPoint, center: CGPoint, radius: CGFloat, slices: [SunburstSlice]) {
        let hit = DiskSunburstLayout.hitTest(
            point: point, center: center, radius: radius, slices: slices)
        switch hit {
        case .center:
            session.hoveredNodeIndex = nil
            session.isHoveringCenterHub = true
        case .slice(let slice):
            session.hoveredNodeIndex = slice.nodeIndex
            session.isHoveringCenterHub = false
        case .outside:
            session.hoveredNodeIndex = nil
            session.isHoveringCenterHub = false
        }
    }

    private func handleTap(at point: CGPoint, center: CGPoint, radius: CGFloat, slices: [SunburstSlice]) {
        let hit = DiskSunburstLayout.hitTest(
            point: point, center: center, radius: radius, slices: slices)
        switch hit {
        case .center:
            session.zoomOut()
        case .slice(let slice):
            if let tree = session.tree, let node = tree.node(at: slice.nodeIndex),
                node.isNavigableDirectory(treatPackagesAsFiles: session.treatPackagesAsFiles)
            {
                session.focus(nodeIndex: slice.nodeIndex)
            } else {
                session.selectedNodeIndex = slice.nodeIndex
            }
        case .outside:
            session.selectedNodeIndex = nil
        }
    }

    private func wedgePath(
        center: CGPoint, innerRadius: CGFloat, outerRadius: CGFloat,
        startAngle: Double, endAngle: Double
    ) -> Path {
        var path = Path()
        let start = Angle(radians: startAngle)
        let end = Angle(radians: endAngle)
        path.addArc(center: center, radius: outerRadius, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: innerRadius, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

struct DiskUsageHoverTooltip: View {
    let nodeIndex: Int
    let node: DiskNode
    let tree: DiskScanTree
    let rootIndex: Int
    let metric: DiskSizeMetric
    let isStaged: Bool
    var swatchColor: Color?

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
    }

    var body: some View {
        let relative = tree.relativePath(of: nodeIndex, from: rootIndex)
        let rootBytes = max(1, tree.size(of: rootIndex, metric: metric))
        let fraction = Double(node.size(for: metric)) / Double(rootBytes)
        let accent = swatchColor ?? Color.accentColor

        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.sm) {
                if let swatchColor {
                    Circle()
                        .fill(swatchColor)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().strokeBorder(Theme.Colors.border, lineWidth: 0.5))
                }
                SymbolImage(
                    name: node.isPackage ? "shippingbox.fill" : (node.isDirectory ? "folder.fill" : "doc.fill"),
                    size: 13)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Text(node.name)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if isStaged {
                    Text("Staged")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.Colors.warning)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, 1)
                        .background(Theme.Colors.warning.opacity(0.18), in: Capsule())
                }
            }

            HStack(spacing: Theme.Spacing.sm) {
                Text(DiskSizeFormat.bytes(node.size(for: metric)))
                    .font(.callout.weight(.bold).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(DiskSizeFormat.percentage(fraction))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(accent)
                    .padding(.horizontal, Theme.Spacing.sm)
                    .padding(.vertical, 1.5)
                    .background(accent.opacity(0.16), in: Capsule())
                if node.isDirectory {
                    Text("\(Int(node.itemCount)) items")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                } else if node.allocatedSize != node.logicalSize {
                    let otherLabel =
                        metric == .allocated
                        ? String(localized: "Logical \(DiskSizeFormat.bytes(node.logicalSize))")
                        : String(localized: "Allocated \(DiskSizeFormat.bytes(node.allocatedSize))")
                    Text(otherLabel)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }

            Text(relative)
                .font(.caption2)
                .foregroundStyle(Theme.Colors.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.lg)
        .background {
            shape
                .fill(Theme.Colors.panelScrim.opacity(0.55))
                .background {
                    Color.clear.glassEffect(.regular, in: shape)
                }
        }
        .overlay {
            shape.strokeBorder(
                swatchColor?.opacity(0.45) ?? Theme.Colors.border,
                lineWidth: Theme.Size.hairline)
        }
        .clipShape(shape)
        .shadow(color: Theme.Colors.tooltipShadow, radius: 14, y: 5)
        .frame(maxWidth: 296, alignment: .leading)
    }
}

struct DiskUsageNodeContextMenu: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    let nodeIndex: Int
    let node: DiskNode

    var body: some View {
        if node.isNavigableDirectory(treatPackagesAsFiles: coordinator.session.treatPackagesAsFiles) {
            Button("Zoom Into Folder") { coordinator.session.focus(nodeIndex: nodeIndex) }
            Divider()
        }
        if let tree = coordinator.session.tree {
            let path = tree.path(of: nodeIndex)
            if coordinator.session.collector.contains(path: path) {
                Button("Remove from Collector") { coordinator.unstage(path: path) }
            } else {
                Button("Stage in Collector") { coordinator.stage(nodeIndex: nodeIndex) }
            }
        }
        Divider()
        Button("Quick Look") { coordinator.quickLook(nodeIndex: nodeIndex) }
        Button("Reveal in Finder") { coordinator.revealInFinder(nodeIndex: nodeIndex) }
        Button("Open") { coordinator.openItem(nodeIndex: nodeIndex) }
        Button("Copy Path") { coordinator.copyPath(nodeIndex: nodeIndex) }
    }
}
