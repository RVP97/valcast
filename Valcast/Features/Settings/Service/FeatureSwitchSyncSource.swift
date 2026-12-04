import Foundation

/// Syncs every non-settings.json feature switch so a new Mac enables the exact same feature set.
@MainActor
final class FeatureSwitchSyncSource: SyncSource {
    let id = SyncSourceID.featureSwitches
    private let settings: AppSettings

    private static let switches: [(key: String, path: ReferenceWritableKeyPath<AppSettings, Bool>)] = [
        ("clipboard.textSearchEnabled", \.clipboardTextSearchEnabled),
        ("clipboard.linkPreviewsEnabled", \.clipboardLinkPreviewsEnabled),
        ("colorPicker.enabled", \.colorPickerEnabled),
        ("dictation.enabled", \.dictationEnabled),
        ("ai.mcpEnabled", \.mcpEnabled),
        ("snippets.enabled", \.snippetsEnabled),
        ("quickActions.enabled", \.quickActionsEnabled),
        ("extensions.enabled", \.extensionsEnabled),
        ("calendar.enabled", \.calendarEnabled),
        ("calendar.autoJoinMeetings", \.autoJoinMeetings),
        ("calendar.cameraPreview", \.cameraPreview),
        ("browser.enabled", \.browserEnabled),
        ("screenCapture.enabled", \.screenCaptureEnabled),
        ("scriptCommands.enabled", \.scriptCommandsEnabled),
        ("contacts.enabled", \.contactsEnabled),
        ("menuBar.enabled", \.menuBarEnabled),
        ("shelf.enabled", \.shelfEnabled),
        ("folderRules.enabled", \.folderRulesEnabled),
        ("mouseScroll.enabled", \.mouseScrollEnabled),
        ("diskUsage.enabled", \.diskUsageEnabled),
        ("bluetooth.enabled", \.bluetoothEnabled),
        ("systemStats.enabled", \.systemStatsEnabled),
        ("audio.enabled", \.audioEnabled),
        ("keystrokeOverlay.enabled", \.keystrokeOverlayEnabled),
        ("idleApps.enabled", \.idleAppsEnabled),
        ("defaultApps.enabled", \.defaultAppsEnabled),
        ("keyboardClean.enabled", \.keyboardCleanEnabled),
        ("windowGestures.enabled", \.windowGesturesEnabled),
        ("scratchpadCalc.enabled", \.scratchpadCalcEnabled),
        ("filePreview.enabled", \.filePreviewEnabled),
        ("agentMCP.enabled", \.agentMCPEnabled),
        ("agentMCP.httpEnabled", \.agentMCPHTTPEnabled)
    ]

    private static let byKey: [String: ReferenceWritableKeyPath<AppSettings, Bool>] = Dictionary(
        uniqueKeysWithValues: switches.map { ($0.key, $0.path) })

    init(settings: AppSettings) {
        self.settings = settings
    }

    func observe() {
        for entry in Self.switches { _ = settings[keyPath: entry.path] }
    }

    func snapshot() async -> [String: String]? {
        var versions: [String: String] = [:]
        for entry in Self.switches {
            if let data = SyncPayload.encode(settings[keyPath: entry.path]) {
                versions[entry.key] = SyncVersion.of(data)
            }
        }
        return versions
    }

    func payload(for key: String) async -> Data? {
        guard let path = Self.byKey[key] else { return nil }
        return SyncPayload.encode(settings[keyPath: path])
    }

    func apply(_ changes: SyncChanges) async -> Set<String> {
        for (key, data) in changes.upserts {
            guard let path = Self.byKey[key],
                let value = SyncPayload.decode(Bool.self, from: data)
            else { continue }
            if settings[keyPath: path] != value { settings[keyPath: path] = value }
        }
        return []
    }
}
