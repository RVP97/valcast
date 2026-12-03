import AppKit
import SwiftUI

enum ShelfInlineOverlay: Equatable {
    case rename(ShelfItem)
    case resize([ShelfItem])
}

@MainActor
@Observable
final class ShelfWindowState {
    var isDragHovering = false
    var hoveredInstantAction: ShelfInstantActionID?
    var selectedItemIDs: Set<UUID> = []
    var lastSelectedItemID: UUID?
    var overlay: ShelfInlineOverlay?

    func clearSelection() {
        selectedItemIDs.removeAll()
        lastSelectedItemID = nil
    }

    func selectOnly(_ id: UUID) {
        selectedItemIDs = [id]
        lastSelectedItemID = id
    }

    func handleClick(on itemID: UUID, orderedIDs: [UUID], modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selectedItemIDs.contains(itemID) {
                selectedItemIDs.remove(itemID)
            } else {
                selectedItemIDs.insert(itemID)
            }
            lastSelectedItemID = itemID
        } else if modifiers.contains(.shift),
            let anchor = lastSelectedItemID,
            let start = orderedIDs.firstIndex(of: anchor),
            let end = orderedIDs.firstIndex(of: itemID)
        {
            let range = min(start, end)...max(start, end)
            selectedItemIDs.formUnion(orderedIDs[range])
            lastSelectedItemID = itemID
        } else {
            selectOnly(itemID)
        }
    }
}

/// Owns one floating shelf `ShelfPanel`, its drag bridge, size transitions and edge-snapped frame.
@MainActor
final class ShelfWindowController: NSObject, NSWindowDelegate {
    private static let compactSize = CGSize(width: 236, height: 220)
    private static let expandedSize = CGSize(width: 340, height: 430)

    let shelfID: UUID
    let state = ShelfWindowState()
    let panel: ShelfPanel
    let containerView: ShelfDropContainerView
    private unowned let coordinator: ShelfCoordinator

    init(
        shelfID: UUID,
        initialOrigin: NSPoint,
        isExpanded: Bool,
        coordinator: ShelfCoordinator,
        core: AppCore
    ) {
        self.shelfID = shelfID
        self.coordinator = coordinator
        let initialSize = isExpanded ? Self.expandedSize : Self.compactSize
        let frame = NSRect(origin: initialOrigin, size: initialSize)
        self.containerView = ShelfDropContainerView(frame: NSRect(origin: .zero, size: initialSize))
        self.panel = ShelfPanel(contentView: containerView, frame: frame)
        super.init()

        let rootView = ShelfPanelView(shelfID: shelfID, windowState: state)
            .environment(core)
            .environment(core.settings)
            .environment(coordinator)
            .environment(coordinator.store)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        containerView.embed(hostingView)

        panel.delegate = self
        panel.quickLookController = coordinator.quickLookController
        wireCallbacks()
    }

    func show() {
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    func focus() {
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        coordinator.noteShelfFocused(shelfID)
    }

    func close() {
        panel.delegate = nil
        panel.quickLookController = nil
        panel.orderOut(nil)
        panel.close()
    }

    func updateSize(isExpanded: Bool, showsInstantActions: Bool, animated: Bool = true) {
        let base = isExpanded ? Self.expandedSize : Self.compactSize
        let extraHeight: CGFloat = showsInstantActions ? ShelfDropContainerView.instantActionsStripHeight : 0
        let targetSize = CGSize(width: base.width, height: base.height + extraHeight)
        guard abs(panel.frame.width - targetSize.width) > 0.5
            || abs(panel.frame.height - targetSize.height) > 0.5
        else { return }

        // Anchor the top-left corner so expanding grows downward like Tinycast's palette.
        let topY = panel.frame.maxY
        let proposedOrigin = ShelfPoint(
            x: Double(panel.frame.origin.x),
            y: Double(topY - targetSize.height)
        )
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let clamped = ShelfEdgeSnap.snappedOrigin(
            for: proposedOrigin,
            size: (width: Double(targetSize.width), height: Double(targetSize.height)),
            visibleFrame: ShelfRect(
                x: Double(visible.minX), y: Double(visible.minY),
                width: Double(visible.width), height: Double(visible.height)),
            threshold: 0
        )
        let newFrame = NSRect(origin: NSPoint(x: clamped.x, y: clamped.y), size: targetSize)
        if animated && Motion.isEnabled {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.duration(0.16)
                panel.animator().setFrame(newFrame, display: true)
            } completionHandler: { [weak panel] in
                Task { @MainActor in panel?.invalidateShadow() }
            }
        } else {
            panel.setFrame(newFrame, display: true)
            panel.invalidateShadow()
        }
    }

    private func wireCallbacks() {
        containerView.enabledInstantActions = { [weak coordinator] in
            coordinator?.enabledInstantActions ?? []
        }
        containerView.onDragHoverChanged = { [weak self] hovering, action in
            guard let self else { return }
            let hadStrip = self.state.isDragHovering && !self.coordinator.enabledInstantActions.isEmpty
            self.state.isDragHovering = hovering
            self.state.hoveredInstantAction = action
            let hasStrip = hovering && !self.coordinator.enabledInstantActions.isEmpty
            if hadStrip != hasStrip, let shelf = self.coordinator.store.shelf(id: self.shelfID) {
                self.updateSize(isExpanded: shelf.isExpanded, showsInstantActions: hasStrip)
            }
        }
        containerView.onDrop = { [weak self] info, instantAction in
            guard let self else { return false }
            return self.coordinator.handleDrop(info, into: self.shelfID, instantAction: instantAction)
        }
        containerView.onDragOutEnded = { [weak self] itemIDs, operation in
            guard let self else { return }
            self.coordinator.handleDragOutEnded(
                itemIDs: itemIDs, from: self.shelfID, operation: operation)
        }
        containerView.onWindowMoveEnded = { [weak self] origin in
            guard let self else { return }
            self.coordinator.recordShelfOrigin(origin, for: self.shelfID)
        }

        panel.onFocus = { [weak self] in
            guard let self else { return }
            self.coordinator.noteShelfFocused(self.shelfID)
        }
        panel.onQuickLook = { [weak self] in
            guard let self else { return }
            self.coordinator.quickLook(shelfID: self.shelfID, selectedIDs: self.state.selectedItemIDs)
        }
        panel.onOpenSelected = { [weak self] in
            guard let self else { return }
            self.coordinator.openItems(shelfID: self.shelfID, selectedIDs: self.state.selectedItemIDs)
        }
        panel.onCopy = { [weak self] in
            guard let self else { return }
            self.coordinator.copyItems(shelfID: self.shelfID, selectedIDs: self.state.selectedItemIDs)
        }
        panel.onSelectAll = { [weak self] in
            guard let self, let shelf = self.coordinator.store.shelf(id: self.shelfID) else { return }
            self.state.selectedItemIDs = Set(shelf.items.map(\.id))
        }
        panel.onRemoveSelected = { [weak self] in
            guard let self else { return }
            self.coordinator.removeSelectedItems(shelfID: self.shelfID, selectedIDs: self.state.selectedItemIDs)
            self.state.clearSelection()
        }
        panel.onTrashSelected = { [weak self] in
            guard let self else { return }
            self.coordinator.moveToTrash(shelfID: self.shelfID, selectedIDs: self.state.selectedItemIDs)
            self.state.clearSelection()
        }
        panel.onUndo = { [weak self] in
            self?.coordinator.undo()
        }
        panel.onCloseRequested = { [weak self] in
            guard let self else { return }
            self.coordinator.requestCloseShelf(id: self.shelfID)
        }
        panel.onEscape = { [weak self] in
            guard let self else { return }
            if self.state.overlay != nil {
                self.state.overlay = nil
            } else if !self.state.selectedItemIDs.isEmpty {
                self.state.clearSelection()
            } else if self.coordinator.store.shelf(id: self.shelfID)?.isExpanded == true {
                self.coordinator.toggleExpanded(shelfID: self.shelfID)
            }
        }
    }
}
