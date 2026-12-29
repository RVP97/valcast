import Foundation

/// Where each settings.json key lives; exhaustive, so a new key fails to build until it is bound.
@MainActor
enum SettingsFileSchema {
    static func bindings(
        settings: AppSettings, ai: AISettingsStore, quickActions: QuickActionSettingsStore,
        shortcuts: HotKeySettingsFile, launcher: LauncherSettingsFile,
        windowManagement: WindowManagementSettingsFile
    ) -> [SettingsFileBinding] {
        SettingsFileKey.allCases.map { key in
            binding(
                for: key, settings: settings, ai: ai, quickActions: quickActions,
                shortcuts: shortcuts, launcher: launcher, windowManagement: windowManagement)
        }
    }

    private static func binding(
        for key: SettingsFileKey, settings: AppSettings, ai: AISettingsStore,
        quickActions: QuickActionSettingsStore, shortcuts: HotKeySettingsFile,
        launcher: LauncherSettingsFile, windowManagement: WindowManagementSettingsFile
    ) -> SettingsFileBinding {
        func bind<Root: AnyObject, Value: SettingsFileValue>(
            _ root: Root, _ path: ReferenceWritableKeyPath<Root, Value>,
            accept: @escaping (Value) -> Value? = { $0 }
        ) -> SettingsFileBinding {
            SettingsFileBinding(key, root, path, accept: accept)
        }

        switch key {
        case .launcherShortcut:
            return shortcuts.binding(
                for: key, action: .togglePalette, name: String(localized: "App Launcher"))
        case .showInMenuBar: return bind(settings, \.showInMenuBar)
        case .showInDock: return bind(settings, \.showInDock)
        case .automaticallyCheckForUpdates: return bind(settings, \.automaticallyCheckForUpdates)
        case .popToRootTimeout: return bind(settings, \.popToRootTimeout)
        case .escapeKeyBehavior: return bind(settings, \.escapeKeyBehavior)
        case .autoSwitchInputSource: return bind(settings, \.autoSwitchInputSourceID)
        case .supportReminders: return bind(settings, \.supportRemindersEnabled)
        case .language: return bind(settings, \.language)
        case .appearance: return bind(settings, \.appearance)
        case .animationsEnabled: return bind(settings, \.animationsEnabled)
        case .iconStyle: return bind(settings, \.iconStyle)
        case .interfaceSize: return bind(settings, \.interfaceSize)
        case .compactMode: return bind(settings, \.compactMode)
        case .compactBarCommands:
            return bind(settings, \.compactBarCommands) {
                CommandID.validCompactBarCommands($0) ? $0 : nil
            }
        case .openOnCursorScreen: return bind(settings, \.openOnCursorScreen)
        case .paletteDraggable: return bind(settings, \.paletteDraggable)
        case .hyperKey: return bind(settings, \.hyperKey)
        case .hyperKeyIncludesShift: return bind(settings, \.hyperKeyIncludesShift)
        case .hyperKeyQuickPress: return bind(settings, \.hyperKeyQuickPress)
        case .hyperKeySecureInputCompatibility:
            return bind(settings, \.hyperKeySecureInputCompatibility)
        case .calcNumberStyle: return bind(settings, \.calcNumberStyle)
        case .calcCopyFormat: return bind(settings, \.calcCopyFormat)
        case .launcherShowsSuggestions: return bind(settings, \.launcherShowsSuggestions)
        case .rootSearchSensitivity: return bind(settings, \.rootSearchSensitivity)
        case .applicationsEnabled: return launcher.kindBinding(for: key, kind: .application)
        case .searchScopes: return bind(settings, \.searchScopes) { SearchScopes.normalize($0) }
        case .applications: return launcher.appsBinding(for: key)
        case .systemSettingsEnabled: return launcher.kindBinding(for: key, kind: .systemSettings)
        case .systemSettings: return launcher.panesBinding(for: key)
        case .systemActionsEnabled: return launcher.kindBinding(for: key, kind: .systemAction)
        case .systemActions: return launcher.systemActionsBinding(for: key)
        case .builtInCommandsEnabled: return launcher.kindBinding(for: key, kind: .command)
        case .builtInCommands: return launcher.commandsBinding(for: key, owner: nil)
        case .customCommandsEnabled: return bind(settings, \.customCommandsEnabled)
        case .customCommandsShowInLauncher: return bind(settings, \.customCommandsShowInLauncher)
        case .quicklinksEnabled: return bind(settings, \.quicklinksEnabled)
        case .quicklinksShowInLauncher: return bind(settings, \.quicklinksShowInLauncher)
        case .quicklinkOpensNewWindow: return bind(settings, \.quicklinkOpensNewWindow)
        case .quicklinkPassesSelectedText: return bind(settings, \.quicklinkPassesSelectedText)
        case .quicklinkConfirmsBeforeDelete: return bind(settings, \.quicklinkConfirmsBeforeDelete)
        case .quicklinkCommands: return launcher.commandsBinding(for: key, owner: .quicklinks)
        case .appleShortcutsEnabled: return bind(settings, \.appleShortcutsEnabled)
        case .scriptCommandsCommands:
            return launcher.commandsBinding(for: key, owner: .scriptCommands)
        case .aiEnabled: return bind(settings, \.aiEnabled)
        case .aiWebSearch: return bind(ai, \.webSearchEnabled)
        case .aiChoices: return bind(ai, \.choicesEnabled)
        case .aiExpandsReasoning: return bind(ai, \.expandsReasoning)
        case .aiUsageMenuBar: return bind(ai, \.usageMenuBarEnabled)
        case .aiUsageAlerts: return bind(ai, \.usageAlertsEnabled)
        case .aiSystemPrompt: return bind(ai, \.systemPrompt)
        case .aiSystemPromptEnabled: return bind(ai, \.systemPromptEnabled)
        case .aiRetention: return bind(ai, \.retention)
        case .aiOpensTo: return bind(ai, \.opensTo)
        case .aiNewChatAfter: return bind(ai, \.newChatAfter)
        case .aiToolRounds: return bind(ai, \.toolRounds)
        case .aiCommands: return launcher.commandsBinding(for: key, owner: .ai)
        case .quickActionLanguage: return bind(quickActions, \.settings.targetLanguage)
        case .quickActionCommands: return launcher.commandsBinding(for: key, owner: .quickActions)
        case .fileSearchEnabled: return bind(settings, \.fileSearchEnabled)
        case .fileSearchScopes: return bind(settings, \.fileSearchScopes)
        case .fileSearchIncludesHiddenFiles: return bind(settings, \.fileSearchIncludesHiddenFiles)
        case .fileSearchIgnorePatterns: return bind(settings, \.fileSearchIgnorePatterns)
        case .fileSearchRemovedDefaultPatterns:
            return bind(settings, \.fileSearchRemovedDefaultPatterns)
        case .fileSearchShowInLauncher: return bind(settings, \.fileSearchShowInLauncher)
        case .fileSearchCommands: return launcher.commandsBinding(for: key, owner: .fileSearch)
        case .notesEnabled: return bind(settings, \.notesEnabled)
        case .notesRendersMarkdown: return bind(settings, \.notesRendersMarkdown)
        case .notesShowsFormattingBar: return bind(settings, \.notesShowsFormattingBar)
        case .notesShowsInMenuBar: return bind(settings, \.notesShowsInMenuBar)
        case .notesFolder: return bind(settings, \.notesFolder, accept: folder)
        case .notesCommands: return launcher.commandsBinding(for: key, owner: .notes)
        case .dictationMode: return bind(settings, \.dictationMode)
        case .dictationShortcut:
            return shortcuts.binding(for: key, action: .dictation, name: String(localized: "Dictation"))
        case .dictationPlaysSounds: return bind(settings, \.dictationPlaysSounds)
        case .dictationModel: return bind(settings, \.dictationModel)
        case .dictationMicrophone: return bind(settings, \.dictationMicrophone)
        case .dictationDestination: return bind(settings, \.dictationDestination)
        case .dictationAdaptsCapitalization: return bind(settings, \.dictationAdaptsCapitalization)
        case .dictationLiveInsertion: return bind(settings, \.dictationLiveInsertion)
        case .dictationIdleRelease: return bind(settings, \.dictationIdleRelease)
        case .dictationLanguage:
            return bind(settings, \.dictationLanguage) { language in
                guard let language else { return .some(nil) }
                return DictationLanguage(rawValue: language) == nil ? nil : .some(language)
            }
        case .snippetsShowInLauncher: return bind(settings, \.snippetsShowInLauncher)
        case .snippetsFolder: return bind(settings, \.snippetsFolder, accept: folder)
        case .snippetDefaultAction: return bind(settings, \.snippetDefaultAction)
        case .snippetsCommands: return launcher.commandsBinding(for: key, owner: .snippets)
        case .navigationEnabled: return bind(settings, \.navigationEnabled)
        case .menuSearchShowsAppleMenu: return bind(settings, \.menuSearchShowsAppleMenu)
        case .windowSwitcherStyle: return bind(settings, \.windowSwitcherStyle)
        case .menuSearchDisabledApps: return bind(settings, \.menuSearchDisabledApps)
        case .navigationCommands: return launcher.commandsBinding(for: key, owner: .navigation)
        case .windowManagementEnabled: return bind(settings, \.windowManagementEnabled)
        case .windowManagementShowInLauncher:
            return bind(settings, \.windowManagementShowInLauncher)
        case .windowGap:
            return bind(settings, \.windowGap) {
                WindowPlacementEngine.gapRange.contains($0) ? $0 : nil
            }
        case .windowCycle: return bind(settings, \.windowCycle)
        case .windowWrapsDisplays: return bind(settings, \.windowWrapsDisplays)
        case .windowKeepsProportions: return bind(settings, \.windowKeepsProportions)
        case .windowLayoutsShowInLauncher: return bind(settings, \.windowLayoutsShowInLauncher)
        case .windowRoomsShowInLauncher: return bind(settings, \.windowRoomsShowInLauncher)
        case .windowShortcuts: return windowManagement.commandShortcutsBinding(for: key)
        case .windowAliases: return windowManagement.commandAliasesBinding(for: key)
        case .customWindowSizes: return windowManagement.customSizesBinding(for: key)
        case .windowLayouts: return windowManagement.layoutsBinding(for: key)
        case .windowRooms: return windowManagement.roomsBinding(for: key)
        case .windowManagementCommands:
            return launcher.commandsBinding(for: key, owner: .windowManagement)
        case .clipboardEnabled: return bind(settings, \.clipboardEnabled)
        case .clipboardRetention: return bind(settings, \.clipboardRetention)
        case .clipboardDefaultAction: return bind(settings, \.clipboardDefaultAction)
        case .clipboardDisabledApps: return bind(settings, \.clipboardDisabledApps)
        case .clipboardCommands: return launcher.commandsBinding(for: key, owner: .clipboard)
        case .emojiSkinTone: return bind(settings, \.emojiSkinTone)
        case .emojiGridColumns: return bind(settings, \.emojiGridColumns)
        case .emojiCommands: return launcher.commandsBinding(for: key, owner: .emoji)
        case .calendarShowInLauncher: return bind(settings, \.calendarShowInLauncher)
        case .calendarLauncherLimit: return bind(settings, \.calendarLauncherLimit)
        case .calendarSpan: return bind(settings, \.calendarSpan)
        case .joinWindowMinutes: return bind(settings, \.joinWindowMinutes)
        case .autoJoinConfirms: return bind(settings, \.autoJoinConfirms)
        case .autoJoinNamedProvidersOnly: return bind(settings, \.autoJoinNamedProvidersOnly)
        case .meetingBrowser: return bind(settings, \.meetingBrowserBundleID)
        case .calendarMenuBarDisplay: return bind(settings, \.calendarMenuBarDisplay)
        case .menuBarEvents: return bind(settings, \.menuBarEvents)
        case .menuBarLinkedEventsOnly: return bind(settings, \.menuBarLinkedEventsOnly)
        case .calendarMenuBarHidesWhenEmpty: return bind(settings, \.calendarMenuBarHidesWhenEmpty)
        case .hideCurrentEvent: return bind(settings, \.hideCurrentEvent)
        case .calendarCommands: return launcher.commandsBinding(for: key, owner: .calendar)
        case .extensionsShowInLauncher: return bind(settings, \.extensionsShowInLauncher)
        case .browserApps:
            return bind(settings, \.browserApps) { chosen in
                chosen.allSatisfy { BrowserApp(rawValue: $0) != nil }
                    ? BrowserApp.decode(chosen).map(\.rawValue) : nil
            }
        case .browserTabsShowInLauncher: return bind(settings, \.browserTabsShowInLauncher)
        case .browserCommands: return launcher.commandsBinding(for: key, owner: .browser)
        case .screenCaptureDetectsCodes: return bind(settings, \.screenCaptureDetectsCodes)
        case .screenCaptureSavesScreenshots: return bind(settings, \.screenCaptureSavesScreenshots)
        case .screenCaptureQuickAccess: return bind(settings, \.screenCaptureQuickAccess)
        case .screenCaptureQuickAccessCorner: return bind(settings, \.screenCaptureQuickAccessCorner)
        case .screenCaptureTimerDelay: return bind(settings, \.screenCaptureTimerDelay)
        case .screenCaptureFreezeScreen: return bind(settings, \.screenCaptureFreezeScreen)
        case .screenCaptureHideDesktopIcons: return bind(settings, \.screenCaptureHideDesktopIcons)
        case .screenCaptureRecordingFormat: return bind(settings, \.screenCaptureRecordingFormat)
        case .screenCaptureRecordingAudio: return bind(settings, \.screenCaptureRecordingAudio)
        case .screenCaptureSavesRecordings: return bind(settings, \.screenCaptureSavesRecordings)
        case .screenCaptureMicrophone: return bind(settings, \.screenCaptureMicrophone)
        case .screenCaptureRecordingCountdown: return bind(settings, \.screenCaptureRecordingCountdown)
        case .screenCaptureFolder: return bind(settings, \.screenCaptureFolder, accept: folder)
        case .screenCaptureCommands: return launcher.commandsBinding(for: key, owner: .screenCapture)
        case .timersPlaySound: return bind(settings, \.timersPlaySound)
        case .utilitiesCommands: return launcher.commandsBinding(for: key, owner: .utilities)
        case .contactsShowInLauncher: return bind(settings, \.contactsShowInLauncher)
        case .contactsCommands: return launcher.commandsBinding(for: key, owner: .contacts)
        case .notchEnabled: return bind(settings, \.notchEnabled)
        case .notchScreenMode: return bind(settings, \.notchScreenMode)
        case .notchNonNotchStyle: return bind(settings, \.notchNonNotchStyle)
        case .notchIslandMaterial: return bind(settings, \.notchIslandMaterial)
        case .notchHomeLayout: return bind(settings, \.notchHomeLayout)
        case .notchShowsAgentFace: return bind(settings, \.notchShowsAgentFace)
        case .notchShowInFullScreen: return bind(settings, \.notchShowInFullScreen)
        case .notchOpenOnHover: return bind(settings, \.notchOpenOnHover)
        case .notchHoverDelay: return bind(settings, \.notchHoverDelay)
        case .notchHapticsEnabled: return bind(settings, \.notchHapticsEnabled)
        case .notchShowsNowPlaying: return bind(settings, \.notchShowsNowPlaying)
        case .notchShowsTimers: return bind(settings, \.notchShowsTimers)
        case .notchShowsKeepAwake: return bind(settings, \.notchShowsKeepAwake)
        case .notchShowsCharging: return bind(settings, \.notchShowsCharging)
        case .notchShowsVolumeHUD: return bind(settings, \.notchShowsVolumeHUD)
        case .notchShowsBatteryHUD: return bind(settings, \.notchShowsBatteryHUD)
        case .notchShowsTimerFinishedHUD: return bind(settings, \.notchShowsTimerFinishedHUD)
        case .notchAIAgentsEnabled: return bind(settings, \.notchAIAgentsEnabled)
        case .notchLyricsEnabled: return bind(settings, \.notchLyricsEnabled)
        case .notchShowsMicrophone: return bind(settings, \.notchShowsMicrophone)
        case .notchShowsDownloadsHUD: return bind(settings, \.notchShowsDownloadsHUD)
        case .notchShowsScreenshotsHUD: return bind(settings, \.notchShowsScreenshotsHUD)
        case .notchDisplayControlEnabled: return bind(settings, \.notchDisplayControlEnabled)
        case .notchCommands: return launcher.commandsBinding(for: key, owner: .notch)
        case .menuBarDisplayMode: return bind(settings, \.menuBarDisplayMode)
        case .menuBarAlwaysHiddenEnabled: return bind(settings, \.menuBarAlwaysHiddenEnabled)
        case .menuBarToggleIcon: return bind(settings, \.menuBarToggleIcon)
        case .menuBarShowOnHover: return bind(settings, \.menuBarShowOnHover)
        case .menuBarShowOnClick: return bind(settings, \.menuBarShowOnClick)
        case .menuBarShowOnScroll: return bind(settings, \.menuBarShowOnScroll)
        case .menuBarAutoRehide: return bind(settings, \.menuBarAutoRehide)
        case .menuBarRehideDelay: return bind(settings, \.menuBarRehideDelay)
        case .menuBarCommands: return launcher.commandsBinding(for: key, owner: .menuBar)
        case .keepAwakeEnabled: return bind(settings, \.keepAwakeEnabled)
        case .keepAwakeMode: return bind(settings, \.keepAwakeMode)
        case .keepAwakeMenuBarVisibility: return bind(settings, \.keepAwakeMenuBarVisibility)
        case .keepAwakeShowsCountdown: return bind(settings, \.keepAwakeShowsCountdown)
        case .keepAwakeClickAction: return bind(settings, \.keepAwakeClickAction)
        case .keepAwakeDefaultDuration:
            return bind(settings, \.keepAwakeDefaultDuration) { $0 == 0 || (60...(24 * 3600)).contains($0) ? $0 : nil }
        case .keepAwakePresets:
            return bind(settings, \.keepAwakePresets) { values in
                guard !values.isEmpty, values.allSatisfy({ (60...(24 * 3600)).contains($0) }) else {
                    return nil
                }
                return KeepAwakePresets.sanitized(values)
            }
        case .keepAwakeStartAtLaunch: return bind(settings, \.keepAwakeStartAtLaunch)
        case .keepAwakeNudgeUserActivity: return bind(settings, \.keepAwakeNudgeUserActivity)
        case .keepAwakeEndingWarningMinutes:
            return bind(settings, \.keepAwakeEndingWarningMinutes) { (0...60).contains($0) ? $0 : nil }
        case .keepAwakeEndOnLowBattery: return bind(settings, \.keepAwakeEndOnLowBattery)
        case .keepAwakeLowBatteryThreshold:
            return bind(settings, \.keepAwakeLowBatteryThreshold) {
                KeepAwakePresets.batteryThresholdRange.contains($0) ? $0 : nil
            }
        case .keepAwakeEndOnPowerDisconnect: return bind(settings, \.keepAwakeEndOnPowerDisconnect)
        case .keepAwakeEndClosedLidOnLowBattery:
            return bind(settings, \.keepAwakeEndClosedLidOnLowBattery)
        case .keepAwakeClosedLidBatteryThreshold:
            return bind(settings, \.keepAwakeClosedLidBatteryThreshold) {
                KeepAwakePresets.batteryThresholdRange.contains($0) ? $0 : nil
            }
        case .keepAwakeTriggers:
            return bind(settings, \.keepAwakeTriggers) { triggers in
                triggers.map { trigger in
                    var copy = trigger
                    copy.allowClosedLid = false
                    return copy
                }
            }
        case .keepAwakeCommands: return launcher.commandsBinding(for: key, owner: .keepAwake)
        case .shelfShakeToSummon: return bind(settings, \.shelfShakeToSummon)
        case .shelfShakeSensitivity: return bind(settings, \.shelfShakeSensitivity)
        case .shelfShakeModifier: return bind(settings, \.shelfShakeModifier)
        case .shelfShowsInMenuBar: return bind(settings, \.shelfShowsInMenuBar)
        case .shelfAutoCloseWhenEmpty: return bind(settings, \.shelfAutoCloseWhenEmpty)
        case .shelfDefaultLayout: return bind(settings, \.shelfDefaultLayout)
        case .shelfInstantActions:
            return bind(settings, \.shelfInstantActions) { chosen in
                chosen.allSatisfy { ShelfInstantActionID(rawValue: $0) != nil }
                    ? ShelfInstantActionID.sanitize(chosen).map(\.rawValue) : nil
            }
        case .shelfDefaultResizePreset: return bind(settings, \.shelfDefaultResizePreset)
        case .shelfCommands: return launcher.commandsBinding(for: key, owner: .shelf)
        case .folderRulesCommands: return launcher.commandsBinding(for: key, owner: .folderRules)
        case .mouseScrollSmoothEnabled: return bind(settings, \.mouseScrollSmoothEnabled)
        case .mouseScrollReverseVertical: return bind(settings, \.mouseScrollReverseVertical)
        case .mouseScrollReverseHorizontal: return bind(settings, \.mouseScrollReverseHorizontal)
        case .mouseScrollPreset: return bind(settings, \.mouseScrollPreset)
        case .mouseScrollStepSize:
            return bind(settings, \.mouseScrollStepSize) {
                MouseScrollBounds.stepSizeRange.contains($0) ? $0 : nil
            }
        case .mouseScrollDurationMs:
            return bind(settings, \.mouseScrollDurationMs) {
                MouseScrollBounds.durationMsRange.contains($0) ? $0 : nil
            }
        case .mouseScrollAccelerationPercent:
            return bind(settings, \.mouseScrollAccelerationPercent) {
                MouseScrollBounds.accelerationPercentRange.contains($0) ? $0 : nil
            }
        case .mouseScrollHorizontalModifier: return bind(settings, \.mouseScrollHorizontalModifier)
        case .mouseScrollBoostModifier: return bind(settings, \.mouseScrollBoostModifier)
        case .mouseScrollBoostMultiplier:
            return bind(settings, \.mouseScrollBoostMultiplier) {
                MouseScrollBounds.boostMultiplierRange.contains($0) ? $0 : nil
            }
        case .mouseScrollBypassModifier: return bind(settings, \.mouseScrollBypassModifier)
        case .mouseScrollSideButtons: return bind(settings, \.mouseScrollSideButtons)
        case .mouseScrollMiddleClickAction: return bind(settings, \.mouseScrollMiddleClickAction)
        case .mouseScrollExceptionMode: return bind(settings, \.mouseScrollExceptionMode)
        case .mouseScrollAppRules:
            return bind(settings, \.mouseScrollAppRules) { MouseScrollBounds.sanitizedRules($0) }
        case .mouseScrollCommands: return launcher.commandsBinding(for: key, owner: .mouseScroll)
        case .diskUsageDefaultVisualization: return bind(settings, \.diskUsageDefaultVisualization)
        case .diskUsageSizeMetric: return bind(settings, \.diskUsageSizeMetric)
        case .diskUsageTreatPackagesAsFiles: return bind(settings, \.diskUsageTreatPackagesAsFiles)
        case .diskUsageCommands: return launcher.commandsBinding(for: key, owner: .diskUsage)
        case .bluetoothShowsMenuBarOverview: return bind(settings, \.bluetoothShowsMenuBarOverview)
        case .bluetoothOverviewStyle: return bind(settings, \.bluetoothOverviewStyle)
        case .bluetoothConnectionHUDEnabled: return bind(settings, \.bluetoothConnectionHUDEnabled)
        case .bluetoothSoundMode: return bind(settings, \.bluetoothSoundMode)
        case .bluetoothLowBatteryAlertEnabled: return bind(settings, \.bluetoothLowBatteryAlertEnabled)
        case .bluetoothLowBatteryThreshold:
            return bind(settings, \.bluetoothLowBatteryThreshold) {
                BluetoothBatteryAlertPolicy.thresholdChoices.contains($0) ? $0 : nil
            }
        case .bluetoothCommands: return launcher.commandsBinding(for: key, owner: .bluetooth)
        case .systemStatsShowInMenuBar: return bind(settings, \.systemStatsMenuBarVisible)
        case .systemStatsCombinedMenuBar: return bind(settings, \.systemStatsCombinedMenuBar)
        case .systemStatsUpdateInterval: return bind(settings, \.systemStatsUpdateInterval)
        case .systemStatsDisplayStyle: return bind(settings, \.systemStatsDisplayStyle)
        case .systemStatsSensors:
            return bind(settings, \.systemStatsSensors) { SystemStatsConfiguration.sanitize($0) }
        case .systemStatsCommands: return launcher.commandsBinding(for: key, owner: .systemStats)
        case .audioMenuBarStyle: return bind(settings, \.audioMenuBarStyle)
        case .audioMicMuteMode: return bind(settings, \.audioMicMuteMode)
        case .audioPlayMuteSound: return bind(settings, \.audioPlayMuteSound)
        case .audioShowMicMutedBadge: return bind(settings, \.audioShowMicMutedBadge)
        case .audioMicBadgeCorner: return bind(settings, \.audioMicBadgeCorner)
        case .audioUnmuteMicOnQuit: return bind(settings, \.audioUnmuteMicOnQuit)
        case .audioPreventBluetoothMicHijack: return bind(settings, \.audioPreventBluetoothMicHijack)
        case .audioPinSystemAlertsToBuiltIn: return bind(settings, \.audioPinSystemAlertsToBuiltIn)
        case .audioAutoSwitchOutput: return bind(settings, \.audioAutoSwitchOutput)
        case .audioAutoSwitchInput: return bind(settings, \.audioAutoSwitchInput)
        case .audioCommands: return launcher.commandsBinding(for: key, owner: .audio)
        case .keystrokeOverlayShowMenuBarIcon: return bind(settings, \.keystrokeOverlayShowMenuBarIcon)
        case .keystrokeOverlayCaptureMode: return bind(settings, \.keystrokeOverlayCaptureMode)
        case .keystrokeOverlayTheme: return bind(settings, \.keystrokeOverlayTheme)
        case .keystrokeOverlaySize: return bind(settings, \.keystrokeOverlaySize)
        case .keystrokeOverlayOpacity:
            return bind(settings, \.keystrokeOverlayOpacity) {
                KeystrokeOverlayConfig.opacityRange.contains($0) ? $0 : nil
            }
        case .keystrokeOverlayLingerDuration:
            return bind(settings, \.keystrokeOverlayLingerDuration) {
                KeystrokeOverlayConfig.lingerRange.contains($0) ? $0 : nil
            }
        case .keystrokeOverlayMaxLines:
            return bind(settings, \.keystrokeOverlayMaxLines) {
                KeystrokeOverlayConfig.maxLinesRange.contains($0) ? $0 : nil
            }
        case .keystrokeOverlayAnchor: return bind(settings, \.keystrokeOverlayAnchor)
        case .keystrokeOverlayDisplayTarget: return bind(settings, \.keystrokeOverlayDisplayTarget)
        case .keystrokeOverlayShowMouseClicks: return bind(settings, \.keystrokeOverlayShowMouseClicks)
        case .keystrokeOverlayExcludedBundleIDs:
            return bind(settings, \.keystrokeOverlayExcludedBundleIDs)
        case .keystrokeOverlayCommands:
            return launcher.commandsBinding(for: key, owner: .keystrokeOverlay)
        case .idleAppsRules:
            return bind(settings, \.idleAppsRules) {
                IdleAppsBounds.sanitizedRules($0, excludingBundleID: Bundle.main.bundleIdentifier)
            }
        case .idleAppsSkipAudioApps: return bind(settings, \.idleAppsSkipAudioApps)
        case .idleAppsSkipFullscreenApps: return bind(settings, \.idleAppsSkipFullscreenApps)
        case .idleAppsNotifyHUD: return bind(settings, \.idleAppsNotifyHUD)
        case .idleAppsCommands: return launcher.commandsBinding(for: key, owner: .idleApps)
        case .defaultAppsCommands: return launcher.commandsBinding(for: key, owner: .defaultApps)
        case .keyboardCleanAutoUnlockSeconds:
            return bind(settings, \.keyboardCleanAutoUnlockSeconds) {
                KeyboardCleanSafetyPolicy.clampedConfiguredDuration($0)
            }
        case .keyboardCleanUnlockShortcut: return bind(settings, \.keyboardCleanUnlockShortcut)
        case .keyboardCleanLockPointerByDefault:
            return bind(settings, \.keyboardCleanLockPointerByDefault)
        case .keyboardCleanOverlayPlacement: return bind(settings, \.keyboardCleanOverlayPlacement)
        case .keyboardCleanPlaysSound: return bind(settings, \.keyboardCleanPlaysSound)
        case .keyboardCleanShowInMenuBar: return bind(settings, \.keyboardCleanShowInMenuBar)
        case .keyboardCleanCommands:
            return launcher.commandsBinding(for: key, owner: .keyboardClean)
        case .windowGesturesTitlebarEnabled: return bind(settings, \.windowGesturesTitlebarEnabled)
        case .windowGesturesMenuBarEnabled: return bind(settings, \.windowGesturesMenuBarEnabled)
        case .windowGesturesDockEnabled: return bind(settings, \.windowGesturesDockEnabled)
        case .windowGesturesSuperchargeModifier:
            return bind(settings, \.windowGesturesSuperchargeModifier)
        case .windowGesturesDisplaySwipeModifier:
            return bind(settings, \.windowGesturesDisplaySwipeModifier)
        case .windowGesturesSensitivity: return bind(settings, \.windowGesturesSensitivity)
        case .windowGesturesDiagonalsEnabled: return bind(settings, \.windowGesturesDiagonalsEnabled)
        case .windowGesturesHapticsEnabled: return bind(settings, \.windowGesturesHapticsEnabled)
        case .windowGesturesPreviewEnabled: return bind(settings, \.windowGesturesPreviewEnabled)
        case .windowGesturesDragSnapEnabled:
            return bind(settings, \.windowGesturesDragSnapEnabled)
        case .windowGesturesMappings: return bind(settings, \.windowGesturesMappings)
        case .windowGesturesExcludedBundleIDs:
            return bind(settings, \.windowGesturesExcludedBundleIDs) {
                WindowGestureExclusionPolicy.sanitizedBundleIDs($0)
            }
        case .windowGesturesCommands:
            return launcher.commandsBinding(for: key, owner: .windowGestures)
        case .scratchpadCalcShowInMenuBar:
            return bind(settings, \.scratchpadCalcShowInMenuBar)
        case .scratchpadCalcFloatOnTop:
            return bind(settings, \.scratchpadCalcFloatOnTop)
        case .scratchpadCalcFontSize:
            return bind(settings, \.scratchpadCalcFontSize) { min(max($0, 12), 24) }
        case .scratchpadCalcDefaultCurrency:
            return bind(settings, \.scratchpadCalcDefaultCurrency)
        case .scratchpadCalcPrecision:
            return bind(settings, \.scratchpadCalcPrecision) { min(max($0, 0), 8) }
        case .scratchpadCalcGroupThousands:
            return bind(settings, \.scratchpadCalcGroupThousands)
        case .scratchpadCalcCSSBaseFontSize:
            return bind(settings, \.scratchpadCalcCSSBaseFontSize) { min(max($0, 8), 32) }
        case .scratchpadCalcScreenPPI:
            return bind(settings, \.scratchpadCalcScreenPPI) { min(max($0, 36), 600) }
        case .scratchpadCalcCommands:
            return launcher.commandsBinding(for: key, owner: .scratchpadCalc)
        case .filePreviewReplacesFileSearchQuickLook:
            return bind(settings, \.filePreviewReplacesFileSearchQuickLook)
        case .filePreviewReplacesShelfQuickLook:
            return bind(settings, \.filePreviewReplacesShelfQuickLook)
        case .filePreviewReplacesFinderSpace:
            return bind(settings, \.filePreviewReplacesFinderSpace)
        case .filePreviewCodeFontSize: return bind(settings, \.filePreviewCodeFontSize)
        case .filePreviewWordWrap: return bind(settings, \.filePreviewWordWrap)
        case .filePreviewShowInspector: return bind(settings, \.filePreviewShowInspector)
        case .filePreviewImageBackdrop: return bind(settings, \.filePreviewImageBackdrop)
        case .filePreviewCommands:
            return launcher.commandsBinding(for: key, owner: .filePreview)
        case .onePasswordDefaultAction:
            return bind(settings, \.onePasswordDefaultAction)
        case .onePasswordClipboardClearDelay:
            return bind(settings, \.onePasswordClipboardClearDelay)
        case .onePasswordCommands:
            return launcher.commandsBinding(for: key, owner: .onePassword)
        case .utilitiesAutoOptimizeClipboard:
            return bind(settings, \.autoOptimizeClipboardEnabled)
        case .utilitiesBatteryChargeGuardTarget:
            return bind(settings, \.batteryChargeGuardTarget)
        case .utilitiesWindowDimmerEnabled:
            return bind(settings, \.windowDimmerEnabled)
        case .utilitiesWindowDimmerOpacity:
            return bind(settings, \.windowDimmerOpacity) {
                (WindowDimmerPolicy.minOpacity...WindowDimmerPolicy.maxOpacity).contains($0)
                    ? $0 : nil
            }
        case .utilitiesVolumesAutoEjectOnSleep:
            return bind(settings, \.volumesAutoEjectOnSleep)
        case .utilitiesWeatherUnit:
            return bind(settings, \.weatherUnit)
        }
    }

    /// A folder is absolute or under `~/`; null puts it back in Application Support.
    private static func folder(_ path: String?) -> String?? {
        guard let path else { return .some(nil) }
        return AppPaths.isFolderPath(path) ? path : nil
    }
}

extension PopToRootTimeout: SettingsFileRawValue {}
extension EscapeKeyBehavior: SettingsFileRawValue {}
extension CommandID: SettingsFileRawValue {}
extension KeepAwakeMode: SettingsFileRawValue {}
extension ScreenCaptureQuickAccessCorner: SettingsFileRawValue {}
extension ScreenCaptureTimerDelay: SettingsFileRawValue {}
extension ScreenCaptureMicrophone: SettingsFileRawValue {}
extension ScreenCaptureRecordingFormat: SettingsFileRawValue {}
extension WeatherUnit: SettingsFileRawValue {}
extension BatteryChargeGuardTarget: SettingsFileRawValue {}
extension NotchScreenMode: SettingsFileRawValue {}
extension NotchNonNotchStyle: SettingsFileRawValue {}
extension NotchIslandMaterial: SettingsFileRawValue {}
extension NotchHomeLayout: SettingsFileRawValue {}
extension NotchHoverDelay: SettingsFileRawValue {}
extension KeepAwakeMenuBarVisibility: SettingsFileRawValue {}
extension KeepAwakeClickAction: SettingsFileRawValue {}
extension MouseScrollPreset: SettingsFileRawValue {}
extension MouseScrollModifier: SettingsFileRawValue {}
extension MouseScrollExceptionMode: SettingsFileRawValue {}
extension MouseScrollExceptionScope: SettingsFileRawValue {}
extension MouseScrollSideButtonMode: SettingsFileRawValue {}
extension MouseScrollMiddleClickAction: SettingsFileRawValue {}

extension MouseScrollAppRule: SettingsFileValue {
    init?(settingsJSON: SettingsFileJSON) {
        guard let bundleID = settingsJSON["bundleID"]?.string, !bundleID.isEmpty else { return nil }
        let scope: MouseScrollExceptionScope
        if let rawScope = settingsJSON["scope"] {
            guard let parsed = MouseScrollExceptionScope(settingsJSON: rawScope) else { return nil }
            scope = parsed
        } else {
            scope = .all
        }
        self.init(bundleID: bundleID, scope: scope)
    }

    var settingsJSON: SettingsFileJSON {
        .object([
            "bundleID": .string(bundleID),
            "scope": scope.settingsJSON
        ])
    }
}
extension DiskVisualizationMode: SettingsFileRawValue {}
extension DiskSizeMetric: SettingsFileRawValue {}
extension BluetoothOverviewStyle: SettingsFileRawValue {}
extension BluetoothSoundMode: SettingsFileRawValue {}
extension AudioMenuBarStyle: SettingsFileRawValue {}
extension AudioMicMuteMode: SettingsFileRawValue {}
extension AudioBadgeCorner: SettingsFileRawValue {}
extension IdleAppAction: SettingsFileRawValue {}

extension IdleAppRule: SettingsFileValue {
    init?(settingsJSON: SettingsFileJSON) {
        guard let bundleID = settingsJSON["bundleID"]?.string, !bundleID.isEmpty else { return nil }
        let action: IdleAppAction
        if let rawAction = settingsJSON["action"] {
            guard let parsed = IdleAppAction(settingsJSON: rawAction) else { return nil }
            action = parsed
        } else {
            action = .hide
        }
        let idleMinutes: Int
        if let rawMinutes = settingsJSON["idleMinutes"] {
            guard let parsed = rawMinutes.int else { return nil }
            idleMinutes = parsed
        } else {
            idleMinutes = 15
        }
        let isEnabled = settingsJSON["enabled"]?.bool ?? true
        self.init(bundleID: bundleID, action: action, idleMinutes: idleMinutes, isEnabled: isEnabled)
    }

    var settingsJSON: SettingsFileJSON {
        .object([
            "bundleID": .string(bundleID),
            "action": action.settingsJSON,
            "idleMinutes": idleMinutes.settingsJSON,
            "enabled": .bool(isEnabled)
        ])
    }
}
extension KeyboardCleanUnlockShortcut: SettingsFileRawValue {}
extension KeyboardCleanOverlayPlacement: SettingsFileRawValue {}
extension WindowGestureModifier: SettingsFileRawValue {}
extension WindowGestureSensitivity: SettingsFileRawValue {}
extension WindowSwitcherStyle: SettingsFileRawValue {}

extension WindowGestureMappings: SettingsFileValue {
    init?(settingsJSON: SettingsFileJSON) {
        guard let members = settingsJSON.members else { return nil }
        var overrides: [String: String] = [:]
        for member in members {
            guard let trigger = WindowGestureTrigger(rawValue: member.key),
                let rawAction = member.value.string,
                let action = WindowGestureAction(rawValue: rawAction)
            else { return nil }
            overrides[trigger.rawValue] = action.rawValue
        }
        self.init(overrides: overrides)
    }

    var settingsJSON: SettingsFileJSON {
        let members = WindowGestureTrigger.allCases.compactMap { trigger -> SettingsFileJSON.Member? in
            guard let raw = overrides[trigger.rawValue] else { return nil }
            return SettingsFileJSON.Member(key: trigger.rawValue, value: .string(raw))
        }
        return .object(members)
    }
}
extension FilePreviewCodeFontSize: SettingsFileRawValue {}
extension FilePreviewBackdropStyle: SettingsFileRawValue {}

extension KeepAwakeTrigger: SettingsFileValue {
    init?(settingsJSON: SettingsFileJSON) {
        guard let idString = settingsJSON["id"]?.string,
            let id = UUID(uuidString: idString),
            let isEnabled = settingsJSON["enabled"]?.bool,
            let kindName = settingsJSON["kind"]?.string
        else { return nil }
        let allowClosedLid = settingsJSON["allowClosedLid"]?.bool ?? false
        let kind: KeepAwakeTriggerKind
        switch kindName {
        case "app":
            guard let bundleID = settingsJSON["bundleID"]?.string, !bundleID.isEmpty else {
                return nil
            }
            let frontmost = settingsJSON["onlyWhenFrontmost"]?.bool ?? false
            kind = .app(bundleID: bundleID, onlyWhenFrontmost: frontmost)
        case "powerAdapter":
            kind = .powerAdapter
        case "externalDisplay":
            kind = .externalDisplay
        case "schedule":
            guard let rawDays = settingsJSON["weekdays"]?.items,
                let startMinutes = settingsJSON["startMinutes"]?.int,
                let endMinutes = settingsJSON["endMinutes"]?.int,
                (0..<KeepAwakeSchedule.minutesPerDay).contains(startMinutes),
                (0..<KeepAwakeSchedule.minutesPerDay).contains(endMinutes)
            else { return nil }
            let days = rawDays.compactMap(\.int)
            guard days.count == rawDays.count, !days.isEmpty,
                days.allSatisfy({ (1...7).contains($0) })
            else { return nil }
            kind = .schedule(
                KeepAwakeSchedule(
                    weekdays: Set(days), startMinutes: startMinutes, endMinutes: endMinutes))
        default:
            return nil
        }
        self.init(id: id, isEnabled: isEnabled, kind: kind, allowClosedLid: allowClosedLid)
    }

    var settingsJSON: SettingsFileJSON {
        var members: [SettingsFileJSON.Member] = [
            .init(key: "id", value: .string(id.uuidString)),
            .init(key: "enabled", value: .bool(isEnabled)),
            .init(key: "allowClosedLid", value: .bool(allowClosedLid))
        ]
        switch kind {
        case .app(let bundleID, let onlyWhenFrontmost):
            members.append(.init(key: "kind", value: .string("app")))
            members.append(.init(key: "bundleID", value: .string(bundleID)))
            members.append(.init(key: "onlyWhenFrontmost", value: .bool(onlyWhenFrontmost)))
        case .powerAdapter:
            members.append(.init(key: "kind", value: .string("powerAdapter")))
        case .externalDisplay:
            members.append(.init(key: "kind", value: .string("externalDisplay")))
        case .schedule(let schedule):
            members.append(.init(key: "kind", value: .string("schedule")))
            members.append(
                .init(
                    key: "weekdays",
                    value: .array(schedule.weekdays.sorted().map { .number(Double($0)) })))
            members.append(.init(key: "startMinutes", value: .number(Double(schedule.startMinutes))))
            members.append(.init(key: "endMinutes", value: .number(Double(schedule.endMinutes))))
        }
        return .object(members)
    }
}
extension ShelfShakeSensitivity: SettingsFileRawValue {}
extension ShelfShakeModifier: SettingsFileRawValue {}
extension ShelfLayoutMode: SettingsFileRawValue {}
extension ShelfImageResizePreset: SettingsFileRawValue {}
extension AppAppearance: SettingsFileRawValue {}
extension IconStyle: SettingsFileRawValue {}
extension AppLanguage: SettingsFileRawValue {}
extension InterfaceSize: SettingsFileRawValue {}
extension HyperKeyPhysicalKey: SettingsFileRawValue {}
extension HyperKeyQuickPress: SettingsFileRawValue {}
extension CalcNumberStyle: SettingsFileRawValue {}
extension CalcCopyFormat: SettingsFileRawValue {}
extension SearchSensitivity: SettingsFileRawValue {}
extension WindowCycle: SettingsFileRawValue {}
extension ClipboardDefaultAction: SettingsFileRawValue {}
extension SnippetDefaultAction: SettingsFileRawValue {}
extension EmojiSkinTone: SettingsFileRawValue {}
extension EmojiGridColumns: SettingsFileRawValue {}
extension DictationModel: SettingsFileRawValue {}
extension DictationMode: SettingsFileRawValue {}
extension DictationDestination: SettingsFileRawValue {}
extension DictationIdleRelease: SettingsFileRawValue {}
extension JoinWindow: SettingsFileRawValue {}
extension MenuBarDisplayMode: SettingsFileRawValue {}
extension MenuBarToggleIcon: SettingsFileRawValue {}
extension MenuBarRehideDelay: SettingsFileRawValue {}

extension ClipboardRetention: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .day: 1
        case .week: 7
        case .month: 30
        case .threeMonths: 90
        case .sixMonths: 180
        case .year: 365
        case .twoYears: 730
        case .forever: "forever"
        }
    }
}

extension AIRetention: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .week: 7
        case .month: 30
        case .threeMonths: 90
        case .forever: "forever"
        }
    }
}

extension AIOpensTo: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .recent: "recent"
        case .newConversation: "newConversation"
        }
    }
}

extension AINewChatAfter: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .twoMinutes: 2
        case .fiveMinutes: 5
        case .tenMinutes: 10
        case .thirtyMinutes: 30
        case .never: "never"
        }
    }
}

extension AIToolRounds: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .ten: 10
        case .twentyFive: 25
        case .fifty: 50
        case .hundred: 100
        case .unlimited: "unlimited"
        }
    }
}

extension CalendarLauncherLimit: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .one: 1
        case .three: 3
        case .five: 5
        case .all: "all"
        }
    }
}

extension MeetingSpan: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .today: "today"
        case .todayAndTomorrow: "todayAndTomorrow"
        case .nextSevenDays: "nextSevenDays"
        }
    }
}

extension CalendarMenuBarDisplay: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .disabled: "disabled"
        case .meetingIcon: "meetingIcon"
        case .meetingTitle: "meetingTitle"
        }
    }
}

extension MenuBarEvents: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .today: "today"
        case .two: 2
        case .five: 5
        case .ten: 10
        case .thirty: 30
        }
    }
}

extension HideCurrentEvent: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .dontHide: "never"
        case .automatically: 0
        case .afterFive: 5
        case .afterTen: 10
        case .afterThirty: 30
        }
    }
}

extension SystemStatsModule: SettingsFileRawValue {}
extension SystemStatsDisplayStyle: SettingsFileRawValue {}
extension SystemStatsUpdateInterval: SettingsFileRawValue {}
extension KeystrokeCaptureMode: SettingsFileRawValue {}
extension KeystrokeOverlayTheme: SettingsFileRawValue {}
extension KeystrokeOverlaySize: SettingsFileRawValue {}
extension KeystrokeOverlayAnchor: SettingsFileRawValue {}
extension KeystrokeOverlayDisplayTarget: SettingsFileRawValue {}
extension OnePasswordDefaultAction: SettingsFileRawValue {}
extension OnePasswordClipboardClearDelay: SettingsFileRawValue {}

extension SystemStatsSensorConfig: SettingsFileValue {
    init?(settingsJSON: SettingsFileJSON) {
        guard let moduleValue = settingsJSON["module"].flatMap(SystemStatsModule.init(settingsJSON:)),
            let isEnabled = settingsJSON["enabled"]?.bool
        else { return nil }
        let style: SystemStatsDisplayStyle?
        if let rawStyle = settingsJSON["style"] {
            if rawStyle == .null {
                style = nil
            } else if let parsed = SystemStatsDisplayStyle(settingsJSON: rawStyle) {
                style = parsed
            } else {
                return nil
            }
        } else {
            style = nil
        }
        self.init(module: moduleValue, isEnabled: isEnabled, style: style)
    }

    var settingsJSON: SettingsFileJSON {
        var members: [SettingsFileJSON.Member] = [
            .init(key: "module", value: module.settingsJSON),
            .init(key: "enabled", value: .bool(isEnabled))
        ]
        if let style {
            members.append(.init(key: "style", value: style.settingsJSON))
        }
        return .object(members)
    }
}
