import AppKit
import Observation

/// Owns the Menu Bar Manager lifecycle, dividers, triggers, floating panel, and item search.
@MainActor
@Observable
final class MenuBarCoordinator {
    let searchSession = MenuBarSearchSession()
    private(set) var layoutItems: [MenuBarLayoutItem] = []
    private(set) var isArrangingLayout = false
    private(set) var isRevealedState = false

    private let settings: AppSettings
    private let appIndex: AppIndex
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    @ObservationIgnored private let statusItems = MenuBarStatusItemsController()
    @ObservationIgnored private let eventMonitor = MenuBarEventMonitor()
    @ObservationIgnored private let panelController = MenuBarPanelController()

    @ObservationIgnored private var machine = MenuBarVisibilityMachine()
    @ObservationIgnored private var rehideTask: Task<Void, Never>?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var panelCaptureTask: Task<Void, Never>?
    @ObservationIgnored private var forwardTask: Task<Void, Never>?
    @ObservationIgnored private var layoutTask: Task<Void, Never>?

    @ObservationIgnored private var hoverEnteredAt: Date?
    @ObservationIgnored private var lastScrollTriggerAt: Date?
    @ObservationIgnored private var lastActivityAt = Date.now
    @ObservationIgnored private var cachedScannedItems: [MenuBarItem] = []
    @ObservationIgnored private var isMouseInMenuBar = false
    @ObservationIgnored private var isMouseInPanel = false
    @ObservationIgnored private var isContextMenuOpen = false
    @ObservationIgnored private var isCommandDragging = false
    @ObservationIgnored private var isForwardingClick = false
    @ObservationIgnored private var didNotifyPanelFallback = false

    init(
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core

        statusItems.onToggle = { [weak self] optionPressed in
            self?.toggleHidden(optionPressed: optionPressed)
        }
        statusItems.onShowAlwaysHidden = { [weak self] in
            self?.showAlwaysHidden()
        }
        statusItems.onSearchItems = { [weak self] in
            self?.showSearch()
        }
        statusItems.onOpenSettings = { [weak self] in
            self?.core.settingsCoordinator.showSettings(tab: .menuBar)
        }
        statusItems.onEmptyBarClick = { [weak self] in
            guard let self, settings.menuBarEnabled, settings.menuBarShowOnClick,
                !machine.state.isRevealed
            else { return }
            let transition = machine.triggerReveal()
            applyTransition(transition)
        }

        panelController.onActivate = { [weak self] item, rightClick in
            self?.activate(item, rightClick: rightClick)
        }
        panelController.onMoveItem = { [weak self] item, section in
            self?.collapse()
            self?.moveLayoutItem(id: item.id, to: section)
        }
        panelController.onHoverChanged = { [weak self] hovered in
            self?.handlePanelHoverChanged(hovered)
        }
        panelController.onContextMenuOpenChanged = { [weak self] isOpen in
            guard let self else { return }
            self.isContextMenuOpen = isOpen
            self.lastActivityAt = .now
            if isOpen {
                self.cancelRehideTask()
            } else if self.machine.state.isRevealed {
                self.scheduleRehideCheck()
            }
        }
        panelController.onSearch = { [weak self] in
            self?.collapse()
            self?.showSearch()
        }
        panelController.onOpenSettings = { [weak self] in
            self?.collapse()
            self?.core.settingsCoordinator.showSettings(tab: .menuBar)
        }
        panelController.onHidePanel = { [weak self] in
            self?.collapse()
        }

        eventMonitor.onMouseMoved = { [weak self] location, modifiers in
            self?.handleMouseMoved(at: location, modifiers: modifiers)
        }
        eventMonitor.onMouseDown = { [weak self] location, isRight, modifiers in
            self?.handleMouseDown(at: location, isRight: isRight, modifiers: modifiers)
        }
        eventMonitor.onScroll = { [weak self] location, deltaX, deltaY in
            self?.handleScroll(at: location, deltaX: deltaX, deltaY: deltaY)
        }
        eventMonitor.onEscapeKey = { [weak self] in
            self?.collapse()
        }
        eventMonitor.onModifiersChanged = { [weak self] modifiers in
            guard let self else { return }
            isCommandDragging = modifiers.contains(.command)
            if isCommandDragging {
                lastActivityAt = .now
                cancelRehideTask()
            } else if machine.state.isRevealed {
                scheduleRehideCheck()
            }
        }
    }

    // MARK: - Lifecycle

    /// Zero status items, monitors, timers, or scans stay alive while disabled.
    func applyEnabled() {
        let enabled = settings.menuBarEnabled
        appIndex.setCommandsVisible(
            [.toggleHiddenMenuBarItems, .showAlwaysHiddenMenuBarItems, .searchMenuBarIcons],
            enabled)

        guard enabled else {
            tearDown()
            if core.palette.mode == .menuBarItems {
                core.palette.prepare(mode: .launcher)
            }
            return
        }

        didNotifyPanelFallback = false
        syncMachineConfiguration()
        statusItems.install(
            toggleIcon: settings.menuBarToggleIcon,
            alwaysHiddenEnabled: settings.menuBarAlwaysHiddenEnabled,
            isExpanded: machine.state.isRevealed)
        updateEventMonitors()
        // macOS 27 MenuBarAgent assigns status item frames asynchronously after install.
        layoutTask?.cancel()
        layoutTask = Task { [weak self] in
            for delayMs in [20, 200, 600] {
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard let self, !Task.isCancelled, settings.menuBarEnabled else { return }
                applyDividerLengths()
                let frames = statusItems.dividerFramesInQuartz()
                let scanned = await MenuBarItemScanner.scanAsync(
                    dividerWindowIDs: statusItems.dividerWindowIDs,
                    dividerFrames: frames)
                guard !Task.isCancelled, settings.menuBarEnabled else { return }
                cachedScannedItems = scanned
                layoutItems = Self.makeLayoutItems(from: scanned)
                if let toggle = frames.toggle, let hidden = frames.hiddenDivider,
                    toggle.minX > 0, hidden.minX < toggle.minX
                {
                    return
                }
            }
        }
    }

    func mainAppStatus() -> MainAppStatus.MenuBar {
        MainAppStatus.MenuBar(
            items: layoutItems,
            isArranging: isArrangingLayout,
            isRevealed: isRevealedState)
    }

    func refreshLayoutSnapshot() {
        guard settings.menuBarEnabled, !isArrangingLayout else { return }
        layoutTask?.cancel()
        layoutTask = Task { [weak self] in
            guard let self else { return }
            let scanned = await MenuBarItemScanner.scanAsync(
                dividerWindowIDs: statusItems.dividerWindowIDs,
                dividerFrames: statusItems.dividerFramesInQuartz())
            guard !Task.isCancelled, settings.menuBarEnabled else { return }
            cachedScannedItems = scanned
            layoutItems = Self.makeLayoutItems(from: scanned)
        }
    }

    /// Moves a menu bar icon into `targetSection` using native ⌘-drag and refreshes the board.
    func moveLayoutItem(id: String, to targetSection: MenuBarSection) {
        guard settings.menuBarEnabled, !isArrangingLayout else { return }
        guard Permissions.isAccessibilityTrusted() else {
            Permissions.ensureAccessibility()
            core.showMessage(
                String(localized: "Accessibility access is needed to arrange menu bar icons"),
                tone: .danger)
            return
        }
        if targetSection == .alwaysHidden, !settings.menuBarAlwaysHiddenEnabled {
            return
        }

        layoutTask?.cancel()
        layoutTask = Task { [weak self] in
            guard let self else { return }
            isArrangingLayout = true
            isForwardingClick = true
            defer {
                isArrangingLayout = false
                isForwardingClick = false
                lastActivityAt = .now
                if machine.state.isRevealed { scheduleRehideCheck() }
            }

            let wasCollapsed = !machine.state.isRevealed
            hidePanel()
            statusItems.applyLengths(
                MenuBarDividerLengths(
                    hidden: MenuBarDividerLengths.expanded,
                    alwaysHidden: MenuBarDividerLengths.expanded))
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, settings.menuBarEnabled else { return }

            let dividerFrames = statusItems.dividerFramesInQuartz()
            let scanned = await MenuBarItemScanner.scanAsync(
                dividerWindowIDs: statusItems.dividerWindowIDs,
                dividerFrames: dividerFrames)
            guard !Task.isCancelled, settings.menuBarEnabled else { return }
            guard let item = scanned.first(where: { $0.id == id }), !item.isPinnedSystemItem else {
                if wasCollapsed { applyDividerLengths() }
                cachedScannedItems = scanned
                layoutItems = Self.makeLayoutItems(from: scanned)
                return
            }

            if item.section != targetSection,
                let destination = destinationPoint(
                    for: targetSection, itemFrame: item.frame, dividerFrames: dividerFrames)
            {
                _ = await MenuBarClickForwarder.commandDrag(from: item.center, to: destination)
                try? await Task.sleep(for: .milliseconds(180))
            }

            guard !Task.isCancelled, settings.menuBarEnabled else { return }
            let updatedFrames = statusItems.dividerFramesInQuartz()
            let updatedItems = await MenuBarItemScanner.scanAsync(
                dividerWindowIDs: statusItems.dividerWindowIDs,
                dividerFrames: updatedFrames)
            guard !Task.isCancelled, settings.menuBarEnabled else { return }
            if wasCollapsed {
                applyDividerLengths()
            }
            cachedScannedItems = updatedItems
            layoutItems = Self.makeLayoutItems(from: updatedItems)
        }
    }

    func applySettings() {
        guard settings.menuBarEnabled else { return }
        syncMachineConfiguration()
        statusItems.applyAlwaysHiddenDividerPresence(settings.menuBarAlwaysHiddenEnabled)
        statusItems.updateToggleAppearance(
            icon: settings.menuBarToggleIcon,
            isExpanded: machine.state.isRevealed)
        if !machine.state.showsPanel {
            hidePanel()
        }
        applyDividerLengths()
        updateEventMonitors()
        if machine.state.isRevealed {
            scheduleRehideCheck()
        } else {
            cancelRehideTask()
        }
    }

    func resetDividerPositions() {
        guard settings.menuBarEnabled else { return }
        cancelTransientTasks()
        machine.collapse()
        isRevealedState = false
        hidePanel()
        statusItems.resetPositions(
            toggleIcon: settings.menuBarToggleIcon,
            alwaysHiddenEnabled: settings.menuBarAlwaysHiddenEnabled)
        applyDividerLengths()
        updateEventMonitors()
        refreshLayoutSnapshot()
        core.showMessage(String(localized: "Menu Bar Dividers Reset"))
    }

    func prepareForTermination() {
        tearDown()
    }

    // MARK: - User Actions

    func toggleHidden(optionPressed: Bool = false) {
        guard ensureEnabled() else { return }
        dismissPaletteIfNeeded()
        syncMachineConfiguration()
        let transition = machine.toggleHidden(optionPressed: optionPressed)
        applyTransition(transition)
    }

    func showAlwaysHidden() {
        guard ensureEnabled() else { return }
        dismissPaletteIfNeeded()
        syncMachineConfiguration()
        let transition = machine.showAlwaysHidden()
        applyTransition(transition)
    }

    func collapse() {
        guard machine.state.isRevealed || panelController.isVisible else { return }
        cancelTransientTasks()
        machine.collapse()
        isRevealedState = false
        hidePanel()
        applyDividerLengths()
        statusItems.updateToggleAppearance(
            icon: settings.menuBarToggleIcon,
            isExpanded: false)
        updateEventMonitors()
    }

    func showSearch(query: String? = nil) {
        guard ensureEnabled() else { return }
        paletteCoordinator.togglePalette(mode: .menuBarItems, seeding: query)
    }

    func loadSearchItems() {
        guard settings.menuBarEnabled else {
            searchSession.reset()
            return
        }
        if !cachedScannedItems.isEmpty {
            searchSession.update(cachedScannedItems)
        }
        layoutTask?.cancel()
        layoutTask = Task { [weak self] in
            guard let self else { return }
            let items = await MenuBarItemScanner.scanAsync(
                dividerWindowIDs: statusItems.dividerWindowIDs,
                dividerFrames: statusItems.dividerFramesInQuartz())
            guard !Task.isCancelled, settings.menuBarEnabled else { return }
            cachedScannedItems = items
            searchSession.update(items)
        }
    }

    func clearSearchItems() {
        searchSession.reset()
    }

    func actions(for item: MenuBarItem) -> PopoverMenuContent {
        var actions: [PopoverMenuItem] = [
            PopoverMenuItem(
                title: String(localized: "Click Menu Bar Icon"),
                systemImage: "cursorarrow.click",
                shortcut: "↵"
            ) { [weak self] in
                self?.activate(item, rightClick: false)
            },
            PopoverMenuItem(
                title: String(localized: "Right-Click Menu Bar Icon"),
                systemImage: "cursorarrow.click.2",
                shortcut: "⌘↵"
            ) { [weak self] in
                self?.activate(item, rightClick: true)
            }
        ]
        if item.section != .visible {
            actions.append(
                PopoverMenuItem(
                    title: String(localized: "Reveal in Menu Bar"),
                    systemImage: "menubar.rectangle",
                    startsSection: true
                ) { [weak self] in
                    guard let self else { return }
                    dismissPaletteIfNeeded()
                    if item.section == .alwaysHidden {
                        showAlwaysHidden()
                    } else {
                        toggleHidden()
                    }
                })
        }
        return PopoverMenuContent(header: item.displayName, items: actions)
    }

    func activate(_ item: MenuBarItem, rightClick: Bool) {
        guard settings.menuBarEnabled else { return }
        guard Permissions.isAccessibilityTrusted() else {
            dismissPaletteIfNeeded()
            hidePanel()
            Permissions.ensureAccessibility()
            core.showMessage(
                String(localized: "Accessibility access is needed to click menu bar icons"),
                tone: .danger)
            return
        }

        dismissPaletteIfNeeded()
        collapse()
        forwardTask?.cancel()

        let needsTemporaryMove = (item.isOffScreen || item.section != .visible) && !item.isPinnedSystemItem
        let originalSection = item.section
        let includeAlwaysHidden = originalSection == .alwaysHidden

        forwardTask = Task { [weak self] in
            guard let self else { return }
            isForwardingClick = true
            isArrangingLayout = needsTemporaryMove
            defer {
                isForwardingClick = false
                isArrangingLayout = false
                lastActivityAt = .now
                if !machine.state.isRevealed {
                    applyDividerLengths()
                } else {
                    scheduleRehideCheck()
                }
            }

            let screenWidth = (NSScreen.primary ?? NSScreen.main)?.frame.width ?? 1440

            // Visible or pinned items are already live on the menu bar: click them directly.
            guard needsTemporaryMove else {
                let targetFrame = MenuBarItemScanner.liveFrame(for: item) ?? item.frame
                guard Self.isFrameOnScreen(targetFrame, screenWidth: screenWidth) else {
                    NSRunningApplication(processIdentifier: item.ownerPID)?.activate()
                    return
                }
                let point = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
                if !(await MenuBarClickForwarder.click(at: point, rightClick: rightClick)) {
                    core.showMessage(
                        String(localized: "Couldn't click \(item.displayName)"), tone: .danger)
                }
                return
            }

            // Ice-style single-item flow: bring only the clicked item next to `<`, click natively, then restore it.
            var sourceFrame = MenuBarItemScanner.liveFrame(for: item) ?? item.frame
            if !Self.isFrameOnScreen(sourceFrame, screenWidth: screenWidth) {
                expandDividersTemporarily(includeAlwaysHidden: includeAlwaysHidden)
                for _ in 0..<8 {
                    try? await Task.sleep(for: .milliseconds(30))
                    guard !Task.isCancelled, settings.menuBarEnabled else { return }
                    let live = MenuBarItemScanner.liveFrame(for: item) ?? sourceFrame
                    sourceFrame = live
                    if Self.isFrameOnScreen(live, screenWidth: screenWidth) { break }
                }
            }

            guard Self.isFrameOnScreen(sourceFrame, screenWidth: screenWidth) else {
                NSRunningApplication(processIdentifier: item.ownerPID)?.activate()
                return
            }

            let dividerFramesBeforeMove = statusItems.dividerFramesInQuartz()
            let visibleDestination = destinationPoint(
                for: .visible, itemFrame: sourceFrame, dividerFrames: dividerFramesBeforeMove)

            var movedToVisible = false
            if let visibleDestination {
                let sourceCenter = CGPoint(x: sourceFrame.midX, y: sourceFrame.midY)
                movedToVisible = await MenuBarClickForwarder.commandDrag(
                    from: sourceCenter, to: visibleDestination)
                // Re-collapse immediately so only this single item sits visibly next to the toggle.
                applyDividerLengths()
                try? await Task.sleep(for: .milliseconds(90))
            }

            guard !Task.isCancelled, settings.menuBarEnabled else {
                if movedToVisible {
                    await restoreTemporarilyMovedItem(item, to: originalSection, screenWidth: screenWidth)
                }
                return
            }

            let liveAfterMove = MenuBarItemScanner.liveFrame(for: item) ?? sourceFrame
            let clickFrame =
                Self.isFrameOnScreen(liveAfterMove, screenWidth: screenWidth)
                ? liveAfterMove : sourceFrame
            let clickPoint = CGPoint(x: clickFrame.midX, y: clickFrame.midY)
            let clicked = await MenuBarClickForwarder.click(at: clickPoint, rightClick: rightClick)

            if !clicked {
                core.showMessage(
                    String(localized: "Couldn't click \(item.displayName)"), tone: .danger)
            } else {
                try? await Task.sleep(for: .milliseconds(180))
                let ignored = ignoredMenuWindowIDs()
                if MenuBarItemScanner.isAnyMenuOpen(ignoredWindowIDs: ignored) {
                    await waitUntilMenuCloses(ignored: ignored)
                } else {
                    // Brief pause so popovers or window activations finish before moving the item back.
                    try? await Task.sleep(for: .milliseconds(160))
                }
            }

            if movedToVisible {
                await restoreTemporarilyMovedItem(item, to: originalSection, screenWidth: screenWidth)
            }
            refreshLayoutSnapshot()
        }
    }

    private func restoreTemporarilyMovedItem(
        _ item: MenuBarItem, to section: MenuBarSection, screenWidth: CGFloat
    ) async {
        guard settings.menuBarEnabled else { return }
        expandDividersTemporarily(includeAlwaysHidden: section == .alwaysHidden)
        try? await Task.sleep(for: .milliseconds(90))
        let currentFrame = MenuBarItemScanner.liveFrame(for: item) ?? item.frame
        let dividerFrames = statusItems.dividerFramesInQuartz()
        if Self.isFrameOnScreen(currentFrame, screenWidth: screenWidth),
            let returnPoint = destinationPoint(
                for: section, itemFrame: currentFrame, dividerFrames: dividerFrames)
        {
            let currentCenter = CGPoint(x: currentFrame.midX, y: currentFrame.midY)
            _ = await MenuBarClickForwarder.commandDrag(from: currentCenter, to: returnPoint)
            try? await Task.sleep(for: .milliseconds(80))
        }
        applyDividerLengths()
    }

    private static func isFrameOnScreen(_ frame: CGRect, screenWidth: CGFloat) -> Bool {
        frame.width >= 4 && frame.height >= 4
            && frame.minX >= 0 && frame.maxX <= screenWidth && frame.minY <= 80
    }

    private func ignoredMenuWindowIDs() -> Set<CGWindowID> {
        var ignored = statusItems.dividerWindowIDs
        if let panelID = panelController.windowID { ignored.insert(panelID) }
        return ignored
    }

    private func waitUntilMenuCloses(ignored: Set<CGWindowID>) async {
        let deadline = ContinuousClock.now + .seconds(60)
        while !Task.isCancelled, settings.menuBarEnabled, ContinuousClock.now < deadline,
            MenuBarItemScanner.isAnyMenuOpen(ignoredWindowIDs: ignored)
        {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    // MARK: - Reveal & Panel

    private func applyTransition(_ transition: MenuBarVisibilityTransition) {
        cancelTransientTasks()
        lastActivityAt = .now

        if transition.fellBackFromPanel, !didNotifyPanelFallback {
            didNotifyPanelFallback = true
            core.showMessage(
                String(localized: "Menu Bar Panel needs Screen Recording; expanded in menu bar"),
                tone: .neutral)
        }

        isRevealedState = transition.state.isRevealed
        statusItems.updateToggleAppearance(
            icon: settings.menuBarToggleIcon,
            isExpanded: transition.state.isRevealed)

        if transition.state.showsPanel {
            openFloatingPanel(includeAlwaysHidden: transition.state.showsAlwaysHidden)
        } else {
            hidePanel()
            applyDividerLengths()
            warnIfDividersMisordered()
            updateEventMonitors()
            if transition.state.isRevealed {
                scheduleRehideCheck()
            }
        }
    }

    private func openFloatingPanel(includeAlwaysHidden: Bool) {
        panelCaptureTask?.cancel()
        panelCaptureTask = nil
        guard let screen = NSScreen.primary ?? NSScreen.main else { return }
        let toggleAppKitFrame = statusItems.toggleAppKitFrame
        let dividerWindowIDs = statusItems.dividerWindowIDs
        let dividerFrames = statusItems.dividerFramesInQuartz()

        func filterPanelItems(_ items: [MenuBarItem]) -> [MenuBarItem] {
            items.filter { item in
                switch item.section {
                case .hidden: true
                case .alwaysHidden: includeAlwaysHidden
                case .visible: false
                }
            }
        }

        // Present immediately from cached items (<2ms) so opening never lags on cross-process AX IPC.
        var presentedIDs: [String]?
        if !cachedScannedItems.isEmpty {
            let cachedPanelItems = filterPanelItems(cachedScannedItems)
            presentedIDs = cachedPanelItems.map(\.id)
            panelController.show(
                items: cachedPanelItems,
                images: [:],
                toggleFrame: toggleAppKitFrame,
                screen: screen,
                alwaysHiddenEnabled: settings.menuBarAlwaysHiddenEnabled)
            lastActivityAt = .now
            updateEventMonitors()
            scheduleRehideCheck()
        }

        panelCaptureTask = Task { [weak self] in
            guard let self else { return }
            let allItems = await MenuBarItemScanner.scanAsync(
                dividerWindowIDs: dividerWindowIDs,
                dividerFrames: dividerFrames)
            guard !Task.isCancelled, settings.menuBarEnabled, machine.state.showsPanel else { return }
            cachedScannedItems = allItems
            layoutItems = Self.makeLayoutItems(from: allItems)
            let panelItems = filterPanelItems(allItems)

            var images: [MenuBarItem.ID: CGImage] = [:]
            if panelItems.contains(where: { $0.windowID != nil }) {
                let screenQuartzBounds = CGRect(
                    x: 0, y: 0, width: screen.frame.width,
                    height: MenuBarItemScanner.menuBarHeight(for: screen) + 12)
                images = await MenuBarItemCapturer.capture(
                    items: panelItems,
                    screenBounds: screenQuartzBounds,
                    scale: screen.backingScaleFactor)
                guard !Task.isCancelled, settings.menuBarEnabled, machine.state.showsPanel else { return }
            }

            if presentedIDs != panelItems.map(\.id) || !images.isEmpty {
                panelController.show(
                    items: panelItems,
                    images: images,
                    toggleFrame: toggleAppKitFrame,
                    screen: screen,
                    alwaysHiddenEnabled: settings.menuBarAlwaysHiddenEnabled)
                lastActivityAt = .now
                updateEventMonitors()
                scheduleRehideCheck()
            }
        }
    }

    /// Expands dividers without altering `machine.displayMode`, so panel mode stays intact afterward.
    private func expandDividersTemporarily(includeAlwaysHidden: Bool) {
        let frames = statusItems.dividerFramesInQuartz()
        let screenWidth = (NSScreen.primary ?? NSScreen.main)?.frame.width
        let collapsed = MenuBarDividerLengths.collapsedLength(forScreenWidth: screenWidth)
        let alwaysLength: CGFloat =
            includeAlwaysHidden || !settings.menuBarAlwaysHiddenEnabled
            ? MenuBarDividerLengths.expanded
            : (frames.alwaysHiddenDivider != nil ? collapsed : MenuBarDividerLengths.expanded)
        statusItems.applyLengths(
            MenuBarDividerLengths(
                hidden: MenuBarDividerLengths.expanded,
                alwaysHidden: alwaysLength))
    }

    // MARK: - Event Handling & Auto-Rehide

    private func handleMouseMoved(at location: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard settings.menuBarEnabled else { return }
        isCommandDragging = modifiers.contains(.command)
        let inBar = isPointInsidePrimaryMenuBar(location)
        let inPanel = panelController.frame?.contains(location) ?? false
        isMouseInMenuBar = inBar
        isMouseInPanel = inPanel

        if machine.state.isRevealed {
            if inBar || inPanel {
                lastActivityAt = .now
                cancelRehideTask()
            } else {
                scheduleRehideCheck()
            }
            return
        }

        guard settings.menuBarShowOnHover else { return }
        if inBar, isPointInRightMenuBarZone(location) {
            if hoverEnteredAt == nil {
                hoverEnteredAt = .now
                scheduleHoverDwellCheck()
            }
        } else {
            hoverEnteredAt = nil
            hoverTask?.cancel()
            hoverTask = nil
        }
    }

    private func handleMouseDown(
        at location: CGPoint, isRight: Bool, modifiers: NSEvent.ModifierFlags
    ) {
        guard settings.menuBarEnabled else { return }
        isCommandDragging = modifiers.contains(.command)
        let inBar = isPointInsidePrimaryMenuBar(location)
        let inPanel = panelController.frame?.contains(location) ?? false
        isMouseInMenuBar = inBar
        isMouseInPanel = inPanel

        if !machine.state.isRevealed {
            guard !isRight, settings.menuBarShowOnClick, inBar, !modifiers.contains(.command) else {
                return
            }
            guard let screen = NSScreen.primary else { return }
            let barHeight = MenuBarItemScanner.menuBarHeight(for: screen)
            let barRect = CGRect(
                x: screen.frame.minX,
                y: screen.frame.maxY - barHeight,
                width: screen.frame.width,
                height: barHeight)
            let appMenuRight = MenuBarItemScanner.frontmostAppMenuRightEdge(on: screen)
            let itemFrames = cachedAppKitItemFrames(
                on: screen, dividerFrames: statusItems.dividerFramesInQuartz())
            if MenuBarRehidePolicy.isPointInEmptyMenuBarSpace(
                location, menuBarRect: barRect, itemFrames: itemFrames,
                appMenuRightEdge: appMenuRight)
            {
                let transition = machine.triggerReveal()
                applyTransition(transition)
            }
            return
        }

        if inBar || inPanel || isContextMenuOpen || modifiers.contains(.command)
            || isClickInsideValcastWindow(location)
        {
            lastActivityAt = .now
            return
        }

        let context = makeRehideContext(now: .now)
        if MenuBarRehidePolicy.shouldRehideOnOutsideClick(context) {
            collapse()
        } else {
            scheduleRehideCheck()
        }
    }

    private func handleScroll(at location: CGPoint, deltaX: CGFloat, deltaY: CGFloat) {
        guard settings.menuBarEnabled, settings.menuBarShowOnScroll else { return }
        guard isPointInsidePrimaryMenuBar(location) else { return }
        let now = Date.now
        guard
            MenuBarRehidePolicy.shouldTriggerScroll(
                deltaX: deltaX, deltaY: deltaY, lastTriggeredAt: lastScrollTriggerAt, now: now)
        else { return }
        lastScrollTriggerAt = now
        if machine.state.isRevealed {
            collapse()
        } else {
            syncMachineConfiguration()
            let transition = machine.triggerReveal()
            applyTransition(transition)
        }
    }

    private func handlePanelHoverChanged(_ hovered: Bool) {
        isMouseInPanel = hovered
        if hovered {
            lastActivityAt = .now
            cancelRehideTask()
        } else if machine.state.isRevealed {
            scheduleRehideCheck()
        }
    }

    private func scheduleHoverDwellCheck() {
        hoverTask?.cancel()
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            guard let self, !Task.isCancelled, settings.menuBarEnabled, settings.menuBarShowOnHover,
                !machine.state.isRevealed
            else { return }
            let location = NSEvent.mouseLocation
            guard isPointInsidePrimaryMenuBar(location),
                MenuBarRehidePolicy.shouldTriggerHover(enteredAt: hoverEnteredAt, now: .now)
            else {
                hoverEnteredAt = nil
                return
            }
            hoverEnteredAt = nil
            syncMachineConfiguration()
            let transition = machine.triggerReveal()
            applyTransition(transition)
        }
    }

    private func scheduleRehideCheck() {
        cancelRehideTask()
        guard settings.menuBarEnabled, settings.menuBarAutoRehide, machine.state.isRevealed else {
            return
        }
        let context = makeRehideContext(now: .now)
        switch MenuBarRehidePolicy.evaluate(context) {
        case .none:
            return
        case .rehideNow:
            collapse()
        case .rehideAfter(let remaining):
            rehideTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(Int(max(remaining, 0.1) * 1000)))
                guard let self, !Task.isCancelled else { return }
                evaluateRehideTimerFired()
            }
        case .hold:
            // Poll gently only while revealed and held (e.g. a dropdown menu is currently open).
            rehideTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard let self, !Task.isCancelled else { return }
                evaluateRehideTimerFired()
            }
        }
    }

    private func evaluateRehideTimerFired() {
        guard settings.menuBarEnabled, settings.menuBarAutoRehide, machine.state.isRevealed else {
            return
        }
        let location = NSEvent.mouseLocation
        isMouseInMenuBar = isPointInsidePrimaryMenuBar(location)
        isMouseInPanel = panelController.frame?.contains(location) ?? false
        let context = makeRehideContext(now: .now)
        switch MenuBarRehidePolicy.evaluate(context) {
        case .none:
            return
        case .rehideNow:
            collapse()
        case .hold:
            lastActivityAt = .now
            scheduleRehideCheck()
        case .rehideAfter:
            scheduleRehideCheck()
        }
    }

    private func makeRehideContext(now: Date) -> MenuBarRehideContext {
        var ignored = statusItems.dividerWindowIDs
        if let panelID = panelController.windowID { ignored.insert(panelID) }
        let menuOpen =
            isContextMenuOpen
            || (machine.state.isRevealed
                ? MenuBarItemScanner.isAnyMenuOpen(ignoredWindowIDs: ignored)
                : false)
        return MenuBarRehideContext(
            isRevealed: machine.state.isRevealed,
            autoRehideEnabled: settings.menuBarAutoRehide,
            rehideDelay: settings.menuBarRehideDelay.seconds,
            isMouseInMenuBar: isMouseInMenuBar,
            isMouseInPanel: isMouseInPanel,
            isMenuOpen: menuOpen,
            isForwardingClick: isForwardingClick,
            isCommandDragging: isCommandDragging,
            lastActivity: lastActivityAt,
            now: now)
    }

    // MARK: - Helpers

    private func syncMachineConfiguration() {
        machine.configure(
            isEnabled: settings.menuBarEnabled,
            displayMode: settings.menuBarDisplayMode,
            hasScreenRecording: Permissions.hasScreenRecording(),
            alwaysHiddenEnabled: settings.menuBarAlwaysHiddenEnabled)
    }

    private func applyDividerLengths() {
        let frames = statusItems.dividerFramesInQuartz()
        let screenWidth = (NSScreen.primary ?? NSScreen.main)?.frame.width
        let lengths = machine.dividerLengths(for: frames, screenWidth: screenWidth)
        statusItems.applyLengths(lengths)
    }

    /// Keeps hover triggers out of the frontmost app's File/Edit/View menus on the left.
    private func isPointInRightMenuBarZone(_ point: CGPoint) -> Bool {
        guard let screen = NSScreen.primary else { return true }
        let appMenuRight = MenuBarItemScanner.frontmostAppMenuRightEdge(on: screen)
        return point.x > appMenuRight
    }

    private func destinationPoint(
        for targetSection: MenuBarSection,
        itemFrame: CGRect,
        dividerFrames: MenuBarDividerFrames
    ) -> CGPoint? {
        let y = itemFrame.midY
        let screen = NSScreen.primary ?? NSScreen.main
        let notchRight = (screen?.safeAreaInsets.top ?? 0) > 0 ? screen?.auxiliaryTopRightArea?.minX : nil
        switch targetSection {
        case .visible:
            guard let anchor = dividerFrames.toggle ?? dividerFrames.hiddenDivider else { return nil }
            return CGPoint(x: anchor.maxX + 22, y: y)
        case .hidden:
            guard let hidden = dividerFrames.hiddenDivider else { return nil }
            let rawX = hidden.minX - 20
            let safeX = notchRight.map { max($0 + 6, rawX) } ?? rawX
            return CGPoint(x: safeX, y: y)
        case .alwaysHidden:
            guard let always = dividerFrames.alwaysHiddenDivider else { return nil }
            let rawX = always.minX - 20
            let safeX = notchRight.map { max($0 + 6, rawX) } ?? rawX
            return CGPoint(x: safeX, y: y)
        }
    }

    private static func makeLayoutItems(from items: [MenuBarItem]) -> [MenuBarLayoutItem] {
        items.map { item in
            let bundleID =
                MenuBarItem.isSystemHost(item.ownerName)
                ? nil
                : NSRunningApplication(processIdentifier: item.ownerPID)?.bundleIdentifier
            return MenuBarLayoutItem(
                id: item.id,
                ownerPID: item.ownerPID,
                ownerName: item.ownerName,
                displayName: item.displayName,
                identifier: item.identifier,
                bundleID: bundleID,
                section: item.section,
                isPinned: item.isPinnedSystemItem)
        }
    }

    private func warnIfDividersMisordered() {
        let status = MenuBarVisibilityMachine.dividerOrderStatus(
            for: statusItems.dividerFramesInQuartz())
        guard status != .valid else { return }
        core.showMessage(
            String(localized: "⌘-drag menu bar dividers to the left of the toggle icon"),
            tone: .neutral)
    }

    private func updateEventMonitors() {
        guard settings.menuBarEnabled else {
            eventMonitor.tearDown()
            return
        }
        eventMonitor.update(
            MenuBarEventMonitor.Configuration(
                watchHover: settings.menuBarShowOnHover,
                watchClickEmptySpace: settings.menuBarShowOnClick,
                watchScroll: settings.menuBarShowOnScroll,
                watchRevealedState: machine.state.isRevealed))
    }

    private func cachedAppKitItemFrames(
        on screen: NSScreen, dividerFrames: MenuBarDividerFrames
    ) -> [CGRect] {
        let primaryHeight = screen.frame.height
        var frames: [CGRect] = cachedScannedItems.filter { !$0.isOffScreen }.map { item in
            CGRect(
                x: item.frame.minX,
                y: primaryHeight - item.frame.maxY,
                width: item.frame.width,
                height: item.frame.height)
        }
        for quartz in [
            dividerFrames.toggle, dividerFrames.hiddenDivider, dividerFrames.alwaysHiddenDivider
        ].compactMap({ $0 }) where quartz.width < 120 {
            frames.append(
                CGRect(
                    x: quartz.minX,
                    y: primaryHeight - quartz.maxY,
                    width: quartz.width,
                    height: quartz.height))
        }
        return frames
    }

    private func isPointInsidePrimaryMenuBar(_ point: CGPoint) -> Bool {
        NSScreen.screens.contains { screen in
            MenuBarRehidePolicy.isPointInMenuBar(
                point,
                screenFrame: screen.frame,
                menuBarHeight: MenuBarItemScanner.menuBarHeight(for: screen))
        }
    }

    private func isClickInsideValcastWindow(_ point: CGPoint) -> Bool {
        NSApp.windows.contains { window in
            window.isVisible && window.level == .normal && window.frame.contains(point)
        }
    }

    private func ensureEnabled() -> Bool {
        guard settings.menuBarEnabled else {
            dismissPaletteIfNeeded()
            core.showMessage(
                String(localized: "Turn Menu Bar Manager on in Settings first"), tone: .neutral)
            return false
        }
        return true
    }

    private func dismissPaletteIfNeeded() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
    }

    private func cancelRehideTask() {
        rehideTask?.cancel()
        rehideTask = nil
    }

    private func cancelTransientTasks() {
        cancelRehideTask()
        hoverTask?.cancel()
        hoverTask = nil
        hoverEnteredAt = nil
        panelCaptureTask?.cancel()
        panelCaptureTask = nil
        forwardTask?.cancel()
        forwardTask = nil
        isForwardingClick = false
    }

    private func hidePanel() {
        isMouseInPanel = false
        panelController.hide()
    }

    private func tearDown() {
        cancelTransientTasks()
        layoutTask?.cancel()
        layoutTask = nil
        isArrangingLayout = false
        isRevealedState = false
        layoutItems = []
        cachedScannedItems = []
        machine.disable()
        isMouseInMenuBar = false
        isMouseInPanel = false
        isContextMenuOpen = false
        isCommandDragging = false
        eventMonitor.tearDown()
        panelController.tearDown()
        statusItems.tearDown()
        searchSession.reset()
    }
}
