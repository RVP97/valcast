import SwiftUI

struct DiskSunburstCanvasView: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme

    private var session: DiskUsageSession { coordinator.session }

    var body: some View {
        let isDark = colorScheme == .dark
        let slices = session.sunburstSlices()
        let hoveredIndex = session.hoveredNodeIndex
        let selectedIndex = session.selectedNodeIndex
        let hoveringHub = session.isHoveringCenterHub

        GeometryReader { proxy in
            let size = proxy.size
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = max(10, min(size.width, size.height) * 0.45)
            let hubDiameter = radius * CGFloat(DiskSunburstLayout.defaultInnerRadiusRatio) * 1.88

            ZStack {
                Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { context, canvasSize in
                    let canvasCenter = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                    let canvasRadius = max(10, min(canvasSize.width, canvasSize.height) * 0.45)
                    let separator = DiskUsagePalette.separatorStroke(isDark: isDark)

                    for slice in slices {
                        let isHighlighted = slice.nodeIndex == hoveredIndex || slice.nodeIndex == selectedIndex
                        let isDimmed = hoveredIndex != nil && !isHighlighted
                        let fill = DiskUsagePalette.color(
                            index: slice.colorIndex, depth: slice.depth, isDark: isDark,
                            highlighted: isHighlighted, dimmed: isDimmed)
                        let path = wedgePath(
                            center: canvasCenter,
                            innerRadius: canvasRadius * CGFloat(slice.innerRadius),
                            outerRadius: canvasRadius * CGFloat(slice.outerRadius),
                            startAngle: slice.startAngle,
                            endAngle: slice.endAngle)
                        context.fill(path, with: .color(fill))
                        context.stroke(
                            path,
                            with: .color(isHighlighted ? Theme.Colors.textPrimary : separator),
                            lineWidth: isHighlighted ? 1.5 : 0.75)
                    }

                    let hubR = canvasRadius * CGFloat(DiskSunburstLayout.defaultInnerRadiusRatio) - 2
                    if hubR > 4 {
                        let hubRect = CGRect(
                            x: canvasCenter.x - hubR, y: canvasCenter.y - hubR,
                            width: hubR * 2, height: hubR * 2)
                        let hubPath = Path(ellipseIn: hubRect)
                        context.fill(
                            hubPath,
                            with: .color(DiskUsagePalette.hubFill(isDark: isDark, hovering: hoveringHub)))
                        context.stroke(hubPath, with: .color(Theme.Colors.separator), lineWidth: 1)
                    }
                }
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let point):
                        updateHover(point: point, center: center, radius: radius, slices: slices)
                    case .ended:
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
                    .allowsHitTesting(false)

                if let hoveredIndex, let tree = session.tree, let node = tree.node(at: hoveredIndex) {
                    DiskUsageHoverTooltip(
                        nodeIndex: hoveredIndex, node: node, tree: tree,
                        rootIndex: session.focusedNodeIndex, metric: session.sizeMetric,
                        isStaged: session.collector.isCovered(path: tree.path(of: hoveredIndex)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(Theme.Spacing.xl)
                    .allowsHitTesting(false)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Sunburst disk usage chart"))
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

    var body: some View {
        let relative = tree.relativePath(of: nodeIndex, from: rootIndex)
        let rootBytes = max(1, tree.size(of: rootIndex, metric: metric))
        let fraction = Double(node.size(for: metric)) / Double(rootBytes)

        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            HStack(spacing: Theme.Spacing.sm) {
                SymbolImage(
                    name: node.isPackage ? "shippingbox.fill" : (node.isDirectory ? "folder.fill" : "doc.fill"),
                    size: 13)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Text(node.name)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                if isStaged {
                    Text("Staged")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.Colors.warning)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, 1)
                        .background(Theme.Colors.warning.opacity(0.18), in: Capsule())
                }
            }
            Text(relative)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: Theme.Spacing.md) {
                Text(DiskSizeFormat.bytes(node.size(for: metric)))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(DiskSizeFormat.percentage(fraction))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textSecondary)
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
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        }
        .shadow(color: Theme.Colors.tooltipShadow, radius: 8, y: 3)
        .frame(maxWidth: 420, alignment: .leading)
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
