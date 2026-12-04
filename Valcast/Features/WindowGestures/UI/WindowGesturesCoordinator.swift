import AppKit
import Observation
import OSLog

private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "Valcast",
    category: "WindowGestures"
)

@MainActor
@Observable
final class WindowGesturesCoordinator {
    private enum ActiveGestureKind {
        case swipe
        case pinch
    }

    private struct ActiveGesture {
        let kind: ActiveGestureKind
        let zone: WindowGestureTargetZone
        let target: WindowGestureLiveTarget
        let screens: [WindowPlacementEngine.Screen]
        let restoreFrame: CGRect?
        var lastPreview: WindowGesturePreviewVisual?
        var lastAction: WindowGestureAction?
        var lastDockAction: WindowGestureDockAction?
        var lastDirection: WindowGestureDirection?
        var lastStrong = false
        var lastPinchTrigger: WindowGestureTrigger?

        var sourceRect: CGRect? {
            if case .externalWindow(_, _, _, _, _, let frame, _) = target { return frame }
            return nil
        }
    }

    private let settings: AppSettings
    private let appIndex: AppIndex
    private let windowMover: WindowMover
    private let spaceSwitcher: SpaceSwitcher
    private unowned let core: AppCore

    @ObservationIgnored private var tap: WindowGesturesTap?
    @ObservationIgnored private var previewController: WindowGesturePreviewController?
    @ObservationIgnored private lazy var actionRunner = WindowGestureActionRunner(
        windowMover: windowMover,
        spaceSwitcher: spaceSwitcher,
        settings: settings
    )
    @ObservationIgnored private lazy var dragSnap = WindowDragSnapController(
        settings: settings, windowMover: windowMover,
        preview: { [unowned self] in self.ensurePreviewController() },
        topExclusionRects: { [unowned self] in self.currentExcludedRects() })
    @ObservationIgnored private var excludedRects: [CGRect] = []
    @ObservationIgnored private var activeGesture: ActiveGesture?
    @ObservationIgnored private var pinchRecognizer = WindowGesturePinchRecognizer()
    @ObservationIgnored private var bundleIDsByPID: [Int32: String] = [:]
    @ObservationIgnored private var workspaceTokens: [NotificationToken] = []
    @ObservationIgnored private var screenToken: NotificationToken?
    @ObservationIgnored private var permissionRetryTask: Task<Void, Never>?

    private(set) var isTapActive = false

    init(
        settings: AppSettings,
        appIndex: AppIndex,
        windowMover: WindowMover,
        spaceSwitcher: SpaceSwitcher,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.windowMover = windowMover
        self.spaceSwitcher = spaceSwitcher
        self.core = core
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(
            Set(SettingsTab.windowGestures.ownedCommands),
            settings.windowGesturesEnabled
        )
        guard settings.windowGesturesEnabled else {
            tearDown()
            return
        }
        installIfNeeded()
        applyDragSnap()
    }

    func applyConfiguration() {
        guard settings.windowGesturesEnabled else { return }
        applyDragSnap()
        if tap == nil {
            installIfNeeded()
            return
        }
        tap?.update(config: currentConfig())
    }

    func updateExcludedRects(_ rects: [CGRect]) {
        excludedRects = rects
        tap?.updateExcludedRects(rects)
    }

    private func currentExcludedRects() -> [CGRect] {
        excludedRects
    }

    func prepareForTermination() {
        tearDown()
    }

    /// The mouse monitor exists only while snapping is on, so an idle switch costs nothing.
    private func applyDragSnap() {
        dragSnap.setEnabled(settings.windowGesturesEnabled && settings.windowGesturesDragSnapEnabled)
    }

    // MARK: - Launcher Commands

    func toggleEnabled() {
        settings.windowGesturesEnabled.toggle()
        if settings.windowGesturesEnabled {
            core.showMessage(String(localized: "Window Gestures On"))
        } else {
            core.showMessage(String(localized: "Window Gestures Off"), tone: .neutral)
        }
    }

    func toggleFrontmostAppPause() {
        guard settings.windowGesturesEnabled else { return }
        guard
            let app = FrontmostApp.current ?? NSWorkspace.shared.frontmostApplication,
            let bundleID = app.bundleIdentifier,
            bundleID != Bundle.main.bundleIdentifier
        else {
            core.showMessage(String(localized: "No frontmost app to pause"), tone: .neutral)
            return
        }

        let appName = app.localizedName ?? bundleID
        var excluded = settings.windowGesturesExcludedBundleIDs
        if let index = excluded.firstIndex(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame }) {
            excluded.remove(at: index)
            settings.windowGesturesExcludedBundleIDs = excluded
            core.showMessage(String(localized: "Window Gestures resumed for \(appName)"))
        } else {
            excluded.append(bundleID)
            settings.windowGesturesExcludedBundleIDs = excluded
            core.showMessage(String(localized: "Window Gestures paused for \(appName)"), tone: .neutral)
        }
    }

    // MARK: - Lifecycle

    private func installIfNeeded() {
        refreshBundleIDCache()
        let screens = currentAXScreens()
        let activeTap = tap ?? WindowGesturesTap()
        activeTap.onSwipeEvent = { [weak self] event in
            self?.handleSwipeTapEvent(event)
        }
        activeTap.onMagnifyEvent = { [weak self] event in
            self?.handleMagnify(event)
        }
        activeTap.onSmartMagnifyEvent = { [weak self] event in
            self?.handleSmartMagnify(event)
        }

        guard
            activeTap.install(
                config: currentConfig(),
                screens: screens,
                bundleIDsByPID: bundleIDsByPID,
                ownBundleID: Bundle.main.bundleIdentifier,
                excludedRects: excludedRects
            )
        else {
            logger.warning(
                "Window Gestures event tap could not be created; Accessibility grant may be missing."
            )
            isTapActive = false
            schedulePermissionRetry()
            return
        }

        permissionRetryTask?.cancel()
        permissionRetryTask = nil
        tap = activeTap
        isTapActive = true
        installObserversIfNeeded()
    }

    private func installObserversIfNeeded() {
        if workspaceTokens.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            let names: [NSNotification.Name] = [
                NSWorkspace.didLaunchApplicationNotification,
                NSWorkspace.didTerminateApplicationNotification,
                NSWorkspace.didActivateApplicationNotification,
            ]
            workspaceTokens = names.map { name in
                let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.refreshBundleIDCache()
                        if let self {
                            self.tap?.updateBundleIDs(self.bundleIDsByPID)
                        }
                    }
                }
                return NotificationToken(token, center: center)
            }
        }

        if screenToken == nil {
            let token = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.tap?.updateScreens(self.currentAXScreens())
                }
            }
            screenToken = NotificationToken(token, center: .default)
        }
    }

    private func schedulePermissionRetry() {
        guard permissionRetryTask == nil else { return }
        permissionRetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, self.settings.windowGesturesEnabled else { break }
                guard Permissions.isAccessibilityTrusted() else { continue }
                self.permissionRetryTask = nil
                self.installIfNeeded()
                return
            }
            self?.permissionRetryTask = nil
        }
    }

    private func tearDown() {
        permissionRetryTask?.cancel()
        permissionRetryTask = nil
        workspaceTokens.removeAll()
        screenToken = nil
        activeGesture = nil
        pinchRecognizer.reset()
        dragSnap.tearDown()
        previewController?.tearDown()
        previewController = nil
        tap?.tearDown()
        tap = nil
        bundleIDsByPID.removeAll()
        isTapActive = false
    }

    // MARK: - Swipe Handling

    private func handleSwipeTapEvent(_ event: WindowGesturesTap.TapEvent) {
        guard settings.windowGesturesEnabled else { return }
        switch event {
        case .swipeBegan(let zone, let cursor, _):
            beginGesture(kind: .swipe, zone: zone, cursor: cursor)
        case .swipeChanged(let update, let modifierFlags):
            handleSwipeUpdate(update, modifierFlags: modifierFlags)
        case .swipeEnded(let update, let modifierFlags):
            handleSwipeCommit(update, modifierFlags: modifierFlags)
        case .swipeCancelled:
            cancelActiveGesture()
        }
    }

    private func beginGesture(
        kind: ActiveGestureKind,
        zone: WindowGestureTargetZone,
        cursor: CGPoint
    ) {
        let screens = currentAXScreens()
        guard
            let target = WindowGestureTargetResolver.resolve(
                zone: zone,
                cursor: cursor,
                excludedBundleIDs: settings.windowGesturesExcludedBundleIDs
            )
        else {
            activeGesture = nil
            previewController?.hide()
            return
        }

        let restoreFrame: CGRect? =
            if case .externalWindow(let pid, _, _, _, let window, _, _) = target {
                windowMover.restoreFrame(forExternalWindow: window, pid: pid)
            } else {
                nil
            }

        activeGesture = ActiveGesture(
            kind: kind,
            zone: zone,
            target: target,
            screens: screens,
            restoreFrame: restoreFrame
        )
    }

    private func handleSwipeUpdate(_ update: WindowGestureSwipeUpdate, modifierFlags: UInt64) {
        guard var active = activeGesture, active.kind == .swipe else { return }

        switch update {
        case .idle, .cancelled:
            if active.lastPreview != nil {
                active.lastPreview = nil
                active.lastAction = nil
                active.lastDockAction = nil
                active.lastDirection = nil
                active.lastStrong = false
                activeGesture = active
                WindowGestureHaptics.perform(.cancel, enabled: settings.windowGesturesHapticsEnabled)
                previewController?.hide(committed: false)
            }
        case .preview(let direction, let isStrong, let progress):
            let config = currentConfig()
            let resolved = resolveSwipePreview(
                direction: direction,
                isStrong: isStrong,
                modifierFlags: modifierFlags,
                active: active,
                config: config
            )
            let directionChanged = active.lastDirection != direction
            let strongChanged = active.lastStrong != isStrong
            let actionChanged =
                active.lastAction != resolved.windowAction
                || active.lastDockAction != resolved.dockAction
            active.lastDirection = direction
            active.lastStrong = isStrong
            active.lastAction = resolved.windowAction
            active.lastDockAction = resolved.dockAction
            active.lastPreview = resolved.preview
            activeGesture = active

            if let preview = resolved.preview {
                if strongChanged && actionChanged {
                    WindowGestureHaptics.perform(.strongThreshold, enabled: config.hapticsEnabled)
                } else if directionChanged || actionChanged {
                    WindowGestureHaptics.perform(.zoneChange, enabled: config.hapticsEnabled)
                }
                if config.previewEnabled {
                    let telemetry = WindowGesturePreviewController.Telemetry(
                        sourceRect: active.sourceRect,
                        direction: direction,
                        progress: progress,
                        isStrong: isStrong,
                        showsProgressRing: resolved.hasStrongVariant
                    )
                    ensurePreviewController().show(preview, telemetry: telemetry)
                }
            } else {
                previewController?.hide(committed: false)
            }
        case .commit:
            break
        }
    }

    private func handleSwipeCommit(_ update: WindowGestureSwipeUpdate, modifierFlags: UInt64) {
        guard let active = activeGesture, active.kind == .swipe else {
            previewController?.hide(committed: false)
            return
        }
        activeGesture = nil

        guard case .commit(let direction, let isStrong) = update else {
            previewController?.hide(committed: false)
            return
        }
        let config = currentConfig()
        let trigger = WindowGesturePreviewPlan.trigger(
            for: direction,
            modifierFlags: modifierFlags,
            config: config
        )

        switch active.target {
        case .dockApp(let app, _, _):
            let dockAction = WindowGestureDockAction.resolve(
                for: trigger,
                isStrong: isStrong,
                strongPinchQuitsApp: config.mappings.strongPinchQuitsApp
            )
            guard dockAction != .none else {
                previewController?.hide(committed: false)
                return
            }
            previewController?.hide(committed: true)
            let feedback: WindowGestureHaptics.Feedback =
                dockAction.isDestructive ? .destructiveCommit : .commit
            WindowGestureHaptics.perform(feedback, enabled: config.hapticsEnabled)
            _ = actionRunner.performDockAction(dockAction, on: app)
        case .externalWindow:
            let context = previewContext(for: active)
            let configured = WindowGesturePreviewPlan.swipeAction(
                for: direction,
                isStrong: isStrong,
                modifierFlags: modifierFlags,
                context: context,
                config: config
            )
            guard
                let resolution = WindowGesturePreviewPlan.resolve(
                    configuredAction: configured,
                    isStrong: isStrong,
                    context: context
                )
            else {
                previewController?.hide(committed: false)
                return
            }
            previewController?.hide(committed: true)
            let feedback: WindowGestureHaptics.Feedback =
                resolution.action.isDestructive ? .destructiveCommit : .commit
            WindowGestureHaptics.perform(feedback, enabled: config.hapticsEnabled)
            _ = actionRunner.perform(resolution.action, on: active.target)
        }
    }

    // MARK: - Pinch & Double-Tap Handling

    private func handleMagnify(_ event: NSEvent) {
        guard settings.windowGesturesEnabled else { return }
        let config = currentConfig()
        let strongPinchEnabled = config.mappings.action(for: .strongPinchIn) != .none

        if event.phase == .began {
            let cursor = currentAXMouseLocation()
            let zone = classifyCurrentCursor(
                cursor: cursor,
                modifierFlags: cgModifierFlags(from: event.modifierFlags),
                config: config
            )
            guard zone.isActive else {
                pinchRecognizer.reset()
                return
            }
            pinchRecognizer.begin()
            beginGesture(kind: .pinch, zone: zone, cursor: cursor)
            return
        }

        guard pinchRecognizer.isActive else { return }

        if event.phase == .changed {
            let update = pinchRecognizer.update(
                magnificationDelta: event.magnification,
                sensitivity: config.sensitivity,
                strongPinchEnabled: strongPinchEnabled
            )
            handlePinchUpdate(update, config: config)
        } else if event.phase == .ended {
            let update = pinchRecognizer.end()
            handlePinchCommit(update, config: config)
        } else if event.phase == .cancelled {
            _ = pinchRecognizer.cancel()
            cancelActiveGesture()
        }
    }

    private func handlePinchUpdate(
        _ update: WindowGesturePinchUpdate,
        config: WindowGestureConfig
    ) {
        guard var active = activeGesture, active.kind == .pinch else { return }

        switch update {
        case .idle, .cancelled:
            if active.lastPreview != nil {
                active.lastPreview = nil
                active.lastPinchTrigger = nil
                activeGesture = active
                WindowGestureHaptics.perform(.cancel, enabled: config.hapticsEnabled)
                previewController?.hide(committed: false)
            }
        case .preview(let trigger, let progress):
            let isStrong = trigger == .strongPinchIn
            let preview = previewForTrigger(trigger, isStrong: isStrong, active: active, config: config)
            let triggerChanged = active.lastPinchTrigger != trigger
            let strongToggled =
                (active.lastPinchTrigger == .strongPinchIn) != isStrong
            active.lastPinchTrigger = trigger
            active.lastPreview = preview
            activeGesture = active

            if let preview {
                if triggerChanged {
                    let feedback: WindowGestureHaptics.Feedback =
                        (isStrong || strongToggled) ? .strongThreshold : .zoneChange
                    WindowGestureHaptics.perform(feedback, enabled: config.hapticsEnabled)
                }
                if config.previewEnabled {
                    let pinchDir: WindowGesturePreviewController.Telemetry.PinchDirection =
                        trigger == .pinchOut ? .outward : .inward
                    let showsRing = trigger != .pinchOut && config.mappings.action(for: .strongPinchIn) != .none
                    let telemetry = WindowGesturePreviewController.Telemetry(
                        sourceRect: active.sourceRect,
                        direction: nil,
                        progress: progress,
                        isStrong: isStrong,
                        showsProgressRing: showsRing,
                        pinchDirection: pinchDir
                    )
                    ensurePreviewController().show(preview, telemetry: telemetry)
                }
            } else {
                previewController?.hide(committed: false)
            }
        case .commit:
            break
        }
    }

    private func handlePinchCommit(
        _ update: WindowGesturePinchUpdate,
        config: WindowGestureConfig
    ) {
        guard let active = activeGesture, active.kind == .pinch else {
            previewController?.hide(committed: false)
            return
        }
        activeGesture = nil

        guard case .commit(let trigger) = update else {
            previewController?.hide(committed: false)
            return
        }
        previewController?.hide(committed: true)
        if trigger == .pinchIn, NSEvent.modifierFlags.contains(.shift),
            case .externalWindow = active.target
        {
            WindowGestureHaptics.perform(.destructiveCommit, enabled: config.hapticsEnabled)
            _ = actionRunner.perform(.quitApp, on: active.target)
            return
        }
        executeTrigger(trigger, isStrong: trigger == .strongPinchIn, active: active, config: config)
    }

    private func handleSmartMagnify(_ event: NSEvent) {
        guard settings.windowGesturesEnabled else { return }
        let config = currentConfig()
        let cursor = currentAXMouseLocation()
        let zone = classifyCurrentCursor(
            cursor: cursor,
            modifierFlags: cgModifierFlags(from: event.modifierFlags),
            config: config
        )
        guard zone.isActive else { return }

        let screens = currentAXScreens()
        guard
            let target = WindowGestureTargetResolver.resolve(
                zone: zone,
                cursor: cursor,
                excludedBundleIDs: config.excludedBundleIDs
            )
        else { return }

        let restoreFrame: CGRect? =
            if case .externalWindow(let pid, _, _, _, let window, _, _) = target {
                windowMover.restoreFrame(forExternalWindow: window, pid: pid)
            } else {
                nil
            }

        let transient = ActiveGesture(
            kind: .pinch,
            zone: zone,
            target: target,
            screens: screens,
            restoreFrame: restoreFrame
        )
        if event.modifierFlags.contains(.control), config.superchargeModifier != .control,
            case .externalWindow = target
        {
            if actionRunner.perform(.hideApp, on: target) {
                WindowGestureHaptics.perform(.commit, enabled: config.hapticsEnabled)
            }
            return
        }
        executeTrigger(.doubleTap, isStrong: false, active: transient, config: config)
    }

    private func executeTrigger(
        _ trigger: WindowGestureTrigger,
        isStrong: Bool,
        active: ActiveGesture,
        config: WindowGestureConfig
    ) {
        switch active.target {
        case .dockApp(let app, _, _):
            let dockAction = WindowGestureDockAction.resolve(
                for: trigger,
                isStrong: isStrong,
                strongPinchQuitsApp: config.mappings.strongPinchQuitsApp
            )
            guard dockAction != .none else { return }
            let feedback: WindowGestureHaptics.Feedback =
                dockAction.isDestructive ? .destructiveCommit : .commit
            WindowGestureHaptics.perform(feedback, enabled: config.hapticsEnabled)
            _ = actionRunner.performDockAction(dockAction, on: app)
        case .externalWindow:
            let configured = config.mappings.action(for: trigger)
            guard
                let resolution = WindowGesturePreviewPlan.resolve(
                    configuredAction: configured,
                    isStrong: isStrong,
                    context: previewContext(for: active)
                )
            else { return }
            let feedback: WindowGestureHaptics.Feedback =
                resolution.action.isDestructive ? .destructiveCommit : .commit
            WindowGestureHaptics.perform(feedback, enabled: config.hapticsEnabled)
            _ = actionRunner.perform(resolution.action, on: active.target)
        }
    }

    private func cancelActiveGesture() {
        let hadPreview = activeGesture?.lastPreview != nil
        activeGesture = nil
        if hadPreview {
            WindowGestureHaptics.perform(.cancel, enabled: settings.windowGesturesHapticsEnabled)
        }
        previewController?.hide(committed: false)
    }

    // MARK: - Helpers

    private struct ResolvedSwipePreview {
        let preview: WindowGesturePreviewVisual?
        let windowAction: WindowGestureAction?
        let dockAction: WindowGestureDockAction?
        let hasStrongVariant: Bool
    }

    private func resolveSwipePreview(
        direction: WindowGestureDirection,
        isStrong: Bool,
        modifierFlags: UInt64,
        active: ActiveGesture,
        config: WindowGestureConfig
    ) -> ResolvedSwipePreview {
        switch active.target {
        case .dockApp(_, let appName, let cursor):
            let trigger = WindowGesturePreviewPlan.trigger(
                for: direction,
                modifierFlags: modifierFlags,
                config: config
            )
            let dockAction = WindowGestureDockAction.resolve(
                for: trigger,
                isStrong: isStrong,
                strongPinchQuitsApp: config.mappings.strongPinchQuitsApp
            )
            let normalDock = WindowGestureDockAction.resolve(
                for: trigger,
                isStrong: false,
                strongPinchQuitsApp: config.mappings.strongPinchQuitsApp
            )
            let strongDock = WindowGestureDockAction.resolve(
                for: trigger,
                isStrong: true,
                strongPinchQuitsApp: config.mappings.strongPinchQuitsApp
            )
            return ResolvedSwipePreview(
                preview: WindowGesturePreviewPlan.dockPreview(
                    action: dockAction,
                    cursor: cursor,
                    appName: appName
                ),
                windowAction: nil,
                dockAction: dockAction,
                hasStrongVariant: normalDock != strongDock && strongDock != .none
            )
        case .externalWindow:
            let context = previewContext(for: active)
            let configured = WindowGesturePreviewPlan.swipeAction(
                for: direction,
                isStrong: isStrong,
                modifierFlags: modifierFlags,
                context: context,
                config: config
            )
            let resolution = WindowGesturePreviewPlan.resolve(
                configuredAction: configured,
                isStrong: isStrong,
                context: context
            )
            let hasStrong = WindowGesturePreviewPlan.hasStrongVariant(
                for: direction,
                modifierFlags: modifierFlags,
                context: context,
                config: config
            )
            return ResolvedSwipePreview(
                preview: resolution?.preview,
                windowAction: resolution?.action,
                dockAction: nil,
                hasStrongVariant: hasStrong
            )
        }
    }

    private func previewForTrigger(
        _ trigger: WindowGestureTrigger,
        isStrong: Bool,
        active: ActiveGesture,
        config: WindowGestureConfig
    ) -> WindowGesturePreviewVisual? {
        switch active.target {
        case .dockApp(_, let appName, let cursor):
            let dockAction = WindowGestureDockAction.resolve(
                for: trigger,
                isStrong: isStrong,
                strongPinchQuitsApp: config.mappings.strongPinchQuitsApp
            )
            return WindowGesturePreviewPlan.dockPreview(
                action: dockAction,
                cursor: cursor,
                appName: appName
            )
        case .externalWindow:
            let configured = config.mappings.action(for: trigger)
            return WindowGesturePreviewPlan.resolve(
                configuredAction: configured,
                isStrong: isStrong,
                context: previewContext(for: active)
            )?.preview
        }
    }

    private func previewContext(for active: ActiveGesture) -> WindowGesturePreviewPlan.Context {
        switch active.target {
        case .externalWindow(_, _, let appName, _, _, let frame, let isFullScreen):
            return WindowGesturePreviewPlan.Context(
                windowFrame: frame,
                screens: active.screens,
                gap: CGFloat(settings.windowGap),
                isFullScreen: isFullScreen,
                restoreFrame: active.restoreFrame,
                wrapsDisplays: settings.windowWrapsDisplays,
                keepsProportions: settings.windowKeepsProportions,
                appName: appName
            )
        case .dockApp(_, let appName, let cursor):
            return WindowGesturePreviewPlan.Context(
                windowFrame: CGRect(x: cursor.x - 100, y: cursor.y - 100, width: 200, height: 100),
                screens: active.screens,
                gap: CGFloat(settings.windowGap),
                isFullScreen: false,
                restoreFrame: nil,
                wrapsDisplays: settings.windowWrapsDisplays,
                keepsProportions: settings.windowKeepsProportions,
                appName: appName
            )
        }
    }

    private func ensurePreviewController() -> WindowGesturePreviewController {
        if let previewController { return previewController }
        let controller = WindowGesturePreviewController()
        previewController = controller
        return controller
    }

    private func classifyCurrentCursor(
        cursor: CGPoint,
        modifierFlags: UInt64,
        config: WindowGestureConfig
    ) -> WindowGestureTargetZone {
        let screens = currentAXScreens()
        let snapshot = WindowGesturesTap.queryWindowList(bundleIDsByPID: bundleIDsByPID)
        return WindowGestureTargetClassifier.classify(
            cursor: cursor,
            screens: screens,
            windows: snapshot.windows,
            dockRects: snapshot.dockRects,
            modifierFlags: modifierFlags,
            config: config,
            ownBundleID: Bundle.main.bundleIdentifier,
            excludedRects: excludedRects
        )
    }

    private func currentAXScreens() -> [WindowPlacementEngine.Screen] {
        let screens = NSScreen.screens
        let geometry = AXGeometry(screens: screens)
        return AXScreens.converted(screens, geometry: geometry)
    }

    private func currentAXMouseLocation() -> CGPoint {
        let screens = NSScreen.screens
        let geometry = AXGeometry(screens: screens)
        let cocoaPoint = NSEvent.mouseLocation
        return CGPoint(x: cocoaPoint.x, y: geometry.anchorHeight - cocoaPoint.y)
    }

    private func cgModifierFlags(from flags: NSEvent.ModifierFlags) -> UInt64 {
        var raw: UInt64 = 0
        if flags.contains(.shift) { raw |= CGEventFlags.maskShift.rawValue }
        if flags.contains(.control) { raw |= CGEventFlags.maskControl.rawValue }
        if flags.contains(.option) { raw |= CGEventFlags.maskAlternate.rawValue }
        if flags.contains(.command) { raw |= CGEventFlags.maskCommand.rawValue }
        return raw
    }

    private func refreshBundleIDCache() {
        var map: [Int32: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let bundleID = app.bundleIdentifier {
                map[app.processIdentifier] = bundleID
            }
        }
        bundleIDsByPID = map
    }

    private func currentConfig() -> WindowGestureConfig {
        WindowGestureConfig(
            titlebarEnabled: settings.windowGesturesTitlebarEnabled,
            menuBarEnabled: settings.windowGesturesMenuBarEnabled,
            dockEnabled: settings.windowGesturesDockEnabled,
            superchargeModifier: settings.windowGesturesSuperchargeModifier,
            displaySwipeModifier: settings.windowGesturesDisplaySwipeModifier,
            sensitivity: settings.windowGesturesSensitivity,
            diagonalsEnabled: settings.windowGesturesDiagonalsEnabled,
            hapticsEnabled: settings.windowGesturesHapticsEnabled,
            previewEnabled: settings.windowGesturesPreviewEnabled,
            mappings: settings.windowGesturesMappings,
            excludedBundleIDs: settings.windowGesturesExcludedBundleIDs
        )
    }
}
