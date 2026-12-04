import AppKit

/// Click-through, non-activating HUD panel visible across Spaces and full-screen apps.
final class KeystrokeOverlayPanel: NSPanel {
    var onDragFinished: ((CGRect) -> Void)?

    private var isDraggable = false
    private var dragStartMouseLocation: CGPoint?
    private var dragStartWindowOrigin: CGPoint?

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func setDraggable(_ enabled: Bool) {
        isDraggable = enabled
        ignoresMouseEvents = !enabled
        if !enabled {
            dragStartMouseLocation = nil
            dragStartWindowOrigin = nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isDraggable else { return }
        dragStartMouseLocation = NSEvent.mouseLocation
        dragStartWindowOrigin = frame.origin
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDraggable, let startMouse = dragStartMouseLocation, let startOrigin = dragStartWindowOrigin
        else { return }
        let current = NSEvent.mouseLocation
        let origin = CGPoint(
            x: startOrigin.x + (current.x - startMouse.x),
            y: startOrigin.y + (current.y - startMouse.y))
        setFrameOrigin(origin)
    }

    override func mouseUp(with event: NSEvent) {
        guard isDraggable, dragStartMouseLocation != nil else { return }
        dragStartMouseLocation = nil
        dragStartWindowOrigin = nil
        onDragFinished?(frame)
    }
}
