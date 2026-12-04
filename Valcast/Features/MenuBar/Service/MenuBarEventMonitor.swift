import AppKit

/// Installs only the NSEvent monitors currently required by enabled triggers or an active reveal.
@MainActor
final class MenuBarEventMonitor {
    struct Configuration: Equatable {
        let watchHover: Bool
        let watchClickEmptySpace: Bool
        let watchScroll: Bool
        let watchRevealedState: Bool

        static let off = Self(
            watchHover: false, watchClickEmptySpace: false, watchScroll: false,
            watchRevealedState: false)

        var globalMask: NSEvent.EventTypeMask {
            var mask: NSEvent.EventTypeMask = []
            if watchHover || watchRevealedState { mask.insert(.mouseMoved) }
            if watchClickEmptySpace || watchRevealedState { mask.insert(.leftMouseDown) }
            if watchRevealedState {
                mask.insert(.rightMouseDown)
                mask.insert(.leftMouseDragged)
                mask.insert(.leftMouseUp)
                mask.insert(.flagsChanged)
                mask.insert(.keyDown)
            }
            if watchScroll { mask.insert(.scrollWheel) }
            return mask
        }

        var localMask: NSEvent.EventTypeMask {
            var mask: NSEvent.EventTypeMask = []
            if watchClickEmptySpace || watchRevealedState {
                mask.insert(.leftMouseDown)
            }
            if watchRevealedState {
                mask.insert(.rightMouseDown)
                mask.insert(.leftMouseDragged)
                mask.insert(.leftMouseUp)
                mask.insert(.flagsChanged)
                mask.insert(.keyDown)
            }
            return mask
        }
    }

    private static let throttleInterval: TimeInterval = 0.08

    var onMouseMoved: ((_ location: CGPoint, _ modifiers: NSEvent.ModifierFlags) -> Void)?
    var onMouseDown: ((_ location: CGPoint, _ isRight: Bool, _ modifiers: NSEvent.ModifierFlags) -> Void)?
    var onScroll: ((_ location: CGPoint, _ deltaX: CGFloat, _ deltaY: CGFloat) -> Void)?
    var onEscapeKey: (() -> Void)?
    var onModifiersChanged: ((_ modifiers: NSEvent.ModifierFlags) -> Void)?

    private var configuration = Configuration.off
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var lastMoveTime: TimeInterval = 0
    private var lastScrollTime: TimeInterval = 0

    func update(_ newConfiguration: Configuration) {
        guard newConfiguration != configuration else { return }
        tearDown()
        configuration = newConfiguration

        let globalMask = newConfiguration.globalMask
        if !globalMask.isEmpty {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: globalMask) { [weak self] event in
                self?.handle(event)
            }
        }

        let localMask = newConfiguration.localMask
        if !localMask.isEmpty {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: localMask) { [weak self] event in
                self?.handle(event)
                return event
            }
        }
    }

    func tearDown() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        configuration = .off
        lastMoveTime = 0
        lastScrollTime = 0
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .mouseMoved:
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastMoveTime >= Self.throttleInterval else { return }
            lastMoveTime = now
            onMouseMoved?(NSEvent.mouseLocation, event.modifierFlags)
        case .leftMouseDown:
            onMouseDown?(NSEvent.mouseLocation, false, event.modifierFlags)
        case .rightMouseDown:
            onMouseDown?(NSEvent.mouseLocation, true, event.modifierFlags)
        case .scrollWheel:
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastScrollTime >= Self.throttleInterval else { return }
            lastScrollTime = now
            onScroll?(NSEvent.mouseLocation, event.scrollingDeltaX, event.scrollingDeltaY)
        case .leftMouseDragged, .leftMouseUp, .flagsChanged:
            onModifiersChanged?(event.modifierFlags)
        case .keyDown:
            if event.keyCode == 53 { onEscapeKey?() }
        default:
            break
        }
    }
}
