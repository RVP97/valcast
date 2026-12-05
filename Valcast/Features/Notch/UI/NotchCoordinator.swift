import AppKit
import SwiftUI

/// Owns the Notch Dynamic Island lifecycle, modules, monitors and zero-idle-CPU teardown.
@MainActor
@Observable
final class NotchCoordinator {
    let state = NotchState()
    let nowPlaying = NotchNowPlayingService()
    /// Assignable so ShelfCoordinator can replace the built-in self-contained drop tray.
    var dropTarget: any NotchDropTarget
    var onSafeZonesChanged: (([CGRect]) -> Void)?

    @ObservationIgnored private let defaultDropTray = NotchDropTrayStore()
    @ObservationIgnored private let batteryMonitor = NotchBatteryMonitor()
    @ObservationIgnored private let volumeMonitor = NotchVolumeMonitor()
    @ObservationIgnored private let screenMonitor = NotchScreenMonitor()
    @ObservationIgnored private let dragMonitor = NotchDragMonitor()
    @ObservationIgnored private lazy var windowController = NotchWindowController(coordinator: self)

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private unowned let core: AppCore

    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var customModules: [any NotchModule] = []
    @ObservationIgnored private var activityQueue = NotchActivityQueue()

    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var collapseTask: Task<Void, Never>?
    @ObservationIgnored private var hudTask: Task<Void, Never>?
    @ObservationIgnored private var observationGeneration = 0
    @ObservationIgnored private var outsideClickMonitor: Any?

    init(settings: AppSettings, appIndex: AppIndex, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.core = core
        self.dropTarget = defaultDropTray
    }

    var isShelfEnabled: Bool { settings.shelfEnabled }
    var calendarStore: CalendarStore { core.calendarStore }
    var calendarCoordinator: CalendarCoordinator { core.calendarCoordinator }
    var keepAwakeCoordinator: KeepAwakeCoordinator { core.keepAwakeCoordinator }
    var timerCoordinator: TimerCoordinator { core.timerCoordinator }

    var modules: [any NotchModule] {
        builtInModules() + customModules
    }

    func registerModule(_ module: any NotchModule) {
        customModules.removeAll { $0.id == module.id }
        customModules.append(module)
        if isRunning { recomputePresentation() }
    }

    /// Active notch safe zones in AX coordinates (+Y down) so Window Gestures stay clear.
    var safeZoneRectsAX: [CGRect] {
        guard isRunning else { return [] }
        let geometry = AXGeometry(screens: NSScreen.screens)
        return windowController.activeDisplayIDs.compactMap { displayID in
            guard let metrics = windowController.metrics(for: displayID) else { return nil }
            let appKitRect = NotchGeometry.safeZoneRect(
                on: metrics,
                nonNotchStyle: settings.notchNonNotchStyle,
                expanded: state.expandedDisplayID == displayID,
                isDraggingFiles: state.isDraggingFiles)
            return CGRect(
                x: appKitRect.minX,
                y: geometry.anchorHeight - appKitRect.maxY,
                width: appKitRect.width,
                height: appKitRect.height)
        }
    }

    private func topDragBarriersAX() -> [NotchGeometry.DragTopBarrier] {
        guard isRunning else { return [] }
        let geometry = AXGeometry(screens: NSScreen.screens)
        return windowController.activeDisplayIDs.compactMap { displayID in
            guard let metrics = windowController.metrics(for: displayID) else { return nil }
            let expanded = NotchGeometry.expandedFrame(
                on: metrics, nonNotchStyle: settings.notchNonNotchStyle)
            let screenTopY = geometry.anchorHeight - metrics.frame.maxY
            return NotchGeometry.DragTopBarrier(
                minX: expanded.minX - 80,
                maxX: expanded.maxX + 80,
                screenTopY: screenTopY,
                clampY: screenTopY + NotchGeometry.dragTopBarrierClampY(for: metrics))
        }
    }

    private func notifySafeZonesChanged() {
        dragMonitor.updateBarriers(topDragBarriersAX())
        onSafeZonesChanged?(safeZoneRectsAX)
    }

    // MARK: - Lifecycle

    func applyEnabled() {
        appIndex.setCommandsVisible([.openNotch], settings.notchEnabled)
        if settings.notchEnabled {
            start()
        } else {
            stop()
        }
    }

    func applySettings() {
        guard isRunning else { return }
        reconcileOptionalMonitors()
        windowController.reconcile(
            mode: settings.notchScreenMode,
            nonNotchStyle: settings.notchNonNotchStyle,
            allowsFullScreen: settings.notchShowInFullScreen)
        recomputePresentation()
        notifySafeZonesChanged()
    }

    func prepareForTermination() {
        stop()
    }

    private func start() {
        guard !isRunning else {
            applySettings()
            return
        }
        isRunning = true

        nowPlaying.onTrackChange = { [weak self] _ in
            self?.recomputePresentation()
        }
        batteryMonitor.onChange = { [weak self] status, connectionChanged in
            guard let self else { return }
            self.state.batteryStatus = status
            if connectionChanged {
                self.enqueueTransientHUD(
                    .battery(
                        percentage: status.percentage,
                        isCharging: status.isCharging,
                        isPluggedIn: status.isPluggedIn))
            }
            self.recomputePresentation()
        }
        volumeMonitor.onChange = { [weak self] level, isMuted in
            self?.enqueueTransientHUD(.volume(level: level, isMuted: isMuted))
        }
        screenMonitor.onTopologyChange = { [weak self] in
            guard let self, self.isRunning else { return }
            self.collapse(immediate: true)
            self.windowController.reconcile(
                mode: self.settings.notchScreenMode,
                nonNotchStyle: self.settings.notchNonNotchStyle,
                allowsFullScreen: self.settings.notchShowInFullScreen)
            self.notifySafeZonesChanged()
        }
        screenMonitor.onSpaceOrAppChange = { [weak self] in
            guard let self, self.isRunning else { return }
            self.windowController.updateFullScreenVisibility(
                allowsFullScreen: self.settings.notchShowInFullScreen,
                nonNotchStyle: self.settings.notchNonNotchStyle)
        }
        screenMonitor.onSleep = { [weak self] in
            self?.collapse(immediate: true)
        }
        screenMonitor.onWake = { [weak self] in
            guard let self, self.isRunning else { return }
            self.windowController.reconcile(
                mode: self.settings.notchScreenMode,
                nonNotchStyle: self.settings.notchNonNotchStyle,
                allowsFullScreen: self.settings.notchShowInFullScreen)
            self.recomputePresentation()
            self.notifySafeZonesChanged()
        }
        dragMonitor.onFileDragMove = { [weak self] point in
            self?.handleGlobalFileDrag(at: point)
        }
        dragMonitor.onFileDragEnd = { [weak self] in
            self?.handleGlobalFileDragEnd()
        }

        screenMonitor.start()
        dragMonitor.start()
        reconcileOptionalMonitors()
        observationGeneration += 1
        trackExternalState(generation: observationGeneration)
        windowController.reconcile(
            mode: settings.notchScreenMode,
            nonNotchStyle: settings.notchNonNotchStyle,
            allowsFullScreen: settings.notchShowInFullScreen)
        recomputePresentation()
        notifySafeZonesChanged()
    }

    private func stop() {
        guard isRunning else { return }
        isRunning = false

        hoverTask?.cancel()
        hoverTask = nil
        collapseTask?.cancel()
        collapseTask = nil
        hudTask?.cancel()
        hudTask = nil
        observationGeneration += 1
        removeOutsideClickMonitor()
        state.hoveredDisplayID = nil

        nowPlaying.stop()
        batteryMonitor.stop()
        volumeMonitor.stop()
        screenMonitor.stop()
        dragMonitor.stop()

        activityQueue.clear()
        NotchDropThumbnailCache.purge()
        state.expandedDisplayID = nil
        state.isDraggingFiles = false
        state.isDropTargeted = false
        state.closedPresentation = .idle
        windowController.teardown()
        notifySafeZonesChanged()
    }

    // MARK: - User Actions & Commands

    func toggleEnabled() {
        settings.notchEnabled.toggle()
    }

    func toggleExpanded() {
        guard settings.notchEnabled else {
            settings.notchEnabled = true
            return
        }
        if state.expandedDisplayID != nil {
            collapse(immediate: false)
        } else if let target = windowController.preferredDisplayID(near: NSEvent.mouseLocation) {
            expand(on: target, haptic: true)
        }
    }

    func expand(on displayID: CGDirectDisplayID, module: NotchModuleID? = nil, haptic: Bool) {
        guard isRunning else { return }
        hoverTask?.cancel()
        hoverTask = nil
        collapseTask?.cancel()
        collapseTask = nil

        if let module {
            state.selectedModuleID = module.rawValue
        }
        let wasExpanded = state.expandedDisplayID == displayID
        state.expandedDisplayID = displayID
        windowController.updateFrames(nonNotchStyle: settings.notchNonNotchStyle)
        notifySafeZonesChanged()
        if !wasExpanded, haptic, settings.notchHapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        installOutsideClickMonitor()

        // Wait past the open spring's peak so IOKit/EventKit refreshes never hitch animation frames.
        let activeModule = state.selectedModuleID
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard let self, self.isRunning, self.state.expandedDisplayID == displayID else { return }
            self.reconcileOptionalMonitors()
            self.nowPlaying.setExpanded(true)
            self.onModuleBecameVisible(activeModule)
        }
    }

    func collapse(immediate: Bool) {
        hoverTask?.cancel()
        hoverTask = nil
        collapseTask?.cancel()
        collapseTask = nil
        removeOutsideClickMonitor()
        guard state.expandedDisplayID != nil else { return }
        state.hoveredDisplayID = nil
        state.expandedDisplayID = nil
        state.isDropTargeted = false
        windowController.updateFrames(
            nonNotchStyle: settings.notchNonNotchStyle, immediate: immediate)
        notifySafeZonesChanged()
        if immediate {
            nowPlaying.setExpanded(false)
            reconcileOptionalMonitors()
        } else {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(260))
                guard let self, self.isRunning, self.state.expandedDisplayID == nil else { return }
                self.nowPlaying.setExpanded(false)
                self.reconcileOptionalMonitors()
            }
        }
    }

    func selectModule(id: String) {
        state.selectedModuleID = id
        reconcileOptionalMonitors()
        onModuleBecameVisible(id)
    }

    func sendTrayToShelf() {
        guard settings.shelfEnabled else { return }
        let urls = dropTarget.items.map(\.url)
        guard !urls.isEmpty else { return }
        if settings.notchHapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        core.shelfCoordinator.addToFrontmostShelf(urls: urls)
    }

    func sendItemToShelf(_ item: NotchDropItem) {
        guard settings.shelfEnabled else { return }
        if settings.notchHapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        core.shelfCoordinator.addToFrontmostShelf(urls: [item.url])
    }

    func toggleKeepAwakeFromNotch() {
        core.keepAwakeCoordinator.toggle()
        if settings.notchHapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func openSettings() {
        collapse(immediate: false)
        core.settingsCoordinator.showSettings(tab: .notch)
    }

    func notifyTimerFinished(title: String) {
        guard isRunning else { return }
        enqueueTransientHUD(.timerFinished(title: title))
    }

    // MARK: - Pointer & Drag Callbacks

    func handleMouseEntered(displayID: CGDirectDisplayID) {
        guard isRunning else { return }
        collapseTask?.cancel()
        collapseTask = nil
        guard state.expandedDisplayID == nil else { return }
        setHovered(displayID)
        guard settings.notchOpenOnHover else { return }
        hoverTask?.cancel()
        let delay = settings.notchHoverDelay.seconds
        let prewarmAt = min(0.12, delay / 2)
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(prewarmAt))
            guard !Task.isCancelled, let self, self.isRunning, self.state.expandedDisplayID == nil
            else { return }
            // Main-thread loads wait out the swell's first frames yet finish before the open.
            self.onModuleBecameVisible(self.state.selectedModuleID)
            try? await Task.sleep(for: .seconds(delay - prewarmAt))
            guard !Task.isCancelled, self.isRunning, self.state.expandedDisplayID == nil
            else { return }
            self.expand(on: displayID, haptic: true)
        }
    }

    func handleMouseExited(displayID: CGDirectDisplayID) {
        hoverTask?.cancel()
        hoverTask = nil
        if state.hoveredDisplayID == displayID { setHovered(nil) }
        guard isRunning, state.expandedDisplayID == displayID, !state.isDraggingFiles else { return }
        scheduleCollapseIfPointerLeft(displayID: displayID)
    }

    func handleDirectDragEntered(displayID: CGDirectDisplayID) {
        guard isRunning else { return }
        dragMonitor.noteDirectDragActive(true)
        state.isDraggingFiles = true
        state.isDropTargeted = true
        expand(on: displayID, module: dropTargetModule(for: displayID), haptic: true)
    }

    func handleDirectDragExited() {
        state.isDropTargeted = false
    }

    func handleFilesDropped(_ urls: [URL], on displayID: CGDirectDisplayID) {
        guard isRunning, !urls.isEmpty else { return }
        dropTarget.accept(urls: urls)
        dragMonitor.noteDirectDragActive(false)
        state.isDraggingFiles = false
        state.isDropTargeted = false
        expand(on: displayID, module: dropTargetModule(for: displayID), haptic: true)
        recomputePresentation()
    }

    private func dropTargetModule(for displayID: CGDirectDisplayID) -> NotchModuleID? {
        if state.expandedDisplayID == displayID,
            state.selectedModuleID == NotchModuleID.home.rawValue
        {
            return nil
        }
        return .dropTray
    }

    private func handleGlobalFileDrag(at point: NSPoint) {
        guard isRunning else { return }
        if !state.isDraggingFiles {
            state.isDraggingFiles = true
            recomputePresentation()
            notifySafeZonesChanged()
        }
        for displayID in windowController.activeDisplayIDs {
            guard let metrics = windowController.metrics(for: displayID) else { continue }
            let zone = NotchGeometry.dragActivationRect(
                on: metrics, nonNotchStyle: settings.notchNonNotchStyle)
            if zone.contains(point) {
                expand(
                    on: displayID,
                    module: dropTargetModule(for: displayID),
                    haptic: state.expandedDisplayID != displayID)
                return
            }
        }
    }

    private func handleGlobalFileDragEnd() {
        guard state.isDraggingFiles else { return }
        state.isDraggingFiles = false
        state.isDropTargeted = false
        recomputePresentation()
        notifySafeZonesChanged()
        if let expandedID = state.expandedDisplayID {
            scheduleCollapseIfPointerLeft(displayID: expandedID)
        }
    }

    private func setHovered(_ displayID: CGDirectDisplayID?) {
        guard state.hoveredDisplayID != displayID else { return }
        state.hoveredDisplayID = displayID
        windowController.updateFrames(nonNotchStyle: settings.notchNonNotchStyle)
    }

    private func scheduleCollapseIfPointerLeft(displayID: CGDirectDisplayID) {
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled, let self, self.isRunning,
                self.state.expandedDisplayID == displayID,
                !self.state.isDraggingFiles
            else { return }
            if let metrics = self.windowController.metrics(for: displayID) {
                let keepRect = NotchGeometry.hoverKeepOpenRect(
                    on: metrics, nonNotchStyle: self.settings.notchNonNotchStyle)
                if keepRect.contains(NSEvent.mouseLocation) { return }
            }
            self.collapse(immediate: false)
        }
    }

    private func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let displayID = self.state.expandedDisplayID,
                    let metrics = self.windowController.metrics(for: displayID)
                else { return }
                let keepRect = NotchGeometry.hoverKeepOpenRect(
                    on: metrics, nonNotchStyle: self.settings.notchNonNotchStyle)
                if !keepRect.contains(NSEvent.mouseLocation) {
                    self.collapse(immediate: false)
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    // MARK: - Activity Queue & Selective Monitors

    private var activityFilter: NotchActivityFilter {
        NotchActivityFilter(
            showsNowPlaying: settings.notchShowsNowPlaying,
            showsTimers: settings.notchShowsTimers,
            showsKeepAwake: settings.notchShowsKeepAwake,
            showsCharging: settings.notchShowsCharging,
            showsVolumeHUD: settings.notchShowsVolumeHUD,
            showsBatteryHUD: settings.notchShowsBatteryHUD,
            showsTimerFinishedHUD: settings.notchShowsTimerFinishedHUD)
    }

    private func enqueueTransientHUD(_ hud: NotchTransientHUD) {
        guard isRunning else { return }
        activityQueue.enqueue(hud, now: .now, filter: activityFilter)
        recomputePresentation()
        scheduleHUDExpiration()
    }

    private func scheduleHUDExpiration() {
        hudTask?.cancel()
        guard let nextDate = activityQueue.nextExpiration(after: .now) else {
            hudTask = nil
            return
        }
        hudTask = Task { [weak self] in
            let wait = max(0.05, nextDate.timeIntervalSinceNow)
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.activityQueue.expire(at: .now)
            self.recomputePresentation()
            self.scheduleHUDExpiration()
        }
    }

    private func recomputePresentation() {
        guard isRunning else { return }
        let now = Date()
        activityQueue.expire(at: now)
        let activities = modules.compactMap(\.liveActivity)
        let next = activityQueue.presentation(
            liveActivities: activities,
            isDraggingFiles: state.isDraggingFiles,
            filter: activityFilter,
            now: now)
        guard next != state.closedPresentation else { return }
        state.closedPresentation = next
        if state.expandedDisplayID == nil {
            windowController.updateFrames(nonNotchStyle: settings.notchNonNotchStyle)
        }
    }

    private func reconcileOptionalMonitors() {
        guard isRunning else { return }
        let expanded = state.expandedDisplayID != nil

        if settings.notchShowsVolumeHUD {
            volumeMonitor.start()
        } else {
            volumeMonitor.stop()
        }

        let needsBatteryInUI =
            expanded
            && (state.selectedModuleID == NotchModuleID.battery.rawValue
                || state.selectedModuleID == NotchModuleID.home.rawValue)
        if settings.notchShowsCharging || settings.notchShowsBatteryHUD || needsBatteryInUI {
            batteryMonitor.start()
            state.batteryStatus = batteryMonitor.status
        } else {
            batteryMonitor.stop()
        }

        if settings.notchShowsNowPlaying || expanded {
            nowPlaying.start()
        } else {
            nowPlaying.stop()
        }
    }

    private func onModuleBecameVisible(_ moduleID: String) {
        switch moduleID {
        case NotchModuleID.home.rawValue:
            if core.calendarStore.access == .granted {
                core.calendarStore.reloadIfStale(now: .now)
            }
            state.batteryStatus = batteryMonitor.readNow()
        case NotchModuleID.calendar.rawValue:
            if core.calendarStore.access == .granted {
                core.calendarStore.reloadIfStale(now: .now)
            }
        case NotchModuleID.battery.rawValue:
            state.batteryStatus = batteryMonitor.readNow()
        default:
            break
        }
    }

    /// Recomputes live activities when Keep Awake or Timers change, without any polling timer.
    private func trackExternalState(generation: Int) {
        guard isRunning, observationGeneration == generation else { return }
        withObservationTracking {
            _ = core.keepAwakeCoordinator.session.isActive
            _ = core.keepAwakeCoordinator.session.end
            _ = core.timerCoordinator.store.timers
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isRunning, self.observationGeneration == generation else {
                    return
                }
                self.trackExternalState(generation: generation)
                self.recomputePresentation()
            }
        }
    }

    private func builtInModules() -> [any NotchModule] {
        [
            BuiltInNotchModule(
                id: .home,
                title: String(localized: "Home"),
                systemImage: "square.grid.2x2.fill",
                page: { [weak self] in
                    if let self { NotchHomeDashboardView(coordinator: self) }
                }),
            BuiltInNotchModule(
                id: .nowPlaying,
                title: String(localized: "Media"),
                systemImage: "music.note",
                hasActiveBadge: { [weak self] in self?.nowPlaying.track?.isPlaying == true },
                liveActivity: { [weak self] in
                    guard let track = self?.nowPlaying.track, track.isPlaying else { return nil }
                    return .nowPlaying(
                        title: track.title, artist: track.artist, isPlaying: track.isPlaying)
                },
                page: { [weak self] in
                    if let self { NotchNowPlayingView(service: self.nowPlaying) }
                }),
            BuiltInNotchModule(
                id: .calendar,
                title: String(localized: "Calendar"),
                systemImage: "calendar",
                page: { [weak self] in
                    if let self {
                        NotchCalendarView(
                            store: self.core.calendarStore,
                            coordinator: self.core.calendarCoordinator)
                    }
                }),
            BuiltInNotchModule(
                id: .timers,
                title: String(localized: "Timers"),
                systemImage: "timer",
                hasActiveBadge: { [weak self] in
                    self?.core.timerCoordinator.store.timers.contains(where: { !$0.isPaused })
                        == true
                },
                liveActivity: { [weak self] in
                    guard let timers = self?.core.timerCoordinator.store.timers else { return nil }
                    let running = TimerOrder.sorted(timers, at: .now).first { !$0.isPaused }
                    guard let running, let endDate = running.endDate else { return nil }
                    return .timer(
                        id: running.id, label: running.label, endDate: endDate,
                        duration: running.duration)
                },
                page: { [weak self] in
                    if let self { NotchTimersView(coordinator: self.core.timerCoordinator) }
                }),
            BuiltInNotchModule(
                id: .keepAwake,
                title: String(localized: "Keep Awake"),
                systemImage: "cup.and.heat.waves.fill",
                hasActiveBadge: { [weak self] in
                    self?.core.keepAwakeCoordinator.session.isActive == true
                },
                liveActivity: { [weak self] in
                    guard let session = self?.core.keepAwakeCoordinator.session, session.isActive
                    else { return nil }
                    return .keepAwake(end: session.end)
                },
                page: { [weak self] in
                    if let self { NotchKeepAwakeView(coordinator: self.core.keepAwakeCoordinator) }
                }),
            BuiltInNotchModule(
                id: .battery,
                title: String(localized: "Battery"),
                systemImage: "battery.100percent",
                hasActiveBadge: { [weak self] in
                    self?.state.batteryStatus.isCharging == true
                },
                liveActivity: { [weak self] in
                    guard let status = self?.state.batteryStatus, status.hasBattery,
                        status.isCharging
                    else { return nil }
                    return .charging(percentage: status.percentage, isCharged: status.isCharged)
                },
                page: { [weak self] in
                    if let self { NotchBatteryView(status: self.state.batteryStatus) }
                }),
            BuiltInNotchModule(
                id: .dropTray,
                title: String(localized: "Tray"),
                systemImage: "tray.and.arrow.down.fill",
                hasActiveBadge: { [weak self] in !(self?.dropTarget.items.isEmpty ?? true) },
                page: { [weak self] in
                    if let self {
                        NotchDropTrayView(
                            target: self.dropTarget,
                            isDropTargeted: self.state.isDropTargeted,
                            isShelfEnabled: self.settings.shelfEnabled,
                            onSendToShelf: { [weak self] in self?.sendTrayToShelf() },
                            onSendItemToShelf: { [weak self] item in self?.sendItemToShelf(item) })
                    }
                })
        ]
    }
}
