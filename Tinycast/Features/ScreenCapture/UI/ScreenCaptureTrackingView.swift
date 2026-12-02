import AppKit
import SwiftUI

/// Routes the pointer and keys of one overlay to its controller; SwiftUI only draws.
final class ScreenCaptureTrackingView: NSView {
    enum Event {
        case moved(CGPoint)
        case down(CGPoint)
        case dragged(CGPoint)
        case up(CGPoint)
        case cancel
        case toggleMode
    }

    private enum KeyCode {
        static let escape: UInt16 = 53
        static let space: UInt16 = 49
    }

    private let onEvent: (Event) -> Void
    private let cursor: () -> NSCursor

    init(content: some View, cursor: @escaping () -> NSCursor, onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
        self.cursor = cursor
        super.init(frame: .zero)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The hosted SwiftUI tree is drawing only, so every click lands here instead.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func layout() {
        super.layout()
        subviews.forEach { $0.frame = bounds }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { cursor().set() }
    override func mouseMoved(with event: NSEvent) { report(event, as: Event.moved) }
    override func mouseDown(with event: NSEvent) { report(event, as: Event.down) }
    override func mouseDragged(with event: NSEvent) { report(event, as: Event.dragged) }
    override func mouseUp(with event: NSEvent) { report(event, as: Event.up) }
    override func rightMouseDown(with event: NSEvent) { onEvent(.cancel) }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case KeyCode.escape: onEvent(.cancel)
        case KeyCode.space where !event.isARepeat: onEvent(.toggleMode)
        default: break
        }
    }

    override func cancelOperation(_ sender: Any?) { onEvent(.cancel) }

    /// A drag past this display keeps reporting here, so the point is taken in global space.
    private func report(_ event: NSEvent, as make: (CGPoint) -> Event) {
        guard let window else { return }
        cursor().set()
        onEvent(make(window.convertPoint(toScreen: event.locationInWindow)))
    }
}
