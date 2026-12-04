import SwiftUI

struct ColorHistoryScreen: PaletteScreen {
    let store: ColorPickerStore
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void

    private var metrics: InterfaceMetrics { core.settings.interfaceSize.metrics }

    var rows: [PickedColor] { store.search(vm.query) }

    var actsWithoutRows: Bool { true }

    var primaryActionTitle: String {
        if rows.isEmpty { return String(localized: "Pick Color") }
        let format = ColorPickerFormat(rawValue: core.settings.colorPickerFormat) ?? .hex
        return String(localized: "Copy \(format.title)")
    }

    private func item(at selection: Int) -> PickedColor? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasActions(at selection: Int) -> Bool { item(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let item = item(at: selection) else { return nil }
        let coordinator = core.colorPickerCoordinator
        let color = item.value
        var items: [PopoverMenuItem] = [
            PopoverMenuItem(
                title: String(localized: "Pick New Color"), systemImage: "eyedropper",
                shortcut: "⌘N"
            ) { coordinator.pickColor() },
            PopoverMenuItem(
                title: String(localized: "Paste Color"),
                icon: .paste(vm.pasteTarget, fallback: "doc.on.clipboard"),
                shortcut: "⌘↵"
            ) { coordinator.paste(item) }
        ]
        for (index, format) in ColorPickerFormat.allCases.enumerated() {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Copy as \(format.title)"),
                    icon: .symbol("doc.on.doc"),
                    sectionTitle: index == 0 ? String(localized: "Copy Format") : nil,
                    startsSection: index == 0,
                    detail: format.formatted(color)
                ) { coordinator.copy(item, as: format) })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Delete Color"), systemImage: "trash",
                startsSection: true, shortcut: "⌃X", isDestructive: true
            ) { coordinator.remove(item) })
        items.append(
            PopoverMenuItem(
                title: String(localized: "Clear All Colors"), systemImage: "trash",
                shortcut: "⌃⇧X", isDestructive: true
            ) { coordinator.clearHistory() })
        return PopoverMenuContent(header: item.hexString, items: items)
    }

    func activate(at selection: Int) {
        guard let item = item(at: selection) else {
            core.colorPickerCoordinator.pickColor()
            return
        }
        core.colorPickerCoordinator.copy(item)
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        core.colorPickerCoordinator.paste(item)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        switch shortcut {
        case .newItem:
            core.colorPickerCoordinator.pickColor()
            return true
        case .favoriteSlot(let index):
            guard rows.indices.contains(index) else { return false }
            core.colorPickerCoordinator.copy(rows[index])
            return true
        case .delete, .commandDelete:
            guard let item = item(at: selection) else { return false }
            core.colorPickerCoordinator.remove(item)
            return true
        case .deleteAll:
            core.colorPickerCoordinator.clearHistory()
            return true
        default:
            return false
        }
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(content(selection: selection, scroll: scroll))
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        if rows.isEmpty {
            EmptyResults(
                text: vm.query.isEmpty
                    ? String(localized: "No picked colors yet")
                    : String(localized: "No matching colors"),
                detail: String(localized: "Press ↵ or ⌘N to sample a color anywhere on screen."),
                systemImage: "eyedropper")
        } else {
            let selected = item(at: selection)
            HStack(spacing: 0) {
                ColorHistoryList(
                    items: rows,
                    selectedID: selected?.id,
                    scroll: scroll,
                    onSelect: { item in vm.selection = rows.firstIndex(of: item) ?? 0 },
                    onActivate: { core.colorPickerCoordinator.copy($0) },
                    onActions: { item in
                        if let idx = rows.firstIndex(of: item) { vm.selection = idx }
                        openActions()
                    }
                )
                .frame(width: metrics.size.clipboardListWidth)
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(width: Theme.Size.hairline)
                ColorHistoryDetail(
                    item: selected,
                    onCopy: { item, format in core.colorPickerCoordinator.copy(item, as: format) },
                    onPickNew: { core.colorPickerCoordinator.pickColor() }
                )
            }
        }
    }
}

private struct ColorHistoryList: View {
    @Environment(\.metrics) private var metrics
    let items: [PickedColor]
    let selectedID: UUID?
    let scroll: ScrollIntent
    let onSelect: (PickedColor) -> Void
    let onActivate: (PickedColor) -> Void
    let onActions: (PickedColor) -> Void

    private var firstRowSelected: Bool {
        selectedID != nil && selectedID == items.first?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    SectionHeader(title: String(localized: "Picked Colors"), isFirst: true)
                    ForEach(items) { item in
                        ColorHistoryRow(item: item, selected: item.id == selectedID)
                            .id(item.id.uuidString)
                            .selectionFrame(item.id == selectedID)
                            .contentShape(Rectangle())
                            .onRowClick(
                                select: { onSelect(item) },
                                activate: { onActivate(item) })
                            .onRightClick { onActions(item) }
                    }
                }
                .padding(.horizontal, metrics.spacing.md)
                .padding(.top, metrics.spacing.xs)
                .padding(.bottom, metrics.spacing.md)
                .hideNativeScrollers()
                .scrollOriginAnchor()
            }
            .edgeDissolve()
            .thinScrollbar()
            .scrollFollowsSelection(
                scroll, row: selectedID?.uuidString, atOrigin: firstRowSelected, proxy: proxy)
        }
    }
}

private struct ColorHistoryRow: View {
    @Environment(\.metrics) private var metrics
    let item: PickedColor
    let selected: Bool
    @State private var hovered = false

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            ColorSwatch(color: item.value, cornerRadius: metrics.radius.thumbnail)
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            Text(item.hexString)
                .font(metrics.typography.rowTitle.monospaced())
                .lineLimit(1)
            Spacer(minLength: 0)
            // A ticking `.relative` style redraws every row each second for a seconds count.
            Text(item.createdAt, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
    }
}

private struct ColorHistoryDetail: View {
    private static let swatchHeight: CGFloat = 150
    @Environment(\.metrics) private var metrics
    let item: PickedColor?
    let onCopy: (PickedColor, ColorPickerFormat) -> Void
    let onPickNew: () -> Void

    var body: some View {
        if let item {
            let color = item.value
            ScrollView {
                VStack(alignment: .leading, spacing: metrics.spacing.lg) {
                    ZStack(alignment: .bottomTrailing) {
                        ColorSwatch(color: color, cornerRadius: metrics.radius.card)
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.swatchHeight)
                        Button(action: onPickNew) {
                            HStack(spacing: metrics.spacing.xs) {
                                Image(systemName: "eyedropper")
                                Text("Pick New")
                                KeyCapChip(text: "⌘N", style: .outline, scale: .compact)
                            }
                            .font(metrics.typography.keyCap.weight(.medium))
                            .padding(.horizontal, metrics.spacing.md)
                            .padding(.vertical, metrics.spacing.xs)
                            .glassEffect(.regular.interactive(), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(metrics.spacing.md)
                    }
                    .padding(.top, metrics.spacing.xl)

                    VStack(alignment: .leading, spacing: metrics.spacing.sm) {
                        Text("Formats")
                            .font(metrics.typography.sectionHeader)
                            .foregroundStyle(.secondary)
                        VStack(spacing: 0) {
                            ForEach(ColorPickerFormat.allCases) { format in
                                ColorFormatRow(title: format.title, value: format.formatted(color)) {
                                    onCopy(item, format)
                                }
                            }
                        }
                        // The rows' hover fill bleeds past the column, so their text lines up with it.
                        .padding(.horizontal, -metrics.spacing.sm)
                    }
                }
                .padding(.horizontal, metrics.spacing.xl)
                .padding(.bottom, metrics.spacing.lg)
            }
            .hideNativeScrollers()
            .thinScrollbar()
        } else {
            Color.clear
        }
    }
}

/// One copyable format: a hover fill like a list row, and a press that darkens and gives.
private struct ColorFormatRow: View {
    let title: String
    let value: String
    let onCopy: () -> Void
    @Environment(\.metrics) private var metrics

    var body: some View {
        Button(action: onCopy) {
            HStack(spacing: metrics.spacing.sm) {
                Text(title)
                    .foregroundStyle(.secondary)
                Spacer(minLength: metrics.spacing.md)
                Text(value)
                    .font(metrics.typography.keyCap.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(metrics.typography.keyCap)
            .padding(.horizontal, metrics.spacing.sm)
            .padding(.vertical, metrics.spacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(ColorFormatRowStyle())
        .help(String(localized: "Copy as \(title)"))
    }
}

private struct ColorFormatRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    private struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.metrics) private var metrics
        @State private var hovered = false

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                        .fill(fill))
                .pressScale(configuration.isPressed)
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }

        private var fill: Color {
            if configuration.isPressed { return Theme.Colors.menuHover }
            return hovered ? Theme.Colors.rowHover : .clear
        }
    }
}
