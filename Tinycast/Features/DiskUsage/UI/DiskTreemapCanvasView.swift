import SwiftUI

struct DiskTreemapCanvasView: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme

    @State private var hoverPoint: CGPoint?

    private var session: DiskUsageSession { coordinator.session }

    var body: some View {
        let isDark = colorScheme == .dark
        let hoveredIndex = session.hoveredNodeIndex
        let selectedIndex = session.selectedNodeIndex

        GeometryReader { proxy in
            let size = proxy.size
            let insetBounds = CGSize(
                width: max(0, size.width - Theme.Spacing.xl * 2),
                height: max(0, size.height - Theme.Spacing.xl * 2))
            let tiles = session.treemapTiles(in: insetBounds)
            let hoveredTile = hoveredIndex.flatMap { target in
                tiles.first { $0.nodeIndex == target }
            }
            let hoveredSwatch = hoveredTile.map {
                DiskUsagePalette.color(index: $0.colorIndex, depth: 1, isDark: isDark)
            }

            ZStack(alignment: .topLeading) {
                Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { context, _ in
                    guard let tree = session.tree else { return }
                    let separator = DiskUsagePalette.separatorStroke(isDark: isDark)
                    let bevel = DiskUsagePalette.hoverBevelStroke(isDark: isDark)
                    let sheen = DiskUsagePalette.hoverInnerSheen(isDark: isDark)
                    var highlightedLeafTiles: [TreemapTile] = []

                    for tile in tiles {
                        let isHighlighted = tile.nodeIndex == hoveredIndex || tile.nodeIndex == selectedIndex
                        if isHighlighted && !tile.isContainer {
                            highlightedLeafTiles.append(tile)
                            continue
                        }
                        let isDimmed = hoveredIndex != nil && !isHighlighted && !tile.isContainer
                        drawTile(
                            tile, tree: tree, in: &context, isDark: isDark,
                            highlighted: isHighlighted, dimmed: isDimmed,
                            separator: separator, bevel: bevel, sheen: sheen)
                    }

                    for tile in highlightedLeafTiles {
                        drawTile(
                            tile, tree: tree, in: &context, isDark: isDark,
                            highlighted: true, dimmed: false,
                            separator: separator, bevel: bevel, sheen: sheen)
                    }
                }
                .padding(Theme.Spacing.xl)
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let point):
                        hoverPoint = point
                        let local = CGPoint(x: point.x - Theme.Spacing.xl, y: point.y - Theme.Spacing.xl)
                        session.hoveredNodeIndex = DiskTreemapLayout.hitTest(point: local, tiles: tiles)?.nodeIndex
                    case .ended:
                        hoverPoint = nil
                        session.hoveredNodeIndex = nil
                    }
                }
                .simultaneousGesture(
                    SpatialTapGesture(coordinateSpace: .local).onEnded { value in
                        let local = CGPoint(
                            x: value.location.x - Theme.Spacing.xl,
                            y: value.location.y - Theme.Spacing.xl)
                        guard let hit = DiskTreemapLayout.hitTest(point: local, tiles: tiles) else {
                            session.selectedNodeIndex = nil
                            return
                        }
                        if let tree = session.tree, let node = tree.node(at: hit.nodeIndex),
                            node.isNavigableDirectory(treatPackagesAsFiles: session.treatPackagesAsFiles)
                        {
                            session.focus(nodeIndex: hit.nodeIndex)
                        } else {
                            session.selectedNodeIndex = hit.nodeIndex
                        }
                    }
                )
                .contextMenu {
                    if let target = hoveredIndex ?? selectedIndex,
                        let tree = session.tree, let node = tree.node(at: target)
                    {
                        DiskUsageNodeContextMenu(nodeIndex: target, node: node)
                    }
                }

                if let hoveredIndex, let tree = session.tree, let node = tree.node(at: hoveredIndex) {
                    let callout = DiskUsageHoverTooltip(
                        nodeIndex: hoveredIndex, node: node, tree: tree,
                        rootIndex: session.focusedNodeIndex, metric: session.sizeMetric,
                        isStaged: session.collector.isCovered(path: tree.path(of: hoveredIndex)),
                        swatchColor: hoveredSwatch)
                    if let anchor = hoverPoint, size.width >= 360, size.height >= 260 {
                        callout
                            .position(calloutPosition(for: anchor, canvasSize: size))
                            .allowsHitTesting(false)
                    } else {
                        callout
                            .padding(Theme.Spacing.xl)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Squarified treemap disk usage chart"))
    }

    private func drawTile(
        _ tile: TreemapTile,
        tree: DiskScanTree,
        in context: inout GraphicsContext,
        isDark: Bool,
        highlighted: Bool,
        dimmed: Bool,
        separator: Color,
        bevel: Color,
        sheen: Color
    ) {
        let colors = DiskUsagePalette.sliceRadialColors(
            index: tile.colorIndex, depth: tile.depth, isDark: isDark,
            highlighted: highlighted, dimmed: dimmed)
        let radius: CGFloat = tile.depth == 1 ? 7 : 4.5
        let rectPath = Path(roundedRect: tile.rect, cornerRadius: radius, style: .continuous)

        if tile.isContainer {
            context.fill(rectPath, with: .color(colors.inner.opacity(isDark ? 0.24 : 0.18)))
            context.stroke(
                rectPath,
                with: .color(highlighted ? bevel : colors.inner.opacity(0.55)),
                lineWidth: highlighted ? 1.5 : 1)
            if tile.rect.width >= 68 && tile.rect.height >= 46 {
                let name = tree.nodes[tile.nodeIndex].name
                let label = Text(name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary.opacity(0.9))
                context.draw(
                    context.resolve(label),
                    in: CGRect(
                        x: tile.rect.minX + 6, y: tile.rect.minY + 2,
                        width: tile.rect.width - 12, height: 15))
            }
        } else {
            let gradient = Gradient(colors: [colors.inner, colors.outer])
            context.fill(
                rectPath,
                with: .linearGradient(
                    gradient,
                    startPoint: CGPoint(x: tile.rect.minX, y: tile.rect.minY),
                    endPoint: CGPoint(x: tile.rect.maxX, y: tile.rect.maxY)))
            if highlighted && tile.rect.width >= 8 && tile.rect.height >= 8 {
                let innerRect = tile.rect.insetBy(dx: 1.25, dy: 1.25)
                let innerPath = Path(
                    roundedRect: innerRect, cornerRadius: max(1, radius - 1), style: .continuous)
                context.stroke(innerPath, with: .color(sheen), lineWidth: 1)
            }
            context.stroke(
                rectPath,
                with: .color(highlighted ? bevel : separator),
                lineWidth: highlighted ? 1.75 : 0.9)

            if tile.rect.width >= 64 && tile.rect.height >= 26 {
                let node = tree.nodes[tile.nodeIndex]
                let nameText = Text(node.name)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.96))
                context.draw(
                    context.resolve(nameText),
                    in: CGRect(
                        x: tile.rect.minX + 5, y: tile.rect.minY + 4,
                        width: tile.rect.width - 10, height: 14))
                if tile.rect.height >= 42 {
                    let sizeLabel = Text(DiskSizeFormat.bytes(node.size(for: session.sizeMetric)))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.84))
                    context.draw(
                        context.resolve(sizeLabel),
                        in: CGRect(
                            x: tile.rect.minX + 5, y: tile.rect.minY + 18,
                            width: tile.rect.width - 10, height: 14))
                }
            }
        }
    }

    private func calloutPosition(for point: CGPoint, canvasSize: CGSize) -> CGPoint {
        let badgeHalfW: CGFloat = 148
        let badgeHalfH: CGFloat = 46
        let margin: CGFloat = 14
        let placeLeft = point.x > canvasSize.width * 0.55
        let placeAbove = point.y > canvasSize.height * 0.55
        let rawX = point.x + (placeLeft ? -(badgeHalfW + 18) : (badgeHalfW + 18))
        let rawY = point.y + (placeAbove ? -(badgeHalfH + 16) : (badgeHalfH + 16))
        let clampedX = min(max(rawX, badgeHalfW + margin), canvasSize.width - badgeHalfW - margin)
        let clampedY = min(max(rawY, badgeHalfH + margin), canvasSize.height - badgeHalfH - margin)
        return CGPoint(x: clampedX, y: clampedY)
    }
}
