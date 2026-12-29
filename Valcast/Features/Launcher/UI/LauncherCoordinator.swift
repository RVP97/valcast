import AppKit

/// Owns launcher activation: the one funnel from a palette row to whatever the entry's kind runs.
@MainActor
final class LauncherCoordinator {
    private let ranking: LauncherRankingStore
    private let windowController: PaletteWindowController
    private let paletteCoordinator: PaletteCoordinator
    private let settingsCoordinator: SettingsCoordinator
    private let customCommandCoordinator: CustomCommandCoordinator
    private let systemActionCoordinator: SystemActionCoordinator
    private let quicklinkCoordinator: QuicklinkCoordinator
    private let windowCommandCoordinator: WindowCommandCoordinator
    private let windowLayoutCoordinator: WindowLayoutCoordinator
    private let snippetCoordinator: SnippetCoordinator
    private let fileSearchCoordinator: FileSearchCoordinator
    private let menuSearchCoordinator: MenuSearchCoordinator
    private let windowSwitchCoordinator: WindowSwitchCoordinator
    private let notesCoordinator: NotesCoordinator
    private let extensionCoordinator: ExtensionCoordinator
    private let calendarCoordinator: CalendarCoordinator
    /// The backup commands only, which need the live stores to gather from and apply to.
    private unowned let core: AppCore

    init(
        ranking: LauncherRankingStore,
        windowController: PaletteWindowController,
        paletteCoordinator: PaletteCoordinator,
        settingsCoordinator: SettingsCoordinator,
        customCommandCoordinator: CustomCommandCoordinator,
        systemActionCoordinator: SystemActionCoordinator,
        quicklinkCoordinator: QuicklinkCoordinator,
        windowCommandCoordinator: WindowCommandCoordinator,
        windowLayoutCoordinator: WindowLayoutCoordinator,
        snippetCoordinator: SnippetCoordinator,
        fileSearchCoordinator: FileSearchCoordinator,
        menuSearchCoordinator: MenuSearchCoordinator,
        windowSwitchCoordinator: WindowSwitchCoordinator,
        notesCoordinator: NotesCoordinator,
        extensionCoordinator: ExtensionCoordinator,
        calendarCoordinator: CalendarCoordinator,
        core: AppCore
    ) {
        self.ranking = ranking
        self.windowController = windowController
        self.paletteCoordinator = paletteCoordinator
        self.settingsCoordinator = settingsCoordinator
        self.customCommandCoordinator = customCommandCoordinator
        self.systemActionCoordinator = systemActionCoordinator
        self.quicklinkCoordinator = quicklinkCoordinator
        self.windowCommandCoordinator = windowCommandCoordinator
        self.windowLayoutCoordinator = windowLayoutCoordinator
        self.snippetCoordinator = snippetCoordinator
        self.fileSearchCoordinator = fileSearchCoordinator
        self.menuSearchCoordinator = menuSearchCoordinator
        self.windowSwitchCoordinator = windowSwitchCoordinator
        self.notesCoordinator = notesCoordinator
        self.extensionCoordinator = extensionCoordinator
        self.calendarCoordinator = calendarCoordinator
        self.core = core
    }

    // MARK: - Activation

    func launch(
        _ app: AppEntry, searchQuery: String? = nil, arguments: [String: String] = [:]
    ) {
        // A category word is no search for the row: learning it would rank the row under "s".
        if !CommandCatalog.isQueryDriven(app) {
            let term = searchQuery.flatMap {
                AppEntry.Kind.matching(by: LauncherOrder.CategoryQuery($0)).contains(app.kind) ? nil : $0
            }
            ranking.visit(itemKey: app.preferenceKey, query: term)
        }
        // Commands dispatch before the palette hides: mode-switching commands keep it open.
        if app.kind == .command {
            guard let id = CommandCatalog.command(for: app) else { return }
            // Query-driven: only this row knows the URL the typed text resolved to.
            if id == .openInBrowser {
                paletteCoordinator.hidePalette(restoreFocus: false)
                AppLauncher.open(app.url)
                return
            }
            runCommand(id)
            return
        }
        if app.kind == .quickAction {
            if let command = CommandCatalog.command(for: app) {
                runCommand(command)
                return
            }
            guard let id = CustomQuickAction.id(fromEntryID: app.id) else { return }
            core.quickActionCoordinator.run(id: id)
            return
        }
        if app.kind == .customCommand {
            guard let id = CustomCommand.id(fromEntryID: app.id) else { return }
            customCommandCoordinator.runCustomCommand(id: id, values: arguments)
            return
        }
        if app.kind == .systemAction {
            guard let action = SystemActionCatalog.action(forEntryID: app.id) else { return }
            systemActionCoordinator.runSystemAction(id: action.id)
            return
        }
        if app.kind == .windowCommand {
            if let command = WindowCommandCatalog.command(forEntryID: app.id) {
                windowCommandCoordinator.runWindowCommand(id: command.id)
                return
            }
            guard let id = CustomWindowSize.id(fromEntryID: app.id) else { return }
            windowCommandCoordinator.runCustomWindowSize(id: id)
            return
        }
        if app.kind == .windowRoom {
            // The coordinator hides the palette itself: entering must not restore focus first.
            guard let id = Room.id(fromEntryID: app.id) else { return }
            core.roomCoordinator.enterRoom(id: id)
            return
        }
        if app.kind == .windowLayout {
            // The coordinator hides the palette itself: a layout must not restore focus first.
            guard let id = WindowLayout.id(fromEntryID: app.id) else { return }
            windowLayoutCoordinator.runWindowLayout(id: id)
            return
        }
        // Before the palette hides: a view command takes the palette over rather than closing it.
        if app.kind == .extensionCommand {
            extensionCoordinator.runExtensionCommand(app, arguments: arguments)
            return
        }
        if app.kind == .meeting {
            guard let id = MeetingEvent.id(fromEntryID: app.id) else { return }
            calendarCoordinator.activateMeeting(id: id)
            return
        }
        // Before the palette hides: an unfilled quicklink stays up to ask first.
        if app.kind == .quicklink {
            guard let id = Quicklink.id(fromEntryID: app.id) else { return }
            quicklinkCoordinator.openQuicklink(id: id, values: arguments)
            return
        }
        if app.kind == .appleShortcut {
            guard let id = AppleShortcut.id(fromEntryID: app.id) else { return }
            core.appleShortcutCoordinator.run(id: id)
            return
        }
        // Before the palette hides: a missing required value keeps the row up to ask for it.
        if app.kind == .scriptCommand {
            core.scriptCommandCoordinator.run(entryID: app.id, values: arguments)
            return
        }
        let previous = windowController.previousTarget
        paletteCoordinator.hidePalette(restoreFocus: false)
        switch app.kind {
        case .application:
            AppLauncher.launch(app.url, allowsRunningApplicationSubstitution: false)
        case .systemSettings:
            guard let bundleID = app.bundleID else { return }
            AppLauncher.openSettingsPane(bundleID: bundleID)
        case .snippet:
            guard let snippetID = StoredSnippet.id(fromEntryID: app.id) else { return }
            snippetCoordinator.expandSnippet(id: snippetID, target: previous)
        case .command, .quickAction, .customCommand, .systemAction, .windowCommand, .windowLayout,
            .windowRoom, .quicklink, .appleShortcut, .extensionCommand, .meeting, .scriptCommand:
            break  // handled above
        }
    }

    /// The one funnel a built-in command runs through, from a palette row or its global shortcut.
    func runCommand(_ id: CommandID) {
        switch id {
        case .quickAI:
            core.quickAICoordinator.show()
        case .aiChat:
            dismissPalette()
            core.aiChatCoordinator.toggleWindow()
        case .fixGrammar:
            core.quickActionCoordinator.run(.fixGrammar)
        case .rewrite:
            core.quickActionCoordinator.run(.rewrite)
        case .translate:
            core.quickActionCoordinator.run(.translate)
        case .summarize:
            core.quickActionCoordinator.run(.summarize)
        case .calculatorHistory:
            paletteCoordinator.togglePalette(mode: .calculatorHistory)
        case .clipboardHistory:
            paletteCoordinator.togglePalette(mode: .clipboard)
        case .pasteSequentially:
            core.clipboardCoordinator.pasteNextInSequence()
        case .pasteAsTyping:
            core.clipboardCoordinator.pasteAsTyping()
        case .searchEmoji:
            paletteCoordinator.togglePalette(mode: .emoji)
        case .searchFiles:
            fileSearchCoordinator.show()
        case .searchMenuItems:
            menuSearchCoordinator.show()
        case .switchWindows:
            windowSwitchCoordinator.show()
        case .switchWindowsBackwards:
            windowSwitchCoordinator.show(backwards: true)
        case .openCamera:
            dismissPalette()
            Task { await core.cameraCoordinator.show() }
        case .pickColor:
            core.colorPickerCoordinator.pickColor()
        case .colorHistory:
            core.colorPickerCoordinator.showHistory()
        case .searchBrowserTabs:
            core.browserCoordinator.show(.tabs)
        case .searchBrowserBookmarks:
            core.browserCoordinator.show(.bookmarks)
        case .searchBrowserHistory:
            core.browserCoordinator.show(.history)
        case .captureText:
            core.screenCaptureCoordinator.captureText()
        case .captureScreenshot:
            core.screenCaptureCoordinator.captureScreenshot()
        case .captureFullscreen:
            core.screenCaptureCoordinator.captureFullscreen()
        case .capturePreviousArea:
            core.screenCaptureCoordinator.capturePreviousArea()
        case .captureScrolling:
            core.screenCaptureCoordinator.captureScrolling()
        case .recordScreen:
            core.screenCaptureCoordinator.recordScreen()
        case .captureAllInOne:
            core.screenCaptureCoordinator.captureAllInOne()
        case .askAIAboutScreen:
            core.screenCaptureCoordinator.askAIAboutScreen()
        case .define:
            core.dictionaryCoordinator.show()
        case .openInBrowser, .runShellCommand:
            break  // Query-driven: each runs where the typed text is, never through this funnel.
        case .joinNextMeeting:
            calendarCoordinator.joinNextMeeting()
        case .copyMeetingLink:
            calendarCoordinator.copyNextMeetingLink()
        case .mySchedule:
            calendarCoordinator.showSchedule()
        case .openInCalendar:
            calendarCoordinator.openNextMeetingInCalendar()
        case .createEvent:
            calendarCoordinator.createEvent()
        case .showNotes:
            dismissPalette()
            notesCoordinator.toggle()
        case .createNote:
            dismissPalette()
            notesCoordinator.createNote()
        case .searchNotes:
            dismissPalette()
            notesCoordinator.searchNotes()
        case .searchQuicklinks:
            paletteCoordinator.togglePalette(mode: .quicklinks)
        case .searchSnippets:
            snippetCoordinator.showSnippets()
        case .createSnippet:
            snippetCoordinator.createSnippetFromSelection()
        case .createWindowLayout:
            dismissPalette()
            windowLayoutCoordinator.editWindowLayout(nil)
        case .captureWindowLayout:
            dismissPalette()
            windowLayoutCoordinator.captureWindowLayout()
        case .switchRoom:
            core.roomCoordinator.showRooms()
        case .createRoom:
            core.roomCoordinator.createRoom()
        case .switchToPreviousRoom:
            core.roomCoordinator.enterPreviousRoom()
        case .tidyCurrentRoom:
            core.roomCoordinator.tidyCurrentRoom()
        case .createQuicklink:
            quicklinkCoordinator.editQuicklink(nil)
        case .createCustomCommand:
            customCommandCoordinator.editCustomCommand(nil)
        case .searchCustomCommands:
            customCommandCoordinator.showCustomCommands()
        case .createScriptCommand:
            Task { await core.scriptCommandCoordinator.createScriptCommand() }
        case .importQuicklinks:
            dismissPalette()
            Task { await quicklinkCoordinator.importQuicklinks() }
        case .exportQuicklinks:
            dismissPalette()
            Task { await quicklinkCoordinator.exportQuicklinks() }
        case .exportSettings:
            dismissPalette()
            Task { await BackupActions.runExportCommand(core: core) }
        case .importSettings:
            dismissPalette()
            Task { await BackupActions.runImportCommand(core: core) }
        case .importFromRaycast:
            settingsCoordinator.showBackupSettings()
            dismissPalette()
        case .checkForUpdates:
            core.updateCoordinator.checkForUpdates()
        case .settings:
            settingsCoordinator.showSettings()
            dismissPalette()
        case .about:
            settingsCoordinator.showAbout()
            dismissPalette()
        case .support:
            dismissPalette()
            core.supportCoordinator.showSupport()
        case .quit:
            core.terminate()
        case .showPerformance:
            dismissPalette()
            core.performanceCoordinator.show()
        case .toggleKeepAwake:
            core.keepAwakeCoordinator.toggle()
        case .keepAwakeIndefinitely:
            core.keepAwakeCoordinator.keepAwake(until: nil)
        case .keepAwakeFor15Minutes:
            core.keepAwakeCoordinator.keepAwake(for: 15 * 60)
        case .keepAwakeFor1Hour:
            core.keepAwakeCoordinator.keepAwake(for: 60 * 60)
        case .keepAwakeFor2Hours:
            core.keepAwakeCoordinator.keepAwake(for: 2 * 60 * 60)
        case .keepAwakeUntil:
            core.keepAwakeCoordinator.showOptions()
        case .keepAwakeWhileDownloading:
            core.keepAwakeCoordinator.keepAwakeWhileDownloading()
        case .toggleKeepAwakeClosedLid:
            core.keepAwakeCoordinator.toggleClosedLidMode()
        case .turnOffKeepAwake:
            core.keepAwakeCoordinator.turnOff()
        case .startTimer, .showTimers:
            core.timerCoordinator.show()
        case .searchProcesses:
            core.processesCoordinator.show()
        case .freePort:
            core.processesCoordinator.showFreePort()
        case .localServers:
            core.processesCoordinator.showLocalServers()
        case .devCacheCleaner:
            core.devCleanerCoordinator.show()
        case .shortcutCheatSheet:
            core.cheatSheetCoordinator.toggle()
        case .batteryHealth:
            core.batteryCoordinator.show()
        case .optimizeClipboard:
            core.autoOptimizeCoordinator.optimizeClipboardNow()
        case .toggleAutoOptimize:
            core.autoOptimizeCoordinator.toggleAutoOptimize()
        case .toggleSelectionBar:
            core.selectionBarCoordinator.toggle()
        case .toggleWindowDimmer:
            core.windowDimmerCoordinator.toggle()
        case .increaseWindowDimmer:
            core.windowDimmerCoordinator.adjustOpacity(delta: 1)
        case .decreaseWindowDimmer:
            core.windowDimmerCoordinator.adjustOpacity(delta: -1)
        case .ejectVolumes:
            core.volumesCoordinator.show()
        case .ejectAllVolumes:
            core.volumesCoordinator.ejectAll()
        case .displayModes:
            core.displaysCoordinator.show()
        case .openTranslator:
            core.translateCoordinator.show()
        case .weather:
            core.weatherCoordinator.show()
        case .searchContacts:
            core.contactsCoordinator.show()
        case .openNotch:
            dismissPalette()
            core.notchCoordinator.toggleExpanded()
        case .toggleHiddenMenuBarItems:
            core.menuBarCoordinator.toggleHidden()
        case .showAlwaysHiddenMenuBarItems:
            core.menuBarCoordinator.showAlwaysHidden()
        case .searchMenuBarIcons:
            core.menuBarCoordinator.showSearch()
        case .newShelf:
            core.shelfCoordinator.newShelfFromPalette()
        case .newShelfFromClipboard:
            core.shelfCoordinator.newShelfFromClipboard()
        case .newShelfFromFinder:
            core.shelfCoordinator.newShelfFromFinderSelection()
        case .showShelves:
            core.shelfCoordinator.showShelvesScreen()
        case .closeAllShelves:
            dismissPalette()
            core.shelfCoordinator.closeAllShelves()
        case .runFolderRulesNow:
            core.folderRulesCoordinator.runAllNow()
        case .pauseFolderRules:
            core.folderRulesCoordinator.togglePaused()
        case .deduplicateFolder:
            core.folderRulesCoordinator.showDeduplicate()
        case .folderRulesActivity:
            core.folderRulesCoordinator.showActivity()
        case .toggleSmoothScrolling:
            dismissPalette()
            core.mouseScrollCoordinator.toggleSmoothScrolling()
        case .toggleReverseMouseScroll:
            dismissPalette()
            core.mouseScrollCoordinator.toggleReverseScroll()
        case .pauseMouseScrollForFrontmostApp:
            dismissPalette()
            core.mouseScrollCoordinator.toggleFrontmostAppPause()
        case .diskUsageMap:
            dismissPalette()
            core.diskUsageCoordinator.showHome()
        case .scanHomeDiskUsage:
            dismissPalette()
            core.diskUsageCoordinator.scanHomeFolder()
        case .scanDownloadsDiskUsage:
            dismissPalette()
            core.diskUsageCoordinator.scanDownloadsFolder()
        case .bluetoothDevices:
            core.bluetoothCoordinator.showDevicesScreen()
        case .connectFavoriteBluetooth1:
            dismissPalette()
            core.bluetoothCoordinator.toggleFavorite(slot: 1)
        case .connectFavoriteBluetooth2:
            dismissPalette()
            core.bluetoothCoordinator.toggleFavorite(slot: 2)
        case .connectFavoriteBluetooth3:
            dismissPalette()
            core.bluetoothCoordinator.toggleFavorite(slot: 3)
        case .disconnectAllBluetooth:
            dismissPalette()
            core.bluetoothCoordinator.disconnectAll()
        case .showSystemStats:
            dismissPalette()
            core.systemStatsCoordinator.showStatsPanel()
        case .toggleSystemStatsMenuBar:
            dismissPalette()
            core.systemStatsCoordinator.toggleMenuBar()
        case .audioDevices:
            core.audioCoordinator.showAudioDevices(filter: .all)
        case .switchAudioOutput:
            core.audioCoordinator.showAudioDevices(filter: .outputs)
        case .switchAudioInput:
            core.audioCoordinator.showAudioDevices(filter: .inputs)
        case .toggleAudioMicMute:
            core.audioCoordinator.handleMicHotKeyPressed()
        case .toggleAudioOutputMute:
            core.audioCoordinator.toggleOutputMute(showHUD: true)
        case .cycleAudioOutput:
            core.audioCoordinator.cycleFavoriteOutput()
        case .toggleKeystrokeOverlay:
            dismissPalette()
            core.keystrokeOverlayCoordinator.toggleCasting()
        case .toggleKeystrokeShortcutsOnly:
            dismissPalette()
            core.keystrokeOverlayCoordinator.toggleShortcutsOnly()
        case .idleAppRules:
            core.idleAppsCoordinator.showScreen()
        case .toggleIdleAppsPause:
            dismissPalette()
            core.idleAppsCoordinator.togglePause()
        case .hideIdleAppsNow:
            dismissPalette()
            core.idleAppsCoordinator.hideIdleAppsNow()
        case .reopenLastAutoQuitApp:
            dismissPalette()
            core.idleAppsCoordinator.reopenLastAutoQuitApp()
        case .defaultApps:
            core.defaultAppsCoordinator.showDefaultApps()
        case .switchDefaultBrowser:
            core.defaultAppsCoordinator.showBrowserSwitcher()
        case .cleanKeyboard:
            dismissPalette()
            core.keyboardCleanCoordinator.startCleaning()
        case .cleanKeyboardAndTrackpad:
            dismissPalette()
            core.keyboardCleanCoordinator.startCleaning(lockPointer: true)
        case .toggleWindowGestures:
            dismissPalette()
            core.windowGesturesCoordinator.toggleEnabled()
        case .pauseWindowGesturesForFrontmostApp:
            dismissPalette()
            core.windowGesturesCoordinator.toggleFrontmostAppPause()
        case .scratchpadCalc:
            dismissPalette()
            core.scratchpadCalcCoordinator.toggleWindow()
        case .newCalculationSheet:
            dismissPalette()
            core.scratchpadCalcCoordinator.createNewSheet(openWindow: true)
        case .previewSelectedFile:
            dismissPalette()
            core.filePreviewCoordinator.previewSelectedFinderFile()
        case .previewFile:
            dismissPalette()
            core.filePreviewCoordinator.previewChosenFile()
        case .openToolbox:
            dismissPalette()
            core.toolboxCoordinator.open()
        case .networkSpeedTest:
            dismissPalette()
            core.toolboxCoordinator.open(tool: .networkSpeedTest)
        case .removeImageBackground:
            dismissPalette()
            core.toolboxCoordinator.open(tool: .removeBackground)
        case .batchRenameFiles:
            dismissPalette()
            core.toolboxCoordinator.open(tool: .batchRename)
        case .pdfStudio:
            dismissPalette()
            core.toolboxCoordinator.open(tool: .mergePDF)
        case .presentationMode:
            dismissPalette()
            core.toolboxCoordinator.togglePresentationMode()
        case .deadPixelTest:
            dismissPalette()
            core.toolboxCoordinator.startDeadPixelTest()
        case .searchOnePassword:
            core.onePasswordCoordinator.show()
        case .generateOnePassword:
            core.onePasswordCoordinator.generateStrongPassword()
        }
    }

    /// A shortcut runs these with nothing open, where a plain hide would still reset palette state.
    private func dismissPalette() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
    }

    // MARK: - Row actions

    func resetRanking(for app: AppEntry) {
        ranking.reset(itemKey: app.preferenceKey)
    }

    func showInFinder(_ app: AppEntry) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(app.url)
    }

    func argumentValues(for entry: AppEntry) -> [String: String] {
        let palette = core.palette
        switch entry.kind {
        case .quicklink:
            guard let quicklink = Quicklink.id(fromEntryID: entry.id).flatMap(core.quicklinks.quicklink)
            else { return [:] }
            return QuicklinkArgumentsAccessory.values(for: quicklink, vm: palette)
        case .customCommand:
            guard let command = core.customCommands.command(entryID: entry.id) else { return [:] }
            return CustomCommandArgumentsAccessory.values(for: command, vm: palette)
        case .scriptCommand:
            guard let script = core.scriptCommandCoordinator.script(entryID: entry.id) else { return [:] }
            return ScriptCommandArgumentsAccessory.values(for: script, vm: palette)
        default:
            var values: [String: String] = [:]
            for argument in extensionCoordinator.commandArguments(for: entry) ?? [] {
                let typed = palette.commandArguments[PaletteState.argumentKey(entry.id, argument.name)]
                if let typed, !typed.isEmpty { values[argument.name] = typed }
            }
            return values
        }
    }

    func deepLink(for app: AppEntry) -> URL? {
        let values = argumentValues(for: app)
        guard app.kind != .extensionCommand else {
            return extensionCoordinator.deepLink(forEntryID: app.id, arguments: values)
        }
        return core.deepLinkCoordinator.url(forEntryID: app.id, values: values)
    }

    func deepLink(for action: HotKeyAction) -> URL? {
        if case .extensionCommand(let entryID) = action {
            return extensionCoordinator.deepLink(forEntryID: entryID, arguments: [:])
        }
        return action.entryID.flatMap { core.deepLinkCoordinator.url(forEntryID: $0) }
    }

    func copyDeepLink(_ url: URL) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        core.deepLinkCoordinator.copy(url)
    }

    /// Focus is never handed back: the relaunch takes it, or the app that refused has it.
    func restart(_ app: AppEntry) {
        guard app.kind == .application, let bundleID = app.bundleID else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        Task { await AppLauncher.restart(bundleID: bundleID, url: app.url) }
    }

    /// Quits the app behind an entry; a no-op (palette stays put) when it isn't running.
    func quit(_ app: AppEntry, force: Bool = false) {
        guard app.kind == .application, let bundleID = app.bundleID else { return }
        // Nothing here takes focus, so hand it back unless that app is on its way out.
        let quittingPreviousApp =
            windowController.previousApp?.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path
            == app.id
        guard AppLauncher.quit(bundleID: bundleID, url: app.url, force: force) else { return }
        paletteCoordinator.hidePalette(restoreFocus: !quittingPreviousApp)
    }
}
