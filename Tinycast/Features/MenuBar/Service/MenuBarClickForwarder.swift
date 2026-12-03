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
}
