import AppKit
import Synchronization

private func notchDragTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<NotchDragMonitor.TapSession>.fromOpaque(userInfo).takeUnretainedValue()
        .handle(type, event)
}

/// Tracks file drags via an event tap and keeps the pointer below the menu bar over the notch.
@MainActor
final class NotchDragMonitor {
    var onFileDragMove: ((NSPoint) -> Void)?
    var onFileDragEnd: (() -> Void)?

    private static let promisedFileType = NSPasteboard.PasteboardType(
        "com.apple.pasteboard.promised-file-url")

    private var tapSession: TapSession?
    private var fallbackMonitor: Any?
    private var barriers: [NotchGeometry.DragTopBarrier] = []
    private var baselineDragChangeCount: Int = -1
    private var isActiveDrag = false

    isolated deinit {
        stop()
    }

    func start() {
        guard tapSession == nil, fallbackMonitor == nil else { return }
        baselineDragChangeCount = NSPasteboard(name: .drag).changeCount
        tapSession = TapSession(
            barriers: barriers,
            onDragMove: { [weak self] in self?.handleDragMove() },
            onDragEnd: { [weak self] in self?.handleDragEnd() }
        )
        if tapSession == nil {
            fallbackMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDragged, .leftMouseUp]
            ) { [weak self] event in
                let type = event.type
                Task { @MainActor in
                    switch type {
                    case .leftMouseDragged: self?.handleDragMove()
                    case .leftMouseUp: self?.handleDragEnd()
                    default: break
                    }
                }
            }
        }
    }

    func stop() {
        tapSession?.stop()
        tapSession = nil
        if let monitor = fallbackMonitor {
            NSEvent.removeMonitor(monitor)
            fallbackMonitor = nil
        }
        if isActiveDrag {
            isActiveDrag = false
            onFileDragEnd?()
        }
        baselineDragChangeCount = -1
    }

    func updateBarriers(_ barriers: [NotchGeometry.DragTopBarrier]) {
        self.barriers = barriers
        tapSession?.updateBarriers(barriers)
    }

    func noteDirectDragActive(_ active: Bool) {
        if active {
            isActiveDrag = true
            tapSession?.setFileDragActive(true)
        } else {
            isActiveDrag = false
            tapSession?.setFileDragActive(false)
            baselineDragChangeCount = NSPasteboard(name: .drag).changeCount
        }
    }

    private func handleDragMove() {
        if !isActiveDrag {
            let board = NSPasteboard(name: .drag)
            let count = board.changeCount
            // A fresh change count avoids window or text drags reusing a stale file URL pasteboard.
            guard count != baselineDragChangeCount else { return }
            if Self.pasteboardHasFiles(board) {
                isActiveDrag = true
                tapSession?.setFileDragActive(true)
            } else {
                baselineDragChangeCount = count
                return
            }
        }
        onFileDragMove?(NSEvent.mouseLocation)
    }

    private func handleDragEnd() {
        baselineDragChangeCount = NSPasteboard(name: .drag).changeCount
        guard isActiveDrag else { return }
        isActiveDrag = false
        tapSession?.setFileDragActive(false)
        onFileDragEnd?()
    }

    private static func pasteboardHasFiles(_ board: NSPasteboard) -> Bool {
        if board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return true
        }
        return board.types?.contains(promisedFileType) == true
    }

    /// Dedicated tap thread so main-actor UI work never delays top-edge clamping during Finder drags.
    fileprivate final class TapSession: Sendable {
        private struct Installation: @unchecked Sendable {
            let port: CFMachPort
            var source: CFRunLoopSource?
            var runLoop: CFRunLoop?
        }

        private struct State {
            var barriers: [NotchGeometry.DragTopBarrier]
            var isFileDragActive = false
            var sawDrag = false
            var lastMainNotifyNs: UInt64 = 0
            var installation: Installation?
            var isRunning = true
        }

        private let state: Mutex<State>
        private let onDragMove: @MainActor @Sendable () -> Void
        private let onDragEnd: @MainActor @Sendable () -> Void

        init?(
            barriers: [NotchGeometry.DragTopBarrier],
            onDragMove: @escaping @MainActor @Sendable () -> Void,
            onDragEnd: @escaping @MainActor @Sendable () -> Void
        ) {
            self.state = Mutex(State(barriers: barriers))
            self.onDragMove = onDragMove
            self.onDragEnd = onDragEnd

            let mask: CGEventMask =
                (1 << CGEventType.leftMouseDragged.rawValue)
                | (1 << CGEventType.leftMouseUp.rawValue)
            let userInfo = Unmanaged.passUnretained(self).toOpaque()
            let port =
                CGEvent.tapCreate(
                    tap: .cghidEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: mask,
                    callback: notchDragTapCallback,
                    userInfo: userInfo
                )
                ?? CGEvent.tapCreate(
                    tap: .cgSessionEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: mask,
                    callback: notchDragTapCallback,
                    userInfo: userInfo
                )
            guard let port else { return nil }

            state.withLock { $0.installation = Installation(port: port) }
            let thread = Thread { [self] in run() }
            thread.name = "com.rovapin.valcast.notch-drag"
            thread.qualityOfService = .userInteractive
            thread.start()
        }

        func updateBarriers(_ barriers: [NotchGeometry.DragTopBarrier]) {
            state.withLock { $0.barriers = barriers }
        }

        func setFileDragActive(_ active: Bool) {
            state.withLock { $0.isFileDragActive = active }
        }

        func stop() {
            state.withLock { state in
                state.isRunning = false
                state.isFileDragActive = false
                state.sawDrag = false
                if let port = state.installation?.port {
                    CGEvent.tapEnable(tap: port, enable: false)
                }
                guard let runLoop = state.installation?.runLoop else { return }
                CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) {
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
                CFRunLoopWakeUp(runLoop)
            }
        }

        private func run() {
            autoreleasepool {
                guard let port = state.withLock({ $0.installation })?.port else { return }
                defer {
                    CGEvent.tapEnable(tap: port, enable: false)
                    CFMachPortInvalidate(port)
                }
                guard
                    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0),
                    let runLoop = CFRunLoopGetCurrent()
                else { return }
                CFRunLoopAddSource(runLoop, source, .defaultMode)
                defer { CFRunLoopRemoveSource(runLoop, source, .defaultMode) }
                let shouldRun = state.withLock { state in
                    guard state.isRunning else { return false }
                    state.installation = Installation(port: port, source: source, runLoop: runLoop)
                    return true
                }
                guard shouldRun else { return }
                CGEvent.tapEnable(tap: port, enable: true)
                CFRunLoopRun()
            }
        }

        func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
            let unchanged = Unmanaged.passUnretained(event)
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                state.withLock { state in
                    if state.isRunning, let port = state.installation?.port {
                        CGEvent.tapEnable(tap: port, enable: true)
                    }
                }
                return unchanged
            }
            if type == .leftMouseUp {
                let needsEnd = state.withLock { state -> Bool in
                    let hadDrag = state.sawDrag || state.isFileDragActive
                    state.sawDrag = false
                    state.isFileDragActive = false
                    state.lastMainNotifyNs = 0
                    return state.isRunning && hadDrag
                }
                if needsEnd {
                    let notify = onDragEnd
                    Task { @MainActor in notify() }
                }
                return unchanged
            }
            guard type == .leftMouseDragged else { return unchanged }
            let now = DispatchTime.now().uptimeNanoseconds
            let decision: (barriers: [NotchGeometry.DragTopBarrier], notifyMain: Bool) =
                state.withLock { state in
                    guard state.isRunning else { return ([], false) }
                    state.sawDrag = true
                    let interval: UInt64 = state.isFileDragActive ? 25_000_000 : 12_000_000
                    let shouldNotify = now &- state.lastMainNotifyNs >= interval
                    if shouldNotify { state.lastMainNotifyNs = now }
                    return (state.isFileDragActive ? state.barriers : [], shouldNotify)
                }
            if decision.notifyMain {
                let notify = onDragMove
                Task { @MainActor in notify() }
            }
            if !decision.barriers.isEmpty,
                let clamped = NotchGeometry.clampedDragLocation(
                    event.location, barriers: decision.barriers)
            {
                event.location = clamped
                if event.getIntegerValueField(.mouseEventDeltaY) < 0 {
                    event.setIntegerValueField(.mouseEventDeltaY, value: 0)
                }
                // Disassociating around warp bypasses Quartz's 250ms local-event suppression freeze.
                CGAssociateMouseAndMouseCursorPosition(0)
                CGWarpMouseCursorPosition(clamped)
                CGAssociateMouseAndMouseCursorPosition(1)
            }
            return unchanged
        }
    }
}
