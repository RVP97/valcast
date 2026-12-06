import Foundation

struct SettingsSearchEntry: Identifiable, Hashable, Sendable {
    let tab: SettingsTab
    /// Where picking this result lands; nil for the pane itself, which is its own result.
    let target: SettingsTarget?
    let title: String
    let keywords: [String]

    /// Taking the pane from the target is what makes a row filed under the wrong pane unwritable.
    private init(_ target: SettingsTarget, _ title: String, _ keywords: [String]) {
        self.tab = target.tab
        self.target = target
        self.title = title
        self.keywords = keywords
    }

    /// One setting, which its pane marks with a matching `SettingsRowTitle`.
    init(_ anchor: SettingsAnchor, _ title: LocalizedStringResource, keywords: [String] = []) {
        let localized = title.resolved()
        self.init(.row(anchor, localized), localized, keywords + [title.key])
    }

    /// A whole group, for a result no single row answers — a list, or a section's master switch.
    init(group anchor: SettingsAnchor, _ title: LocalizedStringResource, keywords: [String] = []) {
        self.init(.section(anchor), title.resolved(), keywords + [title.key])
    }

    init(pane: SettingsTab, keywords: [String] = []) {
        self.tab = pane
        self.target = nil
        self.title = pane.title
        self.keywords = keywords
    }

    var anchor: SettingsAnchor? { target?.anchor }

    var id: String { "\(tab.title)/\(anchor?.title ?? "")/\(title)" }

    var breadcrumb: String {
        guard let anchor, anchor.title != tab.title else { return tab.title }
        return "\(tab.title) › \(anchor.title)"
    }
}

/// What Settings offers to search. Hand-written: a `Form` can't be asked what rows it holds, so a
/// new row is searchable only once it is listed here.
enum SettingsSearchCatalog {
    struct Query: Sendable {
        let terms: [FuzzyMatch.Query]

        init(_ raw: String) {
            terms = raw.split(whereSeparator: \Character.isWhitespace).map {
                FuzzyMatch.Query(String($0))
            }
        }

        var isEmpty: Bool { terms.isEmpty }
    }

    static func results(for raw: String, limit: Int = 50) -> [SettingsSearchEntry] {
        let query = Query(raw)
        guard !query.isEmpty else { return [] }
        // Catalog order is the tie-break, so results don't reshuffle between equal-scoring rows.
        return
            entries
            .enumerated()
            .compactMap { item -> (entry: SettingsSearchEntry, score: Int, rank: Int)? in
                guard let score = score(query, item.element) else { return nil }
                return (item.element, score, item.offset)
            }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.rank < $1.rank }
            .prefix(limit)
            .map(\.entry)
    }

    /// Every term must land somewhere; a term matched in the title outranks one found off it.
    private static func score(_ query: Query, _ entry: SettingsSearchEntry) -> Int? {
        var titleScore = 0
        var titleMatches = 0
        for term in query.terms {
            if let match = FuzzyMatch.match(term, candidate: entry.title) {
                titleMatches += 1
                titleScore += match.score
                continue
            }
            guard
                entry.keywords.contains(where: { FuzzyMatch.match(term, candidate: $0) != nil })
                    || FuzzyMatch.match(term, candidate: entry.breadcrumb) != nil
            else { return nil }
        }

        let band: Int
        if titleMatches == query.terms.count {
            band = 2_000_000
        } else if titleMatches > 0 {
            band = 1_000_000
        } else {
            band = 0
        }
        // A pane outranks its own rows, so a bare "clipboard" lands on the pane rather than a row.
        return band + titleScore + (entry.anchor == nil ? 500_000 : 0)
    }

    // MARK: - The index
    // Pane order, then section order within a pane, so this reads as a table of contents.

    static let entries: [SettingsSearchEntry] =
        general + iCloudSync + applications + systemSettings + systemActions + commands + quicklinks
        + appleShortcuts + scriptCommands + fallbacks + clipboard + snippets + fileSearch
        + windowManagement + navigation + notes + calendar + emoji + colorPicker + screenCapture + ai
        + quickActions + dictation + extensions + permissions + backup + about + browser + utilities
        + contacts + notch + menuBar + keepAwake + shelf + folderRules + mouseScroll + diskUsage
        + bluetooth + audio + keystrokeOverlay + idleApps + defaultApps + keyboardClean
        + windowGestures + scratchpadCalc + filePreview + onePassword

    private static let general: [SettingsSearchEntry] = [
        .init(pane: .general, keywords: ["preferences", "settings"]),
        .init(
            .generalGlobalShortcuts, "Show Launcher",
            keywords: ["hotkey", "shortcut", "summon", "palette"]),
        .init(
            .generalGeneral, "Language",
            keywords: ["localization", "translation", "locale", "region"]),
        .init(
            .generalGeneral, "Launch at login",
            keywords: ["startup", "login item", "start", "boot"]),
        .init(
            .generalGeneral, "Show in menu bar",
            keywords: ["menubar", "status item", "icon", "hide"]),
        .init(
            .generalGeneral, "Show in Dock",
            keywords: ["dock", "icon", "hide", "menubar", "accessory"]),
        .init(
            .generalGeneral, "Automatically check for updates",
            keywords: ["software", "update", "automatic", "disable", "popup"]),
        .init(
            .generalGeneral, "Pop to Root Search",
            keywords: ["reset", "timeout", "back"]),
        .init(
            .generalGeneral, "Escape Key Behavior",
            keywords: ["escape", "esc", "back", "close", "navigate"]),
        .init(
            .generalGeneral, "Auto-switch input source",
            keywords: ["keyboard", "layout", "language", "abc"]),
        .init(
            .generalGeneral, "Welcome guide",
            keywords: ["onboarding", "welcome", "setup", "first run", "intro", "tour"]),
        .init(
            .generalAppearance, "Appearance",
            keywords: ["dark", "light", "mode", "theme"]),
        .init(
            .generalAppearance, "Icon style",
            keywords: ["icons", "colorful", "clear", "tinted", "dark", "widget", "theme"]),
        .init(
            .generalAppearance, "Show animations",
            keywords: ["motion", "transitions", "reduce motion", "effects", "instant"]),
        .init(
            .generalAppearance, "Interface size",
            keywords: ["text size", "font size", "scale", "zoom", "bigger", "larger", "legible"]),
        .init(
            .generalAppearance, "Window mode",
            keywords: ["compact", "expanded", "slim", "search bar", "small"]),
        .init(
            group: .generalCompactShortcuts, "Compact Shortcuts",
            keywords: ["slots", "buttons", "reorder", "clipboard", "emoji", "notes", "schedule", "quick ai"]),
        .init(
            .generalAppearance, "Follow the cursor across displays",
            keywords: ["monitor", "screen", "pointer", "multi display"]),
        .init(
            .generalAppearance, "Drag to move the launcher",
            keywords: ["move", "position", "window"]),
        .init(
            .generalHyperKey, "Hyper Key",
            keywords: ["modifier", "remap", "caps lock", "capslock"]),
        .init(
            .generalHyperKey, "Quick Press",
            keywords: ["tap", "escape", "single press"]),
        .init(
            .generalHyperKey, "Include Shift (⇧)",
            keywords: ["modifier", "chord"]),
        .init(
            .generalHyperKey, "Secure Input Compatibility",
            keywords: ["password", "secure input", "right control"]),
        .init(
            .generalCalculator, "Number format",
            keywords: ["decimal", "comma", "separator", "locale", "region", "thousands"]),
        .init(
            .generalCalculator, "Default copy format",
            keywords: ["calculator", "copy", "formatted", "unformatted", "raw", "units", "question", "answer"]),
        .init(
            .generalSearch, "Show suggestions",
            keywords: ["frequent", "recent", "recommended", "empty", "root search"]),
        .init(
            .generalSearch, "Search sensitivity",
            keywords: ["fuzzy", "strict", "loose", "matching", "typo", "root search"]),
        .init(
            .generalSearch, "Learned ranking",
            keywords: ["reset", "history", "order", "privacy"]),
        .init(
            group: .generalDeepLinks, "Deeplinks",
            keywords: ["link", "url", "valcast://", "allow", "karabiner", "shortcuts", "automation"]),
        .init(
            .generalAgentMCP, "Local Agent MCP Server",
            keywords: ["mcp", "agent", "claude", "codex", "cursor", "automation", "socket", "http"]),
        .init(
            .generalAgentMCP, "HTTP Endpoint",
            keywords: ["mcp", "http", "localhost", "port", "token", "agent"])
    ]

    private static let applications: [SettingsSearchEntry] = [
        .init(pane: .applications, keywords: ["apps", "index", "launcher"]),
        .init(
            .applicationsApplications, "Enable Applications",
            keywords: ["hide apps", "visibility"]),
        .init(
            group: .applicationsSearchScopes, "Search Scopes",
            keywords: ["folders", "indexed", "locations", "add folder"]),
        .init(
            group: .applicationsApplications, "Aliases and shortcuts",
            keywords: ["alias", "hotkey", "per app", "hide"])
    ]

    private static let systemSettings: [SettingsSearchEntry] = [
        .init(
            pane: .systemSettings,
            keywords: ["panes", "preferences", "macos"]),
        .init(
            .systemSettingsSystemSettings, "Enable System Settings",
            keywords: ["hide panes", "visibility"])
    ]

    private static let systemActions: [SettingsSearchEntry] = [
        .init(
            pane: .systemActions,
            keywords: ["sleep", "lock", "restart", "shut down", "empty trash"]),
        .init(
            .systemActionsSystemActions, "Enable System Actions",
            keywords: ["hide", "visibility"])
    ]

    private static let commands: [SettingsSearchEntry] = [
        .init(
            pane: .commands,
            keywords: ["custom", "script", "shell", "terminal"]),
        .init(
            .commandsCommands, "Enable Commands",
            keywords: ["hide", "visibility"]),
        .init(
            .commandsCustomCommands, "Enable custom commands",
            keywords: ["script", "shell"]),
        .init(
            .commandsCustomCommands, "Add Custom Command",
            keywords: ["new", "script", "shell", "shortcut"]),
        .init(
            .commandsCustomCommands, "Import Raycast Scripts",
            keywords: ["raycast", "script", "folder", "directory", "migrate"])
    ]

    private static let quicklinks: [SettingsSearchEntry] = [
        .init(pane: .quicklinks, keywords: ["url", "bookmark", "link"]),
        .init(
            .quicklinksQuicklinks, "Enable quicklinks",
            keywords: ["url", "bookmark"]),
        .init(
            .quicklinksQuicklinks, "Add Quicklink",
            keywords: ["new", "url", "bookmark", "alias"]),
        .init(
            group: .quicklinksCommands, "Quicklink commands",
            keywords: ["shortcut", "launcher", "search", "import", "export"]),
        .init(
            .quicklinksBehaviour, "Open in a new window",
            keywords: ["browser", "tab"]),
        .init(
            .quicklinksBehaviour, "Pass selected text as argument",
            keywords: ["selection", "hotkey", "shortcut", "argument"]),
        .init(
            .quicklinksBehaviour, "Confirm before deleting",
            keywords: ["ask", "delete", "prompt"]),
        .init(
            .quicklinksImportExport, "Import quicklinks",
            keywords: ["json", "restore"]),
        .init(
            .quicklinksImportExport, "Export quicklinks",
            keywords: ["json", "backup"])
    ]

    private static let appleShortcuts: [SettingsSearchEntry] = [
        .init(pane: .appleShortcuts, keywords: ["shortcuts app", "automation", "workflow"]),
        .init(
            .appleShortcutsAppleShortcuts, "Enable Apple Shortcuts",
            keywords: ["shortcuts app", "automation", "workflow"]),
        .init(
            group: .appleShortcutsShortcuts, "Aliases and shortcuts",
            keywords: ["alias", "hotkey", "hide"])
    ]

    private static let scriptCommands: [SettingsSearchEntry] = [
        .init(pane: .scriptCommands, keywords: ["raycast", "script", "bash", "python", "shell"]),
        .init(
            .scriptCommandsScriptCommands, "Enable Script Commands",
            keywords: ["raycast", "script", "bash", "python", "shell"]),
        .init(
            group: .scriptCommandsDirectories, "Script folders",
            keywords: ["directory", "folder", "add", "watch"]),
        .init(
            group: .scriptCommandsCommands, "Create Script Command",
            keywords: ["new", "template"]),
        .init(
            group: .scriptCommandsScripts, "Aliases and shortcuts",
            keywords: ["alias", "hotkey", "hide"])
    ]

    private static let fallbacks: [SettingsSearchEntry] = [
        .init(
            pane: .fallbacks,
            keywords: ["no results", "empty", "search web", "order"])
    ]

    private static let ai: [SettingsSearchEntry] = [
        .init(
            pane: .ai, keywords: ["chat", "quick ai", "llm", "model", "openai", "anthropic"]),
        .init(.aiAI, "Enable AI", keywords: ["chat", "llm"]),
        .init(
            .aiProviders, "Providers",
            keywords: [
                "sign in", "connect", "codex", "claude", "grok", "xai", "opencode", "cursor", "agent",
                "api key", "connection", "base url", "openai", "anthropic", "ollama", "models",
                "hide models"
            ]),
        .init(.aiDefault, "Default model", keywords: ["llm", "gpt", "claude", "grok"]),
        .init(.aiDefault, "Reasoning effort", keywords: ["thinking", "effort", "deepseek"]),
        .init(.aiChat, "Web search", keywords: ["browse", "internet"]),
        .init(.aiChat, "Suggested replies", keywords: ["choices", "chips", "follow-up", "buttons"]),
        .init(.aiChat, "Expand thinking", keywords: ["reasoning", "thoughts", "collapse", "fold", "unfold"]),
        .init(.aiChat, "Tool call rounds", keywords: ["mcp", "tools", "limit", "loop", "agent", "unlimited"]),
        .init(
            .aiUsage, "Show usage in menu bar",
            keywords: ["limits", "rate limit", "quota", "claude", "chatgpt", "codex", "status item"]),
        .init(.aiUsage, "Usage alerts", keywords: ["limits", "notify", "warning", "reset"]),
        .init(
            .aiConversations, "Opens to",
            keywords: ["new chat", "last", "summon", "resume", "window", "quick ai"]),
        .init(
            .aiConversations, "Start a new conversation after",
            keywords: ["idle", "timeout", "fresh"]),
        .init(
            .aiConversations, "Keep conversations",
            keywords: ["retention", "delete", "history", "privacy"]),
        .init(
            .aiSystemPrompt, "Send a system prompt",
            keywords: ["instructions", "persona"]),
        .init(
            group: .aiChatPresets, "Chat Presets",
            keywords: ["persona", "instructions", "system prompt"]),
        .init(
            .aiChatPresets, "Add Chat Preset",
            keywords: ["new", "persona", "instructions", "system prompt"]),
        .init(
            .aiMCPServers, "Enable MCP servers",
            keywords: ["tools", "model context protocol"]),
        .init(
            .aiMCPServers, "Add MCP Server",
            keywords: ["tools", "model context protocol", "stdio"]),
        .init(
            group: .aiCommands, "AI commands",
            keywords: ["shortcut", "launcher", "chat"])
    ]

    private static let quickActions: [SettingsSearchEntry] = [
        .init(
            pane: .quickActions,
            keywords: ["selected text", "rewrite", "translate", "summarize"]),
        .init(
            .quickActionsQuickActions, "Enable Quick Actions",
            keywords: ["selected text", "accessibility"]),
        .init(
            group: .quickActionsActions, "Actions",
            keywords: ["shortcut", "replace", "preview", "customize"]),
        .init(
            .quickActionsActions, "Add Quick Action",
            keywords: ["new", "custom", "prompt", "instructions", "alias"]),
        .init(
            .quickActionsModel, "Model",
            keywords: ["llm", "ai", "default"]),
        .init(
            .quickActionsTranslate, "Translate to",
            keywords: ["language", "locale"])
    ]

    private static let dictation: [SettingsSearchEntry] = [
        .init(pane: .dictation, keywords: ["speech", "voice", "transcription", "microphone"]),
        .init(.dictationDictation, "Enable Dictation"),
        .init(.dictationCommands, "Shortcut behavior"),
        .init(.dictationCommands, "Shortcut"),
        .init(.dictationCommands, "Play sounds", keywords: ["sound", "chime", "beep", "audio", "feedback"]),
        .init(.dictationModel, "Model"),
        .init(.dictationModel, "Engine", keywords: ["parakeet", "redux", "ultra", "qwen"]),
        .init(.dictationModel, "Language"),
        .init(.dictationMemory, "Release model from memory"),
        .init(.dictationOutput, "Microphone"),
        .init(.dictationOutput, "When finished"),
        .init(.dictationOutput, "Adapt capitalization", keywords: ["uppercase", "lowercase", "sentence"]),
        .init(.dictationOutput, "Insert while recording", keywords: ["live", "streaming", "chunk", "pause"])
    ]

    private static let fileSearch: [SettingsSearchEntry] = [
        .init(
            pane: .fileSearch,
            keywords: ["files", "folders", "find", "disk"]),
        .init(
            .fileSearchFileSearch, "Enable File Search",
            keywords: ["index", "disk", "show in launcher", "root search"]),
        .init(
            group: .fileSearchFullDiskAccess, "Full Disk Access",
            keywords: ["permission", "privacy", "grant", "fda"]),
        .init(
            group: .fileSearchIndex, "File index",
            keywords: ["rebuild", "refresh", "reindex", "indexed files"]),
        .init(
            group: .fileSearchCommands, "File search commands",
            keywords: ["shortcut", "launcher"]),
        .init(
            group: .fileSearchSearchScopes, "Search Scopes",
            keywords: ["folders", "locations", "home", "whole disk", "add folder"]),
        .init(
            .fileSearchSearchScopes, "Include hidden files",
            keywords: ["dotfiles", "dot folders", "invisible"]),
        .init(
            group: .fileSearchIgnorePatterns, "Ignore Patterns",
            keywords: ["exclude", "glob", "node_modules", "skip", "ignore folder"])
    ]

    private static let notes: [SettingsSearchEntry] = [
        .init(pane: .notes, keywords: ["markdown", "scratchpad", "floating"]),
        .init(
            .notesNotes, "Enable Notes",
            keywords: ["markdown", "scratchpad"]),
        .init(
            .notesOptions, "Render Markdown",
            keywords: ["markdown", "formatting", "preview", "raw", "source"]),
        .init(
            .notesOptions, "Show Formatting Bar",
            keywords: ["toolbar", "format bar", "buttons", "bold", "heading", "markdown"]),
        .init(
            .notesOptions, "Show in Menu Bar",
            keywords: ["status bar", "menu bar icon", "status item", "toolbar icon"]),
        .init(
            .notesOptions, "Notes Folder",
            keywords: ["location", "path", "dotfiles", "files", "markdown"]),
        .init(
            group: .notesCommands, "Notes commands",
            keywords: ["shortcut", "new note", "search notes"])
    ]

    private static let snippets: [SettingsSearchEntry] = [
        .init(
            pane: .snippets,
            keywords: ["expansion", "keyword", "text replacement", "template"]),
        .init(
            .snippetsSnippets, "Enable snippets",
            keywords: ["expansion", "keystrokes", "accessibility"]),
        .init(
            .snippetsSnippets, "Default action",
            keywords: ["enter", "return", "paste", "copy", "primary"]),
        .init(
            group: .snippetsCommands, "Snippet commands",
            keywords: ["shortcut", "hotkey", "launcher", "browser"]),
        .init(
            .snippetsLibrary, "New Snippet",
            keywords: ["add", "keyword", "expansion"]),
        .init(
            .snippetsLibrary, "Snippets Folder",
            keywords: ["reveal", "finder", "markdown", "files", "location", "path", "dotfiles"])
    ]

    private static let navigation: [SettingsSearchEntry] = [
        .init(
            pane: .navigation,
            keywords: ["window", "switch", "menu bar", "focus", "raise"]),
        .init(
            .navigationNavigation, "Enable navigation",
            keywords: ["window switcher", "menu bar", "accessibility"]),
        .init(
            group: .navigationCommands, "Navigation commands",
            keywords: ["shortcut", "hotkey", "alias", "launcher"]),
        .init(
            .navigationSwitcher, "Switcher style",
            keywords: ["alt tab", "thumbnail", "preview", "overlay", "grid", "witch", "cmd tab"]),
        .init(
            .navigationMenuSearch, "Show Apple menu items",
            keywords: ["apple menu", "about this mac", "recent items", "sleep", "logo"]),
        .init(
            .navigationMenuSearch, "Excluded Applications",
            keywords: ["exclude", "password manager", "ignore", "privacy", "menu bar"])
    ]

    private static let windowManagement: [SettingsSearchEntry] = [
        .init(
            pane: .windowManagement,
            keywords: ["tile", "halves", "thirds", "maximize", "snap", "layouts", "arrangement"]),
        .init(
            .windowManagementWindowManagement, "Enable window management",
            keywords: ["tile", "accessibility"]),
        .init(
            .windowManagementOptions, "Cycling",
            keywords: ["repeat", "thirds", "halves", "displays", "monitor", "screens"]),
        .init(
            .windowManagementOptions, "Gap between windows",
            keywords: ["padding", "spacing", "margin", "points"]),
        .init(
            .windowManagementOptions, "Wrap around displays",
            keywords: ["next display", "previous display", "monitor", "screens", "loop"]),
        .init(
            .windowManagementOptions, "Keep aspect ratio",
            keywords: ["next display", "previous display", "monitor", "scale", "resize"]),
        .init(
            .windowManagementOptions, "Shortcut preset",
            keywords: ["rectangle", "magnet", "spectacle", "defaults", "import", "shortcuts"]),
        .init(
            group: .windowManagementOptions, "Window commands",
            keywords: ["shortcut", "alias", "left half", "maximize", "center"]),
        .init(
            group: .windowManagementLayoutCommands, "Layout and room commands",
            keywords: [
                "shortcut", "launcher", "create layout", "capture", "switch room", "create room"
            ]),
        .init(
            group: .windowManagementLayouts, "Window Layouts",
            keywords: [
                "layout", "arrangement", "workspace", "preset", "restore windows",
                "multi display", "monitor", "alias"
            ]),
        .init(
            .windowManagementLayouts, "Show layouts in launcher",
            keywords: ["hide", "visibility", "search"]),
        .init(
            .windowManagementLayouts, "New Layout",
            keywords: ["add", "create", "arrangement", "preset"]),
        .init(
            .windowManagementLayouts, "Create Layout from Current Windows",
            keywords: ["capture", "snapshot", "current", "save arrangement"]),
        .init(
            group: .windowManagementRooms, "Rooms",
            keywords: [
                "room", "project", "workspace", "tile", "focus", "columns", "grid", "stack",
                "hide other apps", "switch project", "alias"
            ]),
        .init(
            .windowManagementRooms, "Show rooms in launcher",
            keywords: ["hide", "visibility", "search"]),
        .init(
            .windowManagementRooms, "New Room",
            keywords: ["add", "create", "project", "windows"]),
        .init(
            group: .windowManagementCustomSizes, "Custom Sizes",
            keywords: ["custom", "size", "resize", "dimensions", "pixels", "points", "percent", "alias"]),
        .init(
            .windowManagementCustomSizes, "New Custom Size",
            keywords: ["add", "create", "resize", "window size"])
    ]

    private static let clipboard: [SettingsSearchEntry] = [
        .init(
            pane: .clipboard,
            keywords: ["paste", "history", "copy", "pasteboard"]),
        .init(
            .clipboardClipboard, "Enable Clipboard History",
            keywords: ["disable", "turn off", "monitor", "record", "privacy"]),
        .init(
            group: .clipboardCommands, "Clipboard commands",
            keywords: ["shortcut", "hotkey", "launcher", "paste", "browser"]),
        .init(
            .clipboardHistory, "Keep history for",
            keywords: ["retention", "delete", "privacy", "expire"]),
        .init(
            .clipboardHistory, "Search text in images and PDFs",
            keywords: ["OCR", "recognize", "scan", "screenshot", "background", "idle"]),
        .init(
            .clipboardHistory, "Default action",
            keywords: ["enter", "return", "paste", "copy", "primary"]),
        .init(
            group: .clipboardDisabledApplications, "Excluded Applications",
            keywords: ["exclude", "password manager", "ignore", "privacy"]),
        .init(
            .clipboardDisabledApplications, "Clear history",
            keywords: ["delete", "erase", "wipe"])
    ]

    private static let emoji: [SettingsSearchEntry] = [
        .init(
            pane: .emoji,
            keywords: ["picker", "character", "unicode", "smiley"]),
        .init(
            group: .emojiCommands, "Emoji commands",
            keywords: ["shortcut", "hotkey", "launcher", "picker"]),
        .init(
            .emojiAppearance, "Emoji Skin Tone",
            keywords: ["colour", "color", "fitzpatrick", "default"]),
        .init(
            .emojiAppearance, "Column Count",
            keywords: ["columns", "density", "zoom", "six", "eight", "ten"])
    ]

    private static let utilities: [SettingsSearchEntry] = [
        .init(
            pane: .utilities,
            keywords: ["timer", "countdown", "process", "kill", "port"]),
        .init(
            group: .utilitiesCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher"]),
        .init(
            .utilitiesTimers, "Play a sound when a timer ends",
            keywords: ["alert", "chime", "notification"])
    ]

    private static let keepAwake: [SettingsSearchEntry] = [
        .init(
            pane: .keepAwake,
            keywords: ["caffeinate", "amphetamine", "caffeine", "sleep", "awake", "clamshell", "lid"]),
        .init(
            .keepAwakeKeepAwake, "Enable Keep Awake",
            keywords: ["caffeinate", "sleep", "awake"]),
        .init(
            group: .keepAwakeCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher"]),
        .init(
            .keepAwakeMenuBar, "Show in menu bar",
            keywords: ["indicator", "status", "icon", "cup"]),
        .init(
            .keepAwakeMenuBar, "Show remaining time",
            keywords: ["countdown", "timer", "menu bar"]),
        .init(
            .keepAwakeMenuBar, "Left-click action",
            keywords: ["toggle", "menu", "click", "caffeine"]),
        .init(
            .keepAwakeSession, "Prevent",
            keywords: ["display", "screen", "system", "sleep"]),
        .init(
            .keepAwakeSession, "Default duration",
            keywords: ["indefinitely", "toggle", "preset"]),
        .init(
            .keepAwakeSession, "Start session at launch",
            keywords: ["startup", "open", "auto"]),
        .init(
            .keepAwakeSession, "Keep status active",
            keywords: ["away", "idle", "slack", "teams", "activity", "nudge"]),
        .init(
            .keepAwakeSession, "Warn before ending",
            keywords: ["notification", "alert", "reminder"]),
        .init(
            .keepAwakeSession, "Preset durations",
            keywords: ["duration", "minutes", "hours", "custom"]),
        .init(
            .keepAwakePower, "End on low battery",
            keywords: ["battery", "percent", "threshold", "charge"]),
        .init(
            .keepAwakePower, "End when power adapter disconnects",
            keywords: ["charger", "ac", "unplug", "power"]),
        .init(
            .keepAwakeClosedLid, "Keep awake with lid closed by default",
            keywords: ["clamshell", "closed display", "pmset", "disablesleep"]),
        .init(
            .keepAwakeClosedLid, "End closed-lid mode on low battery",
            keywords: ["clamshell", "battery", "heat", "limit"]),
        .init(
            .keepAwakeClosedLid, "Privileged helper",
            keywords: ["daemon", "login items", "admin", "password", "pmset"]),
        .init(
            group: .keepAwakeTriggers, "Triggers",
            keywords: ["automatic", "schedule", "app", "power", "display", "rules"])
    ]

    private static let contacts: [SettingsSearchEntry] = [
        .init(pane: .contacts, keywords: ["people", "address book", "email", "phone", "call"]),
        .init(
            .contactsContacts, "Search contacts from Valcast",
            keywords: ["permission", "privacy", "access"]),
        .init(
            group: .contactsCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher"])
    ]

    private static let shelf: [SettingsSearchEntry] = [
        .init(
            pane: .shelf,
            keywords: ["dropover", "drag", "drop", "floating", "shake", "airdrop", "zip"]),
        .init(
            .shelfShelf, "Enable Shelf",
            keywords: ["dropover", "floating", "drag", "drop"]),
        .init(
            .shelfActivation, "Shake Cursor to Summon",
            keywords: ["shake", "mouse", "gesture", "drag"]),
        .init(
            .shelfActivation, "Shake Sensitivity",
            keywords: ["shake", "low", "medium", "high"]),
        .init(
            .shelfActivation, "Trigger Key",
            keywords: ["shift", "option", "control", "command", "key", "modifier"]),
        .init(
            .shelfActivation, "Show in Menu Bar",
            keywords: ["menubar", "status", "icon"]),
        .init(
            .shelfBehavior, "Auto-Close When Emptied",
            keywords: ["close", "empty", "drag out"]),
        .init(
            .shelfBehavior, "Default View",
            keywords: ["list", "grid", "layout"]),
        .init(
            .shelfBehavior, "Default Resize Preset",
            keywords: ["resize", "image", "pixels", "scale"]),
        .init(
            group: .shelfInstantActions, "Instant Actions",
            keywords: ["airdrop", "zip", "copy", "move", "resize", "convert", "ocr", "pdf", "icloud"]),
        .init(
            group: .shelfCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher", "clipboard", "finder"])
    ]

    private static let folderRules: [SettingsSearchEntry] = [
        .init(
            pane: .folderRules,
            keywords: ["hazel", "organize", "downloads", "sort", "deduplicate", "empty folders", "hygiene"]),
        .init(
            .folderRulesEnable, "Enable Folder Rules",
            keywords: ["automation", "watch", "fsevents", "organize"]),
        .init(
            group: .folderRulesFolders, "Watched Folders",
            keywords: ["downloads", "desktop", "template", "hygiene", "empty", "deduplicate", "categorize"]),
        .init(
            group: .folderRulesTrash, "Trash Management & Safety",
            keywords: ["trash", "delete", "retention", "size cap"]),
        .init(
            group: .folderRulesActivity, "Recent Activity",
            keywords: ["log", "history", "undo"]),
        .init(
            group: .folderRulesCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher", "pause", "run"])
    ]

    private static let mouseScroll: [SettingsSearchEntry] = [
        .init(
            pane: .mouseScroll,
            keywords: ["mos", "linearmouse", "wheel", "smooth", "reverse", "natural", "inertia", "120hz"]),
        .init(
            .mouseScrollEnable, "Enable Mouse Scroll",
            keywords: ["mouse", "wheel", "smooth", "reverse", "accessibility"]),
        .init(
            group: .mouseScrollCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher", "toggle", "pause"]),
        .init(
            .mouseScrollDirection, "Reverse vertical scroll",
            keywords: ["natural", "invert", "direction", "trackpad", "wheel"]),
        .init(
            .mouseScrollDirection, "Reverse horizontal scroll",
            keywords: ["invert", "tilt", "horizontal", "direction"]),
        .init(
            .mouseScrollSmooth, "Smooth scrolling",
            keywords: ["mos", "120hz", "promotion", "interpolation", "glide"]),
        .init(
            .mouseScrollSmooth, "Feel preset",
            keywords: ["crisp", "balanced", "fluid", "custom"]),
        .init(
            .mouseScrollSmooth, "Step size",
            keywords: ["distance", "pixels", "notch", "speed"]),
        .init(
            .mouseScrollSmooth, "Smoothness",
            keywords: ["duration", "inertia", "decay", "glide"]),
        .init(
            .mouseScrollSmooth, "Rapid-scroll acceleration",
            keywords: ["accelerate", "flick", "fast", "curve"]),
        .init(
            .mouseScrollModifiers, "Horizontal scroll",
            keywords: ["shift", "pan", "sideways", "modifier"]),
        .init(
            .mouseScrollModifiers, "Speed boost",
            keywords: ["option", "dash", "fast", "accelerate", "modifier"]),
        .init(
            .mouseScrollModifiers, "Boost multiplier",
            keywords: ["speed", "multiplier", "factor"]),
        .init(
            .mouseScrollModifiers, "Bypass Mouse Scroll",
            keywords: ["command", "zoom", "raw", "disable", "modifier"]),
        .init(
            .mouseScrollButtons, "Side buttons",
            keywords: ["back", "forward", "thumb", "button 4", "button 5"]),
        .init(
            .mouseScrollButtons, "Middle click",
            keywords: ["wheel click", "close tab", "new tab", "button 3"]),
        .init(
            .mouseScrollExceptions, "Exception mode",
            keywords: ["blocklist", "allowlist", "exclude", "games", "cad", "per-app"])
    ]

    private static let diskUsage: [SettingsSearchEntry] = [
        .init(
            pane: .diskUsage,
            keywords: ["daisydisk", "grandperspective", "storage", "space", "sunburst", "treemap", "drive", "cleanup"]),
        .init(
            .diskUsageEnable, "Enable Disk Usage Map",
            keywords: ["disk", "usage", "map", "storage", "analyzer"]),
        .init(
            .diskUsageDisplay, "Default Visualization",
            keywords: ["sunburst", "treemap", "chart", "ring"]),
        .init(
            .diskUsageDisplay, "Default Size Metric",
            keywords: ["allocated", "logical", "physical", "blocks", "bytes"]),
        .init(
            .diskUsageDisplay, "Treat Packages as Single Files",
            keywords: ["app", "bundle", "packages", "photoslibrary"]),
        .init(
            .diskUsageDisplay, "Disk Usage Window",
            keywords: ["open", "scan", "volumes", "folder"]),
        .init(
            .diskUsagePermissions, "Full Disk Access",
            keywords: ["privacy", "permissions", "protected", "system"]),
        .init(
            group: .diskUsageCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher", "home", "downloads"])
    ]

    private static let colorPicker: [SettingsSearchEntry] = [
        .init(
            pane: .colorPicker,
            keywords: ["eyedropper", "sample", "pick", "loupe", "hex", "rgb", "hsl", "oklch"]),
        .init(
            group: .colorPickerCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher", "history"])
    ]

    private static let screenCapture: [SettingsSearchEntry] = [
        .init(
            pane: .screenCapture,
            keywords: ["ocr", "screenshot", "text", "recognize", "region", "grab", "snip"]),
        .init(
            group: .screenCaptureScreenCapture, "Enable Screen Capture",
            keywords: ["screen recording", "permission", "privacy"]),
        .init(
            .screenCaptureOptions, "Copy QR codes and barcodes",
            keywords: ["qr", "barcode", "scan"]),
        .init(
            .screenCaptureOptions, "Save screenshots to a folder",
            keywords: ["save", "png", "file"]),
        .init(
            .screenCaptureOptions, "Screenshots Folder",
            keywords: ["folder", "location", "desktop"]),
        .init(
            .screenCaptureOptions, "Show Quick Access after a screenshot",
            keywords: ["preview", "thumbnail", "overlay", "drag", "floating"]),
        .init(
            .screenCaptureOptions, "Quick Access Position",
            keywords: ["corner", "position", "left", "right"]),
        .init(
            group: .screenCaptureCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher"])
    ]

    private static let calendar: [SettingsSearchEntry] = [
        .init(
            pane: .calendar,
            keywords: ["meetings", "events", "zoom", "join", "schedule"]),
        .init(
            .calendarCalendar, "Join meetings from Valcast",
            keywords: ["zoom", "meet", "teams", "permission"]),
        .init(
            .calendarCalendar, "Upcoming meetings in launcher",
            keywords: ["count", "limit", "events"]),
        .init(
            .calendarJoining, "Show the meeting card",
            keywords: ["hud", "timing", "early", "reminder"]),
        .init(
            .calendarJoining, "Auto Join Meetings",
            keywords: ["automatic", "start"]),
        .init(
            .calendarJoining, "Only join known meeting services",
            keywords: ["zoom", "meet", "teams", "links", "placeholder", "skip"]),
        .init(
            .calendarJoining, "Confirm before joining",
            keywords: ["ask", "prompt"]),
        .init(
            .calendarJoining, "Camera Preview",
            keywords: ["webcam", "mirror", "video", "check"]),
        .init(
            .calendarJoining, "Open Meeting Links In",
            keywords: ["browser", "chrome", "safari", "firefox", "meet", "web"]),
        .init(
            .calendarMenuBar, "Calendar in Menu Bar",
            keywords: ["status item", "menubar", "date"]),
        .init(
            .calendarMenuBar, "Days to Show",
            keywords: ["tomorrow", "week", "next 7 days", "range", "agenda", "schedule"]),
        .init(
            .calendarMenuBar, "Show Upcoming Events",
            keywords: ["menubar", "next event", "title"]),
        .init(
            .calendarMenuBar, "Only show events with meetings",
            keywords: ["links", "filter", "menubar"]),
        .init(
            .calendarMenuBar, "Hide when there are no upcoming events",
            keywords: ["empty", "idle", "menubar", "space"]),
        .init(
            .calendarMenuBar, "Hide Current Event",
            keywords: ["started", "time left", "menubar"]),
        .init(
            group: .calendarCommands, "Calendar commands",
            keywords: ["shortcut", "launcher", "join", "schedule", "create event"]),
        .init(
            group: .calendarCalendars, "Calendars",
            keywords: ["accounts", "sources", "choose", "icloud", "google"])
    ]

    private static let extensions: [SettingsSearchEntry] = [
        .init(
            pane: .extensions,
            keywords: ["raycast", "plugins", "store", "javascript"]),
        .init(
            .extensionsExtensions, "Enable extensions",
            keywords: ["raycast", "third party", "javascript"]),
        .init(
            .extensionsInstall, "Search extensions",
            keywords: ["store", "browse", "install"]),
        .init(
            .extensionsInstall, "Install from GitHub",
            keywords: ["source", "build", "repository", "package manager", "pnpm", "npm", "yarn", "bun"]),
        .init(
            .extensionsInstall, "Import from Raycast",
            keywords: ["migrate", "existing"]),
        .init(
            .extensionsInstall, "Add from folder",
            keywords: ["local", "develop", "sideload"]),
        .init(
            group: .extensionsInstalled, "Installed extensions",
            keywords: [
                "library", "uninstall", "update", "preferences", "appearance", "alias", "shortcut"
            ]),
        .init(
            group: .extensionsCompatibility, "Compatibility",
            keywords: ["supported", "unsupported", "raycast api"]),
        .init(
            .extensionsStorage, "Leftover files",
            keywords: ["clean up", "disk", "reclaim", "cache"])
    ]

    private static let permissions: [SettingsSearchEntry] = [
        .init(
            pane: .permissions,
            keywords: ["privacy", "tcc", "access", "grant"]),
        .init(
            .permissionsAccessibility, "Accessibility",
            keywords: ["paste", "keystrokes", "privacy", "grant"]),
        .init(
            .permissionsFullDiskAccess, "Full Disk Access",
            keywords: ["files", "folders", "uninstall", "leftovers", "privacy", "grant", "fda"]),
        .init(
            .permissionsCalendars, "Calendars",
            keywords: ["events", "privacy", "grant", "eventkit"]),
        .init(
            .permissionsMicrophone, "Microphone",
            keywords: ["dictation", "recording", "privacy", "grant"]),
        .init(
            .permissionsScreenRecording, "Screen Recording",
            keywords: ["capture", "screenshot", "menu bar", "panel", "privacy", "grant"]),
        .init(
            .permissionsSystemAudioRecording, "System Audio Recording",
            keywords: ["audio capture", "app volume", "mixer", "notch", "privacy", "grant"])
    ]

    private static let iCloudSync: [SettingsSearchEntry] = [
        .init(pane: .iCloudSync, keywords: ["icloud", "sync", "cloud", "cloudkit", "other macs"]),
        .init(.iCloudSyncSwitch, "Sync with iCloud", keywords: ["turn on", "enable", "sync"]),
        .init(
            group: .iCloudSyncContent, "Synced Content",
            keywords: [
                "notes", "snippets", "quicklinks", "chats", "extensions", "presets", "clipboard", "images"
            ]),
        .init(group: .iCloudSyncGeneral, "Synced Settings", keywords: ["appearance", "login", "menu bar"]),
        .init(group: .iCloudSyncNotSynced, "Not Synced", keywords: ["copied files", "passwords", "excluded"]),
        .init(group: .iCloudSyncMacs, "Synced Macs", keywords: ["devices", "remove", "rename", "computers"]),
        .init(.iCloudSyncData, "Delete iCloud Data", keywords: ["reset", "erase", "remove", "cloud data"])
    ]

    private static let backup: [SettingsSearchEntry] = [
        .init(
            pane: .backup,
            keywords: ["export", "import", "restore", "migrate", "raycast"]),
        .init(
            .backupExport, "Export Backup",
            keywords: ["save", "valcast file", "archive"]),
        .init(
            group: .backupNotIncluded, "Not Included",
            keywords: ["excluded", "extensions", "chats", "passwords", "api keys"]),
        .init(
            .backupImport, "Backup File",
            keywords: ["restore", "choose", "valcast file"]),
        .init(
            .backupImportFromRaycast, "Raycast Export",
            keywords: ["migrate", "rayconfig", "passphrase"]),
        .init(
            .backupImportFromAlfred, "Alfred Preferences",
            keywords: ["migrate", "alfredpreferences", "web search", "snippets", "hotkeys"]),
        .init(
            .backupSettingsFile, "Sync settings file",
            keywords: ["settings.json", "config", "json", "dotfiles", ".config", "edit"])
    ]

    private static let about: [SettingsSearchEntry] = [
        .init(
            pane: .about,
            keywords: ["version", "licence", "license", "credits"]),
        .init(
            .aboutAbout, "Check for Updates",
            keywords: ["version", "upgrade", "release"]),
        .init(
            .aboutAbout, "What’s New",
            keywords: ["changelog", "release notes", "updates", "changes"]),
        .init(
            group: .aboutLinks, "Links",
            keywords: ["github", "source", "issues", "website", "license"])
    ]

    private static let browser: [SettingsSearchEntry] = [
        .init(
            pane: .browser,
            keywords: ["tabs", "bookmarks", "history", "safari", "chrome", "arc", "web"]),
        .init(
            .browserBrowser, "Enable Browser search",
            keywords: ["tabs", "bookmarks", "history"]),
        .init(
            group: .browserCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher", "tabs", "bookmarks", "history"]),
        .init(
            group: .browserBrowsers, "Browsers",
            keywords: ["safari", "chrome", "arc", "brave", "edge", "vivaldi", "orion"]),
        .init(
            .browserPermissions, "Automation",
            keywords: ["apple events", "permission", "privacy", "tabs"]),
        .init(
            .browserPermissions, "Full Disk Access",
            keywords: ["permission", "privacy", "safari", "history"])
    ]

    private static let notch: [SettingsSearchEntry] = [
        .init(
            pane: .notch,
            keywords: ["dynamic island", "notch", "hud", "media", "now playing", "drop tray"]),
        .init(
            .notchNotch, "Enable Notch",
            keywords: ["dynamic island", "turn on", "enable"]),
        .init(
            .notchDisplay, "Show on",
            keywords: ["screen", "display", "monitor", "built-in", "main", "all"]),
        .init(
            .notchDisplay, "Non-Notch Displays",
            keywords: ["pill", "faux notch", "external monitor", "hide"]),
        .init(
            .notchDisplay, "Show in full-screen apps",
            keywords: ["fullscreen", "video", "space"]),
        .init(
            .notchAppearance, "Island Material",
            keywords: ["glass", "liquid glass", "black", "translucent", "background"]),
        .init(
            .notchAppearance, "Home Page",
            keywords: ["summary", "dashboard", "tiles", "overview", "home"]),
        .init(
            .notchAppearance, "Agent Face",
            keywords: ["claude", "codex", "face", "mood", "agent", "status"]),
        .init(
            .notchInteraction, "Open on hover",
            keywords: ["mouse", "pointer", "expand"]),
        .init(
            .notchInteraction, "Hover Delay",
            keywords: ["mouse", "speed", "instant", "delay"]),
        .init(
            .notchInteraction, "Haptic feedback",
            keywords: ["trackpad", "vibration", "taptic"]),
        .init(
            .notchActivities, "Now Playing",
            keywords: ["music", "spotify", "media", "audio", "artwork"]),
        .init(
            .notchActivities, "Running Timers",
            keywords: ["countdown", "clock"]),
        .init(
            .notchActivities, "Keep Awake Indicator",
            keywords: ["caffeine", "sleep", "awake"]),
        .init(
            .notchActivities, "Charging Status",
            keywords: ["battery", "power", "bolt"]),
        .init(
            .notchNotifications, "Volume Changes",
            keywords: ["sound", "audio", "hud", "mute"]),
        .init(
            .notchNotifications, "Power Connected & Disconnected",
            keywords: ["battery", "charger", "plugged", "hud"]),
        .init(
            .notchNotifications, "Timer Finished",
            keywords: ["countdown", "done", "alert", "hud"]),
        .init(
            .notchNotifications, "Finished Downloads",
            keywords: ["download", "browser", "file", "tray", "hud"]),
        .init(
            .notchNotifications, "New Screenshots",
            keywords: ["screenshot", "screen capture", "file", "tray", "hud"]),
        .init(
            .notchActivities, "Microphone in Use",
            keywords: ["call", "mic", "meeting", "zoom", "recording", "privacy"]),
        .init(
            .notchMonitors, "Brightness & Input Control",
            keywords: ["ddc", "monitor", "brightness", "contrast", "input", "hdmi", "displayport"]),
        .init(
            .notchAudio, "Volume Mixer",
            keywords: ["per-app", "app volume", "mixer", "mute", "boost", "sound"]),
        .init(
            .notchAudio, "Synced Lyrics",
            keywords: ["lyrics", "karaoke", "lrclib", "music", "spotify", "song"]),
        .init(
            .notchAgents, "Show AI agents",
            keywords: ["claude", "codex", "permission", "hooks", "coding", "agent"]),
        .init(
            .notchAgents, "Claude Code hooks",
            keywords: ["claude", "hooks", "permission", "install", "settings.json"]),
        .init(
            .notchAgents, "Codex notifications",
            keywords: ["codex", "notify", "openai", "config.toml"]),
        .init(
            group: .notchCommands, "Commands",
            keywords: ["shortcut", "hotkey", "toggle", "open"])
    ]

    private static let menuBar: [SettingsSearchEntry] = [
        .init(
            pane: .menuBar,
            keywords: ["bartender", "ice", "hidden bar", "status", "icons", "notch", "divider"]),
        .init(
            .menuBarMenuBar, "Enable Menu Bar Manager",
            keywords: ["hide", "organize", "status bar", "turn on"]),
        .init(
            .menuBarMenuBar, "Menu bar layout",
            keywords: ["arrange", "drag", "command", "order", "divider", "reset", "restore", "hide", "visible"]),
        .init(
            .menuBarDisplay, "Show hidden items",
            keywords: ["panel", "ice bar", "notch", "expand", "in place"]),
        .init(
            .menuBarDisplay, "Always-hidden section",
            keywords: ["option", "second divider", "always hidden"]),
        .init(
            .menuBarDisplay, "Toggle icon",
            keywords: ["chevron", "dots", "symbol", "icon"]),
        .init(
            .menuBarTriggers, "Show on hover",
            keywords: ["mouse", "pointer", "reveal"]),
        .init(
            .menuBarTriggers, "Show on clicking empty space",
            keywords: ["click", "blank", "reveal"]),
        .init(
            .menuBarTriggers, "Show on scrolling",
            keywords: ["scroll", "swipe", "gesture", "reveal"]),
        .init(
            .menuBarTriggers, "Automatically rehide",
            keywords: ["auto hide", "collapse", "timeout"]),
        .init(
            .menuBarTriggers, "Rehide after",
            keywords: ["delay", "seconds", "timer"]),
        .init(
            .menuBarSpacing, "Item spacing",
            keywords: ["gap", "padding", "compact", "density", "NSStatusItemSpacing"]),
        .init(
            .menuBarSpacing, "Selection padding",
            keywords: ["highlight", "padding", "NSStatusItemSelectionPadding"]),
        .init(
            group: .menuBarCommands, "Commands",
            keywords: ["shortcut", "hotkey", "search", "toggle"]),
        .init(
            pane: .systemStats,
            keywords: [
                "istat", "stats", "cpu", "memory", "ram", "network", "disk", "battery", "monitor",
                "sensors", "performance", "temperature", "wattage"
            ]),
        .init(
            .systemStatsSystemStats, "Enable System Stats",
            keywords: ["istat", "monitor", "menu bar", "sensors", "turn on"]),
        .init(
            .systemStatsDisplay, "Show in menu bar",
            keywords: ["status bar", "widgets", "icons", "hide"]),
        .init(
            .systemStatsDisplay, "Combine into one item",
            keywords: ["merged", "compact", "single", "combined"]),
        .init(
            .systemStatsDisplay, "Menu bar style",
            keywords: ["graph", "sparkline", "bar", "text", "percentage", "combined"]),
        .init(
            .systemStatsDisplay, "Update interval",
            keywords: ["refresh", "rate", "frequency", "seconds", "polling"]),
        .init(
            group: .systemStatsSensors, "Sensors",
            keywords: ["cpu", "memory", "network", "disk", "battery", "order", "reorder"]),
        .init(
            group: .systemStatsCommands, "Commands",
            keywords: ["shortcut", "hotkey", "show", "toggle"])
    ]

    private static let bluetooth: [SettingsSearchEntry] = [
        .init(
            pane: .bluetooth,
            keywords: ["airbuddy", "toothfairy", "airpods", "headphones", "battery", "wireless", "connect"]),
        .init(
            .bluetoothEnable, "Enable Bluetooth",
            keywords: ["turn on", "airpods", "devices", "battery"]),
        .init(
            .bluetoothMenuBar, "Show Battery Overview in Menu Bar",
            keywords: ["airbuddy", "popover", "mac battery", "status bar"]),
        .init(
            .bluetoothMenuBar, "Overview Button Style",
            keywords: ["badge", "lowest battery", "count", "icon"]),
        .init(
            group: .bluetoothPinned, "Pinned Menu Bar Devices",
            keywords: ["toothfairy", "quick connect", "one click", "pin", "airpods"]),
        .init(
            .bluetoothFavorites, "Favorite Device 1",
            keywords: ["hotkey", "shortcut", "connect", "toggle"]),
        .init(
            .bluetoothFavorites, "Favorite Device 2",
            keywords: ["hotkey", "shortcut", "connect", "toggle"]),
        .init(
            .bluetoothFavorites, "Favorite Device 3",
            keywords: ["hotkey", "shortcut", "connect", "toggle"]),
        .init(
            .bluetoothAlerts, "Connection HUD",
            keywords: ["notification", "popup", "connected", "disconnected"]),
        .init(
            .bluetoothAlerts, "Connection Sound",
            keywords: ["chime", "audio", "feedback"]),
        .init(
            .bluetoothAlerts, "Low-Battery Alerts",
            keywords: ["warning", "charge", "battery"]),
        .init(
            .bluetoothAlerts, "Low-Battery Threshold",
            keywords: ["percent", "15%", "20%", "warning"]),
        .init(
            group: .bluetoothCommands, "Commands",
            keywords: ["shortcut", "hotkey", "connect", "disconnect"])
    ]

    private static let audio: [SettingsSearchEntry] = [
        .init(
            pane: .audio,
            keywords: [
                "soundsource", "micdrop", "speaker", "microphone", "headphones", "airpods", "volume",
                "mute", "output", "input"
            ]),
        .init(
            .audioEnable, "Enable Audio",
            keywords: ["sound", "coreaudio", "device", "switcher", "mic", "turn on"]),
        .init(
            group: .audioCommands, "Commands",
            keywords: ["shortcut", "hotkey", "mute", "cycle", "output", "input"]),
        .init(
            .audioMenuBar, "Show in menu bar",
            keywords: ["controls", "slider", "mic", "indicator", "status", "red"]),
        .init(
            .audioMicrophone, "Microphone shortcut mode",
            keywords: ["push to talk", "push to mute", "ptt", "toggle", "hold"]),
        .init(
            .audioMicrophone, "Play confirmation sound",
            keywords: ["tone", "cue", "beep", "mute", "unmute"]),
        .init(
            .audioMicrophone, "Floating Mic Muted badge",
            keywords: ["pill", "overlay", "indicator", "corner", "on air"]),
        .init(
            .audioMicrophone, "Unmute microphone on quit",
            keywords: ["restore", "safety", "exit", "unmute"]),
        .init(
            .audioPriority, "Prevent Bluetooth mic hijack",
            keywords: ["airpods", "sco", "hands-free", "headset", "quality", "mic"]),
        .init(
            .audioPriority, "Pin system alerts to Built-in Speakers",
            keywords: ["sound effects", "alert", "notification", "speakers"]),
        .init(
            .audioPriority, "Auto-switch output by priority",
            keywords: ["rank", "preferred", "fallback", "dac", "headphones"]),
        .init(
            .audioPriority, "Auto-switch input by priority",
            keywords: ["rank", "preferred", "microphone", "studio"]),
        .init(
            group: .audioDevices, "Devices & Favorites",
            keywords: ["favorite", "cycle", "hidden", "star", "output", "input"])
    ]

    private static let keystrokeOverlay: [SettingsSearchEntry] = [
        .init(
            pane: .keystrokeOverlay,
            keywords: [
                "keycastr", "keys", "keycaps", "shortcuts", "hud", "overlay", "screencast", "demo",
                "tutorial", "clicks", "visualizer", "casting"
            ]),
        .init(
            .keystrokeOverlayKeystrokeOverlay, "Enable Keystroke Overlay",
            keywords: ["keycastr", "visualizer", "casting", "turn on"]),
        .init(
            .keystrokeOverlayCapture, "Show in menu bar",
            keywords: ["status bar", "icon", "indicator", "toggle"]),
        .init(
            .keystrokeOverlayCapture, "Capture mode",
            keywords: ["shortcuts only", "all keystrokes", "privacy", "filter"]),
        .init(
            .keystrokeOverlayCapture, "Show mouse clicks",
            keywords: ["ring", "ripple", "cursor", "right click", "double click"]),
        .init(
            group: .keystrokeOverlayExcludedApps, "Excluded Applications",
            keywords: ["password", "1password", "bitwarden", "keychain", "privacy", "ignore"]),
        .init(
            .keystrokeOverlayAppearance, "Style",
            keywords: ["theme", "liquid glass", "keycaps", "minimal pill"]),
        .init(
            .keystrokeOverlayAppearance, "Size",
            keywords: ["small", "medium", "large", "scale"]),
        .init(
            .keystrokeOverlayAppearance, "Opacity",
            keywords: ["transparency", "alpha"]),
        .init(
            .keystrokeOverlayAppearance, "Linger duration",
            keywords: ["fade", "timeout", "delay", "seconds"]),
        .init(
            .keystrokeOverlayAppearance, "Max lines",
            keywords: ["stack", "rows", "history"]),
        .init(
            .keystrokeOverlayPosition, "Display",
            keywords: ["monitor", "screen", "active", "primary"]),
        .init(
            .keystrokeOverlayPosition, "Screen anchor",
            keywords: ["corner", "bottom", "top", "left", "right", "center"]),
        .init(
            .keystrokeOverlayPosition, "Unlock to drag on screen",
            keywords: ["custom", "move", "reposition", "drag"]),
        .init(
            group: .keystrokeOverlayCommands, "Commands",
            keywords: ["shortcut", "hotkey", "toggle", "casting"])
    ]

    private static let idleApps: [SettingsSearchEntry] = [
        .init(
            pane: .idleApps,
            keywords: ["quitter", "auto quit", "auto hide", "inactive", "distraction", "focus", "timeout"]),
        .init(
            .idleAppsEnable, "Enable Idle Apps",
            keywords: ["quitter", "hide", "quit", "idle", "inactive", "automatic"]),
        .init(
            group: .idleAppsCommands, "Commands",
            keywords: ["shortcut", "hotkey", "launcher", "pause", "hide", "reopen"]),
        .init(
            group: .idleAppsRules, "App Rules",
            keywords: ["hide", "quit", "timeout", "minutes", "countdown", "rules"]),
        .init(
            group: .idleAppsPresets, "Quick Presets",
            keywords: ["mail", "slack", "discord", "messages", "templates", "distractors"]),
        .init(
            .idleAppsSafety, "Skip apps playing audio",
            keywords: ["music", "media", "sound", "audio", "playback"]),
        .init(
            .idleAppsSafety, "Skip apps with fullscreen windows",
            keywords: ["fullscreen", "presentation", "video", "window"]),
        .init(
            .idleAppsSafety, "Show notification on hide or quit",
            keywords: ["hud", "pill", "alert", "notification", "undo"])
    ]

    private static let defaultApps: [SettingsSearchEntry] = [
        .init(
            pane: .defaultApps,
            keywords: [
                "swiftdefaultapps", "rcdefaultapp", "browser", "email", "mailto", "http", "uti",
                "uttype", "extension", "file type", "url scheme", "handler", "open with"
            ]),
        .init(
            .defaultAppsEnable, "Enable Default Apps",
            keywords: ["default", "browser", "handler", "uti", "scheme", "turn on"]),
        .init(
            group: .defaultAppsCommands, "Commands",
            keywords: ["shortcut", "hotkey", "switch browser", "default apps"]),
        .init(
            group: .defaultAppsRoles, "Quick Roles",
            keywords: ["browser", "email", "code editor", "video", "audio", "image", "pdf", "archive", "ssh"]),
        .init(
            group: .defaultAppsFileInspector, "File Inspector",
            keywords: ["drop", "pick", "inspect", "uttype", "uti", "single file"]),
        .init(
            group: .defaultAppsFileTypes, "File Extensions & UTTypes",
            keywords: ["extension", "uttype", "uti", "json", "markdown", "swift", "mkv", "pdf"]),
        .init(
            group: .defaultAppsURLSchemes, "URL Schemes",
            keywords: ["http", "https", "mailto", "tel", "ssh", "vscode", "slack", "protocol"]),
        .init(
            group: .defaultAppsByApp, "By Application",
            keywords: ["application", "supported", "all types", "make default"])
    ]

    private static let keyboardClean: [SettingsSearchEntry] = [
        .init(
            pane: .keyboardClean,
            keywords: [
                "keyboardcleantool", "lock", "wipe", "dust", "clean", "trackpad", "mouse", "cat",
                "keys"
            ]),
        .init(
            .keyboardCleanEnable, "Enable Keyboard Clean",
            keywords: ["lock", "keyboard", "cleaning", "wipe", "turn on"]),
        .init(
            .keyboardCleanEnable, "Start cleaning now",
            keywords: ["lock keyboard", "trackpad", "clean"]),
        .init(
            group: .keyboardCleanCommands, "Commands",
            keywords: ["shortcut", "hotkey", "clean keyboard", "trackpad", "lock"]),
        .init(
            .keyboardCleanSafety, "Auto-unlock timer",
            keywords: ["countdown", "timeout", "safety", "duration", "seconds", "minutes"]),
        .init(
            .keyboardCleanSafety, "Emergency unlock shortcut",
            keywords: ["escape", "chord", "rapid", "shortcut", "unlock"]),
        .init(
            .keyboardCleanSafety, "Lock trackpad by default",
            keywords: ["pointer", "clicks", "scroll", "trackpad", "mouse"]),
        .init(
            .keyboardCleanFeedback, "Overlay display",
            keywords: ["hud", "screen", "monitor", "primary", "all displays"]),
        .init(
            .keyboardCleanFeedback, "Play confirmation sounds",
            keywords: ["sound", "chime", "audio", "feedback"]),
        .init(
            .keyboardCleanFeedback, "Show in menu bar",
            keywords: ["status item", "menubar", "icon", "countdown"])
    ]

    private static let windowGestures: [SettingsSearchEntry] = [
        .init(
            pane: .windowGestures,
            keywords: [
                "swish", "trackpad", "magic mouse", "swipe", "pinch", "double tap", "titlebar",
                "menubar", "dock", "supercharge", "haptics", "snap", "tile", "quarters"
            ]),
        .init(
            .windowGesturesEnable, "Enable Window Gestures",
            keywords: ["swish", "trackpad", "gestures", "window", "turn on"]),
        .init(
            group: .windowGesturesCommands, "Commands",
            keywords: ["shortcut", "hotkey", "toggle", "pause", "window gestures"]),
        .init(
            .windowGesturesTargets, "Titlebar gestures",
            keywords: ["title bar", "toolbar", "window", "swipe", "pinch"]),
        .init(
            .windowGesturesTargets, "Menu bar gestures",
            keywords: ["menubar", "top bar", "frontmost", "window"]),
        .init(
            .windowGesturesTargets, "Dock gestures",
            keywords: ["dock", "app icon", "hide", "minimize", "quit"]),
        .init(
            .windowGesturesTargets, "Supercharge modifier",
            keywords: ["option", "command", "control", "anywhere", "supercharge", "modifier"]),
        .init(
            .windowGesturesTargets, "Modifier swipe key",
            keywords: ["display", "monitor", "space", "modifier", "swipe"]),
        .init(
            .windowGesturesFeedback, "Gesture sensitivity",
            keywords: ["threshold", "deadzone", "compact", "normal", "relaxed", "distance"]),
        .init(
            .windowGesturesFeedback, "Diagonal corner swipes",
            keywords: ["quarter", "corner", "diagonal", "snap"]),
        .init(
            .windowGesturesTargets, "Drag to screen edges to snap",
            keywords: ["drag", "edge", "corner", "snap", "tile", "half", "quarter", "magnet"]),
        .init(
            .windowGesturesFeedback, "Preview overlay",
            keywords: ["ghost", "frame", "glass", "visual", "preview"]),
        .init(
            .windowGesturesFeedback, "Tactile haptic feedback",
            keywords: ["taptic", "vibration", "click", "haptics"]),
        .init(
            .windowGesturesFeedback, "Strong pinch-in quits app",
            keywords: ["pinch", "close", "quit", "terminate", "safety"]),
        .init(
            group: .windowGesturesActions, "Gesture Actions",
            keywords: ["mapping", "swipe", "pinch", "double tap", "halves", "thirds", "maximize"]),
        .init(
            group: .windowGesturesExceptions, "Excluded Applications",
            keywords: ["ignore", "exclude", "pause", "games", "remote desktop", "apps"])
    ]

    private static let scratchpadCalc: [SettingsSearchEntry] = [
        .init(
            pane: .scratchpadCalc,
            keywords: [
                "numi", "soulver", "calculator", "scratchpad", "notepad", "units", "currency",
                "math", "percentages", "variables", "css", "ppi", "timezone", "color"
            ]),
        .init(
            .scratchpadCalcEnable, "Enable Calculator Scratchpad",
            keywords: ["numi", "calculator", "scratchpad", "notepad", "turn on"]),
        .init(
            .scratchpadCalcEnable, "Quick actions",
            keywords: ["open scratchpad", "new sheet", "calculate"]),
        .init(
            group: .scratchpadCalcCommands, "Commands",
            keywords: ["shortcut", "hotkey", "calculator scratchpad", "new calculation sheet"]),
        .init(
            .scratchpadCalcWindow, "Show in Menu Bar",
            keywords: ["status item", "menubar", "popover", "dropdown", "icon"]),
        .init(
            .scratchpadCalcWindow, "Float above other windows",
            keywords: ["pin", "always on top", "floating", "window"]),
        .init(
            .scratchpadCalcWindow, "Editor font size",
            keywords: ["font", "text size", "zoom", "pt"]),
        .init(
            .scratchpadCalcFormatting, "Default currency for $",
            keywords: ["dollar", "usd", "mxn", "eur", "currency", "exchange rate"]),
        .init(
            .scratchpadCalcFormatting, "Decimal precision",
            keywords: ["digits", "rounding", "decimals", "places"]),
        .init(
            .scratchpadCalcFormatting, "Group thousands",
            keywords: ["commas", "separator", "formatting", "numbers"]),
        .init(
            .scratchpadCalcFormatting, "CSS base font size",
            keywords: ["em", "rem", "px", "typography", "css"]),
        .init(
            .scratchpadCalcFormatting, "Screen PPI",
            keywords: ["dpi", "ppi", "pixels", "inches", "pt", "css"])
    ]

    private static let filePreview: [SettingsSearchEntry] = [
        .init(
            pane: .filePreview,
            keywords: [
                "glance", "quick look", "preview", "code", "markdown", "json", "csv", "zip",
                "archive", "jupyter", "ipynb", "sqlite", "hex", "font", "pdf", "svg", "exif"
            ]),
        .init(
            .filePreviewEnable, "Enable File Preview",
            keywords: ["glance", "universal", "preview", "quick look", "turn on"]),
        .init(
            .filePreviewEnable, "Try Universal Preview",
            keywords: ["open file", "preview file", "pick"]),
        .init(
            group: .filePreviewCommands, "Commands",
            keywords: ["shortcut", "hotkey", "preview selected file", "finder"]),
        .init(
            .filePreviewIntegration, "Use Universal Preview for ⌘Y in File Search",
            keywords: ["file search", "quick look", "cmd+y", "replace"]),
        .init(
            .filePreviewIntegration, "Use Universal Preview in Shelf",
            keywords: ["shelf", "quick look", "replace"]),
        .init(
            .filePreviewIntegration, "Use Universal Preview on Space in Finder",
            keywords: ["finder", "space", "spacebar", "quick look", "glance", "replace"]),
        .init(
            .filePreviewAppearance, "Code font size",
            keywords: ["font", "monospace", "text size", "compact", "large"]),
        .init(
            .filePreviewAppearance, "Wrap long code lines",
            keywords: ["word wrap", "code", "lines"]),
        .init(
            .filePreviewAppearance, "Show metadata inspector by default",
            keywords: ["exif", "sha256", "permissions", "inspector", "sidebar"]),
        .init(
            .filePreviewAppearance, "Default image backdrop",
            keywords: ["checkerboard", "transparency", "svg", "dark", "light"])
    ]

    private static let onePassword: [SettingsSearchEntry] = [
        .init(
            pane: .onePassword,
            keywords: [
                "1password", "password", "vault", "otp", "totp", "2fa", "passkey",
                "credentials", "secrets", "login", "cli", "touch id"
            ]),
        .init(
            .onePasswordGeneral, "Enable 1Password",
            keywords: ["1password", "vault", "passwords", "turn on"]),
        .init(
            .onePasswordBehavior, "Default Action",
            keywords: ["copy", "paste", "username", "password", "url", "return"]),
        .init(
            .onePasswordBehavior, "Auto-Clear Copied Secrets",
            keywords: ["clipboard", "clear", "timeout", "concealed", "security", "leak"]),
        .init(
            group: .onePasswordCommands, "Commands",
            keywords: ["shortcut", "hotkey", "search 1password", "generate strong password"])
    ]
}
