import SwiftUI

struct SettingsDetailView: View {
    @Environment(SettingsNavigationState.self) private var navigation

    var body: some View {
        // Not a `TabView`: `NSTabView` re-hosts on selection and breaks the recorder.
        Group {
            switch navigation.tab {
            case .general: GeneralSettingsView()
            case .iCloudSync: CloudSyncSettingsView()
            case .applications: ApplicationsSettingsView()
            case .systemSettings: SystemSettingsSettingsView()
            case .systemActions: SystemActionsSettingsView()
            case .commands: CommandsSettingsView()
            case .quicklinks: QuicklinksSettingsView()
            case .appleShortcuts: AppleShortcutsSettingsView()
            case .scriptCommands: ScriptCommandsSettingsView()
            case .fallbacks: FallbacksSettingsView()
            case .ai: AISettingsView()
            case .quickActions: QuickActionsSettingsView()
            case .dictation: DictationSettingsView()
            case .fileSearch: FileSearchSettingsView()
            case .notes: NotesSettingsView()
            case .snippets: SnippetsSettingsView()
            case .navigation: NavigationSettingsView()
            case .windowManagement: WindowManagementSettingsView()
            case .clipboard: ClipboardSettingsView()
            case .emoji: EmojiSettingsView()
            case .colorPicker: ColorPickerSettingsView()
            case .browser: BrowserSettingsView()
            case .calendar: CalendarSettingsView()
            case .extensions: ExtensionsSettingsView()
            case .permissions: PermissionsSettingsView()
            case .backup: BackupSettingsView()
            case .about: AboutView()
            case .screenCapture: ScreenCaptureSettingsView()
            case .utilities: UtilitiesSettingsView()
            case .contacts: ContactsSettingsView()
            case .notch: NotchSettingsView()
            case .menuBar: MenuBarSettingsView()
            case .keepAwake: KeepAwakeSettingsView()
            case .shelf: ShelfSettingsView()
            case .folderRules: FolderRulesSettingsView()
            case .mouseScroll: MouseScrollSettingsView()
            case .diskUsage: DiskUsageSettingsView()
            case .bluetooth: BluetoothSettingsView()
            case .systemStats: SystemStatsSettingsView()
            case .audio: AudioSettingsView()
            case .keystrokeOverlay: KeystrokeOverlaySettingsView()
            case .idleApps: IdleAppsSettingsView()
            case .defaultApps: DefaultAppsSettingsView()
            case .keyboardClean: KeyboardCleanSettingsView()
            case .windowGestures: WindowGesturesSettingsView()
            case .scratchpadCalc: ScratchpadCalcSettingsView()
            case .filePreview: FilePreviewSettingsView()
            case .onePassword: OnePasswordSettingsView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // One host for every pane, above their scroll views so a callout is never clipped.
        .shortcutRecorderPopoverHost()
    }
}
