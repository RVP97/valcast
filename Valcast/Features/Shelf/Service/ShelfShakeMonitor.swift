import AppKit

/// Watches global drags and summons a shelf when the cursor is shaken while dragging content.
@MainActor
final class ShelfShakeMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var detector = ShelfShakeDetector()
    private var baselineDragChangeCount: Int = 0
    private var sensitivity: ShelfShakeSensitivity = .medium
    private var requiredModifier: ShelfShakeModifier = .none
    private let onShake: (CGPoint) -> Void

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
        self.requiredModifier = requiredModifier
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
        detector.reset()
    }

    private func startIfNeeded() {
        guard globalMonitor == nil else { return }
        baselineDragChangeCount = NSPasteboard(name: .drag).changeCount
        detector.reset()

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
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
        case .leftMouseDown, .leftMouseUp:
            baselineDragChangeCount = dragPasteboard.changeCount
            detector.reset()
        case .leftMouseDragged:
            guard matchesModifier(event.modifierFlags) else { return }
            let changeCount = dragPasteboard.changeCount
            // Only an active drag increments the drag pasteboard beyond the pre-drag baseline.
            guard changeCount != baselineDragChangeCount,
                !(dragPasteboard.types?.isEmpty ?? true)
            else { return }
            let location = NSEvent.mouseLocation
            let triggered = detector.record(
                x: Double(location.x),
                y: Double(location.y),
                timestamp: ProcessInfo.processInfo.systemUptime,
                dragChangeCount: changeCount,
                sensitivity: sensitivity
            )
            if triggered {
                onShake(location)
            }
        default:
            break
        }
    }

    private func matchesModifier(_ flags: NSEvent.ModifierFlags) -> Bool {
        switch requiredModifier {
        case .none: return true
        case .shift: return flags.contains(.shift)
        case .option: return flags.contains(.option)
        case .control: return flags.contains(.control)
        case .command: return flags.contains(.command)
        }
    }
}
