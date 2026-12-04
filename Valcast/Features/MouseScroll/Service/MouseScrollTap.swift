import AppKit
import Carbon.HIToolbox
import Synchronization

private func mouseScrollTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<MouseScrollTap.Session>.fromOpaque(userInfo).takeUnretainedValue()
        .handle(type, event)
}

@MainActor
final class MouseScrollTap {
    private var session: Session?
    private let displayDriver = MouseScrollDisplayDriver()

    isolated deinit {
        tearDown()
    }

    var isInstalled: Bool { session != nil }
    var isEnabled: Bool { session?.isEnabled ?? false }

    @discardableResult
    func install(config: MouseScrollConfig, frontmostBundleID: String?) -> Bool {
        if let session {
            session.update(config: config)
            session.updateFrontmostBundleID(frontmostBundleID)
            return true
        }

        displayDriver.onFrame = { [weak self] dt in
            self?.tickPhysics(dt: dt) ?? false
        }

        session = Session(config: config, frontmostBundleID: frontmostBundleID) { [weak self] in
            self?.displayDriver.startIfNeeded()
        }
        if session == nil {
            displayDriver.onFrame = nil
        }
        return session != nil
    }

    func update(config: MouseScrollConfig) {
        session?.update(config: config)
        if !config.smoothEnabled {
            displayDriver.stop()
        }
    }

    func updateFrontmostBundleID(_ bundleID: String?) {
        session?.updateFrontmostBundleID(bundleID)
    }

    func tearDown() {
        displayDriver.stop()
        displayDriver.onFrame = nil
        session?.stop()
        session = nil
    }

    private func tickPhysics(dt: TimeInterval) -> Bool {
        guard let session else { return false }
        let frame = session.stepPhysics(dt: dt)
        if frame.deltaX != 0 || frame.deltaY != 0 {
            Self.postSmoothScroll(
                deltaX: frame.deltaX,
                deltaY: frame.deltaY,
                clearModifiers: frame.consumedModifiers
            )
        }
        return frame.isActive
    }

    nonisolated static func postSmoothScroll(deltaX: Int32, deltaY: Int32, clearModifiers: Bool) {
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: deltaY,
                wheel2: deltaX,
                wheel3: 0
            )
        else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(deltaY))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(deltaX))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(deltaY))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(deltaX))
        if clearModifiers {
            event.flags = []
        }
        event.setIntegerValueField(.eventSourceUserData, value: MouseScrollTag.synthetic)
        event.post(tap: .cghidEventTap)
    }

    nonisolated static func postButtonCommand(_ command: MouseScrollButtonCommand) {
        let keyCode: CGKeyCode
        switch command {
        case .navigateBack: keyCode = CGKeyCode(kVK_ANSI_LeftBracket)
        case .navigateForward: keyCode = CGKeyCode(kVK_ANSI_RightBracket)
        case .closeTab: keyCode = CGKeyCode(kVK_ANSI_W)
        case .newTab: keyCode = CGKeyCode(kVK_ANSI_T)
        }
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        for event in [down, up] {
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: MouseScrollTag.synthetic)
            event?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Session

    /// Dedicated tap thread so a busy main thread never stalls or times out scroll events.
    fileprivate final class Session: Sendable {
        // Core Foundation allows cross-thread port and run-loop calls; only the worker runs the loop.
        private struct Installation: @unchecked Sendable {
            let port: CFMachPort
            var source: CFRunLoopSource?
            var runLoop: CFRunLoop?
        }

        private struct State {
            var config: MouseScrollConfig
            var frontmostBundleID: String?
            var acceleration = MouseScrollAcceleration()
            var physics = MouseScrollPhysicsEngine()
            var activeRemappedButtons: Set<Int64> = []
            var installation: Installation?
            var isRunning = true
            var displayWakePending = false
        }

        private let state: Mutex<State>
        private let wakeDisplay: @MainActor @Sendable () -> Void

        init?(
            config: MouseScrollConfig,
            frontmostBundleID: String?,
            wakeDisplay: @escaping @MainActor @Sendable () -> Void
        ) {
            self.state = Mutex(State(config: config, frontmostBundleID: frontmostBundleID))
            self.wakeDisplay = wakeDisplay

            let events: CGEventMask =
                (1 << CGEventType.scrollWheel.rawValue)
                | (1 << CGEventType.otherMouseDown.rawValue)
                | (1 << CGEventType.otherMouseUp.rawValue)
            guard
                let port = CGEvent.tapCreate(
                    tap: .cghidEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: events,
                    callback: mouseScrollTapCallback,
                    userInfo: Unmanaged.passUnretained(self).toOpaque()
                )
            else { return nil }

            state.withLock { $0.installation = Installation(port: port) }
            let thread = Thread { [self] in run() }
            thread.name = "com.rovapin.valcast.mouse-scroll"
            thread.qualityOfService = .userInteractive
            thread.start()
        }

        var isEnabled: Bool {
            state.withLock { $0.installation.map { CGEvent.tapIsEnabled(tap: $0.port) } } ?? false
        }

        func update(config: MouseScrollConfig) {
            state.withLock { state in
                state.config = config
                if !config.smoothEnabled {
                    state.physics.reset()
                    state.displayWakePending = false
                }
            }
        }

        func updateFrontmostBundleID(_ bundleID: String?) {
            state.withLock { state in
                guard state.frontmostBundleID != bundleID else { return }
                state.frontmostBundleID = bundleID
                state.acceleration.reset()
                let effect = MouseScrollPolicy.effect(for: bundleID, config: state.config)
                if !effect.smoothEnabled {
                    state.physics.reset()
                    state.displayWakePending = false
                }
            }
        }

        func stepPhysics(dt: TimeInterval) -> MouseScrollFrame {
            state.withLock { state in
                guard state.isRunning else {
                    state.physics.reset()
                    state.displayWakePending = false
                    return MouseScrollFrame(deltaX: 0, deltaY: 0, isActive: false, consumedModifiers: false)
                }
                let frame = state.physics.step(dt: dt)
                if !frame.isActive {
                    state.displayWakePending = false
                }
                return frame
            }
        }

        func stop() {
            state.withLock { state in
                state.isRunning = false
                state.physics.reset()
                state.activeRemappedButtons.removeAll()
                state.displayWakePending = false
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
                    state.acceleration.reset()
                    state.physics.reset()
                    state.activeRemappedButtons.removeAll()
                    state.displayWakePending = false
                }
                return unchanged
            }

            guard event.getIntegerValueField(.eventSourceUserData) != MouseScrollTag.synthetic else {
                return unchanged
            }

            switch type {
            case .scrollWheel:
                return handleScroll(event, unchanged: unchanged)
            case .otherMouseDown:
                return handleOtherMouse(event, isDown: true, unchanged: unchanged)
            case .otherMouseUp:
                return handleOtherMouse(event, isDown: false, unchanged: unchanged)
            default:
                return unchanged
            }
        }

        private func handleScroll(_ event: CGEvent, unchanged: Unmanaged<CGEvent>) -> Unmanaged<CGEvent>? {
            var deltaY = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            var deltaX = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
            if deltaY == 0 {
                deltaY = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
            }
            if deltaX == 0 {
                deltaX = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
            }

            let input = MouseScrollInputEvent(
                deltaY: deltaY,
                deltaX: deltaX,
                isContinuous: event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
                scrollPhase: event.getIntegerValueField(.scrollWheelEventScrollPhase),
                momentumPhase: event.getIntegerValueField(.scrollWheelEventMomentumPhase),
                modifierFlags: event.flags.rawValue,
                userData: event.getIntegerValueField(.eventSourceUserData),
                timestamp: ProcessInfo.processInfo.systemUptime
            )

            let (decision, shouldWake) = state.withLock { state -> (MouseScrollRoutingDecision, Bool) in
                guard state.isRunning else { return (.passThrough, false) }
                let decision = MouseScrollPolicy.route(
                    event: input,
                    frontmostBundleID: state.frontmostBundleID,
                    config: state.config,
                    acceleration: &state.acceleration
                )
                guard case .enqueueSmooth(let impulseX, let impulseY, let consumedModifiers) = decision else {
                    return (decision, false)
                }
                state.physics.enqueue(
                    impulseX: impulseX,
                    impulseY: impulseY,
                    durationSeconds: state.config.effectiveDurationSeconds,
                    consumedModifiers: consumedModifiers
                )
                let wake = !state.displayWakePending
                if wake {
                    state.displayWakePending = true
                }
                return (decision, wake)
            }

            switch decision {
            case .passThrough:
                return unchanged
            case .rewriteDiscrete(let newX, let newY, let clearModifiers):
                event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(newY.rounded()))
                event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(newX.rounded()))
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: newY)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: newX)
                event.setIntegerValueField(
                    .scrollWheelEventPointDeltaAxis1, value: Int64((newY * 10.0).rounded())
                )
                event.setIntegerValueField(
                    .scrollWheelEventPointDeltaAxis2, value: Int64((newX * 10.0).rounded())
                )
                if clearModifiers {
                    event.flags = []
                }
                return unchanged
            case .enqueueSmooth:
                if shouldWake {
                    Task { @MainActor [wakeDisplay] in
                        wakeDisplay()
                    }
                }
                return nil
            }
        }

        private func handleOtherMouse(
            _ event: CGEvent,
            isDown: Bool,
            unchanged: Unmanaged<CGEvent>
        ) -> Unmanaged<CGEvent>? {
            let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
            let decision = state.withLock { state -> MouseScrollButtonDecision in
                guard state.isRunning else { return .passThrough }
                return MouseScrollPolicy.buttonDecision(
                    buttonNumber: buttonNumber,
                    isDown: isDown,
                    frontmostBundleID: state.frontmostBundleID,
                    config: state.config,
                    activeRemappedButtons: &state.activeRemappedButtons
                )
            }
            switch decision {
            case .passThrough:
                return unchanged
            case .suppress:
                return nil
            case .trigger(let command):
                MouseScrollTap.postButtonCommand(command)
                return nil
            }
        }
    }
}
