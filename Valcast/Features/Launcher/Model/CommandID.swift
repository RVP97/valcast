import Foundation

enum CommandID: String, CaseIterable, Codable, Sendable {
    /// The palette's chat keeps the id it shipped with, so its hotkeys and fallback still reach it.
    case quickAI = "command:ai-chat"
    case aiChat = "command:ai-chat-window"
    case fixGrammar = "command:fix-grammar"
    case rewrite = "command:rewrite"
    case translate = "command:translate"
    case summarize = "command:summarize"
    case calculatorHistory = "command:calculator-history"
    case clipboardHistory = "command:clipboard-history"
    case pasteSequentially = "command:paste-sequentially"
    case pasteAsTyping = "command:paste-as-typing"
    case searchEmoji = "command:search-emoji"
    case searchFiles = "command:search-files"
    case searchMenuItems = "command:search-menu-items"
    case switchWindows = "command:switch-windows"
    case switchWindowsBackwards = "command:switch-windows-backwards"
    case openCamera = "command:open-camera"
    case pickColor = "command:pick-color"
    case colorHistory = "command:color-history"
    case openInBrowser = "command:open-in-browser"
    case runShellCommand = "command:run-shell-command"
    case createCustomCommand = "command:create-custom-command"
    case searchCustomCommands = "command:search-custom-commands"
    case createScriptCommand = "command:create-script-command"
    case define = "command:define"
    case joinNextMeeting = "command:join-next-meeting"
    case mySchedule = "command:my-schedule"
    case createEvent = "command:create-event"
    case copyMeetingLink = "command:copy-meeting-link"
    case openInCalendar = "command:open-in-calendar"
    case showNotes = "command:show-notes"
    case createNote = "command:create-note"
    case searchNotes = "command:search-notes"
    case createWindowLayout = "command:create-window-layout"
    case captureWindowLayout = "command:capture-window-layout"
    case switchRoom = "command:switch-room"
    case createRoom = "command:create-room"
    case switchToPreviousRoom = "command:switch-to-previous-room"
    case tidyCurrentRoom = "command:tidy-current-room"
    case createQuicklink = "command:create-quicklink"
    case searchQuicklinks = "command:search-quicklinks"
    case importQuicklinks = "command:import-quicklinks"
    case exportQuicklinks = "command:export-quicklinks"
    case searchSnippets = "command:search-snippets"
    case createSnippet = "command:create-snippet"
    case exportSettings = "command:export-settings"
    case importSettings = "command:import-settings"
    case importFromRaycast = "command:import-from-raycast"
    case checkForUpdates = "command:check-for-updates"
    case settings = "command:settings"
    case about = "command:about"
    case support = "command:support"
    case quit = "command:quit"
    case showPerformance = "command:show-performance"
    case searchBrowserTabs = "command:search-browser-tabs"
    case searchBrowserBookmarks = "command:search-browser-bookmarks"
    case searchBrowserHistory = "command:search-browser-history"
    case captureText = "command:capture-text"
    case captureScreenshot = "command:capture-screenshot"
    case captureFullscreen = "command:capture-fullscreen"
    case capturePreviousArea = "command:capture-previous-area"
    case captureScrolling = "command:capture-scrolling"
    case recordScreen = "command:record-screen"
    case captureAllInOne = "command:capture-all-in-one"
    case askAIAboutScreen = "command:ask-ai-about-screen"
    case toggleKeepAwake = "command:toggle-keep-awake"
    case keepAwakeIndefinitely = "command:keep-awake-indefinitely"
    case keepAwakeFor15Minutes = "command:keep-awake-15-minutes"
    case keepAwakeFor1Hour = "command:keep-awake-1-hour"
    case keepAwakeFor2Hours = "command:keep-awake-2-hours"
    case keepAwakeUntil = "command:keep-awake-until"
    case keepAwakeWhileDownloading = "command:keep-awake-while-downloading"
    case toggleKeepAwakeClosedLid = "command:toggle-keep-awake-closed-lid"
    case turnOffKeepAwake = "command:turn-off-keep-awake"
    case startTimer = "command:start-timer"
    case showTimers = "command:show-timers"
    case searchProcesses = "command:search-processes"
    case freePort = "command:free-port"
    case localServers = "command:local-servers"
    case devCacheCleaner = "command:dev-cache-cleaner"
    case shortcutCheatSheet = "command:shortcut-cheatsheet"
    case batteryHealth = "command:battery-health"
    case optimizeClipboard = "command:optimize-clipboard"
    case toggleAutoOptimize = "command:toggle-auto-optimize"
    case toggleSelectionBar = "command:toggle-selection-bar"
    case toggleWindowDimmer = "command:toggle-window-dimmer"
    case increaseWindowDimmer = "command:increase-window-dimmer"
    case decreaseWindowDimmer = "command:decrease-window-dimmer"
    case ejectVolumes = "command:eject-volumes"
    case ejectAllVolumes = "command:eject-all-volumes"
    case displayModes = "command:display-modes"
    case openTranslator = "command:open-translator"
    case weather = "command:weather"
    case searchContacts = "command:search-contacts"
    case openNotch = "command:open-notch"
    case toggleHiddenMenuBarItems = "command:toggle-hidden-menu-bar-items"
    case showAlwaysHiddenMenuBarItems = "command:show-always-hidden-menu-bar-items"
    case searchMenuBarIcons = "command:search-menu-bar-icons"
    case newShelf = "command:new-shelf"
    case newShelfFromClipboard = "command:new-shelf-from-clipboard"
    case newShelfFromFinder = "command:new-shelf-from-finder"
    case showShelves = "command:show-shelves"
    case closeAllShelves = "command:close-all-shelves"
    case runFolderRulesNow = "command:run-folder-rules-now"
    case pauseFolderRules = "command:pause-folder-rules"
    case deduplicateFolder = "command:deduplicate-folder"
    case folderRulesActivity = "command:folder-rules-activity"
    case toggleSmoothScrolling = "command:toggle-smooth-scrolling"
    case toggleReverseMouseScroll = "command:toggle-reverse-mouse-scroll"
    case pauseMouseScrollForFrontmostApp = "command:pause-mouse-scroll-for-frontmost-app"
    case diskUsageMap = "command:disk-usage-map"
    case scanHomeDiskUsage = "command:scan-home-disk-usage"
    case scanDownloadsDiskUsage = "command:scan-downloads-disk-usage"
    case bluetoothDevices = "command:bluetooth-devices"
    case connectFavoriteBluetooth1 = "command:connect-favorite-bluetooth-1"
    case connectFavoriteBluetooth2 = "command:connect-favorite-bluetooth-2"
    case connectFavoriteBluetooth3 = "command:connect-favorite-bluetooth-3"
    case disconnectAllBluetooth = "command:disconnect-all-bluetooth"
    case showSystemStats = "command:show-system-stats"
    case toggleSystemStatsMenuBar = "command:toggle-system-stats-menu-bar"
    case audioDevices = "command:audio-devices"
    case switchAudioOutput = "command:switch-audio-output"
    case switchAudioInput = "command:switch-audio-input"
    case toggleAudioMicMute = "command:toggle-audio-mic-mute"
    case toggleAudioOutputMute = "command:toggle-audio-output-mute"
    case cycleAudioOutput = "command:cycle-audio-output"
    case toggleKeystrokeOverlay = "command:toggle-keystroke-overlay"
    case toggleKeystrokeShortcutsOnly = "command:toggle-keystroke-shortcuts-only"
    case idleAppRules = "command:idle-app-rules"
    case toggleIdleAppsPause = "command:toggle-idle-apps-pause"
    case hideIdleAppsNow = "command:hide-idle-apps-now"
    case reopenLastAutoQuitApp = "command:reopen-last-auto-quit-app"
    case defaultApps = "command:default-apps"
    case switchDefaultBrowser = "command:switch-default-browser"
    case cleanKeyboard = "command:clean-keyboard"
    case cleanKeyboardAndTrackpad = "command:clean-keyboard-and-trackpad"
    case toggleWindowGestures = "command:toggle-window-gestures"
    case pauseWindowGesturesForFrontmostApp = "command:pause-window-gestures-for-frontmost-app"
    case scratchpadCalc = "command:scratchpad-calc"
    case newCalculationSheet = "command:new-calculation-sheet"
    case previewSelectedFile = "command:preview-selected-file"
    case previewFile = "command:preview-file"
    case openToolbox = "command:open-toolbox"
    case networkSpeedTest = "command:network-speed-test"
    case removeImageBackground = "command:remove-image-background"
    case batchRenameFiles = "command:batch-rename-files"
    case pdfStudio = "command:pdf-studio"
    case presentationMode = "command:presentation-mode"
    case deadPixelTest = "command:dead-pixel-test"
    case searchOnePassword = "command:search-1password"
    case generateOnePassword = "command:generate-password"

    static let defaultCompactBarCommands: [CommandID] = [
        .clipboardHistory, .searchEmoji, .searchFiles, .searchQuicklinks
    ]

    static let compactBarOptions: [CommandID] =
        defaultCompactBarCommands + [
            .searchSnippets, .showNotes, .mySchedule, .quickAI
        ]

    static let compactBarLimit = 4

    static func validCompactBarCommands(_ commands: [CommandID]) -> Bool {
        commands.count <= compactBarLimit && Set(commands).count == commands.count
            && commands.allSatisfy(compactBarOptions.contains)
    }

    static func compactBarCommands(from identifiers: [String]) -> [CommandID]? {
        let commands = identifiers.compactMap(CommandID.init(rawValue:))
        guard commands.count == identifiers.count, validCompactBarCommands(commands) else { return nil }
        return commands
    }

    var name: String { nameResource.resolved() }

    var englishName: String { nameResource.key }

    private var nameResource: LocalizedStringResource {
        switch self {
        case .quickAI: return "Quick AI"
        case .aiChat: return "AI Chat"
        case .fixGrammar: return BuiltInQuickAction.fixGrammar.titleResource
        case .rewrite: return BuiltInQuickAction.rewrite.titleResource
        case .translate: return BuiltInQuickAction.translate.titleResource
        case .summarize: return BuiltInQuickAction.summarize.titleResource
        case .calculatorHistory: return "Calculator History"
        case .clipboardHistory: return "Clipboard History"
        case .pasteSequentially: return "Paste Sequentially"
        case .pasteAsTyping: return "Paste as Typing"
        case .searchEmoji: return "Search Emoji & Symbols"
        case .searchFiles: return "Search Files"
        case .searchMenuItems: return "Search Menu Bar Items"
        case .switchWindows: return "Switch Windows"
        case .switchWindowsBackwards: return "Switch Windows Backwards"
        case .openCamera: return "Open Camera"
        case .pickColor: return "Pick Color"
        case .colorHistory: return "Color Picker History"
        case .openInBrowser: return "Open in Browser"
        case .runShellCommand: return "Run Shell Command"
        case .createCustomCommand: return "Create Custom Command"
        case .searchCustomCommands: return "Search Custom Commands"
        case .createScriptCommand: return "Create Script Command"
        case .define: return "Define Word"
        case .joinNextMeeting: return "Join Next Meeting"
        case .mySchedule: return "My Schedule"
        case .createEvent: return "Create Event"
        case .copyMeetingLink: return "Copy Meeting Link"
        case .openInCalendar: return "Open in Calendar"
        case .showNotes: return "Show Notes"
        case .createNote: return "Create Note"
        case .searchNotes: return "Search Notes"
        case .createWindowLayout: return "Create Window Layout"
        case .captureWindowLayout: return "Create Layout from Current Windows"
        case .switchRoom: return "Switch Room"
        case .createRoom: return "Create Room"
        case .switchToPreviousRoom: return "Switch to Previous Room"
        case .tidyCurrentRoom: return "Tidy Current Room"
        case .createQuicklink: return "Create Quicklink"
        case .searchQuicklinks: return "Search Quicklinks"
        case .importQuicklinks: return "Import Quicklinks"
        case .exportQuicklinks: return "Export Quicklinks"
        case .searchSnippets: return "Search Snippets"
        case .createSnippet: return "Create Snippet"
        case .exportSettings: return "Export Backup"
        case .importSettings: return "Import Backup"
        case .importFromRaycast: return "Import from Raycast"
        case .checkForUpdates: return "Check for Updates"
        case .settings: return "Valcast Settings"
        case .about: return "About Valcast"
        case .support: return "Support Valcast"
        case .quit: return "Quit Valcast"
        case .showPerformance: return "Show Performance"
        case .searchBrowserTabs: return "Search Open Tabs"
        case .searchBrowserBookmarks: return "Search Bookmarks"
        case .searchBrowserHistory: return "Search Browser History"
        case .captureText: return "Capture Text from Screen"
        case .captureScreenshot: return "Capture Screenshot to Clipboard"
        case .captureFullscreen: return "Capture Fullscreen"
        case .capturePreviousArea: return "Capture Previous Area"
        case .captureScrolling: return "Capture Scrolling Area"
        case .recordScreen: return "Record Screen"
        case .captureAllInOne: return "All-in-One Capture"
        case .askAIAboutScreen: return "Ask AI About Screen"
        case .toggleKeepAwake: return "Toggle Keep Awake"
        case .keepAwakeIndefinitely: return "Keep Awake Indefinitely"
        case .keepAwakeFor15Minutes: return "Keep Awake for 15 Minutes"
        case .keepAwakeFor1Hour: return "Keep Awake for 1 Hour"
        case .keepAwakeFor2Hours: return "Keep Awake for 2 Hours"
        case .keepAwakeUntil: return "Keep Awake Until…"
        case .keepAwakeWhileDownloading: return "Keep Awake While Downloading"
        case .toggleKeepAwakeClosedLid: return "Toggle Keep Awake Closed-Lid Mode"
        case .turnOffKeepAwake: return "Turn Off Keep Awake"
        case .startTimer: return "Start Timer"
        case .showTimers: return "Show Timers"
        case .searchProcesses: return "Search Processes"
        case .freePort: return "Free Port"
        case .localServers: return "Active Local Servers"
        case .devCacheCleaner: return "Clean Developer Caches"
        case .shortcutCheatSheet: return "Show Shortcut CheatSheet"
        case .batteryHealth: return "Battery Health"
        case .optimizeClipboard: return "Optimize Clipboard Image"
        case .toggleAutoOptimize: return "Toggle Auto-Optimize Clipboard"
        case .toggleSelectionBar: return "Toggle Text Selection Bar"
        case .toggleWindowDimmer: return "Toggle Window Dimmer"
        case .increaseWindowDimmer: return "Increase Window Dimming"
        case .decreaseWindowDimmer: return "Decrease Window Dimming"
        case .ejectVolumes: return "Mounted Volumes"
        case .ejectAllVolumes: return "Eject All Volumes"
        case .displayModes: return "Display Resolutions"
        case .openTranslator: return "Translate Text"
        case .weather: return "Weather"
        case .searchContacts: return "Search Contacts"
        case .openNotch: return "Toggle Notch"
        case .toggleHiddenMenuBarItems: return "Toggle Hidden Menu Bar Items"
        case .showAlwaysHiddenMenuBarItems: return "Show Always-Hidden Items"
        case .searchMenuBarIcons: return "Search Menu Bar Icons"
        case .newShelf: return "New Shelf"
        case .newShelfFromClipboard: return "New Shelf from Clipboard"
        case .newShelfFromFinder: return "New Shelf from Finder Selection"
        case .showShelves: return "Shelves"
        case .closeAllShelves: return "Close All Shelves"
        case .runFolderRulesNow: return "Run Folder Rules Now"
        case .pauseFolderRules: return "Pause Folder Rules"
        case .deduplicateFolder: return "De-duplicate Folder…"
        case .folderRulesActivity: return "Folder Rules Activity"
        case .toggleSmoothScrolling: return "Toggle Smooth Scrolling"
        case .toggleReverseMouseScroll: return "Toggle Reverse Mouse Scroll"
        case .pauseMouseScrollForFrontmostApp: return "Pause Mouse Scroll for Frontmost App"
        case .diskUsageMap: return "Disk Usage Map"
        case .scanHomeDiskUsage: return "Scan Home Folder Disk Usage"
        case .scanDownloadsDiskUsage: return "Scan Downloads Disk Usage"
        case .bluetoothDevices: return "Bluetooth Devices"
        case .connectFavoriteBluetooth1: return "Connect Favorite Bluetooth 1"
        case .connectFavoriteBluetooth2: return "Connect Favorite Bluetooth 2"
        case .connectFavoriteBluetooth3: return "Connect Favorite Bluetooth 3"
        case .disconnectAllBluetooth: return "Disconnect All Bluetooth Devices"
        case .showSystemStats: return "Show System Stats"
        case .toggleSystemStatsMenuBar: return "Toggle System Stats Menu Bar"
        case .audioDevices: return "Audio Devices"
        case .switchAudioOutput: return "Switch Audio Output"
        case .switchAudioInput: return "Switch Audio Input"
        case .toggleAudioMicMute: return "Toggle Microphone Mute"
        case .toggleAudioOutputMute: return "Toggle Output Mute"
        case .cycleAudioOutput: return "Cycle Audio Output"
        case .toggleKeystrokeOverlay: return "Toggle Keystroke Overlay"
        case .toggleKeystrokeShortcutsOnly: return "Toggle Keystroke Shortcuts-Only Mode"
        case .idleAppRules: return "Idle App Rules"
        case .toggleIdleAppsPause: return "Toggle Idle App Manager Pause"
        case .hideIdleAppsNow: return "Hide Idle Apps Now"
        case .reopenLastAutoQuitApp: return "Reopen Last Auto-Quit App"
        case .defaultApps: return "Default Apps"
        case .switchDefaultBrowser: return "Switch Default Browser"
        case .cleanKeyboard: return "Clean Keyboard"
        case .cleanKeyboardAndTrackpad: return "Clean Keyboard & Trackpad"
        case .toggleWindowGestures: return "Toggle Window Gestures"
        case .pauseWindowGesturesForFrontmostApp: return "Pause Window Gestures for Frontmost App"
        case .scratchpadCalc: return "Calculator Scratchpad"
        case .newCalculationSheet: return "New Calculation Sheet"
        case .previewSelectedFile: return "Preview Selected File"
        case .previewFile: return "Preview File…"
        case .openToolbox: return "Toolbox"
        case .networkSpeedTest: return "Network Speed Test"
        case .removeImageBackground: return "Remove Image Background"
        case .batchRenameFiles: return "Batch Rename Files"
        case .pdfStudio: return "PDF Studio"
        case .presentationMode: return "Toggle Presentation Mode"
        case .deadPixelTest: return "Dead Pixel Display Test"
        case .searchOnePassword: return "Search 1Password"
        case .generateOnePassword: return "Generate Strong Password"
        }
    }

    var sfSymbol: String {
        switch self {
        case .quickAI: return "sparkles"
        case .aiChat: return "bubble.left.and.bubble.right.fill"
        case .fixGrammar: return BuiltInQuickAction.fixGrammar.symbol
        case .rewrite: return BuiltInQuickAction.rewrite.symbol
        case .translate: return BuiltInQuickAction.translate.symbol
        case .summarize: return BuiltInQuickAction.summarize.symbol
        case .calculatorHistory: return "plus.forwardslash.minus"
        case .clipboardHistory: return "list.clipboard.fill"
        case .pasteSequentially: return "arrow.right.doc.on.clipboard"
        case .pasteAsTyping: return "keyboard.badge.ellipsis"
        case .searchEmoji: return "face.smiling.inverse"
        case .searchFiles: return "doc.text.magnifyingglass"
        case .searchMenuItems: return "menubar.rectangle"
        case .switchWindows, .switchWindowsBackwards: return "macwindow.on.rectangle"
        case .openCamera: return "camera.fill"
        case .pickColor: return "eyedropper"
        case .colorHistory: return "paintpalette.fill"
        case .openInBrowser: return "globe"
        case .runShellCommand, .createCustomCommand, .searchCustomCommands: return "terminal.fill"
        case .createScriptCommand: return "scroll.fill"
        case .define: return "book.closed.fill"
        case .joinNextMeeting: return "video.fill"
        case .mySchedule: return "calendar"
        case .createEvent: return "calendar.badge.plus"
        case .copyMeetingLink: return "link"
        case .openInCalendar: return "calendar.badge.clock"
        case .showNotes: return "text.page.fill"
        case .createNote: return "note.text.badge.plus"
        case .searchNotes: return "text.magnifyingglass"
        case .createWindowLayout: return "plus.rectangle.on.rectangle.fill"
        case .captureWindowLayout: return "macwindow.badge.plus"
        case .switchRoom: return "door.left.hand.open"
        case .createRoom: return "rectangle.stack.fill.badge.plus"
        case .switchToPreviousRoom: return "arrowshape.turn.up.backward.fill"
        case .tidyCurrentRoom: return "rectangle.grid.2x2.fill"
        case .createQuicklink: return "link.badge.plus"
        case .searchQuicklinks: return Quicklink.sfSymbol
        case .importQuicklinks: return "square.and.arrow.down.fill"
        case .exportQuicklinks: return "square.and.arrow.up.fill"
        case .searchSnippets: return "curlybraces"
        case .createSnippet: return "plus.rectangle.on.rectangle.fill"
        case .exportSettings: return "square.and.arrow.up.fill"
        case .importSettings: return "square.and.arrow.down.fill"
        case .importFromRaycast: return "arrow.down.doc.fill"
        case .checkForUpdates: return "arrow.down.circle.fill"
        case .settings: return "gearshape.fill"
        case .about: return "info.circle.fill"
        case .support: return "heart.fill"
        case .quit: return "power"
        case .showPerformance: return "gauge.with.dots.needle.67percent"
        case .searchBrowserTabs: return "rectangle.stack.fill"
        case .searchBrowserBookmarks: return "bookmark.fill"
        case .searchBrowserHistory: return "clock.fill"
        case .captureText: return "text.viewfinder"
        case .captureScreenshot: return "camera.viewfinder"
        case .captureFullscreen: return "macwindow.on.rectangle"
        case .capturePreviousArea: return "arrow.counterclockwise.circle"
        case .captureScrolling: return "arrow.up.and.down.text.horizontal"
        case .recordScreen: return "record.circle"
        case .captureAllInOne: return "rectangle.dashed"
        case .askAIAboutScreen: return "sparkle.magnifyingglass"
        case .toggleKeepAwake, .keepAwakeIndefinitely, .keepAwakeFor15Minutes, .keepAwakeFor1Hour,
            .keepAwakeFor2Hours:
            return "cup.and.heat.waves.fill"
        case .keepAwakeUntil: return "alarm.fill"
        case .keepAwakeWhileDownloading: return "arrow.down.circle.fill"
        case .toggleKeepAwakeClosedLid: return "laptopcomputer.slash"
        case .turnOffKeepAwake: return "moon.zzz.fill"
        case .startTimer: return "timer"
        case .showTimers: return "hourglass"
        case .searchProcesses: return "cpu.fill"
        case .freePort: return "network"
        case .localServers: return "server.rack"
        case .devCacheCleaner: return "sparkles.rectangle.stack.fill"
        case .shortcutCheatSheet: return "command.square.fill"
        case .batteryHealth: return "battery.100percent.bolt"
        case .optimizeClipboard: return "arrow.down.right.and.arrow.up.left.circle.fill"
        case .toggleAutoOptimize: return "wand.and.rays"
        case .toggleSelectionBar: return "text.cursor"
        case .toggleWindowDimmer: return "circle.lefthalf.filled"
        case .increaseWindowDimmer: return "sun.min.fill"
        case .decreaseWindowDimmer: return "sun.max.fill"
        case .ejectVolumes: return "externaldrive.fill"
        case .ejectAllVolumes: return "eject.circle.fill"
        case .displayModes: return "display"
        case .openTranslator: return "translate"
        case .weather: return "cloud.sun.fill"
        case .searchContacts: return "person.crop.circle.fill"
        case .openNotch: return "macbook"
        case .toggleHiddenMenuBarItems: return "menubar.arrow.up.rectangle"
        case .showAlwaysHiddenMenuBarItems: return "menubar.dock.rectangle"
        case .searchMenuBarIcons: return "magnifyingglass.circle.fill"
        case .newShelf: return "tray.and.arrow.down.fill"
        case .newShelfFromClipboard: return "doc.on.clipboard.fill"
        case .newShelfFromFinder: return "folder.badge.plus"
        case .showShelves: return "tray.2.fill"
        case .closeAllShelves: return "xmark.rectangle.portrait.fill"
        case .runFolderRulesNow: return "play.circle.fill"
        case .pauseFolderRules: return "pause.circle.fill"
        case .deduplicateFolder: return "doc.on.doc.fill"
        case .folderRulesActivity: return "clock.arrow.circlepath"
        case .toggleSmoothScrolling: return "computermouse.fill"
        case .toggleReverseMouseScroll: return "arrow.up.arrow.down.circle.fill"
        case .pauseMouseScrollForFrontmostApp: return "pause.circle.fill"
        case .diskUsageMap: return "chart.pie.fill"
        case .scanHomeDiskUsage: return "house.fill"
        case .scanDownloadsDiskUsage: return "arrow.down.circle.fill"
        case .bluetoothDevices: return "bluetooth"
        case .connectFavoriteBluetooth1, .connectFavoriteBluetooth2, .connectFavoriteBluetooth3:
            return "airpodspro"
        case .disconnectAllBluetooth: return "bolt.slash.fill"
        case .showSystemStats: return "waveform.path.ecg"
        case .toggleSystemStatsMenuBar: return "menubar.rectangle"
        case .audioDevices: return "speaker.wave.2.fill"
        case .switchAudioOutput: return "hifispeaker.fill"
        case .switchAudioInput: return "mic.fill"
        case .toggleAudioMicMute: return "mic.slash.fill"
        case .toggleAudioOutputMute: return "speaker.slash.fill"
        case .cycleAudioOutput: return "arrow.triangle.2.circlepath"
        case .toggleKeystrokeOverlay: return "keyboard"
        case .toggleKeystrokeShortcutsOnly: return "command.square"
        case .idleAppRules: return "app.badge.clock.fill"
        case .toggleIdleAppsPause: return "pause.circle.fill"
        case .hideIdleAppsNow: return "eye.slash.fill"
        case .reopenLastAutoQuitApp: return "arrow.uturn.backward.circle.fill"
        case .defaultApps: return "app.badge.checkmark.fill"
        case .switchDefaultBrowser: return "globe"
        case .cleanKeyboard: return "keyboard.fill"
        case .cleanKeyboardAndTrackpad: return "lock.shield.fill"
        case .toggleWindowGestures: return "hand.draw.fill"
        case .pauseWindowGesturesForFrontmostApp: return "pause.circle.fill"
        case .scratchpadCalc: return "plus.forwardslash.minus"
        case .newCalculationSheet: return "doc.badge.plus"
        case .previewSelectedFile: return "doc.viewfinder.fill"
        case .previewFile: return "eye.fill"
        case .openToolbox: return "wrench.and.screwdriver.fill"
        case .networkSpeedTest: return "speedometer"
        case .removeImageBackground: return "person.crop.rectangle.badge.plus"
        case .batchRenameFiles: return "pencil.and.list.clipboard"
        case .pdfStudio: return "doc.richtext.fill"
        case .presentationMode: return "play.display"
        case .deadPixelTest: return "display"
        case .searchOnePassword: return "key.fill"
        case .generateOnePassword: return "wand.and.stars"
        }
    }

    var tint: IconTint {
        switch self {
        case .quickAI, .aiChat: return .purple
        case .fixGrammar, .rewrite, .translate, .summarize, .clipboardHistory, .pasteSequentially,
            .pasteAsTyping:
            return .indigo
        case .calculatorHistory, .checkForUpdates: return .green
        case .searchEmoji: return .orange
        case .searchFiles, .openInBrowser, .createQuicklink, .searchQuicklinks, .importQuicklinks,
            .exportQuicklinks:
            return .blue
        case .searchMenuItems, .switchWindows, .switchWindowsBackwards, .runShellCommand,
            .createCustomCommand, .searchCustomCommands:
            return .graphite
        case .openCamera, .settings, .about: return .gray
        case .define, .searchSnippets, .createSnippet: return .brown
        case .joinNextMeeting, .mySchedule, .createEvent, .copyMeetingLink, .openInCalendar, .quit:
            return .red
        case .showNotes, .createNote, .searchNotes: return .yellow
        case .createWindowLayout, .captureWindowLayout, .switchRoom, .createRoom,
            .switchToPreviousRoom, .tidyCurrentRoom:
            return .mint
        case .exportSettings, .importSettings, .importFromRaycast: return .cyan
        case .support, .pickColor, .colorHistory: return .pink
        case .showPerformance: return .green
        case .searchBrowserTabs, .searchBrowserBookmarks, .searchBrowserHistory: return .blue
        case .captureText, .captureScreenshot, .captureFullscreen,
            .capturePreviousArea, .captureScrolling, .recordScreen, .captureAllInOne, .askAIAboutScreen:
            return .cyan
        case .createScriptCommand: return .green
        case .toggleKeepAwake, .keepAwakeIndefinitely, .keepAwakeFor15Minutes, .keepAwakeFor1Hour,
            .keepAwakeFor2Hours, .keepAwakeUntil, .keepAwakeWhileDownloading,
            .toggleKeepAwakeClosedLid, .turnOffKeepAwake, .startTimer, .showTimers:
            return .orange
        case .searchProcesses, .freePort, .localServers, .toggleWindowDimmer,
            .increaseWindowDimmer, .decreaseWindowDimmer:
            return .graphite
        case .devCacheCleaner: return .orange
        case .shortcutCheatSheet: return .blue
        case .batteryHealth: return .green
        case .optimizeClipboard, .toggleAutoOptimize: return .indigo
        case .toggleSelectionBar: return .purple
        case .ejectVolumes, .ejectAllVolumes: return .gray
        case .displayModes, .weather: return .cyan
        case .openTranslator: return .indigo
        case .searchContacts: return .gray
        case .openNotch: return .graphite
        case .toggleHiddenMenuBarItems, .showAlwaysHiddenMenuBarItems, .searchMenuBarIcons:
            return .indigo
        case .newShelf, .newShelfFromClipboard, .newShelfFromFinder, .showShelves, .closeAllShelves:
            return .blue
        case .runFolderRulesNow, .pauseFolderRules, .deduplicateFolder, .folderRulesActivity:
            return .blue
        case .toggleSmoothScrolling, .toggleReverseMouseScroll, .pauseMouseScrollForFrontmostApp:
            return .mint
        case .diskUsageMap, .scanHomeDiskUsage, .scanDownloadsDiskUsage:
            return .purple
        case .bluetoothDevices, .connectFavoriteBluetooth1, .connectFavoriteBluetooth2,
            .connectFavoriteBluetooth3, .disconnectAllBluetooth:
            return .blue
        case .showSystemStats, .toggleSystemStatsMenuBar:
            return .mint
        case .audioDevices, .switchAudioOutput, .switchAudioInput, .toggleAudioMicMute,
            .toggleAudioOutputMute, .cycleAudioOutput:
            return .pink
        case .toggleKeystrokeOverlay, .toggleKeystrokeShortcutsOnly:
            return .indigo
        case .idleAppRules, .toggleIdleAppsPause, .hideIdleAppsNow, .reopenLastAutoQuitApp:
            return .indigo
        case .defaultApps, .switchDefaultBrowser:
            return .blue
        case .cleanKeyboard, .cleanKeyboardAndTrackpad:
            return .cyan
        case .toggleWindowGestures, .pauseWindowGesturesForFrontmostApp:
            return .mint
        case .scratchpadCalc, .newCalculationSheet:
            return .orange
        case .previewSelectedFile, .previewFile:
            return .indigo
        case .openToolbox, .networkSpeedTest, .removeImageBackground, .batchRenameFiles,
            .pdfStudio, .presentationMode, .deadPixelTest:
            return .cyan
        case .searchOnePassword, .generateOnePassword:
            return .blue
        }
    }

    /// Exhaustive, so a fifth shipped action cannot reach the launcher without a row here.
    init(_ action: BuiltInQuickAction) {
        switch action {
        case .fixGrammar: self = .fixGrammar
        case .rewrite: self = .rewrite
        case .translate: self = .translate
        case .summarize: self = .summarize
        }
    }

    var builtInQuickAction: BuiltInQuickAction? {
        switch self {
        case .fixGrammar: return .fixGrammar
        case .rewrite: return .rewrite
        case .translate: return .translate
        case .summarize: return .summarize
        default: return nil
        }
    }

    /// Queries this command wins until the user opens a rival more.
    var boostedTerms: Set<String> {
        switch self {
        case .quickAI: ["ai"]
        case .aiChat: ["chat"]
        default: []
        }
    }

    /// Suggested, highest first, until the user's own habits fill the section.
    var suggestionPriority: Int? {
        switch self {
        case .clipboardHistory: 80
        case .searchFiles: 70
        case .mySchedule: 60
        case .searchEmoji: 50
        case .createQuicklink, .createSnippet: 30
        default: nil
        }
    }

    /// Query-driven: the typed text is their input, so they are built where offered, never listed.
    var isQueryDriven: Bool {
        self == .openInBrowser || self == .runShellCommand
    }

    /// A chord carries no query, and none should be able to terminate the app outright.
    var hotKeyAction: HotKeyAction? {
        isQueryDriven || self == .quit ? nil : .command(self)
    }
}
