import Foundation

/// What the iCloud Sync pane lists; each optional one is a per-Mac choice, on unless `isOptIn`.
enum SyncCategory: String, CaseIterable, Codable, Sendable {
    case aiProviders, aiCommands, aiChats, dictation, mcpServers, customCommands, quicklinks, notes
    case snippets, folderRules, scratchpadCalc, clipboardText, clipboardImages, windowLayouts
    case extensions
    case featureSwitches, launchAtLogin, showInMenuBar, appearance, interfaceSize, windowMode
    case hotkeysAndAliases, favoritesAndFallbacks, otherSettings

    enum Group: CaseIterable, Sendable {
        case content, general, always
    }

    var group: Group {
        switch self {
        case .aiProviders, .aiCommands, .aiChats, .dictation, .mcpServers, .customCommands,
            .quicklinks, .notes, .snippets, .folderRules, .scratchpadCalc, .clipboardText,
            .clipboardImages, .windowLayouts, .extensions:
            .content
        case .featureSwitches, .launchAtLogin, .showInMenuBar, .appearance, .interfaceSize,
            .windowMode:
            .general
        case .hotkeysAndAliases, .favoritesAndFallbacks, .otherSettings: .always
        }
    }

    var isOptional: Bool { group != .always }

    /// What you copy can be private, so the clipboard syncs only once a Mac turns it on.
    var isOptIn: Bool { self == .clipboardText || self == .clipboardImages }

    /// Whether the pane counts its items; a setting is one value, not a collection.
    var isCounted: Bool {
        switch self {
        case .aiCommands, .aiChats, .mcpServers, .customCommands, .quicklinks, .notes, .snippets,
            .folderRules, .scratchpadCalc, .clipboardText, .clipboardImages, .extensions:
            true
        default: false
        }
    }

    var title: String {
        switch self {
        case .aiProviders: String(localized: "AI Providers & Default Model")
        case .aiCommands: String(localized: "AI Commands & Presets")
        case .aiChats: String(localized: "AI Chat History")
        case .dictation: String(localized: "Dictation")
        case .mcpServers: String(localized: "MCP Servers")
        case .customCommands: String(localized: "Custom Commands")
        case .quicklinks: String(localized: "Quicklinks")
        case .notes: String(localized: "Notes")
        case .snippets: String(localized: "Snippets")
        case .folderRules: String(localized: "Folder Rules")
        case .scratchpadCalc: String(localized: "Scratchpad Calculator")
        case .clipboardText: String(localized: "Clipboard Text")
        case .clipboardImages: String(localized: "Clipboard Images")
        case .windowLayouts: String(localized: "Window Layouts")
        case .extensions: String(localized: "Extensions")
        case .featureSwitches: String(localized: "Feature Switches")
        case .launchAtLogin: String(localized: "Open at Login")
        case .showInMenuBar: String(localized: "Show in Menu Bar")
        case .appearance: String(localized: "Appearance")
        case .interfaceSize: String(localized: "Interface Size")
        case .windowMode: String(localized: "Window Mode")
        case .hotkeysAndAliases: String(localized: "Hotkeys & Aliases")
        case .favoritesAndFallbacks: String(localized: "Favorites & Fallback Order")
        case .otherSettings: String(localized: "Other Settings")
        }
    }

    /// A whole feature's row is that feature's tab icon; a part of one takes only its tint.
    var symbol: String {
        switch self {
        case .aiProviders: "cpu.fill"
        case .aiCommands: "sparkles"
        case .aiChats: "bubble.left.fill"
        case .dictation: "waveform"
        case .mcpServers: "server.rack"
        case .customCommands: "terminal.fill"
        case .quicklinks: "link"
        case .notes: "text.page.fill"
        case .snippets: "curlybraces"
        case .folderRules: "folder.badge.gearshape"
        case .scratchpadCalc: "plus.forwardslash.minus"
        case .clipboardText: "text.alignleft"
        case .clipboardImages: "photo.fill"
        case .windowLayouts: "rectangle.split.2x2.fill"
        case .extensions: "puzzlepiece.extension.fill"
        case .featureSwitches: "switch.2"
        case .launchAtLogin: "power"
        case .showInMenuBar: "menubar.rectangle"
        case .appearance: "paintbrush.fill"
        case .interfaceSize: "textformat.size"
        case .windowMode: "macwindow"
        case .hotkeysAndAliases: "keyboard.fill"
        case .favoritesAndFallbacks: "star.fill"
        case .otherSettings: "gearshape.fill"
        }
    }

    var tint: IconTint {
        switch self {
        case .aiProviders, .aiCommands, .aiChats, .mcpServers: .purple
        case .dictation: .pink
        case .customCommands: .graphite
        case .quicklinks, .folderRules: .blue
        case .notes: .yellow
        case .snippets: .brown
        case .scratchpadCalc: .orange
        case .clipboardText, .clipboardImages: .indigo
        case .windowLayouts: .mint
        case .extensions: .green
        case .featureSwitches: .cyan
        case .hotkeysAndAliases: .graphite
        case .launchAtLogin, .showInMenuBar, .appearance, .interfaceSize, .windowMode,
            .favoritesAndFallbacks, .otherSettings:
            .gray
        }
    }

    /// The pane's info tip; nil where the title says it all.
    var detail: String? {
        switch self {
        case .aiProviders:
            String(localized: "Provider endpoints, enabled CLIs and default model. API keys stay in Keychain.")
        case .aiChats:
            String(localized: "Attachments stay on the Mac they were added on.")
        case .mcpServers:
            String(localized: "Credentials stay on each Mac, and a new server asks before it runs.")
        case .extensions:
            String(
                localized: """
                    Store extensions install on every Mac where Extensions is on. Passwords and file \
                    paths in their preferences stay on each Mac.
                    """)
        case .dictation:
            String(localized: "The microphone choice stays on each Mac.")
        case .featureSwitches:
            String(localized: "Enabled features turn on automatically on every Mac you sign in to.")
        case .clipboardImages:
            String(localized: "Images count toward your iCloud storage.")
        case .hotkeysAndAliases:
            String(
                localized: """
                    A shortcut whose app or item isn't on a Mac yet waits until it is, and one that \
                    clashes there keeps that Mac's choice.
                    """)
        case .otherSettings:
            String(localized: "All remaining preferences, language, search scopes and folders.")
        default: nil
        }
    }

    static func categories(in group: Group) -> [SyncCategory] {
        allCases.filter { $0.group == group }
    }
}
