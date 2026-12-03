import AppKit
import SwiftUI

struct ShelfPanelView: View {
    let shelfID: UUID
    let windowState: ShelfWindowState

    @Environment(ShelfCoordinator.self) private var coordinator
    @Environment(ShelfStore.self) private var store
    @Environment(AppSettings.self) private var settings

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

    var body: some View {
        ZStack {
            if let shelf {
                VStack(spacing: 0) {
                    headerBar(for: shelf)
                    contentArea(for: shelf)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let operation {
                        progressBar(operation)
                    } else if shelf.isExpanded && !shelf.isEmpty {
                        bottomActionBar(for: shelf)
                    }
                    if windowState.isDragHovering && !coordinator.enabledInstantActions.isEmpty {
                        ShelfInstantActionsBar(
                            actions: coordinator.enabledInstantActions,
                            hoveredAction: windowState.hoveredInstantAction
                        )
                    }
                }
                .overlay {
                    if let overlay = windowState.overlay {
                        ZStack {
                            Color.black.opacity(0.35)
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
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Theme.Colors.panelScrim
                if let tint = shelf?.colorTag.swiftUIColor {
                    tint.opacity(0.12)
                }
            }
        }
        .background(GlassEffectView())
        .overlay {
            if windowState.isDragHovering && windowState.hoveredInstantAction == nil {
                RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous)
                    .strokeBorder(
                        Theme.Colors.dropGuideArmed,
                        style: StrokeStyle(
                            lineWidth: Theme.Size.dropHintStroke,
                            dash: [Theme.Size.dropHintDash]
                        )
                    )
                    .padding(3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
        .motionScope()
    }

    private func headerBar(for shelf: ShelfRecord) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            ZStack(alignment: .leading) {
                ShelfDragGestureOverlay(isWindowMoveHandle: true)
                HStack(spacing: Theme.Spacing.sm) {
                    if let tint = shelf.colorTag.swiftUIColor {
                        Circle()
                            .fill(tint)
                            .frame(width: Theme.Size.colorDot, height: Theme.Size.colorDot)
                    } else {
                        SymbolImage("tray.2.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Text(shelf.displayTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: Theme.Spacing.xxs) {
                if !shelf.isEmpty {
                    headerButton(
                        symbol: shelf.isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        label: shelf.isExpanded ? String(localized: "Collapse Shelf") : String(localized: "Expand Shelf")
                    ) {
                        coordinator.toggleExpanded(shelfID: shelfID)
                    }
                }
                if shelf.isExpanded && !shelf.isEmpty {
                    headerButton(
                        symbol: shelf.layoutMode == .list ? "square.grid.2x2" : "list.bullet",
                        label: shelf.layoutMode == .list ? String(localized: "Grid View") : String(localized: "List View")
                    ) {
                        coordinator.toggleLayout(shelfID: shelfID)
                    }
                }
                headerButton(
                    symbol: shelf.isPinned ? "pin.fill" : "pin",
                    label: shelf.isPinned ? String(localized: "Unpin Shelf") : String(localized: "Pin Shelf"),
                    isActive: shelf.isPinned
                ) {
                    coordinator.togglePinned(shelfID: shelfID)
                }
                shelfMenuButton(for: shelf)
                headerButton(symbol: "xmark", label: String(localized: "Close Shelf")) {
                    coordinator.requestCloseShelf(id: shelfID)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .frame(height: 36)
    }

    private func headerButton(
        symbol: String,
        label: String,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            SymbolImage(symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isActive ? Theme.Colors.brand : Theme.Colors.textSecondary)
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill(isActive ? Theme.Colors.selection : .clear)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func shelfMenuButton(for shelf: ShelfRecord) -> some View {
        Menu {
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
        } label: {
            SymbolImage("ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 22, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(String(localized: "Shelf Options"))
    }

    @ViewBuilder
    private func contentArea(for shelf: ShelfRecord) -> some View {
        if shelf.isEmpty {
            emptyDropArea
        } else if !shelf.isExpanded {
            ShelfStackPreviewView(
                shelf: shelf,
                stagingDirectory: store.stagingDirectory,
                onExpand: { coordinator.toggleExpanded(shelfID: shelfID) }
            )
            .contextMenu {
                itemContextMenu(for: shelf.items, in: shelf)
            }
        } else {
            expandedItemsArea(for: shelf)
        }
    }

    private var emptyDropArea: some View {
        ZStack {
            ShelfDragGestureOverlay(isWindowMoveHandle: true)
            VStack(spacing: Theme.Spacing.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .strokeBorder(
                            windowState.isDragHovering ? Theme.Colors.dropGuideArmed : Theme.Colors.dropGuide,
                            style: StrokeStyle(lineWidth: Theme.Size.dropHintStroke, dash: [Theme.Size.dropHintDash])
                        )
                        .frame(width: 56, height: 56)
                    SymbolImage("arrow.down.doc")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(
                            windowState.isDragHovering ? Theme.Colors.dropGuideArmed : Theme.Colors.textSecondary
                        )
                }
                Text("Drop items here")
                    .font(Theme.Typography.rowTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("Files, folders, images, text or links")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, Theme.Spacing.xl)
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
                            }
                        )
                        .contextMenu {
                            itemContextMenu(for: itemsForInteraction(clicked: item, in: shelf), in: shelf)
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
            } else {
                let columns = [GridItem(.adaptive(minimum: 84, maximum: 100), spacing: Theme.Spacing.sm)]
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
                            }
                        )
                        .contextMenu {
                            itemContextMenu(for: itemsForInteraction(clicked: item, in: shelf), in: shelf)
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
            }
        }
        .scrollIndicators(.hidden)
    }

    private func bottomActionBar(for shelf: ShelfRecord) -> some View {
        let targets = selectedOrAllItems
        return HStack(spacing: Theme.Spacing.xs) {
            actionPillButton(symbol: "eye", label: String(localized: "Quick Look")) {
                coordinator.quickLook(items: targets)
            }
            .disabled(!targets.contains(where: \.canQuickLook))

            actionPillButton(symbol: "airplayaudio", label: String(localized: "AirDrop")) {
                coordinator.airDrop(targets, from: shelfID)
            }

            actionPillButton(symbol: "square.and.arrow.up", label: String(localized: "Share")) {
                coordinator.share(targets, from: shelfID)
            }

            actionPillButton(symbol: "doc.zipper", label: String(localized: "Compress to ZIP")) {
                coordinator.compressToZip(targets, in: shelfID)
            }
            .disabled(!targets.contains(where: \.isFileBacked))

            Spacer(minLength: 0)

            Menu {
                itemContextMenu(for: targets, in: shelf)
            } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    Text("Actions")
                        .font(.caption.weight(.medium))
                    SymbolImage("chevron.up.chevron.down")
                        .font(.caption2)
                }
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, Theme.Spacing.md)
                .frame(height: Theme.Size.barButtonHeight)
                .background(Theme.Colors.controlSurface, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.md)
    }

    private func actionPillButton(
        symbol: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            SymbolImage(symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.Colors.textPrimary)
                .frame(width: Theme.Size.barButtonHeight, height: Theme.Size.barButtonHeight)
                .background(Theme.Colors.controlSurface, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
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
            .font(.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.md)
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

        if targets.count == 1, (targets[0].isTextBased || targets[0].isImageFile) {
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
