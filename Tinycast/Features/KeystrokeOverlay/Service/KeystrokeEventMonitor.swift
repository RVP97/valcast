import AppKit
import Carbon.HIToolbox

/// Captures global and local keyboard/mouse events only while live casting is active.
@MainActor
final class KeystrokeEventMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var includeMouseClicks = false

    var isRunning: Bool {
        globalMonitor != nil || localMonitor != nil
    }

    isolated deinit {
        stop()
    }

    func start(
        includeMouseClicks: Bool,
        onEvent: @escaping @MainActor (KeystrokeInputEvent, CGPoint?, String?) -> Void
    ) {
        stop()
        self.includeMouseClicks = includeMouseClicks

        var mask: NSEvent.EventTypeMask = [.keyDown]
        if includeMouseClicks {
            mask.formUnion([.leftMouseDown, .rightMouseDown, .otherMouseDown])
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event, onEvent: onEvent)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event, onEvent: onEvent)
            return event
        }
    }

    func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        includeMouseClicks = false
    }

    func isConfigured(includeMouseClicks: Bool) -> Bool {
        isRunning && self.includeMouseClicks == includeMouseClicks
    }

    private func handle(
        _ event: NSEvent,
        onEvent: @MainActor (KeystrokeInputEvent, CGPoint?, String?) -> Void
    ) {
        let frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let modifiers = Self.modifiers(from: event.modifierFlags)

        switch event.type {
        case .keyDown:
            // Check Carbon Secure Input before reading any characters so secrets never enter memory.
            guard !IsSecureEventInputEnabled() else { return }
            let input = KeystrokeInputEvent.keyDown(
                keyCode: event.keyCode,
                modifiers: modifiers,
                characters: event.characters,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers)
            onEvent(input, nil, frontmostBundleID)

        case .leftMouseDown:
            let input = KeystrokeInputEvent.mouseClick(
                button: .left, clickCount: max(event.clickCount, 1), modifiers: modifiers)
            onEvent(input, NSEvent.mouseLocation, frontmostBundleID)

        case .rightMouseDown:
            let input = KeystrokeInputEvent.mouseClick(
                button: .right, clickCount: max(event.clickCount, 1), modifiers: modifiers)
            onEvent(input, NSEvent.mouseLocation, frontmostBundleID)

        case .otherMouseDown:
            let input = KeystrokeInputEvent.mouseClick(
                button: .other, clickCount: max(event.clickCount, 1), modifiers: modifiers)
            onEvent(input, NSEvent.mouseLocation, frontmostBundleID)

        default:
            break
        }
    }

    private static func modifiers(from flags: NSEvent.ModifierFlags) -> KeystrokeModifiers {
        var result: KeystrokeModifiers = []
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.function) { result.insert(.function) }
        return result
    }
}
