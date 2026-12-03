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
                    if shelf.isExpanded {
                        expandedBody(for: shelf)
                    } else {
                        compactCardBody(for: shelf)
                    }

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
                Theme.Colors.panelScrim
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
        .clipShape(panelShape)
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
                    ShelfStackPreviewView(
                        shelf: shelf,
                        stagingDirectory: store.stagingDirectory,
                        onExpand: { coordinator.toggleExpanded(shelfID: shelfID) }
                    )
                    .padding(.top, 16)
                    .contextMenu {
                        itemContextMenu(for: shelf.items, in: shelf)
                    }

                    if let operation {
                        compactProgressPill(operation)
                            .padding(.bottom, 10)
                    } else {
                        compactFooterPill(for: shelf)
                            .padding(.bottom, 10)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            compactTopControls(for: shelf)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func compactTopControls(for shelf: ShelfRecord) -> some View {
        let revealControls = isCardHovered || shelf.isEmpty
        let controlOpacity: Double = isCardHovered ? 1 : (shelf.isEmpty ? 0.52 : 0)

        return ZStack {
            ShelfDragGestureOverlay(isWindowMoveHandle: true)

            if !isCardHovered && !shelf.isEmpty {
                HStack(spacing: Theme.Spacing.xs) {
                    if let tint = shelf.colorTag.swiftUIColor {
                        Circle()
                            .fill(tint)
                            .frame(width: 6, height: 6)
                    }
                    Capsule()
                        .fill(ShelfChrome.dragGrip)
                        .frame(width: 24, height: 3)
                    if shelf.isPinned {
                        SymbolImage(name: "pin.fill", size: 8)
                            .foregroundStyle(Theme.Colors.brand)
                    }
                }
                .allowsHitTesting(false)
            }

            HStack(spacing: 2) {
                ShelfMicroIconButton(
                    symbol: shelf.isPinned ? "pin.fill" : "pin",
                    label: shelf.isPinned ? String(localized: "Unpin Shelf") : String(localized: "Pin Shelf"),
                    size: 20,
                    glyphSize: 10,
                    isActive: shelf.isPinned,
                    tooltipEdge: .bottom,
                    tooltipAlignment: .leading
                ) {
                    coordinator.togglePinned(shelfID: shelfID)
                }

                Spacer(minLength: 0)

                if shelf.isEmpty {
                    shelfMenuButton(for: shelf, buttonSize: 20, glyphSize: 10)
                } else {
                    ShelfMicroIconButton(
                        symbol: "arrow.up.left.and.arrow.down.right",
                        label: String(localized: "Expand Shelf"),
                        size: 20,
                        glyphSize: 10,
                        tooltipEdge: .bottom,
                        tooltipAlignment: .trailing
                    ) {
                        coordinator.toggleExpanded(shelfID: shelfID)
                    }
                }

                ShelfMicroIconButton(
                    symbol: "xmark",
                    label: String(localized: "Close Shelf"),
                    size: 20,
                    glyphSize: 10,
                    tooltipEdge: .bottom,
                    tooltipAlignment: .trailing
                ) {
                    coordinator.requestCloseShelf(id: shelfID)
                }
            }
            .padding(.horizontal, 8)
            .opacity(controlOpacity)
            .allowsHitTesting(revealControls)
        }
        .frame(height: 28)
    }

    private func compactFooterPill(for shelf: ShelfRecord) -> some View {
        let targets = shelf.items
        return HStack(spacing: 2) {
            ShelfMicroIconButton(
                symbol: "eye",
                label: String(localized: "Quick Look"),
                size: 24,
                glyphSize: 11,
                tooltipEdge: .top,
                tooltipAlignment: .leading
            ) {
                coordinator.quickLook(items: targets)
            }
            .disabled(!targets.contains(where: \.canQuickLook))
            .opacity(targets.contains(where: \.canQuickLook) ? 1 : 0.35)

            ShelfMicroIconButton(
                symbol: "airplayaudio",
                label: String(localized: "AirDrop"),
                size: 24,
                glyphSize: 11,
                tooltipEdge: .top
            ) {
                coordinator.airDrop(targets, from: shelfID)
            }

            ShelfMicroMenuButton(
                symbol: "ellipsis",
                label: String(localized: "Actions"),
                size: 24,
                glyphSize: 11
            ) {
                itemContextMenu(for: targets, in: shelf)
                Divider()
                shelfOptionsMenuItems(for: shelf)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: ShelfChrome.compactFooterHeight)
        .background(ShelfChrome.pillFill, in: Capsule())
        .frosted(in: Capsule())
        .overlay(Capsule().strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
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
        .frame(height: ShelfChrome.compactFooterHeight)
        .background(ShelfChrome.pillFill, in: Capsule())
        .frosted(in: Capsule())
        .overlay(Capsule().strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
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
        HStack(spacing: Theme.Spacing.xs) {
            ZStack(alignment: .leading) {
                ShelfDragGestureOverlay(isWindowMoveHandle: true)
                HStack(spacing: Theme.Spacing.sm) {
                    if let tint = shelf.colorTag.swiftUIColor {
                        Circle()
                            .fill(tint)
                            .frame(width: Theme.Size.colorDot, height: Theme.Size.colorDot)
                    } else {
                        SymbolImage(name: "tray.2.fill", size: 12)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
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
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 2) {
                if !shelf.isEmpty {
                    ShelfMicroIconButton(
                        symbol: "arrow.down.right.and.arrow.up.left",
                        label: String(localized: "Collapse Shelf"),
                        size: 24,
                        glyphSize: 11,
                        tooltipEdge: .bottom
                    ) {
                        coordinator.toggleExpanded(shelfID: shelfID)
                    }

                    ShelfMicroIconButton(
                        symbol: shelf.layoutMode == .list ? "square.grid.2x2" : "list.bullet",
                        label: shelf.layoutMode == .list ? String(localized: "Grid View") : String(localized: "List View"),
                        size: 24,
                        glyphSize: 11,
                        tooltipEdge: .bottom
                    ) {
                        coordinator.toggleLayout(shelfID: shelfID)
                    }
                }

                ShelfMicroIconButton(
                    symbol: shelf.isPinned ? "pin.fill" : "pin",
                    label: shelf.isPinned ? String(localized: "Unpin Shelf") : String(localized: "Pin Shelf"),
                    size: 24,
                    glyphSize: 11,
                    isActive: shelf.isPinned,
                    tooltipEdge: .bottom
                ) {
                    coordinator.togglePinned(shelfID: shelfID)
                }

                shelfMenuButton(for: shelf, buttonSize: 24, glyphSize: 11)

                ShelfMicroIconButton(
                    symbol: "xmark",
                    label: String(localized: "Close Shelf"),
                    size: 24,
                    glyphSize: 11,
                    tooltipEdge: .bottom,
                    tooltipAlignment: .trailing
                ) {
                    coordinator.requestCloseShelf(id: shelfID)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .frame(height: 40)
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
        Button("Add from Clipboard") {
            coordinator.addClipboardItems(to: shelfID)
        }
        Button("Add from Finder Selection") {
            coordinator.addFinderSelection(to: shelfID)
        }
        Divider()
        Menu("Color Tag") {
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
        }
        if !shelf.isEmpty {
            Divider()
            Button("Select All") {
                windowState.selectedItemIDs = Set(shelf.items.map(\.id))
            }
            Button("Clear Shelf", role: .destructive) {
                coordinator.clearShelf(id: shelfID)
                windowState.clearSelection()
            }
        }
        if store.canUndo {
            Divider()
            Button("Undo") { coordinator.undo() }
        }
        Divider()
        Button("New Shelf") {
            coordinator.newShelf()
        }
        Button("Shelf Settings…") {
            coordinator.openSettings()
        }
    }

    private func emptyDropArea(compact: Bool) -> some View {
        let active = windowState.isDragHovering && windowState.hoveredInstantAction == nil
        let wellSize: CGFloat = compact ? 46 : 56
        return ZStack {
            ShelfDragGestureOverlay(isWindowMoveHandle: true)
            VStack(spacing: compact ? Theme.Spacing.sm : Theme.Spacing.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: compact ? 13 : 15, style: .continuous)
                        .fill(active ? Theme.Colors.dropGuideArmed.opacity(0.14) : ShelfChrome.pillFill)
                        .frame(width: wellSize, height: wellSize)
                    RoundedRectangle(cornerRadius: compact ? 13 : 15, style: .continuous)
                        .strokeBorder(
                            active ? Theme.Colors.dropGuideArmed : Theme.Colors.dropGuide,
                            style: StrokeStyle(
                                lineWidth: Theme.Size.dropHintStroke,
                                lineCap: .round,
                                dash: [5, 5]
                            )
                        )
                        .frame(width: wellSize, height: wellSize)
                    SymbolImage(name: "arrow.down.doc", size: compact ? 19 : 22)
                        .foregroundStyle(active ? Theme.Colors.dropGuideArmed : Theme.Colors.textSecondary)
                }
                .scaleEffect(active ? 1.07 : 1.0)
                .animation(ShelfChrome.spring(reduceMotion: reduceMotion), value: active)

                VStack(spacing: 2) {
                    Text("Drop items here")
                        .font(compact ? .subheadline.weight(.medium) : Theme.Typography.rowTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text("Files, folders, images, text or links")
                        .font(compact ? .caption2 : .caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.top, compact ? 12 : 0)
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
                        }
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
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
            }
        }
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
                    symbol: "airplayaudio",
                    label: String(localized: "AirDrop")
                ) {
                    coordinator.airDrop(targets, from: shelfID)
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
        .frame(height: 48)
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
        .frame(height: 48)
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
            Button("Quick Look") { coordinator.quickLook(items: targets) }
        }
        Button("Open") { coordinator.openItems(targets) }
        if targets.count == 1, let fileURL = targets[0].url, targets[0].isFileBacked {
            let apps = coordinator.openWithApps(for: fileURL)
            if !apps.isEmpty {
                Menu("Open With") {
                    ForEach(apps, id: \.path) { appURL in
                        Button(appURL.deletingPathExtension().lastPathComponent) {
                            coordinator.open(fileURL, withApplication: appURL)
                        }
                    }
                }
            }
        }
        if targets.contains(where: \.isFileBacked) {
            Button("Reveal in Finder") { coordinator.revealInFinder(targets) }
        }

        Divider()

        Button("Copy") { coordinator.copyItems(targets) }
        if targets.contains(where: \.isFileBacked) {
            Button("Copy Path") { coordinator.copyPaths(targets) }
        }
        Button("Share…") { coordinator.share(targets, from: shelfID) }
        Button("AirDrop") { coordinator.airDrop(targets, from: shelfID) }

        Divider()

        if targets.contains(where: \.isFileBacked) {
            Menu("Copy to…") {
                Button("Choose Folder…") {
                    coordinator.copyOrMoveToChosenFolder(targets, move: false, in: shelfID)
                }
                if !store.recentFolders.isEmpty {
                    Divider()
                    ForEach(store.recentFolders, id: \.path) { folder in
                        Button(folder.lastPathComponent) {
                            coordinator.copyOrMove(targets, to: folder, move: false, in: shelfID)
                        }
                    }
                }
            }
            Menu("Move to…") {
                Button("Choose Folder…") {
                    coordinator.copyOrMoveToChosenFolder(targets, move: true, in: shelfID)
                }
                if !store.recentFolders.isEmpty {
                    Divider()
                    ForEach(store.recentFolders, id: \.path) { folder in
                        Button(folder.lastPathComponent) {
                            coordinator.copyOrMove(targets, to: folder, move: true, in: shelfID)
                        }
                    }
                }
            }
            if ShelfItemActions.isICloudDriveAvailable() {
                Button("Copy to iCloud Drive") {
                    coordinator.copyToICloudDrive(targets, in: shelfID)
                }
            }
        }

        if targets.count == 1, targets[0].isTextBased || targets[0].isImageFile {
            Button("Save As…") { coordinator.saveItem(targets[0]) }
        }
        if targets.count == 1 {
            Button("Rename…") { windowState.overlay = .rename(targets[0]) }
        }
        if targets.contains(where: \.isFileBacked) {
            Button("Duplicate") { coordinator.duplicateItems(targets, in: shelfID) }
        }

        Divider()

        if targets.contains(where: \.isFileBacked) {
            Button("Compress to ZIP") { coordinator.compressToZip(targets, in: shelfID) }
        }
        if targets.count == 1, targets[0].isArchiveFile {
            Button("Extract Archive") { coordinator.extractArchive(targets[0], in: shelfID) }
        }

        let imageTargets = targets.filter(\.isImageFile)
        if !imageTargets.isEmpty {
            Menu("Resize Images") {
                ForEach(ShelfImageResizePreset.allCases) { preset in
                    Button(preset.title) {
                        coordinator.resizeImages(
                            imageTargets, preset: preset, customWidth: nil, customHeight: nil,
                            preserveAspectRatio: true, in: shelfID)
                    }
                }
                Divider()
                Button("Custom Size…") {
                    windowState.overlay = .resize(imageTargets)
                }
            }
            Menu("Convert Images") {
                ForEach(ShelfImageFormat.allCases) { format in
                    Button(format.title) {
                        coordinator.convertImages(imageTargets, to: format, in: shelfID)
                    }
                }
            }
            Button("Remove Background") {
                coordinator.removeBackground(imageTargets, in: shelfID)
            }
        }

        if targets.contains(where: \.canOCR) {
            Button("Copy Text from Image") {
                coordinator.extractTextOCR(targets, in: shelfID)
            }
        }
        if targets.filter(\.canCombineToPDF).count >= 2 || (targets.count == 1 && targets[0].isImageFile) {
            Button("Combine into PDF") {
                coordinator.combineToPDF(targets, in: shelfID)
            }
        }

        Divider()

        Button("Remove from Shelf") {
            coordinator.removeItems(ids: Set(targets.map(\.id)), from: shelfID)
            windowState.selectedItemIDs.subtract(targets.map(\.id))
        }
        if targets.contains(where: \.isFileBacked) {
            Button("Move to Trash", role: .destructive) {
                coordinator.moveToTrash(targets, in: shelfID)
                windowState.selectedItemIDs.subtract(targets.map(\.id))
            }
        }
    }

    private func itemsForInteraction(clicked: ShelfItem, in shelf: ShelfRecord) -> [ShelfItem] {
        if windowState.selectedItemIDs.contains(clicked.id) {
            let selected = shelf.items.filter { windowState.selectedItemIDs.contains($0.id) }
            if !selected.isEmpty { return selected }
        }
        return [clicked]
    }
}
