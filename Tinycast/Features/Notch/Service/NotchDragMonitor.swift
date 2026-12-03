import AppKit

/// Watches external file drags so dragging files near the notch expands the drop tray.
@MainActor
final class NotchDragMonitor {
    var onFileDragMove: ((NSPoint) -> Void)?
    var onFileDragEnd: (() -> Void)?

    private var globalMonitor: Any?
    private var lastDragChangeCount: Int = -1
    private var currentDragHasFiles = false
    private var isActiveDrag = false

    isolated deinit {
        stop()
    }

    func start() {
        guard globalMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            let type = event.type
            Task { @MainActor in self?.handle(eventType: type) }
        }
    }

    func stop() {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        if isActiveDrag {
            isActiveDrag = false
            onFileDragEnd?()
        }
        lastDragChangeCount = -1
        currentDragHasFiles = false
    }

    private func handle(eventType: NSEvent.EventType) {
        switch eventType {
        case .leftMouseDragged:
            let board = NSPasteboard(name: .drag)
            let count = board.changeCount
            if count != lastDragChangeCount {
                lastDragChangeCount = count
                currentDragHasFiles = board.canReadObject(
                    forClasses: [NSURL.self],
                    options: [.urlReadingFileURLsOnly: true])
            }
            guard currentDragHasFiles else { return }
            isActiveDrag = true
            onFileDragMove?(NSEvent.mouseLocation)
        case .leftMouseUp:
            guard isActiveDrag else { return }
            isActiveDrag = false
            onFileDragEnd?()
        default:
            break
        }
    }
}
