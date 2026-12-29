import AppKit

enum PaletteMode: String, CaseIterable, Identifiable {
    case launcher
    case clipboard
    case ai
    case aiHistory
    case calculatorHistory
    case emoji
    case colorHistory
    case fileSearch
    case menuSearch
    case switchWindows
    case rooms
    /// Choosing a room's windows and apps; the room was named on the Rooms screen.
    case roomWindows
    case schedule
    case eventEditor
    case customCommandEditor
    case customCommands
    /// One meeting's read-only page, pushed from that meeting's own actions.
    case meetingDetails
    case uninstall
    case quicklinks
    case quicklinkEditor
    case snippets
    case snippetEditor
    case dictionary
    case extensionCommand
    case browserTabs
    case browserBookmarks
    case browserHistory
    case keepAwake
    case timers
    case processes
    case freePort
    case localServers
    case devCacheCleaner
    case batteryHealth
    case volumes
    case displays
    case translator
    case weather
    case contacts
    case menuBarItems
    case shelves
    case folderRulesActivity
    case folderRulesDedupe
    case bluetooth
    case audioDevices
    case idleApps
    case defaultApps
    case defaultAppPicker
    case onePassword

    var id: String { rawValue }

    var isNativeEditor: Bool {
        self == .snippetEditor || self == .quicklinkEditor || self == .eventEditor
            || self == .customCommandEditor
    }

    var systemImage: String {
        switch self {
        case .launcher: return "magnifyingglass"
        case .clipboard: return "doc.on.doc"
        case .ai: return "sparkles"
        case .aiHistory: return "clock.arrow.circlepath"
        case .calculatorHistory: return "plus.forwardslash.minus"
        case .emoji: return "face.smiling"
        case .colorHistory: return "eyedropper"
        case .fileSearch: return "doc.text.magnifyingglass"
        case .menuSearch: return "menubar.rectangle"
        case .switchWindows: return "macwindow.on.rectangle"
        case .rooms: return "door.left.hand.open"
        case .roomWindows: return "macwindow.badge.plus"
        case .schedule: return "calendar"
        case .eventEditor: return "calendar.badge.plus"
        case .customCommandEditor, .customCommands: return CustomCommand.sfSymbol
        case .meetingDetails: return "calendar"
        case .uninstall: return "trash"
        case .quicklinks, .quicklinkEditor: return Quicklink.sfSymbol
        case .snippets, .snippetEditor: return "curlybraces"
        case .dictionary: return "book.closed"
        case .extensionCommand: return "puzzlepiece.extension"
        case .browserTabs: return "rectangle.stack"
        case .browserBookmarks: return "bookmark"
        case .browserHistory: return "clock"
        case .keepAwake: return "cup.and.heat.waves.fill"
        case .timers: return "timer"
        case .processes: return "cpu.fill"
        case .freePort: return "network"
        case .localServers: return "server.rack"
        case .devCacheCleaner: return "sparkles.rectangle.stack.fill"
        case .batteryHealth: return "battery.100percent.bolt"
        case .volumes: return "externaldrive.fill"
        case .displays: return "display"
        case .translator: return "translate"
        case .weather: return "cloud.sun.fill"
        case .contacts: return "person.crop.circle.fill"
        case .menuBarItems: return "menubar.arrow.up.rectangle"
        case .shelves: return "tray.2.fill"
        case .folderRulesActivity: return "clock.arrow.circlepath"
        case .folderRulesDedupe: return "doc.on.doc.fill"
        case .bluetooth: return "dot.radiowaves.left.and.right"
        case .audioDevices: return "speaker.wave.2.fill"
        case .idleApps: return "app.badge.clock.fill"
        case .defaultApps: return "app.badge.checkmark.fill"
        case .defaultAppPicker: return "arrow.triangle.2.circlepath"
        case .onePassword: return "key.fill"
        }
    }
    var placeholder: String {
        switch self {
        case .launcher: return String(localized: "Search for apps and commands…")
        case .clipboard: return String(localized: "Type to filter entries…")
        case .ai: return String(localized: "Ask anything…")
        case .aiHistory: return String(localized: "Search chats…")
        case .calculatorHistory:
            return String(localized: "Do math, convert units, or search your past calculations…")
        case .emoji: return String(localized: "Search emoji and symbols…")
        case .colorHistory: return String(localized: "Search picked colors…")
        case .fileSearch: return String(localized: "Search files and folders…")
        case .menuSearch: return String(localized: "Search menu bar items…")
        case .switchWindows: return String(localized: "Search open windows…")
        case .rooms: return String(localized: "Search rooms, or name a new one…")
        case .roomWindows: return String(localized: "Search windows, or type an app to add…")
        case .schedule: return String(localized: "Search your schedule…")
        case .eventEditor: return String(localized: "Event editor")
        case .customCommandEditor: return String(localized: "Command editor")
        case .customCommands: return String(localized: "Search custom commands…")
        case .meetingDetails: return String(localized: "Meeting details")
        case .uninstall: return String(localized: "Filter files and folders by name…")
        case .quicklinks: return String(localized: "Search quicklinks…")
        case .quicklinkEditor: return String(localized: "Quicklink editor")
        case .snippets: return String(localized: "Search snippets…")
        case .snippetEditor: return String(localized: "Snippet editor")
        case .dictionary: return String(localized: "Look up a word…")
        // Replaced by the command's own `searchBarPlaceholder` whenever it declares one.
        case .extensionCommand: return String(localized: "Search…")
        case .browserTabs: return String(localized: "Search open tabs…")
        case .browserBookmarks: return String(localized: "Search bookmarks…")
        case .browserHistory: return String(localized: "Search browser history…")
        case .keepAwake: return String(localized: "Keep awake for how long? Try 45m or 17:30…")
        case .timers: return String(localized: "Start a timer, like 25m or 5 min tea…")
        case .processes: return String(localized: "Search processes…")
        case .freePort: return String(localized: "Type a port number…")
        case .localServers: return String(localized: "Filter local servers…")
        case .devCacheCleaner: return String(localized: "Filter developer caches…")
        case .batteryHealth: return String(localized: "Battery health")
        case .volumes: return String(localized: "Search mounted volumes…")
        case .displays: return String(localized: "Filter display resolutions…")
        case .translator: return String(localized: "Translate text")
        case .weather: return String(localized: "Search for a city…")
        case .contacts: return String(localized: "Search contacts…")
        case .menuBarItems: return String(localized: "Search menu bar icons…")
        case .shelves: return String(localized: "Search shelves…")
        case .folderRulesActivity: return String(localized: "Search folder rules activity…")
        case .folderRulesDedupe: return String(localized: "Choose a folder or filter duplicates…")
        case .bluetooth: return String(localized: "Search Bluetooth devices…")
        case .audioDevices: return String(localized: "Search audio outputs and inputs…")
        case .idleApps: return String(localized: "Filter idle app rules…")
        case .defaultApps: return String(localized: "Search extensions (.json), schemes (mailto), or roles…")
        case .defaultAppPicker: return String(localized: "Choose a default application…")
        case .onePassword: return String(localized: "Search 1Password…")
        }
    }
}

/// The app a paste lands in, resolved once per show so nothing re-reads it per render.
struct PasteTarget: Equatable {
    let name: String
    /// Bundle path for `IconCache` — nil for a target with no on-disk bundle.
    let iconPath: String?

    init?(app: NSRunningApplication?) {
        guard let app, let name = app.localizedName else { return nil }
        self.name = name
        iconPath = app.bundleURL?.path
    }

    var pasteTitle: String { String(localized: "Paste to \(name)") }
}
