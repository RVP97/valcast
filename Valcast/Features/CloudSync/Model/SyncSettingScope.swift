import Foundation

/// Which category carries each setting; nil keeps it on this Mac. Exhaustive by construction.
enum SyncSettingScope {
    /// Open at Login has no settings.json key: `LaunchAtLogin` owns it, not `UserDefaults`.
    static let launchAtLoginKey = "general.launchAtLogin"

    /// Extra settings outside settings.json that sync under `.otherSettings`.
    static let extraOtherSettingKeys: [String] = [
        "colorPicker.format",
        "extensions.packageManager",
        "extensions.customSearchPaths",
        "scriptCommands.directories",
        "keepAwake.closedLidDefault",
        "general.allowedDeepLinks"
    ]

    static func category(of key: String) -> SyncCategory? {
        if key == launchAtLoginKey { return .launchAtLogin }
        if extraOtherSettingKeys.contains(key) { return .otherSettings }
        return SettingsFileKey(rawValue: key).flatMap(category)
    }

    static var syncedKeys: [String] {
        [launchAtLoginKey]
            + extraOtherSettingKeys
            + SettingsFileKey.allCases.filter { category(of: $0) != nil }.map(\.rawValue)
    }

    static func category(of key: SettingsFileKey) -> SyncCategory? {
        switch key {
        // Hardware-specific audio device UID stays on each Mac.
        case .dictationMicrophone, .screenCaptureMicrophone:
            nil
        // Agent hooks are installed per Mac, so the switch that answers them stays with them.
        case .notchAIAgentsEnabled:
            nil
        // DDC support belongs to the displays wired to this Mac.
        case .notchDisplayControlEnabled:
            nil
        case .applicationsEnabled, .systemSettingsEnabled, .systemActionsEnabled,
            .builtInCommandsEnabled, .customCommandsEnabled, .quicklinksEnabled,
            .appleShortcutsEnabled, .aiEnabled, .fileSearchEnabled, .notesEnabled,
            .navigationEnabled, .windowManagementEnabled, .clipboardEnabled, .notchEnabled,
            .keepAwakeEnabled:
            .featureSwitches
        case .showInMenuBar: .showInMenuBar
        case .showInDock, .language, .searchScopes, .fileSearchScopes, .notesFolder,
            .snippetsFolder, .screenCaptureFolder, .keepAwakeTriggers:
            .otherSettings
        case .appearance, .animationsEnabled, .iconStyle: .appearance
        case .interfaceSize: .interfaceSize
        case .compactMode, .compactBarCommands: .windowMode
        case .aiSystemPrompt, .aiSystemPromptEnabled: .aiCommands
        case .aiRetention: .aiChats
        case .dictationMode, .dictationPlaysSounds, .dictationModel, .dictationDestination,
            .dictationAdaptsCapitalization, .dictationLiveInsertion, .dictationIdleRelease,
            .dictationLanguage:
            .dictation
        case .customWindowSizes, .windowLayouts, .windowRooms: .windowLayouts
        case .launcherShortcut, .hyperKey, .hyperKeyIncludesShift, .hyperKeyQuickPress,
            .hyperKeySecureInputCompatibility, .applications, .systemSettings, .systemActions,
            .builtInCommands, .quicklinkCommands, .aiCommands, .quickActionCommands,
            .dictationShortcut, .fileSearchCommands, .notesCommands, .snippetsCommands,
            .navigationCommands, .windowShortcuts, .windowAliases, .windowManagementCommands,
            .clipboardCommands, .emojiCommands, .calendarCommands, .screenCaptureCommands,
            .scriptCommandsCommands, .utilitiesCommands, .contactsCommands, .notchCommands,
            .menuBarCommands, .keepAwakeCommands, .shelfCommands, .folderRulesCommands,
            .mouseScrollCommands, .diskUsageCommands, .bluetoothCommands, .systemStatsCommands,
            .audioCommands, .keystrokeOverlayCommands, .idleAppsCommands, .defaultAppsCommands,
            .keyboardCleanCommands, .windowGesturesCommands, .scratchpadCalcCommands,
            .filePreviewCommands, .onePasswordCommands:
            .hotkeysAndAliases
        case .automaticallyCheckForUpdates, .popToRootTimeout, .escapeKeyBehavior,
            .autoSwitchInputSource, .supportReminders, .openOnCursorScreen, .paletteDraggable,
            .calcNumberStyle, .calcCopyFormat, .launcherShowsSuggestions, .rootSearchSensitivity,
            .customCommandsShowInLauncher, .quicklinksShowInLauncher, .quicklinkOpensNewWindow,
            .quicklinkPassesSelectedText, .quicklinkConfirmsBeforeDelete, .aiWebSearch,
            .aiChoices, .aiExpandsReasoning, .aiUsageMenuBar, .aiUsageAlerts, .aiOpensTo, .aiNewChatAfter,
            .aiToolRounds,
            .quickActionLanguage, .fileSearchIncludesHiddenFiles, .fileSearchIgnorePatterns,
            .fileSearchRemovedDefaultPatterns, .fileSearchShowInLauncher, .notesRendersMarkdown,
            .notesShowsFormattingBar, .notesShowsInMenuBar, .snippetsShowInLauncher,
            .snippetDefaultAction, .menuSearchShowsAppleMenu, .menuSearchDisabledApps,
            .windowSwitcherStyle,
            .windowManagementShowInLauncher, .windowGap, .windowCycle, .windowWrapsDisplays,
            .windowKeepsProportions, .windowLayoutsShowInLauncher, .windowRoomsShowInLauncher,
            .clipboardRetention, .clipboardDefaultAction, .clipboardDisabledApps, .emojiSkinTone,
            .emojiGridColumns, .calendarShowInLauncher, .calendarLauncherLimit, .calendarSpan,
            .joinWindowMinutes, .autoJoinConfirms, .autoJoinNamedProvidersOnly, .meetingBrowser,
            .calendarMenuBarDisplay, .menuBarEvents, .menuBarLinkedEventsOnly,
            .calendarMenuBarHidesWhenEmpty, .hideCurrentEvent, .extensionsShowInLauncher,
            .screenCaptureDetectsCodes, .screenCaptureSavesScreenshots, .screenCaptureQuickAccess,
            .screenCaptureQuickAccessCorner, .screenCaptureTimerDelay, .screenCaptureFreezeScreen,
            .screenCaptureHideDesktopIcons, .screenCaptureRecordingFormat,
            .screenCaptureRecordingAudio, .screenCaptureSavesRecordings,
            .screenCaptureRecordingCountdown, .keepAwakeMode,
            .keepAwakeMenuBarVisibility, .keepAwakeShowsCountdown, .keepAwakeClickAction,
            .keepAwakeDefaultDuration, .keepAwakePresets, .keepAwakeStartAtLaunch,
            .keepAwakeNudgeUserActivity, .keepAwakeEndingWarningMinutes,
            .keepAwakeEndOnLowBattery, .keepAwakeLowBatteryThreshold,
            .keepAwakeEndOnPowerDisconnect, .keepAwakeEndClosedLidOnLowBattery,
            .keepAwakeClosedLidBatteryThreshold, .timersPlaySound, .browserTabsShowInLauncher,
            .contactsShowInLauncher, .notchScreenMode, .notchNonNotchStyle, .notchIslandMaterial,
            .notchHomeLayout, .notchShowsAgentFace, .notchShowInFullScreen,
            .notchOpenOnHover, .notchHoverDelay, .notchHapticsEnabled, .notchShowsNowPlaying,
            .notchShowsTimers, .notchShowsKeepAwake, .notchShowsCharging, .notchShowsVolumeHUD,
            .notchShowsBatteryHUD, .notchShowsTimerFinishedHUD, .notchLyricsEnabled,
            .notchShowsMicrophone, .notchShowsDownloadsHUD, .notchShowsScreenshotsHUD,
            .menuBarDisplayMode, .menuBarAlwaysHiddenEnabled,
            .menuBarToggleIcon, .menuBarShowOnHover, .menuBarShowOnClick, .menuBarShowOnScroll,
            .menuBarAutoRehide, .menuBarRehideDelay,
            .shelfShakeToSummon, .shelfShakeSensitivity,
            .shelfShakeModifier, .shelfShowsInMenuBar, .shelfAutoCloseWhenEmpty,
            .shelfDefaultLayout, .shelfInstantActions, .shelfDefaultResizePreset,
            .mouseScrollSmoothEnabled, .mouseScrollReverseVertical, .mouseScrollReverseHorizontal,
            .mouseScrollPreset, .mouseScrollStepSize, .mouseScrollDurationMs,
            .mouseScrollAccelerationPercent, .mouseScrollHorizontalModifier,
            .mouseScrollBoostModifier, .mouseScrollBoostMultiplier, .mouseScrollBypassModifier,
            .mouseScrollSideButtons, .mouseScrollMiddleClickAction, .mouseScrollExceptionMode,
            .mouseScrollAppRules,
            .diskUsageDefaultVisualization, .diskUsageSizeMetric, .diskUsageTreatPackagesAsFiles,
            .bluetoothShowsMenuBarOverview, .bluetoothOverviewStyle,
            .bluetoothConnectionHUDEnabled, .bluetoothSoundMode,
            .bluetoothLowBatteryAlertEnabled, .bluetoothLowBatteryThreshold,
            .systemStatsShowInMenuBar, .systemStatsCombinedMenuBar, .systemStatsUpdateInterval,
            .systemStatsDisplayStyle, .systemStatsSensors,
            .audioMenuBarStyle, .audioMicMuteMode, .audioPlayMuteSound, .audioShowMicMutedBadge,
            .audioMicBadgeCorner, .audioUnmuteMicOnQuit, .audioPreventBluetoothMicHijack,
            .audioPinSystemAlertsToBuiltIn, .audioAutoSwitchOutput, .audioAutoSwitchInput,
            .keystrokeOverlayShowMenuBarIcon, .keystrokeOverlayCaptureMode, .keystrokeOverlayTheme,
            .keystrokeOverlaySize, .keystrokeOverlayOpacity, .keystrokeOverlayLingerDuration,
            .keystrokeOverlayMaxLines, .keystrokeOverlayAnchor, .keystrokeOverlayDisplayTarget,
            .keystrokeOverlayShowMouseClicks, .keystrokeOverlayExcludedBundleIDs,
            .idleAppsRules, .idleAppsSkipAudioApps, .idleAppsSkipFullscreenApps,
            .idleAppsNotifyHUD,
            .keyboardCleanAutoUnlockSeconds, .keyboardCleanUnlockShortcut,
            .keyboardCleanLockPointerByDefault, .keyboardCleanOverlayPlacement,
            .keyboardCleanPlaysSound, .keyboardCleanShowInMenuBar,
            .windowGesturesTitlebarEnabled, .windowGesturesMenuBarEnabled,
            .windowGesturesDockEnabled, .windowGesturesSuperchargeModifier,
            .windowGesturesDisplaySwipeModifier, .windowGesturesSensitivity,
            .windowGesturesDiagonalsEnabled, .windowGesturesHapticsEnabled,
            .windowGesturesPreviewEnabled, .windowGesturesDragSnapEnabled, .windowGesturesMappings,
            .windowGesturesExcludedBundleIDs,
            .scratchpadCalcShowInMenuBar, .scratchpadCalcFloatOnTop,
            .scratchpadCalcFontSize, .scratchpadCalcDefaultCurrency,
            .scratchpadCalcPrecision, .scratchpadCalcGroupThousands,
            .scratchpadCalcCSSBaseFontSize, .scratchpadCalcScreenPPI,
            .filePreviewReplacesFileSearchQuickLook, .filePreviewReplacesShelfQuickLook,
            .filePreviewReplacesFinderSpace,
            .filePreviewCodeFontSize, .filePreviewWordWrap, .filePreviewShowInspector,
            .filePreviewImageBackdrop,
            .onePasswordDefaultAction, .onePasswordClipboardClearDelay,
            .utilitiesAutoOptimizeClipboard, .utilitiesBatteryChargeGuardTarget,
            .utilitiesWindowDimmerEnabled, .utilitiesWindowDimmerOpacity, .utilitiesWeatherUnit:
            .otherSettings
        case .utilitiesVolumesAutoEjectOnSleep: nil
        case .browserApps: nil
        case .browserCommands: .hotkeysAndAliases
        }
    }
}
