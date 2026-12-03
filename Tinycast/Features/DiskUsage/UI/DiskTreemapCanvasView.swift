import SwiftUI

struct DiskTreemapCanvasView: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme

    private var session: DiskUsageSession { coordinator.session }

    var body: some View {
        let isDark = colorScheme == .dark
        let hoveredIndex = session.hoveredNodeIndex
        let selectedIndex = session.selectedNodeIndex

        GeometryReader { proxy in
            let insetBounds = CGSize(
                width: max(0, proxy.size.width - Theme.Spacing.xl * 2),
                height: max(0, proxy.size.height - Theme.Spacing.xl * 2))
            let tiles = session.treemapTiles(in: insetBounds)

            ZStack {
                Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { context, _ in
                    guard let tree = session.tree else { return }
                    let separator = DiskUsagePalette.separatorStroke(isDark: isDark)

                    for tile in tiles {
                        let isHighlighted = tile.nodeIndex == hoveredIndex || tile.nodeIndex == selectedIndex
                        let isDimmed = hoveredIndex != nil && !isHighlighted && !tile.isContainer
                        let fill = DiskUsagePalette.color(
                            index: tile.colorIndex, depth: tile.depth, isDark: isDark,
                            highlighted: isHighlighted, dimmed: isDimmed)
                        let radius: CGFloat = tile.depth == 1 ? 6 : 4
                        let rectPath = Path(roundedRect: tile.rect, cornerRadius: radius, style: .continuous)

                        if tile.isContainer {
                            context.fill(rectPath, with: .color(fill.opacity(isDark ? 0.28 : 0.22)))
                            context.stroke(
                                rectPath,
                                with: .color(isHighlighted ? Theme.Colors.textPrimary : fill.opacity(0.65)),
                                lineWidth: isHighlighted ? 1.5 : 1)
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
                            let gradient = Gradient(colors: [
                                fill.opacity(1.0),
                                fill.opacity(isDark ? 0.78 : 0.88)
                            ])
                            context.fill(
                                rectPath,
                                with: .linearGradient(
                                    gradient,
                                    startPoint: CGPoint(x: tile.rect.minX, y: tile.rect.minY),
                                    endPoint: CGPoint(x: tile.rect.maxX, y: tile.rect.maxY)))
                            context.stroke(
                                rectPath,
                                with: .color(isHighlighted ? Theme.Colors.textPrimary : separator),
                                lineWidth: isHighlighted ? 1.75 : 0.75)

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
                                        .foregroundStyle(Color.white.opacity(0.82))
                                    context.draw(
                                        context.resolve(sizeLabel),
                                        in: CGRect(
                                            x: tile.rect.minX + 5, y: tile.rect.minY + 18,
                                            width: tile.rect.width - 10, height: 14))
                                }
                            }
                        }
                    }
                }
                .padding(Theme.Spacing.xl)
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let point):
                        let local = CGPoint(x: point.x - Theme.Spacing.xl, y: point.y - Theme.Spacing.xl)
                        session.hoveredNodeIndex = DiskTreemapLayout.hitTest(point: local, tiles: tiles)?.nodeIndex
                    case .ended:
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
        .accessibilityLabel(String(localized: "Squarified treemap disk usage chart"))
    }
}
