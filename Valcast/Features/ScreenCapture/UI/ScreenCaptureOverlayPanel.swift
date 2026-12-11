import AppKit

/// One display's selector: it takes keys without activating Valcast, so nothing behind it moves.
final class ScreenCaptureOverlayPanel: NSPanel {
    init(screen: NSScreen, content: NSView) {
        super.init(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        level = .screenCaptureOverlay
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        // A 1/255 alpha tint stays invisible while preventing WindowServer click-through.
        backgroundColor = NSColor(white: 0, alpha: 0.005)
        hasShadow = false
        // AppKit's order-in pop would scale the frozen full-screen backdrop, so the screen jumps.
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        contentView = content
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
