import CoreGraphics
import Foundation

/// Forwards a click to a menu bar status item via CGEvent when Accessibility is trusted.
@MainActor
enum MenuBarClickForwarder {
    @discardableResult
    static func click(at point: CGPoint, rightClick: Bool = false) -> Bool {
        guard Permissions.isAccessibilityTrusted() else { return false }
        let downType: CGEventType = rightClick ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = rightClick ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = rightClick ? .right : .left
        guard
            let move = CGEvent(
                mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point,
                mouseButton: button),
            let down = CGEvent(
                mouseEventSource: nil, mouseType: downType, mouseCursorPosition: point,
                mouseButton: button),
            let up = CGEvent(
                mouseEventSource: nil, mouseType: upType, mouseCursorPosition: point,
                mouseButton: button)
        else { return false }
        move.post(tap: .cghidEventTap)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    /// Repositions a macOS menu bar status item via native ⌘-drag and restores the user's cursor.
    static func commandDrag(from source: CGPoint, to destination: CGPoint) async -> Bool {
        guard Permissions.isAccessibilityTrusted() else { return false }
        let savedCursor = CGEvent(source: nil)?.location
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let commandKey: CGKeyCode = 55

        func postMouse(
            _ type: CGEventType, at point: CGPoint, dx: Int64 = 0, flags: CGEventFlags
        ) {
            guard
                let event = CGEvent(
                    mouseEventSource: eventSource, mouseType: type, mouseCursorPosition: point,
                    mouseButton: .left)
            else { return }
            event.flags = flags
            if dx != 0 {
                event.setIntegerValueField(.mouseEventDeltaX, value: dx)
            }
            event.post(tap: .cghidEventTap)
        }

        postMouse(.mouseMoved, at: source, flags: [])
        try? await Task.sleep(for: .milliseconds(35))

        let cmdDown = CGEvent(
            keyboardEventSource: eventSource, virtualKey: commandKey, keyDown: true)
        cmdDown?.flags = .maskCommand
        cmdDown?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(45))

        postMouse(.leftMouseDown, at: source, flags: [.maskCommand])
        try? await Task.sleep(for: .milliseconds(85))

        let steps = 12
        var lastX = source.x
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let nextX = source.x + (destination.x - source.x) * t
            let nextY = source.y + (destination.y - source.y) * t
            postMouse(
                .leftMouseDragged,
                at: CGPoint(x: nextX, y: nextY),
                dx: Int64((nextX - lastX).rounded()),
                flags: [.maskCommand])
            lastX = nextX
            try? await Task.sleep(for: .milliseconds(18))
        }

        try? await Task.sleep(for: .milliseconds(80))
        postMouse(.leftMouseUp, at: destination, flags: [.maskCommand])
        try? await Task.sleep(for: .milliseconds(45))

        let cmdUp = CGEvent(
            keyboardEventSource: eventSource, virtualKey: commandKey, keyDown: false)
        cmdUp?.flags = []
        cmdUp?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(30))

        if let savedCursor {
            postMouse(.mouseMoved, at: savedCursor, flags: [])
        }
        return true
    }
}
