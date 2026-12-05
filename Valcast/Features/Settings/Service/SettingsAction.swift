import Foundation

/// Work a pane asks of the main app, because the engine or surface it needs runs only there.
enum SettingsAction: Codable, Sendable {
    case resetLauncherRanking
    case inspectHyperKey(diagnostics: Bool)
    case restartHyperKey
    case setICloudSyncEnabled(Bool)
    case setICloudSyncIncluded(SyncCategory, Bool)
    case refreshICloudSync
    case renameThisMac(String)
    case removeSyncDevice(String)
    case deleteICloudData
    case editCustomCommand(UUID?)
    case deleteCustomCommand(UUID)
    case editQuicklink(UUID?)
    case deleteQuicklink(UUID)
    case editSnippet(StoredSnippet.ID?)
    case createRoom
    case editRoomWindows(UUID)
    case deleteRoom(UUID)
    case enterRoom(UUID)
    case runWindowLayout(UUID)
    case deleteWindowLayout(UUID)
    case deleteCustomWindowSize(UUID)
    case deleteCustomQuickAction(UUID)
    case setShortcut(HotKeyAction, HotKeyBinding?)
    case clearClipboardHistory
    case rebuildFileIndex
    case refreshFileAccess
    case reloadCalendar
    case downloadDictationModel(DictationModel)
    case removeDictationModel(DictationModel)
    case cancelDictationDownload
    case refreshDictationModels
    case refreshInstalledAI(InstalledAIKind)
    case installedAILaunchChanged(InstalledAIKind)
    case discardUnsavedMCPServer(UUID)
    case setSettingsFile(SettingsFileChange)
    case setExtensionAppearance(String, ExtensionAppearance?)
    case setExtensionBackground(ExtensionCommandRef, Bool)
    case setExtensionMenuBar(ExtensionCommandRef, Bool)
    case setExtensionPreference(String, key: String, ExtensionPreferenceValue?)
    case discardBackup(UUID)
    case checkForUpdates
    case showWhatsNew
    case showSupport
    case showOnboarding
    case resetMenuBarDividers
    case refreshMenuBarLayout
    case moveMenuBarItem(id: String, section: MenuBarSection)
    case toggleMenuBarHidden
    case runFolderRulesAll
    case runFolderRules(UUID)
    case runFolderRule(folderID: UUID, ruleID: UUID)
    case undoFolderRuleActivity(UUID)
    case clearFolderRuleActivity
    case trashFolderDuplicates(folderID: UUID?, folderPath: String, batches: [VerifiedDuplicateBatch])
    case openDiskUsage
    case toggleKeystrokeOverlayCasting
    case setKeystrokeOverlayPositionUnlocked(Bool)
    case resetKeystrokeOverlayCustomPosition
    case previewKeystrokeOverlay
    case runIdleAppsCheckNow
    case reopenLastAutoQuitApp
    case startKeyboardClean(lockPointer: Bool)
    case openScratchpadCalc
    case newScratchpadCalcSheet
    case previewFile
    case regenerateAgentMCPToken

    var presentsWindow: Bool {
        switch self {
        case .showWhatsNew, .showSupport, .showOnboarding, .openDiskUsage, .openScratchpadCalc,
            .newScratchpadCalcSheet, .previewFile:
            true
        default: false
        }
    }
}

/// What the Backup pane decided about the settings file, after asking in its own window.
enum SettingsFileChange: Codable, Sendable {
    case stop
    case start(importing: Bool)
}
