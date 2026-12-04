import Foundation

/// Complete registry of toggleable features and AppSettings keys excluded from settings.json.
@MainActor
enum AgentMCPFeatureRegistry {
    struct FeatureEntry {
        let key: String
        let title: String
        let settingsTab: String
        let permission: String?
        let get: (AppCore) -> Bool
        let set: (AppCore, Bool) -> Void
    }

    struct ExtraSettingBinding {
        let key: String
        let read: (AppCore) -> JSONValue
        let write: (AppCore, JSONValue) -> String?
    }

    static let features: [FeatureEntry] = [
        flag("launchAtLogin", "Launch at Login", "general", nil, \.launchAtLogin),
        FeatureEntry(
            key: "settingsFile", title: "Settings File Mirror", settingsTab: "backup",
            permission: nil,
            get: { $0.settings.settingsFileEnabled },
            set: { core, enabled in
                if enabled {
                    core.startSettingsFile(importing: false)
                } else {
                    core.stopSettingsFile()
                }
            }),
        FeatureEntry(
            key: "iCloudSync", title: "iCloud Sync", settingsTab: "icloud-sync",
            permission: nil,
            get: { $0.settings.iCloudSyncEnabled },
            set: { core, enabled in core.cloudSyncCoordinator.setEnabled(enabled) }),
        FeatureEntry(
            key: "applications", title: "Applications", settingsTab: "applications",
            permission: nil,
            get: { $0.visibility.isKindEnabled(.application) },
            set: { $0.visibility.setKindEnabled($1, for: .application) }),
        FeatureEntry(
            key: "systemSettings", title: "System Settings", settingsTab: "system-settings",
            permission: nil,
            get: { $0.visibility.isKindEnabled(.systemSettings) },
            set: { $0.visibility.setKindEnabled($1, for: .systemSettings) }),
        FeatureEntry(
            key: "systemActions", title: "System Actions", settingsTab: "system-actions",
            permission: nil,
            get: { $0.visibility.isKindEnabled(.systemAction) },
            set: { $0.visibility.setKindEnabled($1, for: .systemAction) }),
        FeatureEntry(
            key: "builtInCommands", title: "Built-in Commands", settingsTab: "commands",
            permission: nil,
            get: { $0.visibility.isKindEnabled(.command) },
            set: { $0.visibility.setKindEnabled($1, for: .command) }),
        flag("customCommands", "Custom Commands", "commands", nil, \.customCommandsEnabled),
        flag("quicklinks", "Quicklinks", "quicklinks", nil, \.quicklinksEnabled),
        flag("appleShortcuts", "Apple Shortcuts", "apple-shortcuts", nil, \.appleShortcutsEnabled),
        flag("scriptCommands", "Script Commands", "script-commands", nil, \.scriptCommandsEnabled),
        flag("clipboard", "Clipboard History", "clipboard", nil, \.clipboardEnabled),
        flag(
            "clipboardTextSearch", "Clipboard Text Recognition (OCR)", "clipboard", nil,
            \.clipboardTextSearchEnabled),
        flag(
            "clipboardLinkPreviews", "Clipboard Link Previews", "clipboard", nil,
            \.clipboardLinkPreviewsEnabled),
        flag("snippets", "Snippets", "snippets", "accessibility", \.snippetsEnabled),
        flag("fileSearch", "File Search", "file-search", "fullDiskAccess", \.fileSearchEnabled),
        flag("windowManagement", "Window Management", "window-management", "accessibility", \.windowManagementEnabled),
        flag("navigation", "Window & Menu Navigation", "navigation", "accessibility", \.navigationEnabled),
        flag("notes", "Floating Notes", "notes", nil, \.notesEnabled),
        flag("calendar", "Calendar", "calendar", "calendar", \.calendarEnabled),
        flag("autoJoinMeetings", "Auto Join Meetings", "calendar", "calendar", \.autoJoinMeetings),
        flag("cameraPreview", "Meeting Camera Preview", "calendar", "camera", \.cameraPreview),
        flag("colorPicker", "Color Picker", "color-picker", "screenRecording", \.colorPickerEnabled),
        flag("dictation", "Dictation", "dictation", "microphone", \.dictationEnabled),
        flag("ai", "AI Chat & Quick AI", "ai", nil, \.aiEnabled),
        flag("mcp", "Outgoing MCP Client Servers", "ai", nil, \.mcpEnabled),
        flag("quickActions", "AI Quick Actions", "quick-actions", "accessibility", \.quickActionsEnabled),
        flag("extensions", "Raycast Extensions", "extensions", nil, \.extensionsEnabled),
        flag("browser", "Browser Search", "browser", "automation", \.browserEnabled),
        flag("screenCapture", "Screen Capture & OCR", "screen-capture", "screenRecording", \.screenCaptureEnabled),
        flag("contacts", "Contacts", "contacts", "contacts", \.contactsEnabled),
        flag("notch", "Notch Shelf & Media", "notch", nil, \.notchEnabled),
        flag("menuBar", "Menu Bar Manager", "menu-bar", "accessibility", \.menuBarEnabled),
        flag("keepAwake", "Keep Awake", "keep-awake", nil, \.keepAwakeEnabled),
        flag("shelf", "File Shelf", "shelf", nil, \.shelfEnabled),
        flag("folderRules", "Folder Rules", "folder-rules", nil, \.folderRulesEnabled),
        flag("folderRulesPaused", "Folder Rules Paused", "folder-rules", nil, \.folderRulesPaused),
        flag("mouseScroll", "Mouse Scroll", "mouse-scroll", "accessibility", \.mouseScrollEnabled),
        flag("diskUsage", "Disk Usage", "disk-usage", "fullDiskAccess", \.diskUsageEnabled),
        flag("bluetooth", "Bluetooth Manager", "bluetooth", nil, \.bluetoothEnabled),
        flag("systemStats", "System Stats", "system-stats", nil, \.systemStatsEnabled),
        flag("audio", "Audio Manager", "audio", nil, \.audioEnabled),
        flag("keystrokeOverlay", "Keystroke Overlay", "keystroke-overlay", "inputMonitoring", \.keystrokeOverlayEnabled),
        flag("idleApps", "Idle Apps", "idle-apps", nil, \.idleAppsEnabled),
        flag("idleAppsPaused", "Idle Apps Paused", "idle-apps", nil, \.idleAppsPaused),
        flag("defaultApps", "Default Apps", "default-apps", nil, \.defaultAppsEnabled),
        flag("keyboardClean", "Keyboard Clean", "keyboard-clean", "accessibility", \.keyboardCleanEnabled),
        flag("windowGestures", "Window Gestures", "window-gestures", "accessibility", \.windowGesturesEnabled),
        flag("scratchpadCalc", "Scratchpad Calculator", "scratchpad-calc", nil, \.scratchpadCalcEnabled),
        flag("filePreview", "Universal File Preview", "file-preview", nil, \.filePreviewEnabled),
        flag("onePassword", "1Password", "one-password", nil, \.onePasswordEnabled),
        flag("agentMCP", "Local Agent MCP Server", "general", nil, \.agentMCPEnabled),
        flag("agentMCPHTTP", "Local Agent MCP HTTP Endpoint", "general", nil, \.agentMCPHTTPEnabled)
    ]

    static let extraSettings: [ExtraSettingBinding] = [
        boolBinding("general.launchAtLogin", \.launchAtLogin),
        boolBinding("agentMCP.enabled", \.agentMCPEnabled),
        boolBinding("agentMCP.httpEnabled", \.agentMCPHTTPEnabled),
        ExtraSettingBinding(
            key: "agentMCP.httpPort",
            read: { .number(Double($0.settings.agentMCPHTTPPort)) },
            write: { core, value in
                guard let port = value.intValue, (1024...65_535).contains(port) else {
                    return "agentMCP.httpPort must be an integer between 1024 and 65535."
                }
                core.settings.agentMCPHTTPPort = port
                return nil
            }),
        boolBinding("clipboard.textSearchEnabled", \.clipboardTextSearchEnabled),
        boolBinding("clipboard.linkPreviewsEnabled", \.clipboardLinkPreviewsEnabled),
        boolBinding("colorPicker.enabled", \.colorPickerEnabled),
        stringBinding("colorPicker.format", \.colorPickerFormat),
        boolBinding("dictation.enabled", \.dictationEnabled),
        boolBinding("ai.mcpEnabled", \.mcpEnabled),
        boolBinding("snippets.enabled", \.snippetsEnabled),
        boolBinding("quickActions.enabled", \.quickActionsEnabled),
        boolBinding("extensions.enabled", \.extensionsEnabled),
        ExtraSettingBinding(
            key: "extensions.packageManager",
            read: { .string($0.settings.extensionPackageManager.rawValue) },
            write: { core, value in
                guard let raw = value.stringValue,
                    let manager = ExtensionPackageManager(rawValue: raw)
                else {
                    let allowed = ExtensionPackageManager.allCases.map(\.rawValue).joined(separator: ", ")
                    return "extensions.packageManager must be one of: \(allowed)."
                }
                core.settings.extensionPackageManager = manager
                return nil
            }),
        stringArrayBinding("extensions.customSearchPaths", \.extensionCustomSearchPaths),
        boolBinding("calendar.enabled", \.calendarEnabled),
        boolBinding("calendar.autoJoinMeetings", \.autoJoinMeetings),
        boolBinding("calendar.cameraPreview", \.cameraPreview),
        ExtraSettingBinding(
            key: "backup.settingsFileEnabled",
            read: { .bool($0.settings.settingsFileEnabled) },
            write: { core, value in
                guard let flag = value.boolValue else {
                    return "backup.settingsFileEnabled must be a boolean."
                }
                if flag {
                    core.startSettingsFile(importing: false)
                } else {
                    core.stopSettingsFile()
                }
                return nil
            }),
        ExtraSettingBinding(
            key: "iCloudSync.enabled",
            read: { .bool($0.settings.iCloudSyncEnabled) },
            write: { core, value in
                guard let flag = value.boolValue else {
                    return "iCloudSync.enabled must be a boolean."
                }
                core.cloudSyncCoordinator.setEnabled(flag)
                return nil
            }),
        stringArrayBinding("general.allowedDeepLinks", \.allowedDeepLinks),
        boolBinding("browser.enabled", \.browserEnabled),
        boolBinding("screenCapture.enabled", \.screenCaptureEnabled),
        boolBinding("scriptCommands.enabled", \.scriptCommandsEnabled),
        stringArrayBinding("scriptCommands.directories", \.scriptCommandDirectories),
        boolBinding("keepAwake.closedLidDefault", \.keepAwakeClosedLidDefault),
        boolBinding("contacts.enabled", \.contactsEnabled),
        boolBinding("menuBar.enabled", \.menuBarEnabled),
        boolBinding("shelf.enabled", \.shelfEnabled),
        boolBinding("folderRules.enabled", \.folderRulesEnabled),
        boolBinding("folderRules.paused", \.folderRulesPaused),
        boolBinding("mouseScroll.enabled", \.mouseScrollEnabled),
        boolBinding("diskUsage.enabled", \.diskUsageEnabled),
        boolBinding("bluetooth.enabled", \.bluetoothEnabled),
        stringBinding("bluetooth.pinnedDevices", \.bluetoothPinnedDevices),
        stringBinding("bluetooth.favorite1Address", \.bluetoothFavorite1Address),
        stringBinding("bluetooth.favorite2Address", \.bluetoothFavorite2Address),
        stringBinding("bluetooth.favorite3Address", \.bluetoothFavorite3Address),
        boolBinding("systemStats.enabled", \.systemStatsEnabled),
        boolBinding("audio.enabled", \.audioEnabled),
        optionalStringBinding("audio.pinnedSystemAlertUID", \.audioPinnedSystemAlertUID),
        stringArrayBinding("audio.outputPriorityUIDs", \.audioOutputPriorityUIDs),
        stringArrayBinding("audio.inputPriorityUIDs", \.audioInputPriorityUIDs),
        stringArrayBinding("audio.favoriteOutputUIDs", \.audioFavoriteOutputUIDs),
        stringArrayBinding("audio.hiddenDeviceUIDs", \.audioHiddenDeviceUIDs),
        boolBinding("keystrokeOverlay.enabled", \.keystrokeOverlayEnabled),
        boolBinding("idleApps.enabled", \.idleAppsEnabled),
        boolBinding("idleApps.paused", \.idleAppsPaused),
        boolBinding("defaultApps.enabled", \.defaultAppsEnabled),
        boolBinding("keyboardClean.enabled", \.keyboardCleanEnabled),
        boolBinding("windowGestures.enabled", \.windowGesturesEnabled),
        boolBinding("scratchpadCalc.enabled", \.scratchpadCalcEnabled),
        boolBinding("filePreview.enabled", \.filePreviewEnabled),
        boolBinding("onePassword.enabled", \.onePasswordEnabled)
    ]

    static let featuresByKey: [String: FeatureEntry] = Dictionary(
        uniqueKeysWithValues: features.map { ($0.key, $0) })

    static let extraSettingsByKey: [String: ExtraSettingBinding] = Dictionary(
        uniqueKeysWithValues: extraSettings.map { ($0.key, $0) })

    private static func flag(
        _ key: String, _ title: String, _ tab: String, _ permission: String?,
        _ path: ReferenceWritableKeyPath<AppSettings, Bool>
    ) -> FeatureEntry {
        FeatureEntry(
            key: key, title: title, settingsTab: tab, permission: permission,
            get: { $0.settings[keyPath: path] },
            set: { core, enabled in
                if core.settings[keyPath: path] != enabled {
                    core.settings[keyPath: path] = enabled
                }
            })
    }

    private static func boolBinding(
        _ key: String, _ path: ReferenceWritableKeyPath<AppSettings, Bool>
    ) -> ExtraSettingBinding {
        ExtraSettingBinding(
            key: key,
            read: { .bool($0.settings[keyPath: path]) },
            write: { core, value in
                guard let flag = value.boolValue else { return "\(key) must be a boolean." }
                if core.settings[keyPath: path] != flag { core.settings[keyPath: path] = flag }
                return nil
            })
    }

    private static func stringBinding(
        _ key: String, _ path: ReferenceWritableKeyPath<AppSettings, String>
    ) -> ExtraSettingBinding {
        ExtraSettingBinding(
            key: key,
            read: { .string($0.settings[keyPath: path]) },
            write: { core, value in
                guard let text = value.stringValue else { return "\(key) must be a string." }
                if core.settings[keyPath: path] != text { core.settings[keyPath: path] = text }
                return nil
            })
    }

    private static func optionalStringBinding(
        _ key: String, _ path: ReferenceWritableKeyPath<AppSettings, String?>
    ) -> ExtraSettingBinding {
        ExtraSettingBinding(
            key: key,
            read: { $0.settings[keyPath: path].map(JSONValue.string) ?? .null },
            write: { core, value in
                switch value {
                case .null:
                    if core.settings[keyPath: path] != nil { core.settings[keyPath: path] = nil }
                    return nil
                case .string(let text):
                    if core.settings[keyPath: path] != text { core.settings[keyPath: path] = text }
                    return nil
                default:
                    return "\(key) must be a string or null."
                }
            })
    }

    private static func stringArrayBinding(
        _ key: String, _ path: ReferenceWritableKeyPath<AppSettings, [String]>
    ) -> ExtraSettingBinding {
        ExtraSettingBinding(
            key: key,
            read: { .array($0.settings[keyPath: path].map(JSONValue.string)) },
            write: { core, value in
                guard let items = value.arrayValue else {
                    return "\(key) must be an array of strings."
                }
                var parsed: [String] = []
                for item in items {
                    guard let text = item.stringValue else {
                        return "\(key) must contain only strings."
                    }
                    parsed.append(text)
                }
                if core.settings[keyPath: path] != parsed { core.settings[keyPath: path] = parsed }
                return nil
            })
    }
}
