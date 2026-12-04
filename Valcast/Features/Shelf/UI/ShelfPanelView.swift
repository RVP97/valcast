import AppKit
import SwiftUI

struct ShelfPanelView: View {
    let shelfID: UUID
    let windowState: ShelfWindowState

    @Environment(ShelfCoordinator.self) private var coordinator
    @Environment(ShelfStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isCardHovered = false
    @State private var isTitleHovered = false
    @State private var isCollapseHovered = false

    private struct LayoutSignature: Equatable {
        let isExpanded: Bool
        let layoutMode: ShelfLayoutMode
        let itemCount: Int
        let hasOverlay: Bool
        let isResizeOverlay: Bool
    }

    private var shelf: ShelfRecord? {
        store.shelf(id: shelfID)
    }

    private var operation: ShelfOperationProgress? {
        store.activeOperations[shelfID]
    }

    private var selectedOrAllItems: [ShelfItem] {
        guard let shelf else { return [] }
        if windowState.selectedItemIDs.isEmpty { return shelf.items }
        let selected = shelf.items.filter { windowState.selectedItemIDs.contains($0.id) }
        return selected.isEmpty ? shelf.items : selected
    }

    private var layoutSignature: LayoutSignature? {
        guard let shelf else { return nil }
        let isResize: Bool
        if case .resize = windowState.overlay {
            isResize = true
        } else {
            isResize = false
        }
        return LayoutSignature(
            isExpanded: shelf.isExpanded,
            layoutMode: shelf.layoutMode,
            itemCount: shelf.items.count,
            hasOverlay: windowState.overlay != nil,
            isResizeOverlay: isResize
        )
    }

    var body: some View {
        let panelShape = RoundedRectangle(cornerRadius: ShelfChrome.panelRadius, style: .continuous)
        let showsDropHighlight = windowState.isDragHovering && windowState.hoveredInstantAction == nil
        let showsInstantStrip = windowState.isDragHovering && !coordinator.enabledInstantActions.isEmpty

        ZStack {
            if let shelf {
                VStack(spacing: 0) {
                    ZStack(alignment: .top) {
                        if shelf.isExpanded {
                            expandedBody(for: shelf)
                                .transition(contentSwap)
                        } else {
                            compactCardBody(for: shelf)
                                .transition(contentSwap)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if showsInstantStrip {
                        ShelfInstantActionsBar(
                            actions: coordinator.enabledInstantActions,
                            hoveredAction: windowState.hoveredInstantAction,
                            isCompact: !shelf.isExpanded
                        )
                        .transition(
                            Motion.isEnabled && !reduceMotion
                                ? .move(edge: .bottom).combined(with: .opacity)
                                : .identity
                        )
                    }
                }
                .animation(ShelfChrome.spring(reduceMotion: reduceMotion), value: showsInstantStrip)
                .overlay {
                    if let overlay = windowState.overlay {
                        inlineOverlayBackdrop(overlay)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                ShelfChrome.cardScrim
                if let tint = shelf?.colorTag.swiftUIColor {
                    RadialGradient(
                        colors: [tint.opacity(0.24), tint.opacity(0.06), .clear],
                        center: .top,
                        startRadius: 4,
                        endRadius: shelf?.isExpanded == true ? 180 : 120
                    )
                }
                if showsDropHighlight {
                    Theme.Colors.dropGuideArmed.opacity(0.08)
                }
            }
        }
        .background(GlassEffectView())
        .overlay {
            specularRim(for: shelf?.colorTag.swiftUIColor)
        }
        .overlay {
            if showsDropHighlight {
                RoundedRectangle(
                    cornerRadius: ShelfChrome.panelRadius - ShelfChrome.dropBorderInset,
                    style: .continuous
                )
                .strokeBorder(
                    Theme.Colors.dropGuideArmed,
                    style: StrokeStyle(
                        lineWidth: Theme.Size.dropHintStroke,
                        lineCap: .round,
                        dash: [Theme.Size.dropHintDash, Theme.Size.dropHintDash]
                    )
                )
                .padding(ShelfChrome.dropBorderInset)
                .allowsHitTesting(false)
            }
        }
        .animation(ShelfChrome.quick(reduceMotion: reduceMotion), value: showsDropHighlight)
        .clipShape(panelShape)
        .scaleEffect(windowState.isPresented ? 1 : 0.86, anchor: windowState.presentAnchor)
        .opacity(windowState.isPresented ? 1 : 0)
        .padding(windowState.cardInsets)
        .onHover { hovering in
            withAnimation(ShelfChrome.quick(reduceMotion: reduceMotion)) {
                isCardHovered = hovering
            }
        }
        .onChange(of: layoutSignature) { _, _ in
            coordinator.syncWindowSize(for: shelfID)
        }
        .motionScope()
    }

    private var itemTransition: AnyTransition {
        guard Motion.isEnabled, !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .scale(scale: 0.6).combined(with: .opacity),
            removal: .scale(scale: 0.85).combined(with: .opacity))
    }

    /// The glass morphs first; old content leaves fast and the new fades in once the card has room.
    private var contentSwap: AnyTransition {
        guard Motion.isEnabled, !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.08)),
            removal: .opacity.animation(.easeIn(duration: 0.08)))
    }

    private func specularRim(for colorTint: Color?) -> some View {
        let topColor = colorTint?.opacity(0.42) ?? ShelfChrome.rimTop
        return RoundedRectangle(cornerRadius: ShelfChrome.panelRadius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: topColor, location: 0),
                        .init(color: ShelfChrome.rimMid, location: 0.45),
                        .init(color: ShelfChrome.rimBottom, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.5
            )
            .allowsHitTesting(false)
    }

    // MARK: - Compact Card

    private func compactCardBody(for shelf: ShelfRecord) -> some View {
        ZStack(alignment: .top) {
            if shelf.isEmpty {
                emptyDropArea(compact: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ShelfStackPreviewView(
                        shelf: shelf,
                        stagingDirectory: store.stagingDirectory,
                        isCardHovered: isCardHovered,
                        isReceivingDrop: windowState.isDragHovering,
                        startsFanned: windowState.hasFannedIn,
                        onExpand: { coordinator.toggleExpanded(shelfID: shelfID) }
                    )
                    .contextMenu {
                        itemContextMenu(for: shelf.items, in: shelf)
                            .labelStyle(.titleAndIcon)
                    }
                    .onAppear { windowState.hasFannedIn = true }
                    Spacer(minLength: 4)
                    if let operation {
                        compactProgressPill(operation)
                    } else {
                        compactTitlePill(for: shelf)
                    }
                }
                .padding(.top, 28)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            compactTopControls(for: shelf)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func compactTopControls(for shelf: ShelfRecord) -> some View {
        let revealControls = isCardHovered

        return ZStack {
            ShelfDragGestureOverlay(isWindowMoveHandle: true)

            HStack(spacing: 2) {
                ShelfMicroIconButton(
                    symbol: "xmark",
                    label: String(localized: "Close Shelf"),
                    size: 26,
                    glyphSize: 11,
                    tooltipEdge: .bottom,
                    tooltipAlignment: .leading
                ) {
                    coordinator.requestCloseShelf(id: shelfID)
                }
                .shelfRevealed(revealControls)

                Spacer(minLength: 0)

                if let tint = shelf.colorTag.swiftUIColor, !revealControls {
                    Circle()
                        .fill(tint)
                        .frame(width: 6, height: 6)
                        .padding(.trailing, 7)
                        .transition(.opacity)
                }

                ShelfMicroIconButton(
                    symbol: shelf.isPinned ? "pin.fill" : "pin",
                    label: shelf.isPinned ? String(localized: "Unpin Shelf") : String(localized: "Pin Shelf"),
                    size: 26,
                    glyphSize: 11,
                    isActive: shelf.isPinned,
                    tooltipEdge: .bottom,
                    tooltipAlignment: .trailing
                ) {
                    coordinator.togglePinned(shelfID: shelfID)
                }
                .shelfRevealed(revealControls || shelf.isPinned)

                ShelfMicroMenuButton(
                    symbol: "ellipsis",
                    label: String(localized: "Shelf Options"),
                    size: 26,
                    glyphSize: 11
                ) {
                    if !shelf.isEmpty {
                        itemContextMenu(for: shelf.items, in: shelf)
                        Divider()
                    }
                    shelfOptionsMenuItems(for: shelf)
                }
                .shelfRevealed(revealControls)
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(revealControls || shelf.isPinned)
        }
        .frame(height: 36)
    }

    /// The card's one label, and its door: Dropover's "5 Files ›".
    private func compactTitlePill(for shelf: ShelfRecord) -> some View {
        Button {
            coordinator.toggleExpanded(shelfID: shelfID)
        } label: {
            HStack(spacing: 4) {
                Text(shelf.displayTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .contentTransition(.numericText(value: Double(shelf.items.count)))
                SymbolImage(name: "chevron.right", size: 8.5)
                    .offset(x: isTitleHovered ? 1.5 : 0)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            .padding(.leading, 12)
            .padding(.trailing, 9)
            .frame(height: 26)
            .background(isTitleHovered ? ShelfChrome.pillHoverFill : ShelfChrome.pillFill, in: Capsule())
            .overlay(Capsule().strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(ShelfPressableStyle())
        .animation(ShelfChrome.bouncy(reduceMotion: reduceMotion), value: shelf.items.count)
        .frame(maxWidth: ShelfWindowController.compactSize.width - 28)
        .onHover { hovering in
            withAnimation(ShelfChrome.quick(reduceMotion: reduceMotion)) { isTitleHovered = hovering }
        }
        .accessibilityLabel(String(localized: "Expand Shelf"))
    }

    private func compactProgressPill(_ progress: ShelfOperationProgress) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            ProgressView()
                .controlSize(.mini)
            Text(progress.title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
            Button {
                coordinator.cancelOperation(for: shelfID)
            } label: {
                SymbolImage(name: "xmark", size: 9)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Cancel"))
        }
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(ShelfChrome.pillFill, in: Capsule())
        .padding(.horizontal, 10)
    }

    // MARK: - Expanded Panel

    private func expandedBody(for shelf: ShelfRecord) -> some View {
        VStack(spacing: 0) {
            expandedHeaderBar(for: shelf)
            if shelf.isEmpty {
                emptyDropArea(compact: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                expandedItemsArea(for: shelf)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let operation {
                progressBar(operation)
            } else if !shelf.isEmpty {
                bottomActionBar(for: shelf)
            }
        }
    }

    private func expandedHeaderBar(for shelf: ShelfRecord) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            if !shelf.isEmpty {
                Button {
                    coordinator.toggleExpanded(shelfID: shelfID)
                } label: {
                    SymbolImage(name: "chevron.left", size: 11)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .frame(width: 26, height: 26)
                        .background(
                            isCollapseHovered ? ShelfChrome.pillHoverFill : ShelfChrome.pillFill,
                            in: Circle()
                        )
                        .overlay(Circle().strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
                        .contentShape(Circle())
                }
                .buttonStyle(ShelfPressableStyle())
                .animation(ShelfChrome.quick(reduceMotion: reduceMotion), value: isCollapseHovered)
                .onHover { isCollapseHovered = $0 }
                .tooltip(String(localized: "Collapse Shelf"), alignment: .leading, edge: .bottom)
                .accessibilityLabel(String(localized: "Collapse Shelf"))
            }
            ZStack(alignment: .leading) {
                ShelfDragGestureOverlay(isWindowMoveHandle: true)
                HStack(spacing: Theme.Spacing.sm) {
                    if let tint = shelf.colorTag.swiftUIColor {
                        Circle()
                            .fill(tint)
                            .frame(width: Theme.Size.colorDot, height: Theme.Size.colorDot)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(shelf.displayTitle)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if shelf.items.count > 1, let totalSize = shelf.totalFileSize {
                            Text(ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file))
                                .font(.caption2)
                                .foregroundStyle(Theme.Colors.textTertiary)
                                .lineLimit(1)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 4) {
                if !shelf.isEmpty {
                    ShelfMicroIconButton(
                        symbol: shelf.layoutMode == .list ? "square.grid.2x2" : "list.bullet",
                        label: shelf.layoutMode == .list ? String(localized: "Grid View") : String(localized: "List View"),
                        size: 26,
                        glyphSize: 11.5,
                        tooltipEdge: .bottom
                    ) {
                        coordinator.toggleLayout(shelfID: shelfID)
                    }
                }

                ShelfMicroIconButton(
                    symbol: shelf.isPinned ? "pin.fill" : "pin",
                    label: shelf.isPinned ? String(localized: "Unpin Shelf") : String(localized: "Pin Shelf"),
                    size: 26,
                    glyphSize: 11.5,
                    isActive: shelf.isPinned,
                    tooltipEdge: .bottom
                ) {
                    coordinator.togglePinned(shelfID: shelfID)
                }

                shelfMenuButton(for: shelf, buttonSize: 26, glyphSize: 11.5)

                ShelfMicroIconButton(
                    symbol: "xmark",
                    label: String(localized: "Close Shelf"),
                    size: 26,
                    glyphSize: 11.5,
                    tooltipEdge: .bottom,
                    tooltipAlignment: .trailing
                ) {
                    coordinator.requestCloseShelf(id: shelfID)
                }
            }
        }
        .padding(.leading, Theme.Spacing.md)
        .padding(.trailing, Theme.Spacing.md)
        .frame(height: 46)
    }

    private func shelfMenuButton(for shelf: ShelfRecord, buttonSize: CGFloat, glyphSize: CGFloat) -> some View {
        ShelfMicroMenuButton(
            symbol: "ellipsis",
            label: String(localized: "Shelf Options"),
            size: buttonSize,
            glyphSize: glyphSize
        ) {
            shelfOptionsMenuItems(for: shelf)
        }
    }

    @ViewBuilder
    private func shelfOptionsMenuItems(for shelf: ShelfRecord) -> some View {
        Button {
            coordinator.addClipboardItems(to: shelfID)
        } label: {
            Label("Add from Clipboard", systemImage: "doc.on.clipboard")
        }
        Button {
            coordinator.addFinderSelection(to: shelfID)
        } label: {
            Label("Add from Finder Selection", systemImage: "plus.rectangle.on.folder")
        }
        Divider()
        Menu {
            ForEach(ShelfColorTag.allCases, id: \.self) { tag in
                Button {
                    coordinator.setColorTag(tag, for: shelfID)
                } label: {
                    if shelf.colorTag == tag {
                        Label(tag.title, systemImage: "checkmark")
                    } else {
                        Text(tag.title)
                    }
                }
            }
        } label: {
            Label("Color Tag", systemImage: "tag")
        }
        if !shelf.isEmpty {
            Divider()
            Button {
                windowState.selectedItemIDs = Set(shelf.items.map(\.id))
            } label: {
                Label("Select All", systemImage: "checkmark.circle")
            }
            Button(role: .destructive) {
                coordinator.clearShelf(id: shelfID)
                windowState.clearSelection()
            } label: {
                Label("Clear Shelf", systemImage: "xmark.bin")
            }
        }
        if store.canUndo {
            Divider()
            Button {
                coordinator.undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
        }
        Divider()
        Button {
            coordinator.newShelf()
        } label: {
            Label("New Shelf", systemImage: "plus.square")
        }
        Button {
            coordinator.openSettings()
        } label: {
            Label("Shelf Settings…", systemImage: "gearshape")
        }
    }

    private func emptyDropArea(compact: Bool) -> some View {
        let active = windowState.isDragHovering && windowState.hoveredInstantAction == nil
        let wellSize: CGFloat = compact ? 54 : 62
        return ZStack {
            ShelfDragGestureOverlay(isWindowMoveHandle: true)
            VStack(spacing: compact ? Theme.Spacing.md : Theme.Spacing.lg) {
                ZStack {
                    Circle()
                        .fill(
                            active
                                ? Theme.Colors.dropGuideArmed.opacity(0.18)
                                : ShelfChrome.pillFill
                        )
                        .frame(width: wellSize, height: wellSize)
                    Circle()
                        .strokeBorder(
                            active
                                ? Theme.Colors.dropGuideArmed.opacity(0.85)
                                : ShelfChrome.pillStroke,
                            lineWidth: active ? 1.5 : 0.75
                        )
                        .frame(width: wellSize, height: wellSize)
                    SymbolImage(
                        name: active ? "arrow.down.circle.fill" : "plus",
                        size: compact ? 22 : 24
                    )
                    .foregroundStyle(
                        active ? Theme.Colors.dropGuideArmed : Theme.Colors.textSecondary
                    )
                    .contentTransition(
                        Motion.isEnabled && !reduceMotion ? .symbolEffect(.replace) : .identity
                    )
                }
                .scaleEffect(active ? 1.08 : 1.0)
                .animation(ShelfChrome.spring(reduceMotion: reduceMotion), value: active)

                VStack(spacing: 2) {
                    Text(active ? "Release to add" : "Drop here")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(
                            active ? Theme.Colors.dropGuideArmed : Theme.Colors.textPrimary
                        )
                    if !compact {
                        Text("Files, folders, images, text or links")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .padding(.horizontal, compact ? Theme.Spacing.lg : Theme.Spacing.xl)
            .allowsHitTesting(false)
        }
    }

    private func expandedItemsArea(for shelf: ShelfRecord) -> some View {
        ScrollView {
            let orderedIDs = shelf.items.map(\.id)
            if shelf.layoutMode == .list {
                LazyVStack(spacing: Theme.Spacing.xxs) {
                    ForEach(shelf.items) { item in
                        let isSelected = windowState.selectedItemIDs.contains(item.id)
                        ShelfListRowView(
                            item: item,
                            isSelected: isSelected,
                            dragItems: { itemsForInteraction(clicked: item, in: shelf) },
                            stagingDirectory: store.stagingDirectory,
                            onClick: { event in
                                windowState.handleClick(
                                    on: item.id, orderedIDs: orderedIDs, modifiers: event.modifierFlags)
                            },
                            onDoubleClick: {
                                coordinator.openItems([item])
                            },
                            onQuickLook: {
                                coordinator.quickLook(items: [item])
                            },
                            onReveal: {
                                coordinator.revealInFinder([item])
                            },
                            onRemove: {
                                coordinator.removeItems(ids: [item.id], from: shelfID)
                                windowState.selectedItemIDs.remove(item.id)
                            }
                        )
                        .contextMenu {
                            itemContextMenu(for: itemsForInteraction(clicked: item, in: shelf), in: shelf)
                                .labelStyle(.titleAndIcon)
                        }
                        .transition(itemTransition)
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
            } else {
                let columns = [GridItem(.adaptive(minimum: 92, maximum: 112), spacing: Theme.Spacing.sm)]
                LazyVGrid(columns: columns, spacing: Theme.Spacing.sm) {
                    ForEach(shelf.items) { item in
                        let isSelected = windowState.selectedItemIDs.contains(item.id)
                        ShelfGridCellView(
                            item: item,
                            isSelected: isSelected,
                            dragItems: { itemsForInteraction(clicked: item, in: shelf) },
                            stagingDirectory: store.stagingDirectory,
                            onClick: { event in
                                windowState.handleClick(
                                    on: item.id, orderedIDs: orderedIDs, modifiers: event.modifierFlags)
                            },
                            onDoubleClick: {
                                coordinator.openItems([item])
                            },
                            onQuickLook: {
                                coordinator.quickLook(items: [item])
                            },
                            onRemove: {
                                coordinator.removeItems(ids: [item.id], from: shelfID)
                                windowState.selectedItemIDs.remove(item.id)
                            }
                        )
                        .contextMenu {
                            itemContextMenu(for: itemsForInteraction(clicked: item, in: shelf), in: shelf)
                                .labelStyle(.titleAndIcon)
                        }
                        .transition(itemTransition)
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
            }
        }
        .animation(ShelfChrome.reflow(reduceMotion: reduceMotion), value: shelf.items.map(\.id))
        .scrollIndicators(.hidden)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 6)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 6)
            }
        }
    }

    private func bottomActionBar(for shelf: ShelfRecord) -> some View {
        let targets = selectedOrAllItems
        return HStack(spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.xs) {
                ShelfGlassCapsuleButton(
                    symbol: "eye",
                    label: String(localized: "Quick Look"),
                    isDisabled: !targets.contains(where: \.canQuickLook),
                    tooltipAlignment: .leading
                ) {
                    coordinator.quickLook(items: targets)
                }

                ShelfGlassCapsuleButton(
                    symbol: "square.and.arrow.up",
                    label: String(localized: "Share")
                ) {
                    coordinator.share(targets, from: shelfID)
                }

                ShelfGlassCapsuleButton(
                    symbol: "doc.zipper",
                    label: String(localized: "Compress to ZIP"),
                    isDisabled: !targets.contains(where: \.isFileBacked)
                ) {
                    coordinator.compressToZip(targets, in: shelfID)
                }
            }

            Spacer(minLength: 0)

            ShelfGlassCapsuleMenu(title: String(localized: "Actions")) {
                itemContextMenu(for: targets, in: shelf)
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .frame(height: 42)
    }

    private func progressBar(_ progress: ShelfOperationProgress) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(progress.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                if let fraction = progress.fraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                }
            }
            Spacer(minLength: 0)
            Button("Cancel") {
                coordinator.cancelOperation(for: shelfID)
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .frame(height: 42)
    }

    private func inlineOverlayBackdrop(_ overlay: ShelfInlineOverlay) -> some View {
        ZStack {
            ShelfChrome.overlayScrim
                .onTapGesture { windowState.overlay = nil }
            switch overlay {
            case .rename(let item):
                ShelfRenameOverlay(
                    item: item,
                    onCommit: { newName in
                        windowState.overlay = nil
                        coordinator.renameItem(item, to: newName, in: shelfID)
                    },
                    onCancel: { windowState.overlay = nil }
                )
            case .resize(let targets):
                ShelfResizeOverlay(
                    items: targets,
                    onResizePreset: { preset in
                        windowState.overlay = nil
                        coordinator.resizeImages(
                            targets, preset: preset, customWidth: nil, customHeight: nil,
                            preserveAspectRatio: true, in: shelfID)
                    },
                    onResizeCustom: { width, height, preserveAspect in
                        windowState.overlay = nil
                        coordinator.resizeImages(
                            targets, preset: nil, customWidth: width, customHeight: height,
                            preserveAspectRatio: preserveAspect, in: shelfID)
                    },
                    onCancel: { windowState.overlay = nil }
                )
            }
        }
    }

    @ViewBuilder
    private func itemContextMenu(for targets: [ShelfItem], in shelf: ShelfRecord) -> some View {
        if targets.contains(where: \.canQuickLook) {
            Button {
                coordinator.quickLook(items: targets)
            } label: {
                Label("Quick Look", systemImage: "eye")
            }
        }
        Button {
            coordinator.openItems(targets)
        } label: {
            Label("Open", systemImage: "arrow.up.forward.square")
        }
        if targets.count == 1, let fileURL = targets[0].url, targets[0].isFileBacked {
            let apps = coordinator.openWithApps(for: fileURL)
            if !apps.isEmpty {
                Menu {
                    ForEach(apps, id: \.path) { appURL in
                        Button {
                            coordinator.open(fileURL, withApplication: appURL)
                        } label: {
                            Label {
                                Text(appURL.deletingPathExtension().lastPathComponent)
                            } icon: {
                                Image(nsImage: Self.menuAppIcon(for: appURL))
                            }
                        }
                    }
                } label: {
                    Label("Open With", systemImage: "arrow.up.forward.app")
                }
            }
        }
        if targets.contains(where: \.isFileBacked) {
            Button {
                coordinator.revealInFinder(targets)
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
            }
        }

        Divider()

        Button {
            coordinator.copyItems(targets)
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }
        if targets.contains(where: \.isFileBacked) {
            Button {
                coordinator.copyPaths(targets)
            } label: {
                Label("Copy Path", systemImage: "link")
            }
        }
        Button {
            coordinator.share(targets, from: shelfID)
        } label: {
            Label("Share…", systemImage: "square.and.arrow.up")
        }
        Button {
            coordinator.airDrop(targets, from: shelfID)
        } label: {
            Label("AirDrop", systemImage: "dot.radiowaves.left.and.right")
        }

        Divider()

        if targets.contains(where: \.isFileBacked) {
            Menu {
                Button {
                    coordinator.copyOrMoveToChosenFolder(targets, move: false, in: shelfID)
                } label: {
                    Label("Choose Folder…", systemImage: "folder")
                }
                if !store.recentFolders.isEmpty {
                    Divider()
                    ForEach(store.recentFolders, id: \.path) { folder in
                        Button {
                            coordinator.copyOrMove(targets, to: folder, move: false, in: shelfID)
                        } label: {
                            Label(folder.lastPathComponent, systemImage: "folder")
                        }
                    }
                }
            } label: {
                Label("Copy to…", systemImage: "folder.badge.plus")
            }
            Menu {
                Button {
                    coordinator.copyOrMoveToChosenFolder(targets, move: true, in: shelfID)
                } label: {
                    Label("Choose Folder…", systemImage: "folder")
                }
                if !store.recentFolders.isEmpty {
                    Divider()
                    ForEach(store.recentFolders, id: \.path) { folder in
                        Button {
                            coordinator.copyOrMove(targets, to: folder, move: true, in: shelfID)
                        } label: {
                            Label(folder.lastPathComponent, systemImage: "folder")
                        }
                    }
                }
            } label: {
                Label("Move to…", systemImage: "arrow.right.circle")
            }
            if ShelfItemActions.isICloudDriveAvailable() {
                Button {
                    coordinator.copyToICloudDrive(targets, in: shelfID)
                } label: {
                    Label("Copy to iCloud Drive", systemImage: "icloud.and.arrow.up")
                }
            }
        }

        if targets.count == 1, targets[0].isTextBased || targets[0].isImageFile {
            Button {
                coordinator.saveItem(targets[0])
            } label: {
                Label("Save As…", systemImage: "square.and.arrow.down")
            }
        }
        if targets.count == 1 {
            Button {
                windowState.overlay = .rename(targets[0])
            } label: {
                Label("Rename…", systemImage: "pencil")
            }
        }
        if targets.contains(where: \.isFileBacked) {
            Button {
                coordinator.duplicateItems(targets, in: shelfID)
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
        }

        Divider()

        if targets.contains(where: \.isFileBacked) {
            Button {
                coordinator.compressToZip(targets, in: shelfID)
            } label: {
                Label("Compress to ZIP", systemImage: "archivebox")
            }
        }
        if targets.count == 1, targets[0].isArchiveFile {
            Button {
                coordinator.extractArchive(targets[0], in: shelfID)
            } label: {
                Label("Extract Archive", systemImage: "archivebox.fill")
            }
        }

        let imageTargets = targets.filter(\.isImageFile)
        if !imageTargets.isEmpty {
            Menu {
                ForEach(ShelfImageResizePreset.allCases) { preset in
                    Button(preset.title) {
                        coordinator.resizeImages(
                            imageTargets, preset: preset, customWidth: nil, customHeight: nil,
                            preserveAspectRatio: true, in: shelfID)
                    }
                }
                Divider()
                Button {
                    windowState.overlay = .resize(imageTargets)
                } label: {
                    Label("Custom Size…", systemImage: "slider.horizontal.3")
                }
            } label: {
                Label("Resize Images", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            Menu {
                ForEach(ShelfImageFormat.allCases) { format in
                    Button(format.title) {
                        coordinator.convertImages(imageTargets, to: format, in: shelfID)
                    }
                }
            } label: {
                Label("Convert Images", systemImage: "photo.on.rectangle.angled")
            }
            Button {
                coordinator.removeBackground(imageTargets, in: shelfID)
            } label: {
                Label("Remove Background", systemImage: "person.and.background.dotted")
            }
        }

        if targets.contains(where: \.canOCR) {
            Button {
                coordinator.extractTextOCR(targets, in: shelfID)
            } label: {
                Label("Copy Text from Image", systemImage: "text.viewfinder")
            }
        }
        if targets.filter(\.canCombineToPDF).count >= 2 || (targets.count == 1 && targets[0].isImageFile) {
            Button {
                coordinator.combineToPDF(targets, in: shelfID)
            } label: {
                Label("Combine into PDF", systemImage: "doc.richtext")
            }
        }

        Divider()

        Button {
            coordinator.removeItems(ids: Set(targets.map(\.id)), from: shelfID)
            windowState.selectedItemIDs.subtract(targets.map(\.id))
        } label: {
            Label("Remove from Shelf", systemImage: "minus.circle")
        }
        if targets.contains(where: \.isFileBacked) {
            Button(role: .destructive) {
                coordinator.moveToTrash(targets, in: shelfID)
                windowState.selectedItemIDs.subtract(targets.map(\.id))
            } label: {
                Label("Move to Trash", systemImage: "trash")
            }
        }
    }

    private static func menuAppIcon(for appURL: URL) -> NSImage {
        let icon = (NSWorkspace.shared.icon(forFile: appURL.path).copy() as? NSImage)
            ?? NSWorkspace.shared.icon(forFile: appURL.path)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }

    private func itemsForInteraction(clicked: ShelfItem, in shelf: ShelfRecord) -> [ShelfItem] {
        if windowState.selectedItemIDs.contains(clicked.id) {
            let selected = shelf.items.filter { windowState.selectedItemIDs.contains($0.id) }
            if !selected.isEmpty { return selected }
        }
        return [clicked]
    }
}
