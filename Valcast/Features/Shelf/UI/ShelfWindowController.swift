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
    var isInstantActionsExpanded = false
    var hoveredInstantAction: ShelfInstantActionID?
    var selectedItemIDs: Set<UUID> = []
    var lastSelectedItemID: UUID?
    var overlay: ShelfInlineOverlay?
    /// Where the card sits inside a panel temporarily grown to hold both ends of a resize.
    var cardInsets = EdgeInsets()
    /// Keeps the compact card anchored horizontally when a wider Instant Actions tray clamps to a screen edge.
    var cardLeadingOffset: CGFloat = 0
    var isPresented = false
    /// The stack fans in on the shelf's first show only, never again on each collapse.
    var hasFannedIn = false
    var presentAnchor: UnitPoint = .center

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
    static let compactSize = CGSize(width: 168, height: 168)
    static let expandedWidth: CGFloat = 340
    static let expandedMinHeight: CGFloat = 240
    static let expandedMaxHeight: CGFloat = 460
    private static let expandedChromeHeight: CGFloat = 100
    private static let listRowPitch: CGFloat = 52
    private static let gridRowPitch: CGFloat = 116
    private static let gridColumnCount = 3

    static func cardSize(for shelf: ShelfRecord?, overlay: ShelfInlineOverlay? = nil) -> CGSize {
        guard let shelf, shelf.isExpanded else {
            var base = compactSize
            if let overlay {
                base.width = max(base.width, 280)
                switch overlay {
                case .rename:
                    base.height = max(base.height, 220)
                case .resize:
                    base.height = max(base.height, 390)
                }
            }
            return base
        }

        let contentHeight: CGFloat
        if shelf.isEmpty {
            contentHeight = 0
        } else if shelf.layoutMode == .list {
            contentHeight = CGFloat(shelf.items.count) * listRowPitch
        } else {
            let rows = (shelf.items.count + gridColumnCount - 1) / gridColumnCount
            contentHeight = CGFloat(rows) * gridRowPitch
        }

        var height = min(max(expandedChromeHeight + contentHeight, expandedMinHeight), expandedMaxHeight)
        if case .resize = overlay {
            height = max(height, 390)
        }
        return CGSize(width: expandedWidth, height: height)
    }

    static func preferredSize(
        for shelf: ShelfRecord?,
        showsInstantTrigger: Bool = false,
        showsInstantTray: Bool = false,
        instantActionCount: Int = 0,
        overlay: ShelfInlineOverlay? = nil
    ) -> CGSize {
        let base = cardSize(for: shelf, overlay: overlay)
        if showsInstantTray, instantActionCount > 0 {
            let trayHeight = ShelfDropContainerView.instantTrayHeight(for: instantActionCount)
            return CGSize(
                width: max(base.width, ShelfDropContainerView.instantTrayWidth),
                height: base.height + trayHeight)
        }
        if showsInstantTrigger, instantActionCount > 0 {
            return CGSize(
                width: base.width,
                height: base.height + ShelfDropContainerView.instantTriggerHeight)
        }
        return base
    }

    let shelfID: UUID
    let state = ShelfWindowState()
    let panel: ShelfPanel
    let containerView: ShelfDropContainerView
    private unowned let coordinator: ShelfCoordinator
    /// The card's final size and its insets inside the grown panel, until the morph settles.
    private var pendingMorph: (size: CGSize, insets: EdgeInsets)?
    private var expandedFromRight: Bool?
    private var hadFooter = false
    private var settleTask: Task<Void, Never>?
    private var shadowLink: CADisplayLink?
    private var shadowTrackingUntil: CFTimeInterval = 0

    init(
        shelfID: UUID,
        initialOrigin: NSPoint,
        initialSize: CGSize,
        coordinator: ShelfCoordinator,
        core: AppCore
    ) {
        self.shelfID = shelfID
        self.coordinator = coordinator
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
        hostingView.safeAreaRegions = []
        containerView.embed(hostingView)

        panel.delegate = self
        panel.quickLookController = coordinator.quickLookController
        wireCallbacks()
    }

    /// The card's own frame, which the panel only matches once a morph has settled.
    var cardFrame: NSRect {
        guard let pendingMorph else { return panel.frame }
        return NSRect(
            x: panel.frame.minX + pendingMorph.insets.leading,
            y: panel.frame.minY + pendingMorph.insets.bottom,
            width: pendingMorph.size.width,
            height: pendingMorph.size.height)
    }

    func show() {
        let mouse = NSEvent.mouseLocation
        let frame = panel.frame
        state.presentAnchor = frame.contains(mouse)
            ? UnitPoint(
                x: (mouse.x - frame.minX) / max(frame.width, 1),
                y: 1 - (mouse.y - frame.minY) / max(frame.height, 1))
            : .center
        guard Motion.isEnabled, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            state.isPresented = true
            panel.orderFrontRegardless()
            panel.invalidateShadow()
            return
        }
        // Draw the closed state before ordering in, so the pop always has a first frame to grow from.
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        panel.orderFrontRegardless()
        trackShadow(for: 0.42)
        withAnimation(.spring(duration: 0.32, bounce: 0.14)) { state.isPresented = true }
    }

    func focus() {
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        coordinator.noteShelfFocused(shelfID)
    }

    func close() {
        panel.delegate = nil
        panel.quickLookController = nil
        settleTask?.cancel()
        let panel = panel
        guard Motion.isEnabled, panel.isVisible,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else {
            stopShadowTracking()
            panel.orderOut(nil)
            panel.close()
            return
        }
        panel.ignoresMouseEvents = true
        trackShadow(for: 0.2)
        withAnimation(.easeIn(duration: 0.14)) { state.isPresented = false }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            self?.stopShadowTracking()
            panel.orderOut(nil)
            panel.close()
        }
    }

    func updateSize(
        for shelf: ShelfRecord?,
        showsInstantTrigger: Bool = false,
        showsInstantTray: Bool = false,
        instantActionCount: Int = 0,
        animated: Bool = true
    ) {
        let targetSize = Self.preferredSize(
            for: shelf,
            showsInstantTrigger: showsInstantTrigger,
            showsInstantTray: showsInstantTray,
            instantActionCount: instantActionCount,
            overlay: state.overlay
        )
        let current = cardFrame
        guard abs(current.width - targetSize.width) > 0.5
            || abs(current.height - targetSize.height) > 0.5
        else { return }

        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let cardBaseWidth = Self.cardSize(for: shelf, overlay: state.overlay).width
        let currentCardMinX = current.minX + state.cardLeadingOffset
        let closingTrayToCard =
            !showsInstantTray && abs(current.width - ShelfDropContainerView.instantTrayWidth) < 0.5
            && abs(targetSize.width - cardBaseWidth) < 0.5
        let proposedX: Double
        if showsInstantTray {
            // Keep the compact card anchored in place while the wider tray opens centered below it.
            proposedX = Double(currentCardMinX + cardBaseWidth / 2 - targetSize.width / 2)
        } else if closingTrayToCard {
            proposedX = Double(currentCardMinX)
        } else {
            // Grow toward the roomier side, and remember that edge so collapsing lands back home.
            let growsLeft: Bool
            if targetSize.width > current.width + 0.5 {
                growsLeft = current.midX > visible.midX
                expandedFromRight = growsLeft
            } else if targetSize.width < current.width - 0.5 {
                growsLeft = expandedFromRight ?? (current.midX > visible.midX)
                expandedFromRight = nil
            } else {
                growsLeft = current.midX > visible.midX
            }
            proposedX = Double(growsLeft ? current.maxX - targetSize.width : current.minX)
        }
        let proposedOrigin = ShelfPoint(
            x: proposedX,
            y: Double(current.maxY - targetSize.height)
        )
        let clamped = ShelfEdgeSnap.snappedOrigin(
            for: proposedOrigin,
            size: (width: Double(targetSize.width), height: Double(targetSize.height)),
            visibleFrame: ShelfRect(
                x: Double(visible.minX), y: Double(visible.minY),
                width: Double(visible.width), height: Double(visible.height)),
            threshold: 0
        )
        let target = NSRect(origin: NSPoint(x: clamped.x, y: clamped.y), size: targetSize)
        let targetCardLeading: CGFloat =
            showsInstantTray
            ? max(0, min(targetSize.width - cardBaseWidth, currentCardMinX - CGFloat(clamped.x)))
            : 0
        let hasFooter = showsInstantTrigger || showsInstantTray
        let footerOnlyChange = hasFooter || hadFooter
        hadFooter = hasFooter
        if footerOnlyChange {
            settle(at: target, cardLeadingOffset: targetCardLeading)
            trackShadow(for: 0.35)
            return
        }
        let morph = ShelfChrome.morph(
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        guard animated, panel.isVisible, let morph else {
            settle(at: target)
            return
        }

        // The panel jumps once to hold both shapes; the card then springs inside it at frame rate.
        let host = panel.frame.union(target)
        if host != panel.frame {
            withTransaction(Transaction(animation: nil)) {
                state.cardInsets = Self.insets(of: current, in: host)
            }
            panel.setFrame(host, display: true)
        }
        let insets = Self.insets(of: target, in: host)
        pendingMorph = (targetSize, insets)
        withAnimation(morph) { state.cardInsets = insets }
        trackShadow(for: 0.5)

        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(480))
            guard !Task.isCancelled, let self else { return }
            self.settle(at: self.cardFrame)
        }
    }

    private func settle(at frame: NSRect, cardLeadingOffset: CGFloat = 0) {
        settleTask?.cancel()
        settleTask = nil
        pendingMorph = nil
        withTransaction(Transaction(animation: nil)) {
            state.cardInsets = EdgeInsets()
            state.cardLeadingOffset = cardLeadingOffset
        }
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        panel.invalidateShadow()
    }

    private static func insets(of card: NSRect, in host: NSRect) -> EdgeInsets {
        EdgeInsets(
            top: host.maxY - card.maxY,
            leading: card.minX - host.minX,
            bottom: card.minY - host.minY,
            trailing: host.maxX - card.maxX)
    }

    /// The window shadow is traced from the card's pixels, so it is re-traced while they move.
    private func trackShadow(for seconds: CFTimeInterval) {
        shadowTrackingUntil = max(shadowTrackingUntil, CACurrentMediaTime() + seconds)
        guard shadowLink == nil, let view = panel.contentView else { return }
        let link = view.displayLink(target: self, selector: #selector(shadowTick(_:)))
        link.add(to: .main, forMode: .common)
        shadowLink = link
    }

    @objc private func shadowTick(_ link: CADisplayLink) {
        panel.invalidateShadow()
        if CACurrentMediaTime() >= shadowTrackingUntil { stopShadowTracking() }
    }

    private func stopShadowTracking() {
        shadowLink?.invalidate()
        shadowLink = nil
    }

    private func wireCallbacks() {
        containerView.enabledInstantActions = { [weak coordinator] in
            coordinator?.enabledInstantActions ?? []
        }
        containerView.onDragHoverChanged = { [weak self] hovering, trayExpanded, action in
            guard let self else { return }
            let actionCount = self.coordinator.enabledInstantActions.count
            let hadTrigger = self.state.isDragHovering && !self.state.isInstantActionsExpanded && actionCount > 0
            let hadTray = self.state.isDragHovering && self.state.isInstantActionsExpanded && actionCount > 0
            self.state.isDragHovering = hovering
            self.state.isInstantActionsExpanded = hovering && trayExpanded && actionCount > 0
            self.state.hoveredInstantAction = action
            let hasTrigger = hovering && !self.state.isInstantActionsExpanded && actionCount > 0
            let hasTray = self.state.isInstantActionsExpanded
            if hadTrigger != hasTrigger || hadTray != hasTray,
                let shelf = self.coordinator.store.shelf(id: self.shelfID)
            {
                self.updateSize(
                    for: shelf,
                    showsInstantTrigger: hasTrigger,
                    showsInstantTray: hasTray,
                    instantActionCount: actionCount
                )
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
            self.expandedFromRight = nil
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
