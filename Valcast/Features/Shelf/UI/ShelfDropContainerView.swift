import AppKit
import SwiftUI

/// AppKit drag-in, drag-out and window-move host wrapping a shelf's SwiftUI content.
@MainActor
final class ShelfDropContainerView: NSView, NSDraggingSource {
    static let instantTriggerTopGap: CGFloat = 8
    static let instantTriggerSize: CGFloat = 34
    static let instantTriggerHeight: CGFloat = instantTriggerTopGap + instantTriggerSize
    static let instantTrayWidth: CGFloat = 300
    static let instantTrayTileHeight: CGFloat = 54
    static let instantTraySpacing: CGFloat = 6
    static let instantTrayTopGap: CGFloat = 8
    static let instantTrayPadding: CGFloat = 8

    static func instantTrayColumns(for count: Int) -> Int {
        count == 4 ? 2 : min(max(count, 1), 3)
    }

    static func instantTrayHeight(for count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        let cols = instantTrayColumns(for: count)
        let rows = (count + cols - 1) / cols
        return instantTrayTopGap
            + instantTrayPadding * 2
            + CGFloat(rows) * instantTrayTileHeight
            + CGFloat(max(rows - 1, 0)) * instantTraySpacing
    }

    var enabledInstantActions: () -> [ShelfInstantActionID] = { [] }
    var onDragHoverChanged: ((Bool, Bool, ShelfInstantActionID?) -> Void)?
    var onDrop: ((NSDraggingInfo, ShelfInstantActionID?) -> Bool)?
    var onDragOutEnded: ((Set<UUID>, NSDragOperation) -> Void)?
    var onWindowMoveEnded: ((NSPoint) -> Void)?

    private var activeDraggedItemIDs: Set<UUID> = []
    private var windowDragStartScreenPoint: NSPoint?
    private var windowDragStartOrigin: NSPoint?
    private var isInternalDrag = false
    private var isInstantTrayExpanded = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes(ShelfDropIngestor.registeredDragTypes())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func embed(_ hostingView: NSView) {
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    func beginWindowDrag(from event: NSEvent) {
        guard let window else { return }
        windowDragStartScreenPoint = NSEvent.mouseLocation
        windowDragStartOrigin = window.frame.origin
    }

    func continueWindowDrag() {
        guard let window,
            let startMouse = windowDragStartScreenPoint,
            let startOrigin = windowDragStartOrigin
        else { return }
        let current = NSEvent.mouseLocation
        let proposed = NSPoint(
            x: startOrigin.x + (current.x - startMouse.x),
            y: startOrigin.y + (current.y - startMouse.y)
        )
        window.setFrameOrigin(proposed)
    }

    func endWindowDrag() {
        guard let window, windowDragStartOrigin != nil else { return }
        windowDragStartScreenPoint = nil
        windowDragStartOrigin = nil
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let snapped = ShelfEdgeSnap.snappedOrigin(
            for: ShelfPoint(x: Double(window.frame.origin.x), y: Double(window.frame.origin.y)),
            size: (width: Double(window.frame.width), height: Double(window.frame.height)),
            visibleFrame: ShelfRect(
                x: Double(visible.minX), y: Double(visible.minY),
                width: Double(visible.width), height: Double(visible.height))
        )
        let target = NSPoint(x: snapped.x, y: snapped.y)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.duration(0.14)
            window.animator().setFrameOrigin(target)
        }
        onWindowMoveEnded?(target)
    }

    func beginItemDrag(
        items: [ShelfItem],
        stagingDirectory: URL,
        event: NSEvent,
        sourceRect: NSRect
    ) {
        guard !items.isEmpty else { return }
        let draggingItems = ShelfDropIngestor.draggingItems(
            for: items, stagingDirectory: stagingDirectory, originFrame: sourceRect)
        guard !draggingItems.isEmpty else { return }
        activeDraggedItemIDs = Set(items.map(\.id))
        isInternalDrag = true
        beginDraggingSession(with: draggingItems, event: event, source: self)
    }

    // MARK: - NSDraggingDestination

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if isInternalDrag, (sender.draggingSource as? NSView) === self { return [] }
        // Let the floating ⚡ trigger appear first rather than expanding when entering the card's bottom edge.
        isInstantTrayExpanded = false
        onDragHoverChanged?(true, false, nil)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if isInternalDrag, (sender.draggingSource as? NSView) === self { return [] }
        let point = convert(sender.draggingLocation, from: nil)
        let action = updateInstantHover(at: point)
        onDragHoverChanged?(true, isInstantTrayExpanded, action)
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isInstantTrayExpanded = false
        onDragHoverChanged?(false, false, nil)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        isInstantTrayExpanded = false
        onDragHoverChanged?(false, false, nil)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if isInternalDrag, (sender.draggingSource as? NSView) === self { return false }
        let point = convert(sender.draggingLocation, from: nil)
        let action = isInstantTrayExpanded ? instantActionInTray(at: point) : nil
        isInstantTrayExpanded = false
        onDragHoverChanged?(false, false, nil)
        return onDrop?(sender, action) ?? false
    }

    private func updateInstantHover(at point: NSPoint) -> ShelfInstantActionID? {
        let actions = enabledInstantActions()
        guard !actions.isEmpty else {
            isInstantTrayExpanded = false
            return nil
        }
        if !isInstantTrayExpanded {
            // Dragging onto the floating ⚡ circle below the card fans out the full Instant Actions tray.
            if point.y >= 0, point.y <= Self.instantTriggerHeight,
                abs(point.x - bounds.midX) <= 34
            {
                isInstantTrayExpanded = true
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                return instantActionInTray(at: point)
            }
            return nil
        }

        let trayHeight = Self.instantTrayHeight(for: actions.count)
        if point.y > trayHeight + 16 {
            isInstantTrayExpanded = false
            return nil
        }
        return instantActionInTray(at: point)
    }

    private func instantActionInTray(at point: NSPoint) -> ShelfInstantActionID? {
        let actions = enabledInstantActions()
        guard !actions.isEmpty else { return nil }
        let trayHeight = Self.instantTrayHeight(for: actions.count)
        let trayInnerHeight = trayHeight - Self.instantTrayTopGap
        guard point.y >= 0, point.y <= trayInnerHeight else { return nil }

        let trayWidth = min(bounds.width, Self.instantTrayWidth)
        let trayMinX = (bounds.width - trayWidth) / 2 + Self.instantTrayPadding
        let usableWidth = max(trayWidth - Self.instantTrayPadding * 2, 1)
        let localX = point.x - trayMinX
        guard localX >= 0, localX <= usableWidth else { return nil }

        let cols = Self.instantTrayColumns(for: actions.count)
        let rows = (actions.count + cols - 1) / cols
        let colWidth = (usableWidth - CGFloat(cols - 1) * Self.instantTraySpacing) / CGFloat(cols)
        let col = min(max(Int(localX / (colWidth + Self.instantTraySpacing)), 0), cols - 1)

        // AppKit y=0 sits at the bottom of the tray, while SwiftUI row 0 sits at the top.
        let fromTop = trayInnerHeight - Self.instantTrayPadding - point.y
        let rowPitch = Self.instantTrayTileHeight + Self.instantTraySpacing
        let row = min(max(Int(fromTop / rowPitch), 0), rows - 1)
        let index = row * cols + col
        guard actions.indices.contains(index) else { return nil }
        return actions[index]
    }

    // MARK: - NSDraggingSource

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link] : [.copy, .move]
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        let ids = activeDraggedItemIDs
        activeDraggedItemIDs.removeAll()
        isInternalDrag = false
        onDragOutEnded?(ids, operation)
    }
}

/// Transparent AppKit gesture interceptor for starting native multi-item drags or body moves.
struct ShelfDragGestureOverlay: NSViewRepresentable {
    let onClick: (NSEvent) -> Void
    let onDoubleClick: (() -> Void)?
    let onBeginDrag: (NSEvent, NSRect, ShelfDropContainerView) -> Void
    let isWindowMoveHandle: Bool
    let excludedTopRight: CGSize

    init(
        isWindowMoveHandle: Bool = false,
        excludedTopRight: CGSize = .zero,
        onClick: @escaping (NSEvent) -> Void = { _ in },
        onDoubleClick: (() -> Void)? = nil,
        onBeginDrag: @escaping (NSEvent, NSRect, ShelfDropContainerView) -> Void = { _, _, _ in }
    ) {
        self.isWindowMoveHandle = isWindowMoveHandle
        self.excludedTopRight = excludedTopRight
        self.onClick = onClick
        self.onDoubleClick = onDoubleClick
        self.onBeginDrag = onBeginDrag
    }

    func makeNSView(context: Context) -> DragInterceptView {
        let view = DragInterceptView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ nsView: DragInterceptView, context: Context) {
        nsView.isWindowMoveHandle = isWindowMoveHandle
        nsView.excludedTopRight = excludedTopRight
        nsView.onClick = onClick
        nsView.onDoubleClick = onDoubleClick
        nsView.onBeginDrag = onBeginDrag
    }

    final class DragInterceptView: NSView {
        var isWindowMoveHandle = false
        var excludedTopRight: CGSize = .zero
        var onClick: ((NSEvent) -> Void)?
        var onDoubleClick: (() -> Void)?
        var onBeginDrag: ((NSEvent, NSRect, ShelfDropContainerView) -> Void)?

        private var mouseDownEvent: NSEvent?
        private var didStartDrag = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard excludedTopRight.width > 0, excludedTopRight.height > 0 else {
                return super.hitTest(point)
            }
            let local = convert(point, from: superview)
            guard bounds.contains(local) else { return nil }
            let inExcludedCorner = local.x >= bounds.width - excludedTopRight.width
                && local.y >= bounds.height - excludedTopRight.height
            return inExcludedCorner ? nil : self
        }

        override func mouseDown(with event: NSEvent) {
            mouseDownEvent = event
            didStartDrag = false
            if isWindowMoveHandle, let container = findContainer() {
                container.beginWindowDrag(from: event)
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let down = mouseDownEvent, let container = findContainer() else { return }
            if isWindowMoveHandle {
                didStartDrag = true
                container.continueWindowDrag()
                return
            }
            guard !didStartDrag else { return }
            let dx = event.locationInWindow.x - down.locationInWindow.x
            let dy = event.locationInWindow.y - down.locationInWindow.y
            guard hypot(dx, dy) >= 5 else { return }
            didStartDrag = true
            let rectInContainer = convert(bounds, to: container)
            onBeginDrag?(down, rectInContainer, container)
        }

        override func mouseUp(with event: NSEvent) {
            defer {
                mouseDownEvent = nil
                didStartDrag = false
            }
            if isWindowMoveHandle, let container = findContainer() {
                container.endWindowDrag()
                if !didStartDrag { onClick?(event) }
                return
            }
            guard !didStartDrag else { return }
            if event.clickCount >= 2, let onDoubleClick {
                onDoubleClick()
            } else {
                onClick?(event)
            }
        }

        private func findContainer() -> ShelfDropContainerView? {
            var cursor: NSView? = superview
            while let view = cursor {
                if let container = view as? ShelfDropContainerView { return container }
                cursor = view.superview
            }
            return nil
        }
    }
}
