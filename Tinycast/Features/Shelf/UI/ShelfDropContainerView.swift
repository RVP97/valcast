import AppKit
import SwiftUI

/// AppKit drag-in, drag-out and window-move host wrapping a shelf's SwiftUI content.
@MainActor
final class ShelfDropContainerView: NSView, NSDraggingSource {
    static let instantActionsStripHeight: CGFloat = 62

    var enabledInstantActions: () -> [ShelfInstantActionID] = { [] }
    var onDragHoverChanged: ((Bool, ShelfInstantActionID?) -> Void)?
    var onDrop: ((NSDraggingInfo, ShelfInstantActionID?) -> Bool)?
    var onDragOutEnded: ((Set<UUID>, NSDragOperation) -> Void)?
    var onWindowMoveEnded: ((NSPoint) -> Void)?

    private var activeDraggedItemIDs: Set<UUID> = []
    private var windowDragStartScreenPoint: NSPoint?
    private var windowDragStartOrigin: NSPoint?
    private var isInternalDrag = false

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
        let action = instantAction(at: convert(sender.draggingLocation, from: nil))
        onDragHoverChanged?(true, action)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if isInternalDrag, (sender.draggingSource as? NSView) === self { return [] }
        let action = instantAction(at: convert(sender.draggingLocation, from: nil))
        onDragHoverChanged?(true, action)
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onDragHoverChanged?(false, nil)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onDragHoverChanged?(false, nil)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if isInternalDrag, (sender.draggingSource as? NSView) === self { return false }
        let action = instantAction(at: convert(sender.draggingLocation, from: nil))
        onDragHoverChanged?(false, nil)
        return onDrop?(sender, action) ?? false
    }

    private func instantAction(at point: NSPoint) -> ShelfInstantActionID? {
        let actions = enabledInstantActions()
        guard !actions.isEmpty else { return nil }
        guard point.y >= 0, point.y <= Self.instantActionsStripHeight else { return nil }
        let horizontalPadding: CGFloat = bounds.width < 220 ? 8 : 12
        let usableWidth = max(bounds.width - horizontalPadding * 2, 1)
        let localX = point.x - horizontalPadding
        guard localX >= 0, localX <= usableWidth else { return nil }
        let slotWidth = usableWidth / CGFloat(actions.count)
        let index = min(max(Int(localX / slotWidth), 0), actions.count - 1)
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
