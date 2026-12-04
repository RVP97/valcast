import AppKit
@preconcurrency import ApplicationServices

/// Snaps a window dragged by its title bar to the screen edge or corner the cursor reaches.
@MainActor
final class WindowDragSnapController {
    private struct Target {
        let pid: pid_t
        let application: AXUIElement
        let window: AXUIElement
        let key: WindowSnapMemory.Key?
        var frame: CGRect
        var cursor: CGPoint
        let screens: [WindowPlacementEngine.Screen]
        /// Set while the press is on a window Valcast snapped: its size from before that snap.
        var restoreSize: CGSize?
    }

    private enum Drag {
        case pending(start: CGPoint)
        case tracking(Target, zone: WindowSnapZone?, isMoving: Bool?)
        case ignored
    }

    /// Past this the press is a drag; before it, a click costs no window-list read at all.
    private static let slop: CGFloat = 6
    /// A title bar that has not moved this far by the time it meets an edge is not being dragged.
    private static let movedTolerance: CGFloat = 2
    /// A snapped window still in place this far into the drag was not grabbed by its title bar.
    private static let restoreGiveUp: CGFloat = 48

    private let settings: AppSettings
    private let windowMover: WindowMover
    private let preview: () -> WindowGesturePreviewController
    private let topExclusionRects: () -> [CGRect]
    private var monitor: Any?
    private var terminations: NotificationToken?
    private var drag: Drag?
    private var dragPasteboardChangeCount: Int = 0
    private var memory = WindowSnapMemory()

    init(
        settings: AppSettings,
        windowMover: WindowMover,
        preview: @escaping () -> WindowGesturePreviewController,
        topExclusionRects: @escaping () -> [CGRect] = { [] }
    ) {
        self.settings = settings
        self.windowMover = windowMover
        self.preview = preview
        self.topExclusionRects = topExclusionRects
    }

    var isInstalled: Bool { monitor != nil }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isInstalled else { return }
        guard enabled else { return tearDown() }
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            self?.handle(event)
        }
        let center = NSWorkspace.shared.notificationCenter
        let token = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let pid = app?.processIdentifier else { return }
            Task { @MainActor [weak self] in self?.memory.forget(pid: pid) }
        }
        terminations = NotificationToken(token, center: center)
    }

    func tearDown() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        terminations = nil
        memory = WindowSnapMemory()
        endDrag()
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            endDrag()
            dragPasteboardChangeCount = NSPasteboard(name: .drag).changeCount
            // macOS tiles the same drag itself, so Valcast stands aside rather than double-snap.
            drag = SystemWindowTiling.tilesAtScreenEdges ? .ignored : .pending(start: axCursor())
        case .leftMouseDragged:
            dragged(modifiers: event.modifierFlags)
        case .leftMouseUp:
            released()
        default:
            break
        }
    }

    private func dragged(modifiers: NSEvent.ModifierFlags) {
        guard let drag else { return }
        // A file or item drag writes to the drag pasteboard; moving a window never does.
        if NSPasteboard(name: .drag).changeCount != dragPasteboardChangeCount {
            endDrag()
            self.drag = .ignored
            return
        }
        let cursor = axCursor()
        switch drag {
        case .ignored:
            return
        case .pending(let start):
            guard hypot(cursor.x - start.x, cursor.y - start.y) >= Self.slop else { return }
            if modifiers.contains(.option) && SystemWindowTiling.tilesWhileOptionHeld {
                self.drag = .ignored
                return
            }
            self.drag = resolveTarget(at: cursor).map { .tracking($0, zone: nil, isMoving: nil) }
                ?? .ignored
        case .tracking(var target, let current, var isMoving):
            if target.restoreSize != nil {
                restoreIfMoved(&target, cursor: cursor, isMoving: &isMoving)
                self.drag = .tracking(target, zone: current, isMoving: isMoving)
            }
            let zone = WindowSnapZone.zone(
                at: cursor,
                screens: target.screens.map(\.frame),
                current: current,
                topExclusionRects: topExclusionRects())
            guard zone != current else { return }
            var moving = isMoving
            if zone != nil, moving == nil { moving = hasMoved(target) }
            guard moving != false else {
                self.drag = .ignored
                return
            }
            self.drag = .tracking(target, zone: zone, isMoving: moving)
            show(zone, for: target, cursor: cursor)
        }
    }

    private func released() {
        var didSnap = false
        defer { endDrag(committed: didSnap) }
        guard case .tracking(let target, let zone?, true?) = drag else { return }
        didSnap = true
        WindowGestureHaptics.perform(.commit, enabled: settings.windowGesturesHapticsEnabled)
        let before = AXWindowAccess.frame(of: target.window)
        let placed = windowMover.perform(
            zone.command, onExternalWindow: target.window, inApplication: target.application,
            pid: target.pid, gap: CGFloat(settings.windowGap), cycle: .off, wrapsDisplays: false,
            keepsProportions: false)
        guard placed, let key = target.key, let before,
            let after = AXWindowAccess.frame(of: target.window)
        else { return }
        memory.retain(windowIDs: Self.existingWindowIDs())
        memory.remember(key, original: before, snapped: after)
    }

    /// Like macOS, a snapped window pulled away takes back its old size under the same grip.
    private func restoreIfMoved(_ target: inout Target, cursor: CGPoint, isMoving: inout Bool?) {
        guard let size = target.restoreSize else { return }
        guard let now = AXWindowAccess.frame(of: target.window), moved(now, from: target.frame)
        else {
            let pulled = hypot(cursor.x - target.cursor.x, cursor.y - target.cursor.y)
            if pulled >= Self.restoreGiveUp { target.restoreSize = nil }
            return
        }
        target.restoreSize = nil
        if let key = target.key { memory.forget(key) }
        let restored = WindowSnapMemory.restoredFrame(original: size, current: now, cursor: cursor)
        let restoreEnhancedUI = AXWindowAccess.suppressEnhancedUserInterface(on: target.application)
        defer { restoreEnhancedUI() }
        _ = AXWindowAccess.setSize(restored.size, on: target.window)
        _ = AXWindowAccess.setPosition(restored.origin, on: target.window)
        target.frame = AXWindowAccess.frame(of: target.window) ?? restored
        target.cursor = cursor
        isMoving = true
    }

    /// Every window number the window server still knows, on screen or not.
    private static func existingWindowIDs() -> Set<UInt32> {
        guard
            let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID)
                as? [[String: Any]]
        else { return [] }
        return Set(list.compactMap { $0[kCGWindowNumber as String] as? UInt32 })
    }

    private func endDrag(committed: Bool = false) {
        if case .tracking(_, _?, _) = drag { preview().hide(committed: committed) }
        drag = nil
    }

    /// One window-list read and one AX lookup per drag, and only for a press on a title bar.
    private func resolveTarget(at cursor: CGPoint) -> Target? {
        let screens = currentAXScreens()
        let windows = WindowGesturesTap.queryWindowList(bundleIDsByPID: [:]).windows
        guard let candidate = WindowGestureTargetClassifier.topmostWindow(at: cursor, in: windows),
            WindowGestureTargetClassifier.isInTitlebarBand(cursor: cursor, windowFrame: candidate.frame),
            let app = NSRunningApplication(processIdentifier: candidate.pid),
            app.bundleIdentifier != Bundle.main.bundleIdentifier,
            !WindowGestureExclusionPolicy.isExcluded(
                bundleID: app.bundleIdentifier,
                excludedBundleIDs: settings.windowGesturesExcludedBundleIDs),
            case .externalWindow(let pid, _, _, let application, let window, let frame, false)? =
                WindowGestureTargetResolver.resolve(
                    zone: .titlebar(window: candidate), cursor: cursor,
                    excludedBundleIDs: settings.windowGesturesExcludedBundleIDs)
        else { return nil }
        let key = AXWindowAccess.windowID(of: window).map {
            WindowSnapMemory.Key(pid: pid, windowID: $0)
        }
        return Target(
            pid: pid, application: application, window: window, key: key, frame: frame,
            cursor: cursor, screens: screens,
            restoreSize: key.flatMap { memory.original(for: $0, frame: frame) })
    }

    /// Clicking and dragging inside a toolbar's search field must not read as a window drag.
    private func hasMoved(_ target: Target) -> Bool {
        guard let now = AXWindowAccess.frame(of: target.window) else { return false }
        return moved(now, from: target.frame)
    }

    private func moved(_ now: CGRect, from start: CGRect) -> Bool {
        abs(now.minX - start.minX) > Self.movedTolerance
            || abs(now.minY - start.minY) > Self.movedTolerance
    }

    private func show(_ zone: WindowSnapZone?, for target: Target, cursor: CGPoint) {
        guard let zone else { return preview().hide() }
        WindowGestureHaptics.perform(.zoneChange, enabled: settings.windowGesturesHapticsEnabled)
        guard settings.windowGesturesPreviewEnabled,
            let command = WindowCommandCatalog.command(id: zone.command),
            let rect = targetFrame(zone, for: target, cursor: cursor)
        else { return }
        preview().show(
            .frame(rect: rect, title: command.name, symbol: command.sfSymbol),
            telemetry: .init(sourceRect: target.frame),
            animation: WindowGesturePreviewView.snap)
    }

    /// The window rides the cursor, so its frame now is its frame then, shifted by the drag.
    private func targetFrame(_ zone: WindowSnapZone, for target: Target, cursor: CGPoint) -> CGRect? {
        let moved = target.frame.offsetBy(
            dx: cursor.x - target.cursor.x, dy: cursor.y - target.cursor.y)
        return WindowPlacementEngine.placement(
            for: WindowPlacementEngine.Input(
                command: zone.command, windowFrame: moved, screens: target.screens,
                gap: CGFloat(settings.windowGap), step: 0, cycle: .off, originScreenID: nil,
                restoreFrame: nil, lastTileCommand: nil, wrapsDisplays: false,
                keepsProportions: false)
        )?.frame
    }

    private func currentAXScreens() -> [WindowPlacementEngine.Screen] {
        let screens = NSScreen.screens
        return AXScreens.converted(screens, geometry: AXGeometry(screens: screens))
    }

    private func axCursor() -> CGPoint {
        let geometry = AXGeometry(screens: NSScreen.screens)
        let point = NSEvent.mouseLocation
        return CGPoint(x: point.x, y: geometry.anchorHeight - point.y)
    }
}
