import AppKit
import Synchronization

private func windowSwitchKeyTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let session = Unmanaged<WindowSwitchKeyTap.Session>.fromOpaque(userInfo).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        session.reenable()
    case .flagsChanged:
        session.modifiersChanged(event.flags)
    case .keyDown, .keyUp:
        guard
            let key = WindowSwitchOverlayKey.command(
                keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                shift: event.flags.contains(.maskShift), keys: session.keys)
        else { break }
        if type == .keyDown { session.deliver(.key(key)) }
        return nil
    default:
        break
    }
    return Unmanaged.passUnretained(event)
}

/// Owns the keyboard only while the switch overlay is up, so its keys never reach the app behind.
@MainActor
final class WindowSwitchKeyTap {
    enum Event: Sendable {
        case installed
        case failed
        case key(WindowSwitchOverlayKey)
        case released
    }

    private var session: Session?

    isolated deinit {
        session?.stop()
    }

    /// `held` are the chord's modifiers; letting go of all of them is the release.
    func start(
        held: CGEventFlags, keys: WindowSwitchKeyMap,
        onEvent: @escaping @MainActor @Sendable (Event) -> Void
    ) {
        stop()
        let session = Session(held: held, keys: keys, onEvent: onEvent)
        self.session = session
        let thread = Thread { session.run() }
        thread.name = "com.rovapin.valcast.window-switch-keys"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() {
        session?.stop()
        session = nil
    }

    fileprivate final class Session: Sendable {
        // Core Foundation allows cross-thread run-loop control; only the worker uses the port.
        private struct Installation: @unchecked Sendable {
            let port: CFMachPort
            let runLoop: CFRunLoop
        }

        private struct State {
            var isActive = true
            var hasReleased = false
            var installation: Installation?
        }

        private static let events: CGEventMask =
            1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue
            | 1 << CGEventType.flagsChanged.rawValue

        private let state = Mutex(State())
        private let held: CGEventFlags
        let keys: WindowSwitchKeyMap
        private let onEvent: @MainActor @Sendable (Event) -> Void

        init(
            held: CGEventFlags, keys: WindowSwitchKeyMap,
            onEvent: @escaping @MainActor @Sendable (Event) -> Void
        ) {
            self.held = held
            self.keys = keys
            self.onEvent = onEvent
        }

        var isActive: Bool { state.withLock { $0.isActive } }

        func stop() {
            state.withLock { state in
                state.isActive = false
                guard let runLoop = state.installation?.runLoop else { return }
                // A queued stop also covers closing before the worker enters its run loop.
                CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) {
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
                CFRunLoopWakeUp(runLoop)
            }
        }

        func run() {
            autoreleasepool {
                defer {
                    state.withLock {
                        $0.isActive = false
                        $0.installation = nil
                    }
                }
                guard isActive else { return }
                guard
                    let port = CGEvent.tapCreate(
                        tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                        eventsOfInterest: Self.events, callback: windowSwitchKeyTapCallback,
                        userInfo: Unmanaged.passUnretained(self).toOpaque())
                else { return deliver(.failed) }
                defer {
                    CGEvent.tapEnable(tap: port, enable: false)
                    CFMachPortInvalidate(port)
                }
                guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0),
                    let runLoop = CFRunLoopGetCurrent()
                else { return deliver(.failed) }
                CFRunLoopAddSource(runLoop, source, .defaultMode)
                defer { CFRunLoopRemoveSource(runLoop, source, .defaultMode) }
                let shouldRun = state.withLock { state in
                    guard state.isActive else { return false }
                    state.installation = Installation(port: port, runLoop: runLoop)
                    return true
                }
                guard shouldRun else { return }
                deliver(.installed)
                CFRunLoopRun()
            }
        }

        func reenable() {
            state.withLock { state in
                guard state.isActive, let port = state.installation?.port else { return }
                CGEvent.tapEnable(tap: port, enable: true)
            }
        }

        func modifiersChanged(_ flags: CGEventFlags) {
            guard flags.isDisjoint(with: held) else { return }
            let first = state.withLock { state in
                defer { state.hasReleased = true }
                return !state.hasReleased
            }
            if first { deliver(.released) }
        }

        func deliver(_ event: Event) {
            guard isActive else { return }
            Task { @MainActor [onEvent] in onEvent(event) }
        }
    }
}
