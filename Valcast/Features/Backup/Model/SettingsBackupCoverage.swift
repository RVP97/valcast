import Foundation

/// What `SettingsBackup.SettingsData` carries, written out so a new setting has to be considered.
enum SettingsBackupCoverage {
    static let mirrored: [String: AppSettingsKey] = [
        "clipboardEnabled": .clipboardEnabled,
        "clipboardRetentionDays": .clipboardRetention,
        "clipboardDefaultAction": .clipboardDefaultAction,
        "clipboardDisabledApps": .clipboardDisabledApps,
        "hyperKey": .hyperKey,
        "hyperKeyIncludesShift": .hyperKeyIncludesShift,
        "hyperKeyQuickPress": .hyperKeyQuickPress,
        "hyperKeySecureInputCompatibility": .hyperKeySecureInputCompatibility,
        "showInMenuBar": .showInMenuBar,
        "showInDock": .showInDock,
        "automaticallyCheckForUpdates": .automaticallyCheckForUpdates,
        "emojiSkinTone": .emojiSkinTone,
        "emojiGridColumns": .emojiGridColumns,
        "colorPickerEnabled": .colorPickerEnabled,
        "colorPickerFormat": .colorPickerFormat,
        "popToRootSeconds": .popToRootTimeout,
        "escapeKeyBehavior": .escapeKeyBehavior,
        "appearance": .appearance,
        "language": .language,
        "calcNumberStyle": .calcNumberStyle,
        "calcCopyFormat": .calcCopyFormat,
        "interfaceSize": .interfaceSize,
        "compactMode": .compactMode,
        "compactBarCommands": .compactBarCommands,
        "searchScopes": .searchScopes,
        "launcherShowsSuggestions": .launcherShowsSuggestions,
        "rootSearchSensitivity": .rootSearchSensitivity,
        "openOnCursorScreen": .openOnCursorScreen,
        "paletteDraggable": .paletteDraggable,
        "animationsEnabled": .animationsEnabled,
        "iconStyle": .iconStyle,
        "fileSearchEnabled": .fileSearchEnabled,
        "fileSearchScopes": .fileSearchScopes,
        "fileSearchIgnorePatterns": .fileSearchIgnorePatterns,
        "fileSearchRemovedDefaultPatterns": .fileSearchRemovedDefaultPatterns,
        "fileSearchShowInLauncher": .fileSearchShowInLauncher,
        "fileSearchIncludesHiddenFiles": .fileSearchIncludesHiddenFiles,
        "notesEnabled": .notesEnabled,
        "notesRendersMarkdown": .notesRendersMarkdown,
        "notesShowsFormattingBar": .notesShowsFormattingBar,
        "notesShowsInMenuBar": .notesShowsInMenuBar,
        "customCommandsEnabled": .customCommandsEnabled,
        "customCommandsShowInLauncher": .customCommandsShowInLauncher,
        "snippetsShowInLauncher": .snippetsShowInLauncher,
        "snippetDefaultAction": .snippetDefaultAction,
        "navigationEnabled": .navigationEnabled,
        "menuSearchDisabledApps": .menuSearchDisabledApps,
        "menuSearchShowsAppleMenu": .menuSearchShowsAppleMenu,
        "windowManagementEnabled": .windowManagementEnabled,
        "windowManagementShowInLauncher": .windowManagementShowInLauncher,
        "windowGap": .windowGap,
        "windowCycle": .windowCycle,
        "windowWrapsDisplays": .windowWrapsDisplays,
        "windowKeepsProportions": .windowKeepsProportions,
        "windowLayoutsShowInLauncher": .windowLayoutsShowInLauncher,
        "windowRoomsShowInLauncher": .windowRoomsShowInLauncher,
        "quicklinksEnabled": .quicklinksEnabled,
        "quicklinksShowInLauncher": .quicklinksShowInLauncher,
        "quicklinkOpensNewWindow": .quicklinkOpensNewWindow,
        "quicklinkPassesSelectedText": .quicklinkPassesSelectedText,
        "quicklinkConfirmsBeforeDelete": .quicklinkConfirmsBeforeDelete,
        "appleShortcutsEnabled": .appleShortcutsEnabled,
        "extensionsShowInLauncher": .extensionsShowInLauncher,
        "calendarShowInLauncher": .calendarShowInLauncher,
        "calendarLauncherLimit": .calendarLauncherLimit,
        "calendarSpan": .calendarSpan,
        "joinWindowMinutes": .joinWindowMinutes,
        "autoJoinConfirms": .autoJoinConfirms,
        "autoJoinNamedProvidersOnly": .autoJoinNamedProvidersOnly,
        "menuBarEvents": .menuBarEvents,
        "calendarMenuBarDisplay": .calendarMenuBarDisplay,
        "menuBarLinkedEventsOnly": .menuBarLinkedEventsOnly,
        "calendarMenuBarHidesWhenEmpty": .calendarMenuBarHidesWhenEmpty,
        "hideCurrentEvent": .hideCurrentEvent,
        "supportReminders": .supportReminders,
        "screenCaptureDetectsCodes": .screenCaptureDetectsCodes,
        "screenCaptureSavesScreenshots": .screenCaptureSavesScreenshots,
        "screenCaptureQuickAccess": .screenCaptureQuickAccess,
        "screenCaptureQuickAccessCorner": .screenCaptureQuickAccessCorner,
        "screenCaptureTimerDelay": .screenCaptureTimerDelay,
        "screenCaptureFreezeScreen": .screenCaptureFreezeScreen,
        "screenCaptureHideDesktopIcons": .screenCaptureHideDesktopIcons,
        "screenCaptureRecordingFormat": .screenCaptureRecordingFormat,
        "screenCaptureRecordingAudio": .screenCaptureRecordingAudio,
        "screenCaptureSavesRecordings": .screenCaptureSavesRecordings,
        "screenCaptureRecordingCountdown": .screenCaptureRecordingCountdown,
        "menuBarDisplayMode": .menuBarDisplayMode,
        "menuBarAlwaysHiddenEnabled": .menuBarAlwaysHiddenEnabled,
        "menuBarToggleIcon": .menuBarToggleIcon,
        "menuBarShowOnHover": .menuBarShowOnHover,
        "menuBarShowOnClick": .menuBarShowOnClick,
        "menuBarShowOnScroll": .menuBarShowOnScroll,
        "menuBarAutoRehide": .menuBarAutoRehide,
        "menuBarRehideDelay": .menuBarRehideDelay
    ]

    /// The `SettingsData` fields no `AppSettings` key stands behind, and what they read instead.
    static let externallySourced: [String: String] = [
        "launchAtLogin": "Read from LaunchAtLogin, which owns the login item, not UserDefaults."
    ]

    /// Keys kept out of a backup on purpose, each with the reason it has to stay out.
    static let deliberatelyExcluded: [String: String] = [
        AppSettingsKey.dictationEnabled.rawValue:
            "Microphone capture is an opt-in capability on this Mac; a backup must not enable it.",
        AppSettingsKey.dictationMode.rawValue: "Dictation preferences stay local until backup supports them.",
        AppSettingsKey.dictationModel.rawValue: "Downloaded models are local to this Mac.",
        AppSettingsKey.dictationLanguage.rawValue:
            "Dictation preferences stay local until backup supports them.",
        AppSettingsKey.dictationMicrophone.rawValue: "Names a microphone attached to this Mac.",
        AppSettingsKey.screenCaptureMicrophone.rawValue:
            "Names a microphone on this Mac, and a backup must not turn on microphone capture.",
        AppSettingsKey.dictationDestination.rawValue:
            "An import must not change where dictated text is sent.",
        AppSettingsKey.dictationAdaptsCapitalization.rawValue:
            "Dictation preferences stay local until backup supports them.",
        AppSettingsKey.dictationLiveInsertion.rawValue:
            "Dictation preferences stay local until backup supports them.",
        AppSettingsKey.dictationPlaysSounds.rawValue:
            "Dictation preferences stay local until backup supports them.",
        AppSettingsKey.dictationIdleRelease.rawValue:
            "Dictation memory use stays a device-local preference.",
        AppSettingsKey.clipboardTextSearchEnabled.rawValue:
            "Background OCR is an opt-in processing choice on this Mac; a backup must not enable it.",
        AppSettingsKey.clipboardLinkPreviewsEnabled.rawValue:
            "Sends copied links to their websites; a backup must not switch that on.",
        AppSettingsKey.snippetsEnabled.rawValue:
            "Doubles as keyword-expansion consent; an import must not enable keystroke listening.",
        AppSettingsKey.scriptCommandsEnabled.rawValue:
            "Its script folders stay on this Mac, so an import would arm a feature it cannot "
            + "configure.",
        AppSettingsKey.scriptCommandDirectories.rawValue:
            "Names folders on this Mac; another Mac may not have them, or may hold other scripts there.",
        AppSettingsKey.extensionPackageManager.rawValue:
            "Names a tool on this Mac; the machine a backup lands on may not have it.",
        AppSettingsKey.extensionCustomSearchPaths.rawValue:
            "Machine-local toolchain paths; the Mac a backup lands on may not have them, or may have "
            + "something else there.",
        AppSettingsKey.extensionsEnabled.rawValue:
            "Doubles as consent to run third-party JavaScript; an import must not switch it on.",
        AppSettingsKey.browserEnabled.rawValue:
            "Doubles as consent to read browser tabs, bookmarks and history; an import must not "
            + "grant that.",
        AppSettingsKey.browserApps.rawValue:
            "Names browsers installed on this Mac; another Mac may not have them.",
        AppSettingsKey.allowedDeepLinks.rawValue:
            "Each entry lets a web page or app run a command unasked; an import must not grant that.",
        AppSettingsKey.palettePosition.rawValue:
            "Machine-local geometry: every entry names a display this Mac has, and no other one.",
        AppSettingsKey.paletteExpandedCenterDisplays.rawValue:
            "Machine-local geometry: every entry names a display this Mac has, and no other one.",
        AppSettingsKey.autoSwitchInputSource.rawValue:
            "Names a keyboard input source installed on this Mac; another Mac may not have it.",
        AppSettingsKey.meetingBrowser.rawValue:
            "Names a browser installed on this Mac; another Mac may not have it.",
        AppSettingsKey.calendarEnabled.rawValue:
            "Doubles as consent to read your calendar; an import must not grant calendar access.",
        AppSettingsKey.contactsEnabled.rawValue:
            "Doubles as consent to read your contacts; an import must not grant contacts access.",
        AppSettingsKey.folderRulesEnabled.rawValue:
            "Doubles as consent to watch and modify local folders; an import must not arm it.",
        AppSettingsKey.folderRulesPaused.rawValue:
            "Pause state applies only to the active watchers on this Mac.",
        AppSettingsKey.mouseScrollEnabled.rawValue:
            "Doubles as consent to intercept global mouse events; an import must not switch it on.",
        AppSettingsKey.mouseScrollSmoothEnabled.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollReverseVertical.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollReverseHorizontal.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollPreset.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollStepSize.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollDurationMs.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollAccelerationPercent.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollHorizontalModifier.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollBoostModifier.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollBoostMultiplier.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollBypassModifier.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollSideButtons.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollMiddleClickAction.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollExceptionMode.rawValue:
            "Mouse Scroll preferences stay local until backup supports them.",
        AppSettingsKey.mouseScrollAppRules.rawValue:
            "Mouse Scroll exceptions reference apps installed on this Mac.",
        AppSettingsKey.bluetoothEnabled.rawValue:
            "Doubles as consent to monitor Bluetooth devices on this Mac; an import must not switch it on.",
        AppSettingsKey.bluetoothShowsMenuBarOverview.rawValue:
            "Bluetooth preferences stay local until backup supports them.",
        AppSettingsKey.bluetoothOverviewStyle.rawValue:
            "Bluetooth preferences stay local until backup supports them.",
        AppSettingsKey.bluetoothPinnedDevices.rawValue:
            "Pinned devices reference Bluetooth hardware addresses paired with this Mac.",
        AppSettingsKey.bluetoothFavorite1Address.rawValue:
            "Favorite devices reference Bluetooth hardware addresses paired with this Mac.",
        AppSettingsKey.bluetoothFavorite2Address.rawValue:
            "Favorite devices reference Bluetooth hardware addresses paired with this Mac.",
        AppSettingsKey.bluetoothFavorite3Address.rawValue:
            "Favorite devices reference Bluetooth hardware addresses paired with this Mac.",
        AppSettingsKey.bluetoothConnectionHUDEnabled.rawValue:
            "Bluetooth preferences stay local until backup supports them.",
        AppSettingsKey.bluetoothSoundMode.rawValue:
            "Bluetooth preferences stay local until backup supports them.",
        AppSettingsKey.bluetoothLowBatteryAlertEnabled.rawValue:
            "Bluetooth preferences stay local until backup supports them.",
        AppSettingsKey.bluetoothLowBatteryThreshold.rawValue:
            "Bluetooth preferences stay local until backup supports them.",
        AppSettingsKey.browserTabsShowInLauncher.rawValue:
            "Launcher switches added with Browser and Contacts stay local until backup supports them.",
        AppSettingsKey.contactsShowInLauncher.rawValue:
            "Launcher switches added with Browser and Contacts stay local until backup supports them.",
        AppSettingsKey.keepAwakeEnabled.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeMode.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeMenuBarVisibility.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeShowsCountdown.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeClickAction.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeDefaultDuration.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakePresets.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeStartAtLaunch.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeNudgeUserActivity.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeEndingWarningMinutes.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeEndOnLowBattery.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeLowBatteryThreshold.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeEndOnPowerDisconnect.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeClosedLidDefault.rawValue:
            "Closed-lid mode alters system sleep power policy on this Mac; an import must not enable it.",
        AppSettingsKey.keepAwakeEndClosedLidOnLowBattery.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeClosedLidBatteryThreshold.rawValue:
            "Keep Awake preferences stay local until backup supports them.",
        AppSettingsKey.keepAwakeTriggers.rawValue:
            "Triggers reference apps, displays and power habits specific to this Mac.",
        AppSettingsKey.timersPlaySound.rawValue: "Utilities preferences stay local until backup supports them.",
        AppSettingsKey.shelfEnabled.rawValue:
            "Doubles as consent to monitor global drag gestures; an import must not switch it on.",
        AppSettingsKey.shelfShakeToSummon.rawValue:
            "Shelf preferences stay local until backup supports them.",
        AppSettingsKey.shelfShakeSensitivity.rawValue:
            "Shelf preferences stay local until backup supports them.",
        AppSettingsKey.shelfShakeModifier.rawValue:
            "Shelf preferences stay local until backup supports them.",
        AppSettingsKey.shelfShowsInMenuBar.rawValue:
            "Shelf preferences stay local until backup supports them.",
        AppSettingsKey.shelfAutoCloseWhenEmpty.rawValue:
            "Shelf preferences stay local until backup supports them.",
        AppSettingsKey.shelfDefaultLayout.rawValue:
            "Shelf preferences stay local until backup supports them.",
        AppSettingsKey.shelfInstantActions.rawValue:
            "Shelf preferences stay local until backup supports them.",
        AppSettingsKey.shelfDefaultResizePreset.rawValue:
            "Shelf preferences stay local until backup supports them.",
        AppSettingsKey.autoJoinMeetings.rawValue:
            "Arms the app to open meeting links unattended; an import must not switch that on.",
        AppSettingsKey.cameraPreview.rawValue:
            "Turns the camera on before a meeting; an import must not grant that.",
        AppSettingsKey.aiEnabled.rawValue:
            "No other AI setting travels in a backup, so an import would arm a feature it cannot "
            + "configure.",
        AppSettingsKey.aiInstalledProviders.rawValue:
            "Installed commands and their accounts belong to this Mac; an import must not enable "
            + "their discovery on another one.",
        AppSettingsKey.aiConnections.rawValue:
            "AI connection metadata stays on the Mac with the Keychain credentials it describes.",
        AppSettingsKey.aiDefaultModel.rawValue:
            "The default model names an external AI destination; importing must not choose one.",
        AppSettingsKey.aiWebSearch.rawValue:
            "Whether prompts may reach a search engine is a choice each Mac makes for itself.",
        AppSettingsKey.aiChoices.rawValue:
            "Changes the instructions every turn carries, and no other AI setting travels.",
        AppSettingsKey.aiExpandsReasoning.rawValue:
            "How much of a reply a reader sees unasked is this Mac's own choice, and no other AI "
            + "setting travels.",
        AppSettingsKey.aiUsageMenuBar.rawValue:
            "Reads the limits of commands signed in on this Mac, and no other AI setting travels.",
        AppSettingsKey.aiUsageAlerts.rawValue:
            "Accompanies the menu bar switch it serves, which stays on the Mac that set it.",
        AppSettingsKey.aiSystemPrompt.rawValue:
            "Standing instructions to a model are the one AI setting that changes every answer; an "
            + "import must not carry them onto another Mac unseen.",
        AppSettingsKey.aiSystemPromptEnabled.rawValue:
            "Governs whether a turn carries standing instructions at all, so it changes every answer "
            + "the same way the prompt it gates does.",
        AppSettingsKey.aiRetention.rawValue:
            "How long conversations survive is a decision about the chats on this Mac, and an import "
            + "must never arrive carrying an instruction to delete them.",
        AppSettingsKey.aiOpensTo.rawValue:
            "Whether chat reopens on an existing conversation depends on the history this Mac holds, "
            + "which no other Mac has.",
        AppSettingsKey.aiNewChatAfter.rawValue:
            "Paces the same decision as the setting it accompanies, against conversations that stay "
            + "on the Mac that had them.",
        AppSettingsKey.aiToolRounds.rawValue:
            "Decides how much a tool-driven reply may spend on this Mac's own connections; no other "
            + "AI setting travels, and an import must not raise a spending limit unasked.",
        AppSettingsKey.aiShownModels.rawValue:
            "Names the models of this Mac's own installed tools and connections, which another Mac "
            + "may not have.",
        AppSettingsKey.aiDisabledRoutes.rawValue:
            "Names this Mac's own API connections and on-device model, which travel in no backup.",
        AppSettingsKey.aiInstalledOverrides.rawValue:
            "Names a command to run and the variables to run it with; an import must never decide "
            + "which program this Mac launches.",
        AppSettingsKey.mcpEnabled.rawValue:
            "Doubles as consent to run third-party MCP servers, one of which is a local process; a "
            + "flag that grants a capability is never carried by a backup.",
        AppSettingsKey.mcpServers.rawValue:
            "An MCP server is a source of executable code and a destination for chat context, and "
            + "it is meaningless without the machine-local Keychain secrets it describes.",
        AppSettingsKey.quickActionsEnabled.rawValue:
            "Grants keystroke delivery into other apps through the Accessibility permission, and a "
            + "flag that grants a capability is never carried by a backup.",
        AppSettingsKey.quickActionModel.rawValue:
            "Names an external AI destination for text taken from whatever app is frontmost; an "
            + "import must not choose one.",
        AppSettingsKey.quickActionModelOverrides.rawValue:
            "Sends one action's text to its own AI destination, some keyed by actions that exist only "
            + "on the Mac that made them.",
        AppSettingsKey.quickActionPreviews.rawValue:
            "Says which actions may rewrite a document without showing the result first, which is a "
            + "decision each Mac makes about its own text.",
        AppSettingsKey.quickActionInstructions.rawValue:
            "Custom model instructions change transformed results and must not move unseen.",
        AppSettingsKey.quickActionLanguage.rawValue:
            "Follows the language the person at this Mac reads, not the one who wrote the backup.",
        AppSettingsKey.snippetsFolder.rawValue:
            "Names a folder on this Mac; the one a backup lands on may not have it.",
        AppSettingsKey.notesFolder.rawValue:
            "Names a folder on this Mac; the one a backup lands on may not have it.",
        AppSettingsKey.settingsFileEnabled.rawValue:
            "Lets a file on this Mac change its settings; an import must not hand that to another.",
        AppSettingsKey.iCloudSyncEnabled.rawValue:
            "Sends this Mac's data to iCloud; only the iCloud Sync pane may turn that on.",
        AppSettingsKey.iCloudSyncDisabledCategories.rawValue:
            "Which categories sync is each Mac's own choice, made in its iCloud Sync pane.",
        AppSettingsKey.iCloudSyncOptedInCategories.rawValue:
            "Which categories sync is each Mac's own choice, made in its iCloud Sync pane.",
        AppSettingsKey.screenCaptureEnabled.rawValue:
            "Reading the screen is an opt-in capability on this Mac; a backup must not enable it.",
        AppSettingsKey.screenCaptureFolder.rawValue:
            "Names a folder on this Mac; the one a backup lands on may not have it.",
        AppSettingsKey.notchEnabled.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchScreenMode.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchNonNotchStyle.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchIslandMaterial.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchHomeLayout.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsAgentFace.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowInFullScreen.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchOpenOnHover.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchHoverDelay.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchHapticsEnabled.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsNowPlaying.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsTimers.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsKeepAwake.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsCharging.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsVolumeHUD.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsBatteryHUD.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsTimerFinishedHUD.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchLyricsEnabled.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsMicrophone.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsDownloadsHUD.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchShowsScreenshotsHUD.rawValue:
            "Notch preferences stay local until backup supports them.",
        AppSettingsKey.notchDisplayControlEnabled.rawValue:
            "DDC/CI control belongs to the displays wired to this Mac.",
        AppSettingsKey.notchVolumeMixerEnabled.rawValue:
            "Tapping other apps' audio is an opt-in capability on this Mac; a backup must not enable it.",
        AppSettingsKey.menuBarEnabled.rawValue:
            "Menu bar monitoring and status-item manipulation are opt-in on this Mac; a backup must not enable them.",
        AppSettingsKey.diskUsageEnabled.rawValue:
            "Local opt-in utility; an import must not enable disk scanning commands on this Mac.",
        AppSettingsKey.diskUsageDefaultVisualization.rawValue:
            "Disk Usage preferences stay local until backup supports them.",
        AppSettingsKey.diskUsageSizeMetric.rawValue:
            "Disk Usage preferences stay local until backup supports them.",
        AppSettingsKey.diskUsageTreatPackagesAsFiles.rawValue:
            "Disk Usage preferences stay local until backup supports them.",
        AppSettingsKey.systemStatsEnabled.rawValue:
            "System monitoring and menu bar sensors are opt-in on this Mac; a backup must not enable them.",
        AppSettingsKey.systemStatsMenuBarVisible.rawValue:
            "System Stats preferences stay local until backup supports them.",
        AppSettingsKey.systemStatsCombinedMenuBar.rawValue:
            "System Stats preferences stay local until backup supports them.",
        AppSettingsKey.systemStatsUpdateInterval.rawValue:
            "System Stats preferences stay local until backup supports them.",
        AppSettingsKey.systemStatsDisplayStyle.rawValue:
            "System Stats preferences stay local until backup supports them.",
        AppSettingsKey.systemStatsSensors.rawValue:
            "System Stats preferences stay local until backup supports them.",
        AppSettingsKey.audioEnabled.rawValue:
            "CoreAudio monitoring and automatic device switching are opt-in on this Mac; a backup must not enable them.",
        AppSettingsKey.audioMenuBarStyle.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioMicMuteMode.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioPlayMuteSound.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioShowMicMutedBadge.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioMicBadgeCorner.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioUnmuteMicOnQuit.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioPreventBluetoothMicHijack.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioPinSystemAlertsToBuiltIn.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioPinnedSystemAlertUID.rawValue:
            "Names an audio device attached to this Mac.",
        AppSettingsKey.audioAutoSwitchOutput.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioAutoSwitchInput.rawValue:
            "Audio preferences stay local until backup supports them.",
        AppSettingsKey.audioOutputPriorityUIDs.rawValue:
            "Names audio output devices attached to this Mac.",
        AppSettingsKey.audioInputPriorityUIDs.rawValue:
            "Names audio input devices attached to this Mac.",
        AppSettingsKey.audioFavoriteOutputUIDs.rawValue:
            "Names audio output devices attached to this Mac.",
        AppSettingsKey.audioHiddenDeviceUIDs.rawValue:
            "Names audio devices attached to this Mac.",
        AppSettingsKey.keystrokeOverlayEnabled.rawValue:
            "Global keystroke observation is opt-in on this Mac; a backup must not enable it.",
        AppSettingsKey.keystrokeOverlayShowMenuBarIcon.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayCaptureMode.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayTheme.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlaySize.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayOpacity.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayLingerDuration.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayMaxLines.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayAnchor.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayDisplayTarget.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayCustomOrigin.rawValue:
            "Screen geometry varies by display setup on this Mac.",
        AppSettingsKey.keystrokeOverlayShowMouseClicks.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.keystrokeOverlayExcludedBundleIDs.rawValue:
            "Keystroke Overlay preferences stay local until backup supports them.",
        AppSettingsKey.idleAppsEnabled.rawValue:
            "Doubles as consent to monitor and automatically hide or quit local apps; an import must not switch it on.",
        AppSettingsKey.idleAppsPaused.rawValue:
            "Pause state applies only to the active idle timers on this Mac.",
        AppSettingsKey.idleAppsRules.rawValue:
            "Idle Apps rules reference apps installed on this Mac.",
        AppSettingsKey.idleAppsSkipAudioApps.rawValue:
            "Idle Apps preferences stay local until backup supports them.",
        AppSettingsKey.idleAppsSkipFullscreenApps.rawValue:
            "Idle Apps preferences stay local until backup supports them.",
        AppSettingsKey.idleAppsNotifyHUD.rawValue:
            "Idle Apps preferences stay local until backup supports them.",
        AppSettingsKey.defaultAppsEnabled.rawValue:
            "Default Apps is a local opt-in utility on this Mac; a backup must not enable it.",
        AppSettingsKey.keyboardCleanEnabled.rawValue:
            "Doubles as consent to intercept global keyboard and trackpad input; an import must not switch it on.",
        AppSettingsKey.keyboardCleanAutoUnlockSeconds.rawValue:
            "Keyboard Clean preferences stay local until backup supports them.",
        AppSettingsKey.keyboardCleanUnlockShortcut.rawValue:
            "Keyboard Clean preferences stay local until backup supports them.",
        AppSettingsKey.keyboardCleanLockPointerByDefault.rawValue:
            "Keyboard Clean preferences stay local until backup supports them.",
        AppSettingsKey.keyboardCleanOverlayPlacement.rawValue:
            "Keyboard Clean preferences stay local until backup supports them.",
        AppSettingsKey.keyboardCleanPlaysSound.rawValue:
            "Keyboard Clean preferences stay local until backup supports them.",
        AppSettingsKey.keyboardCleanShowInMenuBar.rawValue:
            "Keyboard Clean preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesEnabled.rawValue:
            "Doubles as consent to intercept global trackpad and scroll gestures; an import must not switch it on.",
        AppSettingsKey.windowGesturesTitlebarEnabled.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesMenuBarEnabled.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesDockEnabled.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesSuperchargeModifier.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesDisplaySwipeModifier.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesSensitivity.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesDiagonalsEnabled.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesHapticsEnabled.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesPreviewEnabled.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesDragSnapEnabled.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowSwitcherStyle.rawValue:
            "The window switcher's look stays local until backup supports it.",
        AppSettingsKey.windowGesturesMappings.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.windowGesturesExcludedBundleIDs.rawValue:
            "Window Gestures preferences stay local until backup supports them.",
        AppSettingsKey.scratchpadCalcEnabled.rawValue:
            "Calculator Scratchpad is a local opt-in utility on this Mac; a backup must not enable it.",
        AppSettingsKey.scratchpadCalcShowInMenuBar.rawValue:
            "Calculator Scratchpad preferences stay local until backup supports them.",
        AppSettingsKey.scratchpadCalcFloatOnTop.rawValue:
            "Calculator Scratchpad preferences stay local until backup supports them.",
        AppSettingsKey.scratchpadCalcFontSize.rawValue:
            "Calculator Scratchpad preferences stay local until backup supports them.",
        AppSettingsKey.scratchpadCalcDefaultCurrency.rawValue:
            "Calculator Scratchpad preferences stay local until backup supports them.",
        AppSettingsKey.scratchpadCalcPrecision.rawValue:
            "Calculator Scratchpad preferences stay local until backup supports them.",
        AppSettingsKey.scratchpadCalcGroupThousands.rawValue:
            "Calculator Scratchpad preferences stay local until backup supports them.",
        AppSettingsKey.scratchpadCalcCSSBaseFontSize.rawValue:
            "Calculator Scratchpad preferences stay local until backup supports them.",
        AppSettingsKey.scratchpadCalcScreenPPI.rawValue:
            "Calculator Scratchpad preferences stay local until backup supports them.",
        AppSettingsKey.filePreviewEnabled.rawValue:
            "Universal File Preview is a local opt-in utility on this Mac; a backup must not enable it.",
        AppSettingsKey.filePreviewReplacesFileSearchQuickLook.rawValue:
            "File Preview preferences stay local until backup supports them.",
        AppSettingsKey.filePreviewReplacesShelfQuickLook.rawValue:
            "File Preview preferences stay local until backup supports them.",
        AppSettingsKey.filePreviewReplacesFinderSpace.rawValue:
            "Finder Space interception is a local opt-in; a backup must not enable it.",
        AppSettingsKey.filePreviewCodeFontSize.rawValue:
            "File Preview preferences stay local until backup supports them.",
        AppSettingsKey.filePreviewWordWrap.rawValue:
            "File Preview preferences stay local until backup supports them.",
        AppSettingsKey.filePreviewShowInspector.rawValue:
            "File Preview preferences stay local until backup supports them.",
        AppSettingsKey.filePreviewImageBackdrop.rawValue:
            "File Preview preferences stay local until backup supports them.",
        AppSettingsKey.notchAIAgentsEnabled.rawValue:
            "AI agent hooks are installed per Mac; a backup must never start answering them.",
        AppSettingsKey.agentMCPEnabled.rawValue:
            "Local Agent MCP server grants local agent control; a backup must never enable it.",
        AppSettingsKey.agentMCPHTTPEnabled.rawValue:
            "Local Agent MCP HTTP listener opens a loopback port; a backup must never enable it.",
        AppSettingsKey.agentMCPHTTPPort.rawValue:
            "Local Agent MCP HTTP port is machine-local configuration.",
        AppSettingsKey.onePasswordEnabled.rawValue:
            "1Password vault access is an opt-in capability on this Mac; a backup must never enable it.",
        AppSettingsKey.onePasswordDefaultAction.rawValue:
            "1Password preferences stay local until backup supports them.",
        AppSettingsKey.onePasswordClipboardClearDelay.rawValue:
            "1Password preferences stay local until backup supports them.",
        AppSettingsKey.onePasswordCLIPath.rawValue:
            "Machine-local executable path; a backup must never redirect the op binary.",
        AppSettingsKey.selectionBarEnabled.rawValue:
            "Global pointer/accessibility monitoring is opt-in per Mac; a backup must never enable it.",
        AppSettingsKey.autoOptimizeClipboardEnabled.rawValue:
            "Utilities preferences stay local until backup supports them.",
        AppSettingsKey.batteryChargeGuardTarget.rawValue:
            "Utilities preferences stay local until backup supports them.",
        AppSettingsKey.windowDimmerEnabled.rawValue:
            "Utilities preferences stay local until backup supports them.",
        AppSettingsKey.windowDimmerOpacity.rawValue:
            "Utilities preferences stay local until backup supports them.",
        AppSettingsKey.volumesAutoEjectOnSleep.rawValue:
            "Hardware sleep-eject behavior stays local to this Mac.",
        AppSettingsKey.weatherUnit.rawValue:
            "Utilities preferences stay local until backup supports them.",
        AppSettingsKey.weatherLocationJSON.rawValue:
            "Utilities preferences stay local until backup supports them."
    ]
}
