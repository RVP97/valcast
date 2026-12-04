import CoreGraphics
import Foundation

struct MenuBarRehideContext: Equatable, Sendable {
    let isRevealed: Bool
    let autoRehideEnabled: Bool
    let rehideDelay: TimeInterval
    let isMouseInMenuBar: Bool
    let isMouseInPanel: Bool
    let isMenuOpen: Bool
    let isForwardingClick: Bool
    let isCommandDragging: Bool
    let lastActivity: Date
    let now: Date
}

enum MenuBarRehideDecision: Equatable, Sendable {
    case none
    case hold
    case rehideNow
    case rehideAfter(TimeInterval)
}

enum MenuBarRehidePolicy {
    static let hoverDwellSeconds: TimeInterval = 0.25
    static let scrollCooldownSeconds: TimeInterval = 0.45
    static let minimumScrollDelta: CGFloat = 2.0

    static func evaluate(_ context: MenuBarRehideContext) -> MenuBarRehideDecision {
        guard context.isRevealed, context.autoRehideEnabled else { return .none }
        if context.isMouseInMenuBar || context.isMouseInPanel || context.isMenuOpen
            || context.isForwardingClick || context.isCommandDragging
        {
            return .hold
        }
        let elapsed = max(0, context.now.timeIntervalSince(context.lastActivity))
        let remaining = context.rehideDelay - elapsed
        return remaining <= 0 ? .rehideNow : .rehideAfter(remaining)
    }

    static func shouldRehideOnOutsideClick(_ context: MenuBarRehideContext) -> Bool {
        guard context.isRevealed else { return false }
        if context.isMouseInMenuBar || context.isMouseInPanel || context.isMenuOpen
            || context.isForwardingClick || context.isCommandDragging
        {
            return false
        }
        return true
    }

    /// AppKit global coordinates have the origin at the bottom-left of the primary screen.
    static func isPointInMenuBar(
        _ point: CGPoint, screenFrame: CGRect, menuBarHeight: CGFloat
    ) -> Bool {
        guard menuBarHeight > 0 else { return false }
        let barRect = CGRect(
            x: screenFrame.minX,
            y: screenFrame.maxY - menuBarHeight,
            width: screenFrame.width,
            height: menuBarHeight)
        return barRect.contains(point)
    }

    /// Empty space sits to the right of the frontmost app's menus and outside every status item.
    static func isPointInEmptyMenuBarSpace(
        _ point: CGPoint,
        menuBarRect: CGRect,
        itemFrames: [CGRect],
        appMenuRightEdge: CGFloat
    ) -> Bool {
        guard menuBarRect.contains(point) else { return false }
        guard point.x > appMenuRightEdge else { return false }
        return !itemFrames.contains { $0.insetBy(dx: -2, dy: -2).contains(point) }
    }

    static func shouldTriggerHover(
        enteredAt: Date?, now: Date, dwell: TimeInterval = hoverDwellSeconds
    ) -> Bool {
        guard let enteredAt else { return false }
        return now.timeIntervalSince(enteredAt) >= dwell
    }

    static func shouldTriggerScroll(
        deltaX: CGFloat,
        deltaY: CGFloat,
        lastTriggeredAt: Date?,
        now: Date,
        cooldown: TimeInterval = scrollCooldownSeconds
    ) -> Bool {
        let magnitude = max(abs(deltaX), abs(deltaY))
        guard magnitude >= minimumScrollDelta else { return false }
        if let lastTriggeredAt, now.timeIntervalSince(lastTriggeredAt) < cooldown {
            return false
        }
        return true
    }
}
