import SwiftUI

struct DiskUsageSidebarView: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var searchFocused: Bool

    private var session: DiskUsageSession { coordinator.session }

    var body: some View {
        @Bindable var bindableSession = session
        let isDark = colorScheme == .dark
        let items = visibleNodeIndices()
        let focusedBytes = max(
            1, session.tree?.size(of: session.focusedNodeIndex, metric: session.sizeMetric) ?? 1)
        let sliceColors = currentSliceColorMap()

        VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.xs) {
                    SymbolImage(name: "magnifyingglass", size: 12)
                        .foregroundStyle(Theme.Colors.textTertiary)
                    TextField("Filter items…", text: $bindableSession.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.callout)
                        .focused($searchFocused)
                        .onChange(of: searchFocused) { _, focused in
                            session.isSearchFocused = focused
                        }
                    if !session.searchQuery.isEmpty {
                        Button {
                            session.searchQuery = ""
                        } label: {
                            SymbolImage(name: "xmark.circle.fill", size: 12)
                                .foregroundStyle(Theme.Colors.textTertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "Clear filter"))
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
                .background(
                    Theme.Colors.controlSurface,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous))

                Picker(selection: $bindableSession.sortOrder) {
                    ForEach(DiskSortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 118)
                .accessibilityLabel(String(localized: "Sort items"))
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.md)

            Divider()

            if items.isEmpty {
                VStack(spacing: Theme.Spacing.sm) {
                    SymbolImage(name: "folder", size: 24)
                        .foregroundStyle(Theme.Colors.textTertiary)
                    Text(session.searchQuery.isEmpty ? "Empty Folder" : "No Matching Items")
                        .font(.callout)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: Theme.Spacing.xxs) {
                        ForEach(items, id: \.self) { index in
                            if let tree = session.tree, let node = tree.node(at: index) {
                                DiskUsageSidebarRow(
                                    nodeIndex: index,
                                    node: node,
                                    tree: tree,
                                    rootIndex: session.focusedNodeIndex,
                                    rootBytes: focusedBytes,
                                    metric: session.sizeMetric,
                                    colorIndex: sliceColors[index] ?? node.colorIndex,
                                    isDark: isDark,
                                    isHovered: session.hoveredNodeIndex == index,
                                    isSelected: session.selectedNodeIndex == index,
                                    isStaged: session.collector.isCovered(path: tree.path(of: index)),
                                    isSearchResult: !session.searchQuery.isEmpty)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.sm)
                }
            }
        }
    }

    private func visibleNodeIndices() -> [Int] {
        guard let tree = session.tree else { return [] }
        return tree.visibleItems(
            under: session.focusedNodeIndex,
            metric: session.sizeMetric,
            sort: session.sortOrder,
            query: session.searchQuery,
            treatPackagesAsFiles: session.treatPackagesAsFiles)
    }

    /// Maps direct children to the focused zoom level's reassigned branch colors so dots match the chart.
    private func currentSliceColorMap() -> [Int: UInt8] {
        var map: [Int: UInt8] = [:]
        for slice in session.sunburstSlices() where slice.depth == 1 {
            map[slice.nodeIndex] = slice.colorIndex
        }
        return map
    }
}

private struct DiskUsageSidebarRow: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    let nodeIndex: Int
    let node: DiskNode
    let tree: DiskScanTree
    let rootIndex: Int
    let rootBytes: UInt64
    let metric: DiskSizeMetric
    let colorIndex: UInt8
    let isDark: Bool
    let isHovered: Bool
    let isSelected: Bool
    let isStaged: Bool
    let isSearchResult: Bool

    var body: some View {
        let bytes = node.size(for: metric)
        let fraction = min(1, max(0, Double(bytes) / Double(rootBytes)))
        let canDrill = node.isNavigableDirectory(
            treatPackagesAsFiles: coordinator.session.treatPackagesAsFiles)
        let path = tree.path(of: nodeIndex)

        HStack(spacing: Theme.Spacing.md) {
            Circle()
                .fill(DiskUsagePalette.dotColor(for: colorIndex, isDark: isDark))
                .frame(width: 8, height: 8)

            SymbolImage(
                name: node.isPermissionDenied
                    ? "lock.fill"
                    : (node.isPackage ? "shippingbox.fill" : (node.isDirectory ? "folder.fill" : "doc.fill")),
                size: 14)
                .foregroundStyle(
                    node.isPermissionDenied ? Theme.Colors.warning : Theme.Colors.textSecondary)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(node.name)
                        .font(.callout)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if isStaged {
                        SymbolImage(name: "trash.circle.fill", size: 12)
                            .foregroundStyle(Theme.Colors.warning)
                    }
                }
                if isSearchResult {
                    Text(tree.relativePath(of: nodeIndex, from: rootIndex))
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    GeometryReader { barProxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Theme.Colors.controlSurface)
                            Capsule()
                                .fill(DiskUsagePalette.dotColor(for: colorIndex, isDark: isDark).opacity(0.8))
                                .frame(width: max(2, barProxy.size.width * CGFloat(fraction)))
                        }
                    }
                    .frame(height: 3)
                }
            }

            Spacer(minLength: Theme.Spacing.xs)

            if isHovered || isSelected {
                HStack(spacing: Theme.Spacing.xs) {
                    Button {
                        if coordinator.session.collector.contains(path: path) {
                            coordinator.unstage(path: path)
                        } else {
                            coordinator.stage(nodeIndex: nodeIndex)
                        }
                    } label: {
                        SymbolImage(
                            name: isStaged ? "minus.circle.fill" : "plus.circle.fill",
                            size: 14)
                            .foregroundStyle(isStaged ? Theme.Colors.warning : Theme.Colors.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help(isStaged ? "Remove from Collector" : "Stage in Collector")

                    Button {
                        coordinator.revealInFinder(nodeIndex: nodeIndex)
                    } label: {
                        SymbolImage(name: "finder", size: 13)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Reveal in Finder")
                }
            }

            VStack(alignment: .trailing, spacing: 1) {
                Text(DiskSizeFormat.bytes(bytes))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
                if node.isDirectory {
                    Text("\(Int(node.itemCount)) items")
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }

            if canDrill {
                Button {
                    coordinator.session.focus(nodeIndex: nodeIndex)
                } label: {
                    SymbolImage(name: "chevron.right", size: 10)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
                .buttonStyle(.plain)
                .help("Zoom Into Folder")
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(
            isSelected
                ? Theme.Colors.selection
                : (isHovered ? Theme.Colors.rowHover : Color.clear),
            in: RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                coordinator.session.hoveredNodeIndex = nodeIndex
            } else if coordinator.session.hoveredNodeIndex == nodeIndex {
                coordinator.session.hoveredNodeIndex = nil
            }
        }
        .onTapGesture(count: 2) {
            if canDrill {
                coordinator.session.focus(nodeIndex: nodeIndex)
            } else {
                coordinator.quickLook(nodeIndex: nodeIndex)
            }
        }
        .onTapGesture(count: 1) {
            coordinator.session.selectedNodeIndex = nodeIndex
        }
        .draggable(String(nodeIndex))
        .contextMenu {
            DiskUsageNodeContextMenu(nodeIndex: nodeIndex, node: node)
        }
    }
}
