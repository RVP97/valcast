import CoreGraphics
import Foundation
import Synchronization

private func keyboardCleanTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<KeyboardCleanTap.Session>.fromOpaque(userInfo).takeUnretainedValue()
        .handle(type, event)
}

/// Active `CGEventTap` swallowing keyboard, media, and optional pointer events only while locked.
@MainActor
final class KeyboardCleanTap {
    struct BlockedBatch: Sendable {
        var keys = 0
        var media = 0
        var pointer = 0
        var rapidEscapeProgress: Int?
    }

    private var session: Session?

    isolated deinit {
        tearDown()
    }

    var isInstalled: Bool { session != nil }

    @discardableResult
    func install(
        lockPointer: Bool,
        unlockShortcut: KeyboardCleanUnlockShortcut,
        allowedPointerRects: [KeyboardCleanRect],
        onBlocked: @escaping @MainActor @Sendable (BlockedBatch) -> Void,
        onUnlockShortcut: @escaping @MainActor @Sendable () -> Void
    ) -> Bool {
        tearDown()
        guard
            let created = Session(
                lockPointer: lockPointer,
                unlockShortcut: unlockShortcut,
                allowedPointerRects: allowedPointerRects,
                onBlocked: onBlocked,
                onUnlockShortcut: onUnlockShortcut
            )
        else { return false }
        session = created
        return true
    }

    func updateAllowedPointerRects(_ rects: [KeyboardCleanRect]) {
        session?.updateAllowedPointerRects(rects)
    }

    func tearDown() {
        session?.stop()
        session = nil
    }

    // MARK: - Session

    fileprivate final class Session: Sendable {
        /// `NX_SYSDEFINED` carries media, brightness, volume, and Fn/Globe system key events.
        private static let systemDefinedRawType: UInt32 = 14
        private static let mediaCountCooldown: TimeInterval = 0.15
        private static let continuousPointerCooldown: TimeInterval = 0.2

        // Core Foundation allows cross-thread run-loop control; only the worker runs the loop.
        private struct Installation: @unchecked Sendable {
            let port: CFMachPort
            var source: CFRunLoopSource?
            var runLoop: CFRunLoop?
        }

        private struct State {
            var isActive = true
            var lockPointer: Bool
            var detector: KeyboardCleanUnlockDetector
            var pointerFilter: KeyboardCleanPointerFilter
            var installation: Installation?
            var pendingBatch = BlockedBatch()
            var deliveryScheduled = false
            var lastMediaCountTime: TimeInterval = -.infinity
            var lastContinuousPointerTime: TimeInterval = -.infinity
        }

        private let state: Mutex<State>
        private let onBlocked: @MainActor @Sendable (BlockedBatch) -> Void
        private let onUnlockShortcut: @MainActor @Sendable () -> Void

        init?(
            lockPointer: Bool,
            unlockShortcut: KeyboardCleanUnlockShortcut,
            allowedPointerRects: [KeyboardCleanRect],
            onBlocked: @escaping @MainActor @Sendable (BlockedBatch) -> Void,
            onUnlockShortcut: @escaping @MainActor @Sendable () -> Void
        ) {
            self.state = Mutex(
                State(
                    lockPointer: lockPointer,
                    detector: KeyboardCleanUnlockDetector(shortcut: unlockShortcut),
                    pointerFilter: KeyboardCleanPointerFilter(allowedRects: allowedPointerRects)
                )
            )
            self.onBlocked = onBlocked
            self.onUnlockShortcut = onUnlockShortcut

            var events: CGEventMask =
                (1 << CGEventType.keyDown.rawValue)
                | (1 << CGEventType.keyUp.rawValue)
                | (1 << CGEventType.flagsChanged.rawValue)
                | (1 << Self.systemDefinedRawType)

            if lockPointer {
                events |=
                    (1 << CGEventType.leftMouseDown.rawValue)
                    | (1 << CGEventType.leftMouseUp.rawValue)
                    | (1 << CGEventType.leftMouseDragged.rawValue)
                    | (1 << CGEventType.rightMouseDown.rawValue)
                    | (1 << CGEventType.rightMouseUp.rawValue)
                    | (1 << CGEventType.rightMouseDragged.rawValue)
                    | (1 << CGEventType.otherMouseDown.rawValue)
                    | (1 << CGEventType.otherMouseUp.rawValue)
                    | (1 << CGEventType.otherMouseDragged.rawValue)
                    | (1 << CGEventType.scrollWheel.rawValue)
            }

            guard
                let port = CGEvent.tapCreate(
                    tap: .cghidEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: events,
                    callback: keyboardCleanTapCallback,
                    userInfo: Unmanaged.passUnretained(self).toOpaque()
                )
            else { return nil }

            state.withLock { $0.installation = Installation(port: port) }
            let thread = Thread { [self] in run() }
            thread.name = "com.rovapin.valcast.keyboard-clean"
            thread.qualityOfService = .userInteractive
            thread.start()
        }

        func updateAllowedPointerRects(_ rects: [KeyboardCleanRect]) {
            state.withLock { $0.pointerFilter.allowedRects = rects }
        }

        func stop() {
            state.withLock { state in
                state.isActive = false
                state.detector.reset()
                state.pointerFilter.reset()
                if let port = state.installation?.port {
                    CGEvent.tapEnable(tap: port, enable: false)
                }
                guard let runLoop = state.installation?.runLoop else { return }
                // A queued stop also covers closing before the worker enters its run loop.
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
                    state.withLock {
                        $0.isActive = false
                        $0.installation = nil
                    }
                }
                guard
                    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0),
                    let runLoop = CFRunLoopGetCurrent()
                else { return }
                CFRunLoopAddSource(runLoop, source, .defaultMode)
                defer { CFRunLoopRemoveSource(runLoop, source, .defaultMode) }
                let shouldRun = state.withLock { state in
                    guard state.isActive else { return false }
                    state.installation = Installation(port: port, source: source, runLoop: runLoop)
                    return true
                }
                guard shouldRun else { return }
                CFRunLoopRun()
            }
        }

        func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                state.withLock { state in
                    guard state.isActive, let port = state.installation?.port else { return }
                    CGEvent.tapEnable(tap: port, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            if type == .keyDown {
                return handleKeyDown(event)
            }

            if type == .keyUp || type == .flagsChanged {
                return isStillActive ? nil : Unmanaged.passUnretained(event)
            }

            if type.rawValue == Self.systemDefinedRawType {
                return handleSystemDefined(event)
            }

            if let pointerKind = Self.pointerKind(for: type) {
                return handlePointer(kind: pointerKind, event: event)
            }

            return Unmanaged.passUnretained(event)
        }

        private var isStillActive: Bool {
            state.withLock { $0.isActive }
        }

        private func handleKeyDown(_ event: CGEvent) -> Unmanaged<CGEvent>? {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let modifiers = Self.modifiers(from: event.flags)
            let now = ProcessInfo.processInfo.systemUptime

            enum Action {
                case passthrough
                case swallow(scheduleBatch: Bool)
                case unlock
            }

            let action: Action = state.withLock { state in
                guard state.isActive else { return .passthrough }
                let outcome = state.detector.processKeyDown(
                    keyCode: keyCode,
                    modifiers: modifiers,
                    isAutoRepeat: isRepeat,
                    timestamp: now
                )
                switch outcome {
                case .unlock:
                    state.isActive = false
                    if let port = state.installation?.port {
                        CGEvent.tapEnable(tap: port, enable: false)
                    }
                    return .unlock

                case .progress(let count, _):
                    state.pendingBatch.keys += 1
                    state.pendingBatch.rapidEscapeProgress = count
                    let schedule = !state.deliveryScheduled
                    state.deliveryScheduled = true
                    return .swallow(scheduleBatch: schedule)

                case .none:
                    if !isRepeat {
                        state.pendingBatch.keys += 1
                        if state.detector.shortcut == .rapidEscape {
                            state.pendingBatch.rapidEscapeProgress = state.detector.rapidEscapeCount
                        }
                        let schedule = !state.deliveryScheduled
                        state.deliveryScheduled = true
                        return .swallow(scheduleBatch: schedule)
                    }
                    return .swallow(scheduleBatch: false)
                }
            }

            switch action {
            case .passthrough:
                return Unmanaged.passUnretained(event)
            case .swallow(let scheduleBatch):
                if scheduleBatch { scheduleBatchDelivery() }
                return nil
            case .unlock:
                Task { @MainActor [onUnlockShortcut] in onUnlockShortcut() }
                return nil
            }
        }

        private func handleSystemDefined(_ event: CGEvent) -> Unmanaged<CGEvent>? {
            let now = ProcessInfo.processInfo.systemUptime
            enum Action { case passthrough, swallow(scheduleBatch: Bool) }

            let action: Action = state.withLock { state in
                guard state.isActive else { return .passthrough }
                if now - state.lastMediaCountTime >= Self.mediaCountCooldown {
                    state.lastMediaCountTime = now
                    state.pendingBatch.media += 1
                    let schedule = !state.deliveryScheduled
                    state.deliveryScheduled = true
                    return .swallow(scheduleBatch: schedule)
                }
                return .swallow(scheduleBatch: false)
            }

            switch action {
            case .passthrough:
                return Unmanaged.passUnretained(event)
            case .swallow(let scheduleBatch):
                if scheduleBatch { scheduleBatchDelivery() }
                return nil
            }
        }

        private func handlePointer(
            kind: KeyboardCleanPointerEventKind,
            event: CGEvent
        ) -> Unmanaged<CGEvent>? {
            let location = KeyboardCleanPoint(x: event.location.x, y: event.location.y)
            let now = ProcessInfo.processInfo.systemUptime
            enum Action { case passthrough, swallow(scheduleBatch: Bool) }

            let action: Action = state.withLock { state in
                guard state.isActive, state.lockPointer else { return .passthrough }
                let decision = state.pointerFilter.evaluate(kind: kind, location: location)
                if decision == .allow { return .passthrough }

                let shouldCount: Bool
                switch kind {
                case .leftDown, .secondaryDown:
                    shouldCount = true
                case .leftDragged, .secondaryDragged, .scroll:
                    if now - state.lastContinuousPointerTime >= Self.continuousPointerCooldown {
                        state.lastContinuousPointerTime = now
                        shouldCount = true
                    } else {
                        shouldCount = false
                    }
                case .leftUp, .secondaryUp:
                    shouldCount = false
                }

                if shouldCount {
                    state.pendingBatch.pointer += 1
                    let schedule = !state.deliveryScheduled
                    state.deliveryScheduled = true
                    return .swallow(scheduleBatch: schedule)
                }
                return .swallow(scheduleBatch: false)
            }

            switch action {
            case .passthrough:
                return Unmanaged.passUnretained(event)
            case .swallow(let scheduleBatch):
                if scheduleBatch { scheduleBatchDelivery() }
                return nil
            }
        }

        private func scheduleBatchDelivery() {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let batch: BlockedBatch? = state.withLock { state in
                    state.deliveryScheduled = false
                    guard state.isActive else {
                        state.pendingBatch = BlockedBatch()
                        return nil
                    }
                    let current = state.pendingBatch
                    state.pendingBatch = BlockedBatch()
                    return current
                }
                if let batch {
                    onBlocked(batch)
                }
            }
        }

        private static func modifiers(from flags: CGEventFlags) -> KeyboardCleanModifiers {
            var result: KeyboardCleanModifiers = []
            if flags.contains(.maskCommand) { result.insert(.command) }
            if flags.contains(.maskAlternate) { result.insert(.option) }
            if flags.contains(.maskControl) { result.insert(.control) }
            if flags.contains(.maskShift) { result.insert(.shift) }
            return result
        }

        private static func pointerKind(for type: CGEventType) -> KeyboardCleanPointerEventKind? {
            switch type {
            case .leftMouseDown: .leftDown
            case .leftMouseDragged: .leftDragged
            case .leftMouseUp: .leftUp
            case .rightMouseDown, .otherMouseDown: .secondaryDown
            case .rightMouseDragged, .otherMouseDragged: .secondaryDragged
            case .rightMouseUp, .otherMouseUp: .secondaryUp
            case .scrollWheel: .scroll
            default: nil
            }
        }
    }
}
