import SwiftUI

struct FileSearchList: View {

    @Environment(\.metrics) private var metrics
    let title: String
    let results: [FileSearchResult]
    let selectedID: FileSearchResult.ID?
    let scroll: ScrollIntent
    let isSearchingContent: Bool
    let onSelect: (FileSearchResult) -> Void
    let onActivate: (FileSearchResult) -> Void
    let onActions: (FileSearchResult) -> Void
    let onDropped: () -> Void

    init(
        title: String,
        results: [FileSearchResult],
        selectedID: FileSearchResult.ID?,
        scroll: ScrollIntent,
        isSearchingContent: Bool = false,
        onSelect: @escaping (FileSearchResult) -> Void,
        onActivate: @escaping (FileSearchResult) -> Void,
        onActions: @escaping (FileSearchResult) -> Void,
        onDropped: @escaping () -> Void
    ) {
        self.title = title
        self.results = results
        self.selectedID = selectedID
        self.scroll = scroll
        self.isSearchingContent = isSearchingContent
        self.onSelect = onSelect
        self.onActivate = onActivate
        self.onActions = onActions
        self.onDropped = onDropped
    }

    private var firstRowSelected: Bool {
        selectedID != nil && selectedID == results.first?.id
    }

    private var firstContentMatchIndex: Int? {
        results.firstIndex { $0.matchKind == .content }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    let contentIndex = firstContentMatchIndex
                    if contentIndex != 0 {
                        HStack(spacing: metrics.spacing.sm) {
                            SectionHeader(title: title, isFirst: true)
                            Spacer(minLength: 0)
                            if isSearchingContent {
                                ProgressView()
                                    .controlSize(.mini)
                                    .padding(.trailing, metrics.spacing.sm)
                            }
                        }
                    }
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                        if index == contentIndex {
                            SectionHeader(
                                title: String(localized: "Matches in Content"),
                                isFirst: index == 0)
                        }
                        FileSearchRow(
                            result: result,
                            selected: result.id == selectedID,
                            showsTabHint: result.isDirectory && result.id == selectedID
                        )
                        .selectionFrame(result.id == selectedID)
                        .contentShape(Rectangle())
                        .onRowClick(
                            select: { onSelect(result) }, activate: { onActivate(result) },
                            drag: result.rowDrag(dropped: onDropped)
                        )
                        .onRightClick { onActions(result) }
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
                scroll, row: selectedID, atOrigin: firstRowSelected, proxy: proxy)
        }
        .onDisappear { IconCache.purgeFitted() }
    }
}

extension FileSearchResult {
    /// The row's own fitted tile, which is warm by the time a pointer can reach it.
    func rowDrag(dropped: @escaping () -> Void) -> RowDrag {
        RowDrag(item: { .file(url, image: IconCache.cachedFitted(forFile: id)) }, dropped: dropped)
    }
}

struct FileSearchRow: View {

    @Environment(\.metrics) private var metrics
    let result: FileSearchResult
    let selected: Bool
    let showsLocation: Bool
    let showsTabHint: Bool
    let slot: Character?
    @State private var image: NSImage?
    @State private var hovered = false

    init(
        result: FileSearchResult, selected: Bool, showsLocation: Bool = false,
        showsTabHint: Bool = false, slot: Character? = nil
    ) {
        self.result = result
        self.selected = selected
        self.showsLocation = showsLocation
        self.showsTabHint = showsTabHint
        self.slot = slot
        _image = State(initialValue: IconCache.cachedFitted(forFile: result.id))
    }

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    /// A folder is named by where it sits: half the hits are some `src` or `Valcast`.
    private var label: Text {
        guard !showsLocation, result.isDirectory, !result.parentName.isEmpty else {
            return Text(result.name)
        }
        let parent = Text(verbatim: "\(result.parentName)/").foregroundStyle(.secondary)
        return Text("\(parent)\(result.name)")
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            Group {
                if let image {
                    Image(nsImage: image).resizable()
                } else {
                    RoundedRectangle(cornerRadius: metrics.radius.thumbnail, style: .continuous)
                        .fill(Theme.Colors.iconPlaceholder)
                }
            }
            .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            label
                .font(metrics.typography.rowTitle)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            if showsLocation {
                Text(result.parentPath)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if !showsLocation, result.matchKind == .content {
                Text("Content")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.Colors.cardFill))
                    .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5))
            } else if showsTabHint {
                KeyCapChip(text: "⇥", style: .outline, scale: .compact)
                    .opacity(0.75)
                    .help("Press Tab to search inside folder")
            }
            SlotChordReveal(slot: slot) {
                if showsLocation {
                    Text(result.isDirectory ? "Folder" : "File")
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(result.name)
        .accessibilityValue(result.parentPath)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: IconRequest(result.id)) {
            if let warm = IconCache.cachedFitted(forFile: result.id) {
                image = warm
                return
            }
            image = await IconCache.loadFittedAsync(forFile: result.id)
        }
    }
}
