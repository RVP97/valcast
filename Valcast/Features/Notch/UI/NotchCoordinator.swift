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
    private(set) var microphoneSession: NotchCallSession?
    private(set) var microphoneApp: NotchMicrophoneApp?

    @ObservationIgnored private let defaultDropTray = NotchDropTrayStore()
    @ObservationIgnored private let batteryMonitor = NotchBatteryMonitor()
    @ObservationIgnored private let volumeMonitor = NotchVolumeMonitor()
    @ObservationIgnored private let screenMonitor = NotchScreenMonitor()
    @ObservationIgnored private let dragMonitor = NotchDragMonitor()
    @ObservationIgnored private let microphoneMonitor = NotchMicrophoneMonitor()
    @ObservationIgnored private let arrivalWatcher = NotchFileArrivalWatcher()
    @ObservationIgnored private var callTracker = NotchCallTracker()
    @ObservationIgnored private var callGraceTask: Task<Void, Never>?
    @ObservationIgnored private var agentMoodTask: Task<Void, Never>?
    @ObservationIgnored private var recentArrivals: [URL] = []
    @ObservationIgnored private var displayControlStorage: NotchDisplayControlCoordinator?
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
    @ObservationIgnored private var expandedForAgentPrompt = false
    @ObservationIgnored private var appVolumeStorage: NotchAppVolumeCoordinator?
    @ObservationIgnored private var lyricsStorage: NotchLyricsStore?

    init(settings: AppSettings, appIndex: AppIndex, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.core = core
        self.dropTarget = defaultDropTray
    }

    var isShelfEnabled: Bool { settings.shelfEnabled }
    var islandMaterial: NotchIslandMaterial { settings.notchIslandMaterial }
    var homeLayout: NotchHomeLayout { settings.notchHomeLayout }
    var calendarStore: CalendarStore { core.calendarStore }
    var calendarCoordinator: CalendarCoordinator { core.calendarCoordinator }
    var keepAwakeCoordinator: KeepAwakeCoordinator { core.keepAwakeCoordinator }
    var timerCoordinator: TimerCoordinator { core.timerCoordinator }

    /// Built on first use, so a Notch with the mixer off never reads its levels file.
    var appVolume: NotchAppVolumeCoordinator {
        if let appVolumeStorage { return appVolumeStorage }
        let created = NotchAppVolumeCoordinator()
        appVolumeStorage = created
        return created
    }

    var lyricsStore: NotchLyricsStore {
        if let lyricsStorage { return lyricsStorage }
        let created = NotchLyricsStore()
        lyricsStorage = created
        return created
    }

    /// Built when the Displays page first shows, so DDC is never touched while it stays closed.
    var displayControl: NotchDisplayControlCoordinator {
        if let displayControlStorage { return displayControlStorage }
        let created = NotchDisplayControlCoordinator()
        displayControlStorage = created
        return created
    }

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
        reconcileArrivalWatcher()
        windowController.reconcile(
            mode: settings.notchScreenMode,
            nonNotchStyle: settings.notchNonNotchStyle,
            allowsFullScreen: settings.notchShowInFullScreen)
        recomputePresentation()
        scheduleAgentMoodChange()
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
        defaultDropTray.loadIfNeeded()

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
            self.displayControlStorage?.invalidate()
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
        microphoneMonitor.onChange = { [weak self] users in
            self?.microphoneUsersChanged(users)
        }
        arrivalWatcher.onArrival = { [weak self] arrival in
            self?.fileArrived(arrival)
        }

        screenMonitor.start()
        dragMonitor.start()
        reconcileOptionalMonitors()
        reconcileArrivalWatcher()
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
        agentMoodTask?.cancel()
        agentMoodTask = nil
        observationGeneration += 1
        removeOutsideClickMonitor()
        state.hoveredDisplayID = nil

        nowPlaying.stop()
        appVolumeStorage?.stop()
        batteryMonitor.stop()
        volumeMonitor.stop()
        screenMonitor.stop()
        dragMonitor.stop()
        microphoneMonitor.stop()
        arrivalWatcher.stop()
        resetMicrophone()
        recentArrivals = []
        displayControlStorage?.stop()
        displayControlStorage = nil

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
        expandedForAgentPrompt = false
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

    // MARK: - Microphone, Arrivals & Displays

    /// Valcast's own saves carry no screen-capture tag, so Screen Capture reports them here.
    func noteScreenshotSaved(_ url: URL) {
        guard isRunning, settings.notchShowsScreenshotsHUD else { return }
        fileArrived(NotchFileArrival(url: url, kind: .screenshot))
    }

    /// The file the closed notch is flashing, which a click opens and a drag carries out.
    var flashedFile: URL? {
        guard case .transient(.fileArrived(let arrival)) = state.closedPresentation else { return nil }
        return arrival.url
    }

    func handleClosedClick(on displayID: CGDirectDisplayID, modifiers: NSEvent.ModifierFlags) {
        guard let url = flashedFile else {
            expand(on: displayID, haptic: true)
            return
        }
        if modifiers.contains(.command) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url)
        }
        activityQueue.dismissCurrent(now: .now)
        recomputePresentation()
        scheduleHUDExpiration()
    }

    private func fileArrived(_ arrival: NotchFileArrival) {
        guard isRunning else { return }
        let url = arrival.url.standardizedFileURL
        guard !recentArrivals.contains(url) else { return }
        recentArrivals.append(url)
        if recentArrivals.count > 16 { recentArrivals.removeFirst() }
        dropTarget.accept(urls: [url])
        enqueueTransientHUD(.fileArrived(NotchFileArrival(url: url, kind: arrival.kind)))
    }

    private func reconcileArrivalWatcher() {
        guard isRunning else { return }
        var folders: [NotchFileArrivalWatcher.Folder] = []
        func add(_ url: URL, _ kind: NotchFileArrivalKind) {
            let url = url.standardizedFileURL
            if let index = folders.firstIndex(where: { $0.url == url }) {
                folders[index].kinds.insert(kind)
            } else {
                folders.append(NotchFileArrivalWatcher.Folder(url: url, kinds: [kind]))
            }
        }
        if settings.notchShowsDownloadsHUD {
            add(URL.downloadsDirectory, .download)
        }
        if settings.notchShowsScreenshotsHUD {
            let location = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
            add(
                NotchScreenshotLocation.resolve(
                    rawLocation: location, home: URL.homeDirectory,
                    isDirectory: { url in
                        var isDirectory: ObjCBool = false
                        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                            && isDirectory.boolValue
                    }),
                .screenshot)
        }
        arrivalWatcher.configure(folders)
    }

    private func microphoneUsersChanged(_ users: [String]) {
        guard isRunning else { return }
        callTracker.update(users: users, now: .now)
        refreshMicrophoneSession()
    }

    private func refreshMicrophoneSession() {
        let now = Date()
        callTracker.prune(now: now)
        let session = callTracker.current(now: now)
        if session?.appKey != microphoneSession?.appKey {
            microphoneApp = session.map { NotchMicrophoneApp.resolve($0.appKey) }
        }
        if session != microphoneSession { microphoneSession = session }
        recomputePresentation()
        callGraceTask?.cancel()
        callGraceTask = nil
        guard let expiry = callTracker.nextExpiry() else { return }
        callGraceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.05, expiry.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.refreshMicrophoneSession()
        }
    }

    private func resetMicrophone() {
        callGraceTask?.cancel()
        callGraceTask = nil
        callTracker = NotchCallTracker()
        microphoneSession = nil
        microphoneApp = nil
    }

    func notifyTimerFinished(title: String) {
        guard isRunning else { return }
        enqueueTransientHUD(.timerFinished(title: title))
    }

    // MARK: - AI Agents

    func agentsDidChange() {
        recomputePresentation()
        scheduleAgentMoodChange()
    }

    private var showsAgentFace: Bool { settings.notchAIAgentsEnabled && settings.notchShowsAgentFace }

    /// One sleep until a recent finish or failure stops counting, so a resting face never polls.
    private func scheduleAgentMoodChange() {
        agentMoodTask?.cancel()
        agentMoodTask = nil
        guard isRunning, showsAgentFace,
            let deadline = core.aiAgentsCoordinator.board.tally(now: .now).changesAt
        else { return }
        agentMoodTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.05, deadline.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.recomputePresentation()
            self.scheduleAgentMoodChange()
        }
    }

    private func agentsActivity() -> NotchLiveActivity? {
        let board = core.aiAgentsCoordinator.board
        guard showsAgentFace else {
            guard board.needsYouCount > 0 || board.workingCount > 0 else { return nil }
            return .agents(needsYou: board.needsYouCount, working: board.workingCount, mood: nil)
        }
        let tally = board.tally(now: .now)
        let mood = NotchAgentMood.resolve(
            sessions: tally.sessions, needsYou: tally.needsYou, working: tally.working,
            recentlyFailed: tally.recentlyFailed, recentlyDone: tally.recentlyDone)
        guard let mood else { return nil }
        return .agents(needsYou: tally.needsYou, working: tally.working, mood: mood)
    }

    // MARK: - Home

    /// What the Summary home page has to say, already limited and in page order.
    func homeTiles(now: Date) -> [NotchHomeTile] {
        var candidates: [NotchHomeTile] = []
        if settings.notchAIAgentsEnabled {
            let board = core.aiAgentsCoordinator.board
            if board.needsYouCount > 0 || board.workingCount > 0 {
                candidates.append(.agents(needsYou: board.needsYouCount, working: board.workingCount))
            }
        }
        if microphoneSession != nil { candidates.append(.microphone) }
        if nowPlaying.track != nil { candidates.append(.nowPlaying) }
        if core.timerCoordinator.store.timers.contains(where: { !$0.isPaused }) {
            candidates.append(.timer)
        }
        if homeEvent(now: now) != nil { candidates.append(.calendar) }
        if homeArrival(now: now) != nil { candidates.append(.arrival) }
        if core.keepAwakeCoordinator.session.isActive { candidates.append(.keepAwake) }
        if state.batteryStatus.hasBattery, state.batteryStatus.isCharging { candidates.append(.charging) }
        return NotchHomeTiles.arrange(candidates, moduleOrder: modules.map(\.id))
    }

    func homeEvent(now: Date) -> MeetingEvent? {
        guard core.calendarStore.access == .granted else { return nil }
        return UpcomingWindow.agenda(from: core.calendarStore.events, now: now).first {
            NotchHomeTiles.isEventWorthShowing(start: $0.start, end: $0.end, isAllDay: $0.isAllDay, now: now)
        }
    }

    func homeArrival(now: Date) -> NotchDropItem? {
        dropTarget.items.max { $0.addedAt < $1.addedAt }
            .flatMap { NotchHomeTiles.isRecentArrival(addedAt: $0.addedAt, now: now) ? $0 : nil }
    }

    /// Opens on the Agents page without activating Valcast, so the terminal keeps its focus.
    func presentAgentPrompt() {
        guard isRunning else { return }
        if state.expandedDisplayID != nil {
            if state.selectedModuleID != NotchModuleID.agents.rawValue {
                selectModule(id: NotchModuleID.agents.rawValue)
            }
            return
        }
        guard let target = windowController.preferredDisplayID(near: NSEvent.mouseLocation) else {
            return
        }
        expandedForAgentPrompt = true
        expand(on: target, module: .agents, haptic: true)
    }

    /// Closes what a prompt opened, unless the pointer has since moved into the island.
    func agentPromptsCleared() {
        guard expandedForAgentPrompt else { return }
        expandedForAgentPrompt = false
        guard let displayID = state.expandedDisplayID,
            let metrics = windowController.metrics(for: displayID)
        else { return }
        let keepRect = NotchGeometry.hoverKeepOpenRect(
            on: metrics, nonNotchStyle: settings.notchNonNotchStyle)
        if !keepRect.contains(NSEvent.mouseLocation) { collapse(immediate: false) }
    }

    func collapseAfterAgentAction() {
        expandedForAgentPrompt = false
        collapse(immediate: false)
    }

    func notifyAgentFinished(project: String, duration: TimeInterval?, diff: AgentDiffStat?) {
        guard isRunning else { return }
        enqueueTransientHUD(
            .agentFinished(
                AgentFinishedBanner(
                    project: project, duration: duration,
                    insertions: diff?.insertions, deletions: diff?.deletions)))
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
            state.selectedModuleID == NotchModuleID.home.rawValue,
            settings.notchHomeLayout == .dashboard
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
            showsTimerFinishedHUD: settings.notchShowsTimerFinishedHUD,
            showsMicrophone: settings.notchShowsMicrophone,
            showsDownloadsHUD: settings.notchShowsDownloadsHUD,
            showsScreenshotsHUD: settings.notchShowsScreenshotsHUD)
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

        if settings.notchShowsMicrophone {
            microphoneMonitor.start()
        } else if microphoneSession != nil || !callTracker.isEmpty {
            microphoneMonitor.stop()
            resetMicrophone()
            recomputePresentation()
        } else {
            microphoneMonitor.stop()
        }

        if !settings.notchDisplayControlEnabled {
            displayControlStorage?.stop()
            displayControlStorage = nil
        }

        // Saved levels keep discovery alive while closed, so an app re-gets its level when it plays.
        if settings.notchVolumeMixerEnabled {
            appVolume.update(
                isEnabled: true,
                isPageVisible: expanded && state.selectedModuleID == NotchModuleID.volume.rawValue)
        } else {
            appVolumeStorage?.stop()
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
        case NotchModuleID.displays.rawValue where settings.notchDisplayControlEnabled:
            displayControl.pageBecameVisible()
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
        var modules = alwaysOnModules()
        if settings.notchVolumeMixerEnabled,
            let media = modules.firstIndex(where: { $0.id == NotchModuleID.nowPlaying.rawValue })
        {
            modules.insert(volumeModule(), at: media + 1)
        }
        if settings.notchShowsMicrophone, let session = microphoneSession {
            modules.insert(microphoneModule(session), at: min(1, modules.count))
        }
        if settings.notchDisplayControlEnabled,
            let tray = modules.firstIndex(where: { $0.id == NotchModuleID.dropTray.rawValue })
        {
            modules.insert(displaysModule(), at: tray)
        }
        guard settings.notchAIAgentsEnabled else { return modules }
        return modules + [agentsModule()]
    }

    private func volumeModule() -> any NotchModule {
        BuiltInNotchModule(
            id: .volume,
            title: String(localized: "Sound"),
            systemImage: "speaker.wave.2.fill",
            hasActiveBadge: { [weak self] in self?.appVolumeStorage?.hasOverrides == true },
            page: { [weak self] in
                if let self { NotchVolumeMixerView(coordinator: self.appVolume) }
            })
    }

    private func microphoneModule(_ session: NotchCallSession) -> any NotchModule {
        BuiltInNotchModule(
            id: .microphone,
            title: String(localized: "Microphone"),
            systemImage: "mic.fill",
            hasActiveBadge: { true },
            liveActivity: { .microphone(session) },
            page: { [weak self] in
                if let self {
                    NotchMicrophoneView(
                        session: session,
                        app: self.microphoneApp ?? NotchMicrophoneApp.resolve(session.appKey))
                }
            })
    }

    private func displaysModule() -> any NotchModule {
        BuiltInNotchModule(
            id: .displays,
            title: String(localized: "Displays"),
            systemImage: "display.2",
            page: { [weak self] in
                if let self { NotchDisplaysView(coordinator: self.displayControl) }
            })
    }

    private func agentsModule() -> any NotchModule {
        BuiltInNotchModule(
            id: .agents,
            title: String(localized: "Agents"),
            systemImage: "sparkles",
            hasActiveBadge: { [weak self] in
                (self?.core.aiAgentsCoordinator.board.needsYouCount ?? 0) > 0
            },
            liveActivity: { [weak self] in self?.agentsActivity() },
            page: { [weak self] in
                if let self { NotchAgentsView(coordinator: self.core.aiAgentsCoordinator) }
            })
    }

    private func alwaysOnModules() -> [any NotchModule] {
        [
            BuiltInNotchModule(
                id: .home,
                title: String(localized: "Home"),
                systemImage: "square.grid.2x2.fill",
                page: { [weak self] in
                    if let self {
                        switch self.settings.notchHomeLayout {
                        case .summary: NotchHomeSummaryView(coordinator: self)
                        case .dashboard: NotchHomeDashboardView(coordinator: self)
                        }
                    }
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
                    if let self {
                        NotchNowPlayingView(
                            service: self.nowPlaying,
                            lyrics: self.settings.notchLyricsEnabled ? self.lyricsStore : nil,
                            state: self.state)
                    }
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
