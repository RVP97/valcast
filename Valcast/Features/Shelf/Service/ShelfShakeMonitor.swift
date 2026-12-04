import AppKit

/// Watches global drags and summons a shelf on cursor shake OR Dropover-style modifier press while dragging.
@MainActor
final class ShelfShakeMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var detector = ShelfShakeDetector()
    private var idleDragChangeCount: Int = 0
    private var modifierTriggeredForDragCount: Int?
    private var modifierWasHeldOnMouseDown = false
    private var sensitivity: ShelfShakeSensitivity = .medium
    private var triggerModifier: ShelfShakeModifier = .none
    private let onShake: (CGPoint) -> Void
    var onDragEnded: (() -> Void)?

    var isRunning: Bool { globalMonitor != nil }

    init(onShake: @escaping (CGPoint) -> Void) {
        self.onShake = onShake
    }

    func update(
        enabled: Bool,
        sensitivity: ShelfShakeSensitivity,
        requiredModifier: ShelfShakeModifier
    ) {
        self.sensitivity = sensitivity
        self.triggerModifier = requiredModifier
        if enabled {
            startIfNeeded()
        } else {
            stop()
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
        modifierTriggeredForDragCount = nil
        modifierWasHeldOnMouseDown = false
        detector.reset()
    }

    private func startIfNeeded() {
        guard globalMonitor == nil else { return }
        idleDragChangeCount = NSPasteboard(name: .drag).changeCount
        modifierTriggeredForDragCount = nil
        modifierWasHeldOnMouseDown = false
        detector.reset()

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    private func handle(_ event: NSEvent) {
        let dragPasteboard = NSPasteboard(name: .drag)
        switch event.type {
        case .leftMouseDown:
            idleDragChangeCount = dragPasteboard.changeCount
            modifierTriggeredForDragCount = nil
            modifierWasHeldOnMouseDown = matchesModifier(event.modifierFlags)
            detector.reset()
        case .leftMouseUp:
            idleDragChangeCount = dragPasteboard.changeCount
            modifierTriggeredForDragCount = nil
            modifierWasHeldOnMouseDown = false
            detector.reset()
            onDragEnded?()
        case .flagsChanged:
            guard triggerModifier != .none else { return }
            let pressed = matchesModifier(event.modifierFlags)
            if !pressed {
                modifierWasHeldOnMouseDown = false
                return
            }
            guard (NSEvent.pressedMouseButtons & 1) != 0, !modifierWasHeldOnMouseDown else { return }
            let changeCount = dragPasteboard.changeCount
            guard isActiveDrag(pasteboard: dragPasteboard, changeCount: changeCount),
                modifierTriggeredForDragCount != changeCount
            else { return }
            modifierTriggeredForDragCount = changeCount
            detector.reset()
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            onShake(NSEvent.mouseLocation)
        case .leftMouseDragged:
            let changeCount = dragPasteboard.changeCount
            guard isActiveDrag(pasteboard: dragPasteboard, changeCount: changeCount) else { return }
            let location = NSEvent.mouseLocation
            // Pressing the trigger key after mouseDown summons immediately, matching Dropover.
            if triggerModifier != .none,
                matchesModifier(event.modifierFlags),
                !modifierWasHeldOnMouseDown,
                modifierTriggeredForDragCount != changeCount
            {
                modifierTriggeredForDragCount = changeCount
                detector.reset()
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onShake(location)
                return
            }
            let triggered = detector.record(
                x: Double(location.x),
                y: Double(location.y),
                timestamp: ProcessInfo.processInfo.systemUptime,
                dragChangeCount: changeCount,
                sensitivity: sensitivity
            )
            if triggered {
                modifierTriggeredForDragCount = changeCount
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onShake(location)
            }
        default:
            break
        }
    }

    private func isActiveDrag(pasteboard: NSPasteboard, changeCount: Int) -> Bool {
        guard changeCount != idleDragChangeCount else { return false }
        return !(pasteboard.types?.isEmpty ?? true)
    }

    private func matchesModifier(_ flags: NSEvent.ModifierFlags) -> Bool {
        switch triggerModifier {
        case .none: return false
        case .shift: return flags.contains(.shift)
        case .option: return flags.contains(.option)
        case .control: return flags.contains(.control)
        case .command: return flags.contains(.command)
        }
    }
}
