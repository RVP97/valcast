import SwiftUI

/// One titled run of grid cells; `start` is the flat selection index of its first cell.
struct EmojiGridSection: Identifiable {
    let title: String
    let entries: [EmojiEntry]
    let start: Int

    var id: String { title }
}

enum EmojiGrid {
    /// Ranked results while searching, otherwise pinned, frequent and catalog sections in order.
    @MainActor
    static func sections(
        query: String, index: EmojiIndex, frequent: FrequentEmojiStore,
        pinned: PinnedEmojiStore, filter: EmojiCategoryFilter, columns: EmojiGridColumns
    ) -> [EmojiGridSection] {
        var sections: [EmojiGridSection] = []
        var start = 0
        func append(_ title: String, _ entries: [EmojiEntry]) {
            guard !entries.isEmpty else { return }
            sections.append(EmojiGridSection(title: title, entries: entries, start: start))
            start += entries.count
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            switch filter {
            case .all:
                append(String(localized: "Pinned"), pinned.glyphs.compactMap(index.entry(for:)))
                append(
                    String(localized: "Frequently Used"),
                    frequentlyUsed(frequent, in: index, columns: columns))
                for section in index.categorySections {
                    append(section.category.title, section.entries)
                }
            case .pinned:
                append(String(localized: "Pinned"), pinned.glyphs.compactMap(index.entry(for:)))
            case .frequentlyUsed:
                append(
                    String(localized: "Frequently Used"),
                    frequentlyUsed(frequent, in: index, columns: columns))
            case .category(let category):
                if let section = index.categorySections.first(where: { $0.category == category }) {
                    append(section.category.title, section.entries)
                }
            }
        } else {
            let results = index.search(query, frequent: frequent)
            let filtered: [EmojiEntry]
            switch filter {
            case .all:
                filtered = results
            case .pinned:
                let glyphs = Set(pinned.glyphs)
                filtered = results.filter { glyphs.contains($0.glyph) }
            case .frequentlyUsed:
                let glyphs = Set(frequentlyUsed(frequent, in: index, columns: columns).map(\.glyph))
                filtered = results.filter { glyphs.contains($0.glyph) }
            case .category(let category):
                filtered = results.filter { $0.category == category }
            }
            append(String(localized: "Results"), filtered)
        }
        return sections
    }

    /// Two rows of the latest emoji, counted over the catalog so a glyph it lacks takes no cell.
    @MainActor
    static func frequentlyUsed(
        _ frequent: FrequentEmojiStore, in index: EmojiIndex, columns: EmojiGridColumns
    ) -> [EmojiEntry] {
        Array(frequent.records.lazy.compactMap { index.entry(for: $0.glyph) }.prefix(columns.rawValue * 2))
    }
}

/// One grid row of cells; `start` is its first cell's flat selection index.
private struct EmojiGridRow: Identifiable {
    let id: String
    let start: Int
    let entries: ArraySlice<EmojiEntry>
    let isLastInSection: Bool

    subscript(column: Int) -> EmojiEntry {
        entries[entries.index(entries.startIndex, offsetBy: column)]
    }
}

private enum EmojiGridItem: Identifiable {
    case header(id: String, title: String, count: Int)
    case row(EmojiGridRow)

    var id: String {
        switch self {
        case .header(let id, _, _): return id
        case .row(let row): return row.id
        }
    }
}

struct EmojiGridView: View {

    @Environment(\.metrics) private var metrics
    let sections: [EmojiGridSection]
    /// Flat selection index across all sections, as in the list modes.
    let selection: Int
    let tone: EmojiSkinTone
    let tones: EmojiToneMemory
    let columns: EmojiGridColumns
    /// The pending scroll request; mouse selection leaves it untouched.
    let scroll: ScrollIntent
    /// Already validated against the selection, so a stale strip never reaches the grid.
    let strip: EmojiToneStripState?
    let onSelect: (Int) -> Void
    let onActivate: () -> Void
    let onActions: (Int) -> Void
    let onLongPress: (Int) -> Void
    let onPickTone: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Headers + rows in visible order; rows are the scroll targets. docs/features/emoji.md
    private var items: [EmojiGridItem] {
        var items: [EmojiGridItem] = []
        for section in sections {
            items.append(
                .header(
                    id: section.id + "-header", title: section.title,
                    count: section.entries.count))
            var offset = 0
            var row = 0
            while offset < section.entries.count {
                let end = min(offset + columns.rawValue, section.entries.count)
                items.append(
                    .row(
                        EmojiGridRow(
                            id: section.id + "-row-\(row)",
                            start: section.start + offset,
                            entries: section.entries[offset..<end],
                            isLastInSection: end == section.entries.count)))
                offset = end
                row += 1
            }
        }
        return items
    }

    /// The row holding the selection; IDs are section-namespaced, as frequents repeat.
    private var selectedRowID: String? {
        guard let section = sections.last(where: { selection >= $0.start }),
            selection - section.start < section.entries.count
        else { return nil }
        return section.id + "-row-\((selection - section.start) / columns.rawValue)"
    }

    /// First grid row; selecting into it restores the origin instead, so its header shows.
    private var firstRowID: String? { sections.first.map { $0.id + "-row-0" } }

    var body: some View {
        let items = items
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        switch item {
                        case .header(_, let title, let count):
                            EmojiSectionHeader(
                                title: title, count: count, isFirst: item.id == items.first?.id)
                        case .row(let row):
                            EmojiGridRowView(
                                row: row, selection: selection, tone: tone, tones: tones,
                                columns: columns, stripIndex: strip?.index,
                                onSelect: onSelect, onActivate: onActivate, onActions: onActions,
                                onLongPress: onLongPress
                            )
                            .padding(
                                .bottom,
                                row.isLastInSection ? 0 : metrics.spacing.md
                            )
                            .selectionFrame(item.id == selectedRowID)
                        }
                    }
                }
                .padding(.horizontal, metrics.size.emojiGridInset)
                .padding(.top, metrics.spacing.xs)
                .padding(.bottom, metrics.spacing.md)
                .hideNativeScrollers()
                .scrollOriginAnchor()
            }
            .edgeDissolve()
            .thinScrollbar()
            // Snap to the origin on the first grid row so its header shows too.
            .scrollFollowsSelection(
                scroll, row: selectedRowID, atOrigin: selectedRowID == firstRowID, proxy: proxy
            )
            .overlayPreferenceValue(EmojiToneAnchorKey.self) { anchor in
                GeometryReader { proxy in
                    if let strip, let anchor, let entry = entry(at: strip.index) {
                        let placement = stripPlacement(cell: proxy[anchor], in: proxy.size)
                        EmojiToneStripView(
                            entry: entry, selectedIndex: strip.toneIndex, onPick: onPickTone
                        )
                        .position(placement.center)
                        .transition(stripTransition(growingFrom: placement.anchor))
                    }
                }
                .animation(EmojiToneStripMotion.appear, value: strip.map { "\($0.index)" + $0.glyph })
            }
        }
    }

    private func entry(at index: Int) -> EmojiEntry? {
        guard let section = sections.last(where: { index >= $0.start }),
            index - section.start < section.entries.count
        else { return nil }
        return section.entries[index - section.start]
    }

    /// Above the cell when it fits, else below; always inside the grid's own bounds.
    private func stripPlacement(cell: CGRect, in bounds: CGSize) -> (center: CGPoint, anchor: UnitPoint) {
        let size = EmojiToneStripView.size
        let gap = metrics.spacing.sm
        let fitsAbove = cell.minY - gap - size.height >= 0
        let y = fitsAbove ? cell.minY - gap - size.height / 2 : cell.maxY + gap + size.height / 2
        let halfWidth = size.width / 2
        let x = min(max(cell.midX, halfWidth), max(bounds.width - halfWidth, halfWidth))
        let anchorX = (cell.midX - (x - halfWidth)) / size.width
        return (CGPoint(x: x, y: y), UnitPoint(x: anchorX, y: fitsAbove ? 1 : 0))
    }

    private func stripTransition(growingFrom anchor: UnitPoint) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .scale(scale: EmojiToneStripMotion.appearScale, anchor: anchor).combined(with: .opacity)
    }
}

/// Count trails the title without changing the shared section header used by the other screens.
private struct EmojiSectionHeader: View {
    @Environment(\.metrics) private var metrics
    let title: String
    let count: Int
    let isFirst: Bool

    var body: some View {
        HStack(spacing: metrics.spacing.sm) {
            Text(title)
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(count, format: .number)
                .foregroundStyle(Theme.Colors.textTertiary)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .font(metrics.typography.sectionHeader)
        .padding(.top, isFirst ? metrics.spacing.xs : metrics.spacing.emojiSectionSpacing)
        .padding(.bottom, metrics.spacing.md)
    }
}

/// One grid row, owning all interaction for its cells. See docs/features/emoji.md#rendering.
private struct EmojiGridRowView: View {
    @Environment(\.metrics) private var metrics
    let row: EmojiGridRow
    let selection: Int
    let tone: EmojiSkinTone
    let tones: EmojiToneMemory
    let columns: EmojiGridColumns
    let stripIndex: Int?
    let onSelect: (Int) -> Void
    let onActivate: () -> Void
    let onActions: (Int) -> Void
    let onLongPress: (Int) -> Void

    @Environment(PaletteState.self) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredColumn: Int?
    @State private var pressedColumn: Int?
    @State private var longPress: Task<Void, Never>?

    private var spacing: CGFloat { metrics.spacing.md }

    /// The palette has a fixed metric width, so cells can be square without a measuring render pass.
    private var cellSize: CGFloat {
        let count = CGFloat(columns.rawValue)
        let contentWidth = metrics.size.panelWidth - metrics.size.emojiGridInset * 2
        return (contentWidth - spacing * (count - 1)) / count
    }

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<columns.rawValue, id: \.self) { column in
                if column < row.entries.count {
                    EmojiCell(
                        glyph: tones.display(row[column], default: tone),
                        selected: row.start + column == selection,
                        hovered: column == hoveredColumn,
                        pressed: column == pressedColumn,
                        pressScale: reduceMotion ? 1 : Theme.PressMotion.scale,
                        size: cellSize
                    )
                    .anchorPreference(key: EmojiToneAnchorKey.self, value: .bounds) {
                        row.start + column == stripIndex ? $0 : nil
                    }
                } else {
                    // Empty trailing slots keep a partial last row aligned with the full rows.
                    Color.clear.frame(width: cellSize, height: cellSize)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // Single tap selects; the double-tap paste rides along as a simultaneous gesture.
        .gesture(
            SpatialTapGesture().onEnded { value in
                if let column = column(at: value.location) { onSelect(row.start + column) }
            }
        )
        .simultaneousGesture(
            SpatialTapGesture(count: 2).onEnded { value in
                guard let column = column(at: value.location) else { return }
                onSelect(row.start + column)
                onActivate()
            }
        )
        // Tracks the press only; it ends where the pointer leaves the cell it went down in.
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let start = column(at: value.startLocation)
                    let inside = (0...cellSize).contains(value.location.y)
                    let next = inside && start == column(at: value.location) ? start : nil
                    guard next != pressedColumn else { return }
                    pressedColumn = next
                    armLongPress(next)
                }
                .onEnded { _ in
                    pressedColumn = nil
                    armLongPress(nil)
                }
        )
        .onRightClick { point in
            if let column = column(at: point) { onActions(row.start + column) }
        }
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let point):
                hoveredColumn = palette.hoverHighlightArmed ? column(at: point) : nil
            case .ended:
                hoveredColumn = nil
            }
        }
        .onChange(of: palette.hoverDisarmToken) { hoveredColumn = nil }
        .onDisappear { armLongPress(nil) }
    }

    /// Only a tone-capable cell arms; leaving the cell or letting go before the delay disarms.
    private func armLongPress(_ column: Int?) {
        longPress?.cancel()
        longPress = nil
        guard let column, row[column].supportsSkinTone else { return }
        longPress = Task {
            try? await Task.sleep(for: EmojiCellMotion.longPress)
            guard !Task.isCancelled, pressedColumn == column else { return }
            pressedColumn = nil
            onLongPress(row.start + column)
        }
    }

    /// Point → column, rejecting the gap between cells and empty slots in a partial row.
    private func column(at point: CGPoint) -> Int? {
        guard point.x >= 0 else { return nil }
        let pitch = cellSize + spacing
        let column = Int(point.x / pitch)
        let positionInCell = point.x - CGFloat(column) * pitch
        guard column < row.entries.count, positionInCell <= cellSize else { return nil }
        return column
    }
}

private enum EmojiCellMotion {
    static let longPress = Duration.milliseconds(350)
}

/// Pure content: no gestures, overlays or hover tracking. See docs/features/emoji.md#rendering.
private struct EmojiCell: View {
    @Environment(\.metrics) private var metrics
    let glyph: String
    let selected: Bool
    let hovered: Bool
    let pressed: Bool
    let pressScale: CGFloat
    let size: CGFloat

    private var fill: Color {
        if selected || pressed { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return Theme.Colors.emojiCell
    }

    private var glyphSize: CGFloat { min(max(size * 0.48, 30), 52) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.emojiCell, style: .continuous)
        return ZStack {
            shape.fill(fill)
            if selected {
                // A blurred duplicate keeps every colour in the glyph instead of inventing a tint.
                selectedHalo
                    .opacity(0.25)
                    .clipShape(shape)
            }
            Text(glyph)
                .font(.system(size: glyphSize))
            if selected {
                shape.strokeBorder(Theme.Colors.emojiSelectionBorder, lineWidth: 2)
                selectedHalo
                    .opacity(0.30)
                    .mask(shape.strokeBorder(lineWidth: 2))
                shape.inset(by: 2)
                    .strokeBorder(Theme.Colors.emojiInnerBorder, lineWidth: 1)
            } else if hovered {
                ZStack {
                    shape.strokeBorder(
                        Theme.Colors.emojiHoverBorder, lineWidth: 2)
                    shape.inset(by: 2)
                        .strokeBorder(Theme.Colors.emojiInnerBorder, lineWidth: 1)
                }
                .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(pressed ? pressScale : 1)
        .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
        .animation(Theme.PressMotion.animation, value: pressed)
    }

    /// Oversized before blur so its multi-colour wash reaches every corner of the selected tile.
    private var selectedHalo: some View {
        Text(glyph)
            .font(.system(size: size))
            .scaleEffect(1.6)
            .blur(radius: max(16, size * 0.28))
            .saturation(2)
            .opacity(0.76)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
