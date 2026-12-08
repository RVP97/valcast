import AppKit
import SwiftUI

/// Routes the pointer and keys of one overlay to its controller; SwiftUI only draws.
final class ScreenCaptureTrackingView: NSView {
    enum Event {
        case moved(CGPoint)
        case down(CGPoint)
        case dragged(CGPoint)
        case up(CGPoint)
        case shape(ScreenCaptureGeometry.DragShape)
        case zoom(Bool)
        case cancel
        case spaceDown
        case spaceUp
        case confirm
        case action(ScreenCaptureAllInOneAction)
    }

    private enum KeyCode {
        static let escape: UInt16 = 53
        static let space: UInt16 = 49
        static let returnKey: UInt16 = 36
        static let keypadEnter: UInt16 = 76
    }

    private let onEvent: (Event) -> Void
    private let cursor: () -> NSCursor
    /// The one SwiftUI control on this display, in top-left space; clicks there reach its buttons.
    private let interactiveRect: () -> CGRect?
    private let host: NSView

    init(
        content: some View, accessory: NSView, cursor: @escaping () -> NSCursor,
        interactiveRect: @escaping () -> CGRect? = { nil },
        onEvent: @escaping (Event) -> Void
    ) {
        self.onEvent = onEvent
        self.cursor = cursor
        self.interactiveRect = interactiveRect
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        hosting.autoresizingMask = [.width, .height]
        host = hosting
        super.init(frame: .zero)
        addSubview(hosting)
        addSubview(accessory)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The hosted SwiftUI tree is drawing only, so every click lands here instead.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        let local = convert(point, from: superview)
        if isInteractive(local) {
            return host.hitTest(local) ?? self
        }
        return self
    }

    private var isOverInteractive: Bool {
        guard let window else { return false }
        return isInteractive(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private func isInteractive(_ local: NSPoint) -> Bool {
        guard let rect = interactiveRect() else { return false }
        let flipped = CGPoint(x: local.x, y: bounds.height - local.y)
        return rect.contains(flipped)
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

    override func cursorUpdate(with event: NSEvent) { currentCursor.set() }
    override func mouseMoved(with event: NSEvent) { report(event, as: Event.moved) }
    override func mouseDown(with event: NSEvent) { report(event, as: Event.down) }
    override func mouseDragged(with event: NSEvent) { report(event, as: Event.dragged) }
    override func mouseUp(with event: NSEvent) { report(event, as: Event.up) }
    override func flagsChanged(with event: NSEvent) {
        onEvent(.shape(Self.shape(of: event)))
        onEvent(.zoom(event.modifierFlags.contains(.command)))
    }
    override func rightMouseDown(with event: NSEvent) { onEvent(.cancel) }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case KeyCode.escape: onEvent(.cancel)
        case KeyCode.space where !event.isARepeat: onEvent(.spaceDown)
        case KeyCode.returnKey, KeyCode.keypadEnter: onEvent(.confirm)
        default:
            if let digit = event.charactersIgnoringModifiers?.first,
                let action = ScreenCaptureAllInOneAction(digit: digit)
            {
                onEvent(.action(action))
            }
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == KeyCode.space { onEvent(.spaceUp) }
    }

    override func cancelOperation(_ sender: Any?) { onEvent(.cancel) }

    /// A drag past this display keeps reporting here, so the point is taken in global space.
    private func report(_ event: NSEvent, as make: (CGPoint) -> Event) {
        guard let window else { return }
        currentCursor.set()
        onEvent(.shape(Self.shape(of: event)))
        onEvent(.zoom(event.modifierFlags.contains(.command)))
        onEvent(make(window.convertPoint(toScreen: event.locationInWindow)))
    }

    private var currentCursor: NSCursor { isOverInteractive ? .arrow : cursor() }

    private static func shape(of event: NSEvent) -> ScreenCaptureGeometry.DragShape {
        let flags = event.modifierFlags
        return .init(square: flags.contains(.shift), fromCenter: flags.contains(.option))
    }
}
