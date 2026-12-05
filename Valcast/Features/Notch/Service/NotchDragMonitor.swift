import AppKit
import Synchronization

private func notchTopBarrierCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<NotchDragMonitor.TopEdgeBarrier>.fromOpaque(userInfo).takeUnretainedValue()
        .handle(type, event)
}

/// Watches external file drags so dragging files near the notch expands the drop tray
/// and clamps the pointer slightly below the top bezel to prevent macOS Mission Control.
@MainActor
final class NotchDragMonitor {
    var onFileDragMove: ((NSPoint) -> Void)?
    var onFileDragEnd: (() -> Void)?
    var topBarriersProvider: (() -> [NotchGeometry.DragTopBarrier])?

    private static let promisedFileType = NSPasteboard.PasteboardType(
        "com.apple.pasteboard.promised-file-url")

    private var globalMonitor: Any?
    private var lastDragChangeCount: Int = -1
    private var currentDragHasFiles = false
    private var isActiveDrag = false
    private var barrier: TopEdgeBarrier?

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
        teardownBarrier()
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
                currentDragHasFiles = Self.pasteboardHasFiles(board)
            }
            guard currentDragHasFiles else { return }
            if !isActiveDrag {
                isActiveDrag = true
                installBarrierIfNeeded()
            }
            onFileDragMove?(NSEvent.mouseLocation)
        case .leftMouseUp:
            teardownBarrier()
            guard isActiveDrag else { return }
            isActiveDrag = false
            onFileDragEnd?()
        default:
            break
        }
    }

    private func installBarrierIfNeeded() {
        guard barrier == nil, let barriers = topBarriersProvider?(), !barriers.isEmpty else { return }
        barrier = TopEdgeBarrier(barriers: barriers)
    }

    private func teardownBarrier() {
        barrier?.stop()
        barrier = nil
    }

    private static func pasteboardHasFiles(_ board: NSPasteboard) -> Bool {
        if board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return true
        }
        return board.types?.contains(promisedFileType) == true
    }

    /// Active only during a file drag; stops the cursor from hitting y=0 above the notch.
    fileprivate final class TopEdgeBarrier: Sendable {
        private struct Installation: @unchecked Sendable {
            let port: CFMachPort
            let source: CFRunLoopSource
            let runLoop: CFRunLoop
        }

        private struct State {
            let barriers: [NotchGeometry.DragTopBarrier]
            var installation: Installation?
            var isRunning = true
        }

        private let state: Mutex<State>

        init?(barriers: [NotchGeometry.DragTopBarrier]) {
            self.state = Mutex(State(barriers: barriers))
            let mask: CGEventMask = (1 << CGEventType.leftMouseDragged.rawValue)
            let userInfo = Unmanaged.passUnretained(self).toOpaque()
            let port =
                CGEvent.tapCreate(
                    tap: .cghidEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: mask,
                    callback: notchTopBarrierCallback,
                    userInfo: userInfo
                )
                ?? CGEvent.tapCreate(
                    tap: .cgSessionEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: mask,
                    callback: notchTopBarrierCallback,
                    userInfo: userInfo
                )
            guard let port,
                let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0),
                let runLoop = CFRunLoopGetMain()
            else { return nil }

            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            state.withLock {
                $0.installation = Installation(port: port, source: source, runLoop: runLoop)
            }
        }

        func stop() {
            let install = state.withLock { state -> Installation? in
                state.isRunning = false
                let existing = state.installation
                state.installation = nil
                return existing
            }
            guard let install else { return }
            CGEvent.tapEnable(tap: install.port, enable: false)
            CFRunLoopRemoveSource(install.runLoop, install.source, .commonModes)
            CFMachPortInvalidate(install.port)
        }

        func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                state.withLock { state in
                    if state.isRunning, let port = state.installation?.port {
                        CGEvent.tapEnable(tap: port, enable: true)
                    }
                }
                return Unmanaged.passUnretained(event)
            }
            guard type == .leftMouseDragged else { return Unmanaged.passUnretained(event) }
            let barriers = state.withLock { $0.isRunning ? $0.barriers : [] }
            guard let clamped = NotchGeometry.clampedDragLocation(event.location, barriers: barriers)
            else { return Unmanaged.passUnretained(event) }
            event.location = clamped
            if event.getIntegerValueField(.mouseEventDeltaY) < 0 {
                event.setIntegerValueField(.mouseEventDeltaY, value: 0)
            }
            return Unmanaged.passUnretained(event)
        }
    }
}
