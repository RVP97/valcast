import AppKit
import Synchronization

private func windowGesturesTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<WindowGesturesTap.Session>.fromOpaque(userInfo).takeUnretainedValue()
        .handle(type, event)
}

@MainActor
final class WindowGesturesTap {
    enum TapEvent: Sendable {
        case swipeBegan(zone: WindowGestureTargetZone, cursor: CGPoint, modifierFlags: UInt64)
        case swipeChanged(update: WindowGestureSwipeUpdate, modifierFlags: UInt64)
        case swipeEnded(update: WindowGestureSwipeUpdate, modifierFlags: UInt64)
        case swipeCancelled
    }

    private var session: Session?
    private var globalGestureMonitor: Any?
    private var localGestureMonitor: Any?

    var onSwipeEvent: (@MainActor @Sendable (TapEvent) -> Void)?
    var onMagnifyEvent: (@MainActor (NSEvent) -> Void)?
    var onSmartMagnifyEvent: (@MainActor (NSEvent) -> Void)?

    isolated deinit {
        tearDown()
    }

    var isInstalled: Bool { session != nil }
    var isEnabled: Bool { session?.isEnabled ?? false }

    @discardableResult
    func install(
        config: WindowGestureConfig,
        screens: [WindowPlacementEngine.Screen],
        bundleIDsByPID: [Int32: String],
        ownBundleID: String?,
        excludedRects: [CGRect] = []
    ) -> Bool {
        if let session {
            session.update(config: config)
            session.updateScreens(screens)
            session.updateBundleIDs(bundleIDsByPID)
            session.updateExcludedRects(excludedRects)
            installGestureMonitorsIfNeeded()
            return true
        }

        guard let onSwipeEvent else { return false }
        session = Session(
            config: config,
            screens: screens,
            bundleIDsByPID: bundleIDsByPID,
            ownBundleID: ownBundleID,
            excludedRects: excludedRects,
            onSwipeEvent: onSwipeEvent
        )
        guard session != nil else { return false }
        installGestureMonitorsIfNeeded()
        return true
    }

    func update(config: WindowGestureConfig) {
        session?.update(config: config)
    }

    func updateScreens(_ screens: [WindowPlacementEngine.Screen]) {
        session?.updateScreens(screens)
    }

    func updateBundleIDs(_ bundleIDsByPID: [Int32: String]) {
        session?.updateBundleIDs(bundleIDsByPID)
    }

    func updateExcludedRects(_ rects: [CGRect]) {
        session?.updateExcludedRects(rects)
    }

    func tearDown() {
        removeGestureMonitors()
        session?.stop()
        session = nil
    }

    func snapshotWindowsAndDock(
        bundleIDsByPID: [Int32: String]
    ) -> (windows: [WindowGestureCandidate], dockRects: [CGRect]) {
        Self.queryWindowList(bundleIDsByPID: bundleIDsByPID)
    }

    // MARK: - Gesture Monitors (Pinch & Two-Finger Double-Tap)

    private func installGestureMonitorsIfNeeded() {
        if globalGestureMonitor == nil {
            globalGestureMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.magnify, .smartMagnify]
            ) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.dispatchGestureEvent(event)
                }
            }
        }
        if localGestureMonitor == nil {
            localGestureMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.magnify, .smartMagnify]
            ) { [weak self] event in
                self?.dispatchGestureEvent(event)
                return event
            }
        }
    }

    private func removeGestureMonitors() {
        if let globalGestureMonitor {
            NSEvent.removeMonitor(globalGestureMonitor)
            self.globalGestureMonitor = nil
        }
        if let localGestureMonitor {
            NSEvent.removeMonitor(localGestureMonitor)
            self.localGestureMonitor = nil
        }
    }

    private func dispatchGestureEvent(_ event: NSEvent) {
        switch event.type {
        case .magnify:
            onMagnifyEvent?(event)
        case .smartMagnify:
            onSmartMagnifyEvent?(event)
        default:
            break
        }
    }

    nonisolated static func queryWindowList(
        bundleIDsByPID: [Int32: String]
    ) -> (windows: [WindowGestureCandidate], dockRects: [CGRect]) {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
                as? [[String: Any]]
        else { return ([], []) }

        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        var windows: [WindowGestureCandidate] = []
        var dockRects: [CGRect] = []
        windows.reserveCapacity(list.count)

        for entry in list {
            guard let layer = entry[kCGWindowLayer as String] as? Int,
                let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: boundsDict)
            else { continue }

            let ownerName = entry[kCGWindowOwnerName as String] as? String
            if layer == dockLevel && ownerName == "Dock" {
                // Skip macOS's full-screen transparent Dock backdrop; only thin strips are real Docks.
                if frame.width >= 20, frame.height >= 20, min(frame.width, frame.height) <= 220 {
                    dockRects.append(frame)
                }
                continue
            }

            guard layer == 0,
                let pid = entry[kCGWindowOwnerPID as String] as? Int32
            else { continue }

            let windowID = (entry[kCGWindowNumber as String] as? UInt32) ?? 0
            let bundleID = bundleIDsByPID[pid]
            windows.append(
                WindowGestureCandidate(
                    windowID: windowID,
                    pid: pid,
                    bundleID: bundleID,
                    frame: frame,
                    layer: layer
                )
            )
        }
        return (windows, dockRects)
    }

    // MARK: - Session

    /// Dedicated tap thread so main-actor UI or AX work never stalls or times out scroll delivery.
    fileprivate final class Session: Sendable {
        // Core Foundation allows cross-thread port and run-loop calls; only the worker runs the loop.
        private struct Installation: @unchecked Sendable {
            let port: CFMachPort
            var source: CFRunLoopSource?
            var runLoop: CFRunLoop?
        }

        private enum GestureCaptureMode {
            case idle
            case passThrough
            case captured
        }

        private struct State {
            var config: WindowGestureConfig
            var screens: [WindowPlacementEngine.Screen]
            var bundleIDsByPID: [Int32: String]
            var excludedRects: [CGRect]
            let ownBundleID: String?
            var captureMode: GestureCaptureMode = .idle
            var suppressMomentum = false
            var lastCaptureActivityNs: UInt64 = 0
            var recognizer = WindowGestureSwipeRecognizer()
            var isNaturalScrolling = true
            var installation: Installation?
            var isRunning = true
        }

        private let state: Mutex<State>
        private let onSwipeEvent: @MainActor @Sendable (TapEvent) -> Void

        init?(
            config: WindowGestureConfig,
            screens: [WindowPlacementEngine.Screen],
            bundleIDsByPID: [Int32: String],
            ownBundleID: String?,
            excludedRects: [CGRect],
            onSwipeEvent: @escaping @MainActor @Sendable (TapEvent) -> Void
        ) {
            self.state = Mutex(
                State(
                    config: config,
                    screens: screens,
                    bundleIDsByPID: bundleIDsByPID,
                    excludedRects: excludedRects,
                    ownBundleID: ownBundleID
                )
            )
            self.onSwipeEvent = onSwipeEvent

            let mask: CGEventMask = 1 << CGEventType.scrollWheel.rawValue
            guard
                let port = CGEvent.tapCreate(
                    tap: .cgSessionEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: mask,
                    callback: windowGesturesTapCallback,
                    userInfo: Unmanaged.passUnretained(self).toOpaque()
                )
            else { return nil }

            state.withLock { $0.installation = Installation(port: port) }
            let thread = Thread { [self] in run() }
            thread.name = "com.rovapin.valcast.window-gestures"
            thread.qualityOfService = .userInteractive
            thread.start()
        }

        var isEnabled: Bool {
            state.withLock { $0.installation.map { CGEvent.tapIsEnabled(tap: $0.port) } } ?? false
        }

        func update(config: WindowGestureConfig) {
            state.withLock { $0.config = config }
        }

        func updateScreens(_ screens: [WindowPlacementEngine.Screen]) {
            state.withLock { $0.screens = screens }
        }

        func updateBundleIDs(_ bundleIDsByPID: [Int32: String]) {
            state.withLock { $0.bundleIDsByPID = bundleIDsByPID }
        }

        func updateExcludedRects(_ rects: [CGRect]) {
            state.withLock { $0.excludedRects = rects }
        }

        func stop() {
            state.withLock { state in
                state.isRunning = false
                state.captureMode = .idle
                state.suppressMomentum = false
                state.recognizer.reset()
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
                let wasCaptured = state.withLock { state -> Bool in
                    if state.isRunning, let port = state.installation?.port {
                        CGEvent.tapEnable(tap: port, enable: true)
                    }
                    let hadCapture = state.captureMode == .captured
                    state.captureMode = .idle
                    state.suppressMomentum = false
                    state.recognizer.reset()
                    return hadCapture
                }
                if wasCaptured {
                    emit(.swipeCancelled)
                }
                return unchanged
            }

            guard type == .scrollWheel else { return unchanged }
            guard event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 else {
                return unchanged
            }

            let rawPhase = UInt32(truncatingIfNeeded: event.getIntegerValueField(.scrollWheelEventScrollPhase))
            let rawMomentum = UInt32(
                truncatingIfNeeded: event.getIntegerValueField(.scrollWheelEventMomentumPhase))

            if rawMomentum != CGMomentumScrollPhase.none.rawValue {
                let now = DispatchTime.now().uptimeNanoseconds
                let shouldConsume = state.withLock { state -> Bool in
                    guard state.isRunning, state.suppressMomentum else { return false }
                    if now &- state.lastCaptureActivityNs > 1_500_000_000 {
                        state.suppressMomentum = false
                        return false
                    }
                    if rawMomentum == CGMomentumScrollPhase.end.rawValue {
                        state.suppressMomentum = false
                    }
                    return true
                }
                return shouldConsume ? nil : unchanged
            }

            guard rawPhase != 0 else { return unchanged }
            if rawPhase == CGScrollPhase.mayBegin.rawValue {
                return unchanged
            }

            if rawPhase == CGScrollPhase.began.rawValue {
                return handleSwipeBegan(event, unchanged: unchanged)
            }

            if rawPhase == CGScrollPhase.changed.rawValue {
                return handleSwipeChanged(event, unchanged: unchanged)
            }

            if rawPhase == CGScrollPhase.ended.rawValue {
                return handleSwipeEnded(event, unchanged: unchanged)
            }

            if rawPhase == CGScrollPhase.cancelled.rawValue {
                let wasCaptured = state.withLock { state -> Bool in
                    let hadCapture = state.captureMode == .captured
                    state.captureMode = .idle
                    state.suppressMomentum = false
                    state.recognizer.reset()
                    return hadCapture
                }
                if wasCaptured {
                    emit(.swipeCancelled)
                    return nil
                }
                return unchanged
            }

            return unchanged
        }

        private func handleSwipeBegan(
            _ event: CGEvent,
            unchanged: Unmanaged<CGEvent>
        ) -> Unmanaged<CGEvent>? {
            let cursor = event.location
            let modifierFlags = event.flags.rawValue
            let params: (
                WindowGestureConfig, [WindowPlacementEngine.Screen], [Int32: String],
                String?, [CGRect]
            )? = state.withLock { state in
                guard state.isRunning else { return nil }
                state.suppressMomentum = false
                return (
                    state.config, state.screens, state.bundleIDsByPID,
                    state.ownBundleID, state.excludedRects
                )
            }
            guard let (config, screens, bundleIDsByPID, ownBundleID, excludedRects) = params else {
                return unchanged
            }

            let snapshot = WindowGesturesTap.queryWindowList(bundleIDsByPID: bundleIDsByPID)
            let zone = WindowGestureTargetClassifier.classify(
                cursor: cursor,
                screens: screens,
                windows: snapshot.windows,
                dockRects: snapshot.dockRects,
                modifierFlags: modifierFlags,
                config: config,
                ownBundleID: ownBundleID,
                excludedRects: excludedRects
            )

            guard zone.isActive else {
                state.withLock { state in
                    state.captureMode = .passThrough
                    state.recognizer.reset()
                }
                return unchanged
            }

            let naturalScrolling = Self.readNaturalScrolling()
            let (dx, dy) = Self.fingerDeltas(from: event, naturalScrolling: naturalScrolling)

            let now = DispatchTime.now().uptimeNanoseconds
            let initialUpdate = state.withLock { state -> WindowGestureSwipeUpdate? in
                guard state.isRunning else {
                    state.captureMode = .idle
                    state.recognizer.reset()
                    return nil
                }
                state.captureMode = .captured
                state.lastCaptureActivityNs = now
                state.isNaturalScrolling = naturalScrolling
                state.recognizer.begin()
                return state.recognizer.update(
                    fingerDeltaX: dx,
                    fingerDeltaY: dy,
                    sensitivity: state.config.sensitivity,
                    diagonalsEnabled: state.config.diagonalsEnabled
                )
            }
            guard let initialUpdate else { return unchanged }

            emit(.swipeBegan(zone: zone, cursor: cursor, modifierFlags: modifierFlags))
            if initialUpdate != .idle {
                emit(.swipeChanged(update: initialUpdate, modifierFlags: modifierFlags))
            }
            return nil
        }

        private func handleSwipeChanged(
            _ event: CGEvent,
            unchanged: Unmanaged<CGEvent>
        ) -> Unmanaged<CGEvent>? {
            let modifierFlags = event.flags.rawValue
            let now = DispatchTime.now().uptimeNanoseconds
            let result = state.withLock { state -> (captured: Bool, update: WindowGestureSwipeUpdate) in
                guard state.isRunning, state.captureMode == .captured else { return (false, .idle) }
                // Watchdog: never stay stuck in captured mode if an input device skips .ended.
                if now &- state.lastCaptureActivityNs > 1_500_000_000 {
                    state.captureMode = .idle
                    state.suppressMomentum = false
                    state.recognizer.reset()
                    return (false, .idle)
                }
                state.lastCaptureActivityNs = now
                let (dx, dy) = Self.fingerDeltas(from: event, naturalScrolling: state.isNaturalScrolling)
                let update = state.recognizer.update(
                    fingerDeltaX: dx,
                    fingerDeltaY: dy,
                    sensitivity: state.config.sensitivity,
                    diagonalsEnabled: state.config.diagonalsEnabled
                )
                return (true, update)
            }

            guard result.captured else { return unchanged }
            emit(.swipeChanged(update: result.update, modifierFlags: modifierFlags))
            return nil
        }

        private func handleSwipeEnded(
            _ event: CGEvent,
            unchanged: Unmanaged<CGEvent>
        ) -> Unmanaged<CGEvent>? {
            let modifierFlags = event.flags.rawValue
            let now = DispatchTime.now().uptimeNanoseconds
            let result = state.withLock { state -> (captured: Bool, update: WindowGestureSwipeUpdate) in
                guard state.isRunning, state.captureMode == .captured else {
                    state.captureMode = .idle
                    return (false, .idle)
                }
                let update = state.recognizer.end()
                state.captureMode = .idle
                state.suppressMomentum = true
                state.lastCaptureActivityNs = now
                return (true, update)
            }

            guard result.captured else { return unchanged }
            emit(.swipeEnded(update: result.update, modifierFlags: modifierFlags))
            return nil
        }

        private func emit(_ tapEvent: TapEvent) {
            Task { @MainActor [onSwipeEvent] in
                onSwipeEvent(tapEvent)
            }
        }

        /// The key is absent until the user first toggles Natural Scrolling, and macOS defaults it on.
        private static func readNaturalScrolling() -> Bool {
            UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
        }

        private static func fingerDeltas(
            from event: CGEvent,
            naturalScrolling: Bool
        ) -> (dx: CGFloat, dy: CGFloat) {
            var deltaY = CGFloat(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
            var deltaX = CGFloat(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))
            if deltaY == 0 {
                deltaY = CGFloat(event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1))
            }
            if deltaX == 0 {
                deltaX = CGFloat(event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2))
            }
            // Convert scroll content deltas into physical finger motion (+X right, +Y down).
            return naturalScrolling ? (deltaX, deltaY) : (-deltaX, -deltaY)
        }
    }
}
