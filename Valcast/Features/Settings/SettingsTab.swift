enum SettingsTab: CaseIterable, Identifiable {
    case general, iCloudSync, applications, systemSettings, systemActions, commands, quicklinks,
        appleShortcuts,
        scriptCommands,
        fallbacks, clipboard, snippets, fileSearch, windowManagement, navigation, notes, calendar, emoji,
        colorPicker, dictation, ai, quickActions, extensions, permissions, backup, about,
        browser, screenCapture
    case utilities, contacts, notch, menuBar, keepAwake, shelf, folderRules, mouseScroll, diskUsage,
    bluetooth, systemStats, audio, keystrokeOverlay, idleApps, defaultApps, keyboardClean,
    windowGestures, scratchpadCalc, filePreview, onePassword
    /// The case, never an index: a selectable `List` flattens section and row IDs together.
    var id: Self { self }

    init?(slug: String) {
        guard let tab = Self.allCases.first(where: { $0.slug == slug }) else { return nil }
        self = tab
    }

    /// `valcast://settings/<slug>`; spelled out, so renaming a case never breaks a saved link.
    var slug: String {
        switch self {
        case .general: "general"
        case .iCloudSync: "icloud-sync"
        case .applications: "applications"
        case .systemSettings: "system-settings"
        case .systemActions: "system-actions"
        case .commands: "commands"
        case .quicklinks: "quicklinks"
        case .appleShortcuts: "apple-shortcuts"
        case .scriptCommands: "script-commands"
        case .fallbacks: "fallbacks"
        case .clipboard: "clipboard"
        case .snippets: "snippets"
        case .fileSearch: "file-search"
        case .windowManagement: "window-management"
        case .navigation: "navigation"
        case .notes: "notes"
        case .calendar: "calendar"
        case .emoji: "emoji"
        case .colorPicker: "color-picker"
        case .dictation: "dictation"
        case .ai: "ai"
        case .quickActions: "quick-actions"
        case .extensions: "extensions"
        case .permissions: "permissions"
        case .backup: "backup"
        case .about: "about"
        case .browser: "browser"
        case .screenCapture: "screen-capture"
        case .utilities: "utilities"
        case .contacts: "contacts"
        case .notch: "notch"
        case .menuBar: "menu-bar"
        case .keepAwake: "keep-awake"
        case .shelf: "shelf"
        case .folderRules: "folder-rules"
        case .mouseScroll: "mouse-scroll"
        case .diskUsage: "disk-usage"
        case .bluetooth: "bluetooth"
        case .systemStats: "system-stats"
        case .audio: "audio"
        case .keystrokeOverlay: "keystroke-overlay"
        case .idleApps: "idle-apps"
        case .defaultApps: "default-apps"
        case .keyboardClean: "keyboard-clean"
        case .windowGestures: "window-gestures"
        case .scratchpadCalc: "scratchpad-calc"
        case .filePreview: "file-preview"
        case .onePassword: "one-password"
        }
    }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .iCloudSync: return String(localized: "iCloud Sync")
        case .applications: return String(localized: "Applications")
        case .systemSettings: return String(localized: "System Settings")
        case .systemActions: return String(localized: "System Actions")
        case .commands: return String(localized: "Commands")
        case .quicklinks: return String(localized: "Quicklinks")
        case .appleShortcuts: return String(localized: "Apple Shortcuts")
        case .scriptCommands: return String(localized: "Script Commands")
        case .fallbacks: return String(localized: "Fallbacks")
        case .ai: return String(localized: "AI")
        case .quickActions: return String(localized: "Quick Actions")
        case .dictation: return String(localized: "Dictation")
        case .fileSearch: return String(localized: "File Search")
        case .notes: return String(localized: "Notes")
        case .snippets: return String(localized: "Snippets")
        case .navigation: return String(localized: "Navigation")
        case .windowManagement: return String(localized: "Window Management")
        case .clipboard: return String(localized: "Clipboard")
        case .emoji: return String(localized: "Emoji & Symbols")
        case .colorPicker: return String(localized: "Color Picker")
        case .calendar: return String(localized: "Calendar")
        case .extensions: return String(localized: "Extensions")
        case .permissions: return String(localized: "Permissions")
        case .backup: return String(localized: "Backup")
        case .about: return String(localized: "About")
        case .browser: return String(localized: "Browser")
        case .screenCapture: return String(localized: "Screen Capture")
        case .utilities: return String(localized: "Utilities")
        case .contacts: return String(localized: "Contacts")
        case .notch: return String(localized: "Notch")
        case .menuBar: return String(localized: "Menu Bar")
        case .keepAwake: return String(localized: "Keep Awake")
        case .shelf: return String(localized: "Shelf")
        case .folderRules: return String(localized: "Folder Rules")
        case .mouseScroll: return String(localized: "Mouse Scroll")
        case .diskUsage: return String(localized: "Disk Usage")
        case .bluetooth: return String(localized: "Bluetooth")
        case .systemStats: return String(localized: "System Stats")
        case .audio: return String(localized: "Audio")
        case .keystrokeOverlay: return String(localized: "Keystroke Overlay")
        case .idleApps: return String(localized: "Idle Apps")
        case .defaultApps: return String(localized: "Default Apps")
        case .keyboardClean: return String(localized: "Keyboard Clean")
        case .windowGestures: return String(localized: "Window Gestures")
        case .scratchpadCalc: return String(localized: "Scratchpad Calc")
        case .filePreview: return String(localized: "File Preview")
        case .onePassword: return String(localized: "1Password")
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "switch.2"
        case .iCloudSync: return "icloud.fill"
        case .applications: return "square.grid.2x2.fill"
        case .systemSettings: return "gearshape.fill"
        case .systemActions: return "bolt.fill"
        case .commands: return "terminal.fill"
        case .quicklinks: return "link"
        case .appleShortcuts: return "square.2.layers.3d.fill"
        case .scriptCommands: return "scroll.fill"
        case .fallbacks: return "arrow.turn.down.right"
        case .ai: return "sparkles"
        case .quickActions: return "wand.and.sparkles"
        case .dictation: return "waveform"
        case .fileSearch: return "doc.text.magnifyingglass"
        case .notes: return "text.page.fill"
        case .snippets: return "curlybraces"
        case .navigation: return "arrow.left.arrow.right"
        case .windowManagement: return "macwindow"
        case .clipboard: return "list.clipboard.fill"
        case .emoji: return "face.smiling.inverse"
        case .colorPicker: return "eyedropper"
        case .calendar: return "calendar"
        case .extensions: return "puzzlepiece.extension.fill"
        case .permissions: return "lock.shield.fill"
        case .backup: return "arrow.up.arrow.down.circle.fill"
        case .about: return "info.circle.fill"
        case .browser: return "safari.fill"
        case .screenCapture: return "text.viewfinder"
        case .utilities: return "wrench.and.screwdriver.fill"
        case .contacts: return "person.crop.circle.fill"
        case .notch: return "macbook"
        case .menuBar: return "menubar.arrow.up.rectangle"
        case .keepAwake: return "cup.and.heat.waves.fill"
        case .shelf: return "tray.2.fill"
        case .folderRules: return "folder.badge.gearshape"
        case .mouseScroll: return "computermouse.fill"
        case .diskUsage: return "chart.pie.fill"
        case .bluetooth: return "bluetooth"
        case .systemStats: return "waveform.path.ecg"
        case .audio: return "speaker.wave.2.fill"
        case .keystrokeOverlay: return "keyboard"
        case .idleApps: return "app.badge.clock.fill"
        case .defaultApps: return "app.badge.checkmark.fill"
        case .keyboardClean: return "keyboard.fill"
        case .windowGestures: return "hand.draw.fill"
        case .scratchpadCalc: return "plus.forwardslash.minus"
        case .filePreview: return "doc.viewfinder.fill"
        case .onePassword: return "key.fill"
        }
    }

    var tint: IconTint {
        switch self {
        case .general, .systemSettings, .fallbacks, .about: return .gray
        case .commands, .navigation: return .graphite
        case .permissions, .quicklinks, .fileSearch: return .blue
        case .applications, .iCloudSync, .backup: return .cyan
        case .windowManagement: return .mint
        case .extensions: return .green
        case .notes: return .yellow
        case .systemActions, .emoji: return .orange
        case .calendar: return .red
        case .appleShortcuts, .dictation, .colorPicker: return .pink
        case .ai: return .purple
        case .clipboard, .quickActions: return .indigo
        case .screenCapture: return .cyan
        case .snippets: return .brown
        case .browser: return .blue
        case .scriptCommands: return .green
        case .utilities: return .orange
        case .contacts: return .gray
        case .notch: return .graphite
        case .menuBar: return .indigo
        case .keepAwake: return .orange
        case .shelf: return .blue
        case .folderRules: return .blue
        case .mouseScroll: return .mint
        case .diskUsage: return .purple
        case .bluetooth: return .blue
        case .systemStats: return .mint
        case .audio: return .pink
        case .keystrokeOverlay: return .indigo
        case .idleApps: return .indigo
        case .defaultApps: return .blue
        case .keyboardClean: return .cyan
        case .windowGestures: return .mint
        case .scratchpadCalc: return .orange
        case .filePreview: return .indigo
        case .onePassword: return .blue
        }
    }
}

/// Declaration order is display order; not `.Section`, which would shadow SwiftUI's `Section`.
enum SettingsSection: CaseIterable, Identifiable {
    case general, launcher, features, advanced
    /// See `SettingsTab.id`: distinct types keep the two namespaces from colliding.
    var id: Self { self }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .launcher: return String(localized: "Launcher")
        case .features: return String(localized: "Features")
        case .advanced: return String(localized: "Advanced")
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .general: return [.general, .iCloudSync, .permissions]
        case .launcher:
            return [
                .applications, .systemSettings, .systemActions, .commands, .quicklinks,
                .appleShortcuts, .scriptCommands, .fallbacks
            ]
        case .features:
            // Everyday tools first; AI and extensions are opt-in extras.
            return [
                .clipboard, .snippets, .fileSearch, .windowManagement, .navigation, .notes,
                .calendar, .emoji, .colorPicker, .screenCapture, .dictation, .ai, .quickActions,
                .extensions, .browser, .utilities, .contacts, .notch, .menuBar, .keepAwake, .shelf,
                .folderRules, .mouseScroll, .diskUsage, .bluetooth, .systemStats, .audio,
                .keystrokeOverlay, .idleApps, .defaultApps, .keyboardClean, .windowGestures,
                .scratchpadCalc, .filePreview, .onePassword
            ]
        case .advanced: return [.backup, .about]
        }
    }
}

/// By slug, the spelling saved links use, so a renamed case still decodes.
extension SettingsTab: Codable {
    init(from decoder: any Decoder) throws {
        let slug = try decoder.singleValueContainer().decode(String.self)
        guard let tab = Self(slug: slug) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown tab \(slug)"))
        }
        self = tab
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(slug)
    }
}
