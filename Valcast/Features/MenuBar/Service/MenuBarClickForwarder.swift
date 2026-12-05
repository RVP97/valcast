@preconcurrency import ApplicationServices
import CoreGraphics
import Foundation

/// Forwards a click to a menu bar status item via CGEvent when Accessibility is trusted.
@MainActor
enum MenuBarClickForwarder {
    private static var nextEventNumber: Int64 = 1

    @discardableResult
    static func click(at point: CGPoint, rightClick: Bool = false) async -> Bool {
        guard Permissions.isAccessibilityTrusted() else { return false }
        let savedCursor = CGEvent(source: nil)?.location
        let source = CGEventSource(stateID: .hidSystemState)
        let downType: CGEventType = rightClick ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = rightClick ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = rightClick ? .right : .left
        guard
            let move = CGEvent(
                mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point,
                mouseButton: button),
            let down = CGEvent(
                mouseEventSource: source, mouseType: downType, mouseCursorPosition: point,
                mouseButton: button),
            let up = CGEvent(
                mouseEventSource: source, mouseType: upType, mouseCursorPosition: point,
                mouseButton: button)
        else { return false }
        let eventNum = nextEventNumber
        nextEventNumber += 1
        // AppKit status items ignore synthetic clicks whose clickState is 0.
        down.setIntegerValueField(.mouseEventClickState, value: 1)
        down.setIntegerValueField(.mouseEventNumber, value: eventNum)
        up.setIntegerValueField(.mouseEventClickState, value: 1)
        up.setIntegerValueField(.mouseEventNumber, value: eventNum)
        move.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(25))
        down.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(35))
        up.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(25))
        if let savedCursor {
            CGEvent(
                mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: savedCursor,
                mouseButton: .left)?.post(tap: .cghidEventTap)
        }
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

    /// Triggers a menu bar item via AXPress off-main so its menu opens without expanding the top bar.
    @concurrent
    static func pressAXItem(for item: MenuBarItem) async -> Bool {
        performAXAction(kAXPressAction, for: item)
    }

    /// Triggers a menu bar item's secondary menu via AXShowMenu when the app exposes one.
    @concurrent
    static func showAXMenu(for item: MenuBarItem) async -> Bool {
        performAXAction(kAXShowMenuAction, for: item)
    }

    private nonisolated static func performAXAction(_ action: String, for item: MenuBarItem) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let appElement = AXUIElementCreateApplication(item.ownerPID)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        var extrasRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(appElement, kAXExtrasMenuBarAttribute as CFString, &extrasRef)
                == .success,
            let bar = asAXElement(extrasRef)
        else { return false }
        var childrenRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &childrenRef)
                == .success,
            let children = childrenRef as? [AXUIElement], !children.isEmpty
        else { return false }

        guard let target = bestMatchingElement(in: children, for: item) else { return false }
        if trigger(action, on: target) { return true }
        // macOS 27 wraps MenuBarAgent extras in an AXHostingView whose first child owns AXPress.
        var nestedRef: AnyObject?
        if AXUIElementCopyAttributeValue(target, kAXChildrenAttribute as CFString, &nestedRef)
            == .success,
            let first = (nestedRef as? [AXUIElement])?.first
        {
            return trigger(action, on: first)
        }
        return false
    }

    private nonisolated static func trigger(_ action: String, on element: AXUIElement) -> Bool {
        var actionsRef: CFArray?
        guard AXUIElementCopyActionNames(element, &actionsRef) == .success,
            let actions = actionsRef as? [String], actions.contains(action)
        else { return false }
        AXUIElementSetMessagingTimeout(element, 0.25)
        let err = AXUIElementPerformAction(element, action as CFString)
        // Modal NSMenu tracking blocks the target's main thread, causing a harmless timeout reply.
        return err == .success || err == .cannotComplete
    }

    private nonisolated static func bestMatchingElement(
        in elements: [AXUIElement], for item: MenuBarItem
    ) -> AXUIElement? {
        if !item.identifier.isEmpty {
            if let match = elements.first(where: { axIdentifier(of: $0) == item.identifier }) {
                return match
            }
        }
        if !item.itemTitle.isEmpty {
            if let match = elements.first(where: {
                axTitle(of: $0).localizedCaseInsensitiveCompare(item.itemTitle) == .orderedSame
            }) {
                return match
            }
        }
        if elements.count == 1 { return elements[0] }
        let targetCenter = item.center
        return elements.min { lhs, rhs in
            let lDist = axCenter(of: lhs).map { hypot($0.x - targetCenter.x, $0.y - targetCenter.y) }
                ?? .greatestFiniteMagnitude
            let rDist = axCenter(of: rhs).map { hypot($0.x - targetCenter.x, $0.y - targetCenter.y) }
                ?? .greatestFiniteMagnitude
            return lDist < rDist
        }
    }

    private nonisolated static func axIdentifier(of element: AXUIElement) -> String {
        if let direct = axString(element, kAXIdentifierAttribute), !direct.isEmpty { return direct }
        var childrenRef: AnyObject?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
            == .success,
            let first = (childrenRef as? [AXUIElement])?.first
        {
            return axString(first, kAXIdentifierAttribute) ?? ""
        }
        return ""
    }

    private nonisolated static func axTitle(of element: AXUIElement) -> String {
        for attr in [kAXTitleAttribute, kAXDescriptionAttribute] {
            if let text = axString(element, attr)?.trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty
            {
                return text
            }
        }
        var childrenRef: AnyObject?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
            == .success,
            let first = (childrenRef as? [AXUIElement])?.first
        {
            for attr in [kAXDescriptionAttribute, kAXTitleAttribute] {
                if let text = axString(first, attr)?.trimmingCharacters(in: .whitespacesAndNewlines),
                    !text.isEmpty
                {
                    return text
                }
            }
        }
        return ""
    }

    private nonisolated static func axCenter(of element: AXUIElement) -> CGPoint? {
        var posRef: AnyObject?
        var sizeRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef)
                == .success,
            AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef)
                == .success,
            let posRef, CFGetTypeID(posRef) == AXValueGetTypeID(),
            let sizeRef, CFGetTypeID(sizeRef) == AXValueGetTypeID()
        else { return nil }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(unsafeDowncast(posRef, to: AXValue.self), .cgPoint, &pt),
            AXValueGetValue(unsafeDowncast(sizeRef, to: AXValue.self), .cgSize, &sz)
        else { return nil }
        return CGPoint(x: pt.x + sz.width / 2, y: pt.y + sz.height / 2)
    }

    private nonisolated static func axString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    private nonisolated static func asAXElement(_ ref: AnyObject?) -> AXUIElement? {
        guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(ref, to: AXUIElement.self)
    }
}
