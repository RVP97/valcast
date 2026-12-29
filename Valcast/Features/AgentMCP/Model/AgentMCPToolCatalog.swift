import Foundation

/// Pure catalog of all MCP tools and resources exposed by Valcast's local agent MCP server.
enum AgentMCPToolCatalog {
    struct ToolDefinition: Equatable, Sendable {
        let name: String
        let description: String
        let inputSchema: JSONValue

        var mcpObject: JSONValue {
            .object([
                "name": .string(name),
                "description": .string(description),
                "inputSchema": inputSchema
            ])
        }
    }

    struct ResourceDefinition: Equatable, Sendable {
        let uri: String
        let name: String
        let description: String
        let mimeType: String

        var mcpObject: JSONValue {
            .object([
                "uri": .string(uri),
                "name": .string(name),
                "description": .string(description),
                "mimeType": .string(mimeType)
            ])
        }
    }

    static let resources: [ResourceDefinition] = [
        ResourceDefinition(
            uri: "valcast://status", name: "Valcast Status",
            description: "Live status, permissions, engines, and channel metadata.",
            mimeType: "application/json"),
        ResourceDefinition(
            uri: "valcast://features", name: "Valcast Features",
            description: "All toggleable features with current enabled state and settings tab.",
            mimeType: "application/json"),
        ResourceDefinition(
            uri: "valcast://settings", name: "Valcast Settings",
            description: "Complete settings snapshot covering settings.json and extra AppSettings keys.",
            mimeType: "application/json"),
        ResourceDefinition(
            uri: "valcast://commands", name: "Valcast Commands",
            description: "All built-in commands, system actions, window commands, and settings tabs.",
            mimeType: "application/json")
    ]

    static let tools: [ToolDefinition] = [
        ToolDefinition(
            name: "valcast_get_status",
            description:
                "Get full live status of Valcast: version, channel, socket/HTTP endpoints, "
                + "macOS permissions, running engines, and feature counts.",
            inputSchema: schema(properties: [:])),
        ToolDefinition(
            name: "valcast_list_features",
            description:
                "List every toggleable feature in Valcast with its key, enabled state, "
                + "settings tab slug, and whether it requires a macOS permission.",
            inputSchema: schema(properties: [
                "query": prop("string", "Optional filter by feature key or name.")
            ])),
        ToolDefinition(
            name: "valcast_set_features",
            description:
                "Enable or disable one or many Valcast features at once (including all capability "
                + "switches like snippets, extensions, mcp, dictation, calendar, screenCapture, "
                + "scriptCommands, browser, contacts, folderRules, audio, bluetooth, launchAtLogin, "
                + "settingsFile, iCloudSync, etc.). Pass a map of feature key to boolean.",
            inputSchema: schema(
                properties: [
                    "features": .object([
                        "type": .string("object"),
                        "description": .string(
                            "Map of feature key (from valcast_list_features) to boolean."),
                        "additionalProperties": .object(["type": .string("boolean")])
                    ])
                ],
                required: ["features"])),
        ToolDefinition(
            name: "valcast_get_settings",
            description:
                "Read all Valcast settings (all 294 settings.json keys plus extra AppSettings "
                + "keys). Optionally filter by section names, exact keys, or search query.",
            inputSchema: schema(properties: [
                "sections": arrayProp("string", "Optional list of section names (e.g. general, ai)."),
                "keys": arrayProp("string", "Optional list of exact section.key paths."),
                "query": prop("string", "Optional substring filter on key names.")
            ])),
        ToolDefinition(
            name: "valcast_set_settings",
            description:
                "Update one or many Valcast settings atomically. Accepts flat 'section.key' paths "
                + "or nested { section: { key: value } } objects. Covers every settings.json key "
                + "and extra AppSettings keys (device lists, paths, deep links, toggles). Commits "
                + "shortcuts without self-collisions and returns applied keys plus any issues.",
            inputSchema: schema(
                properties: [
                    "settings": .object([
                        "type": .string("object"),
                        "description": .string(
                            "Flat 'section.key' or nested '{section: {key: value}}' dictionary.")
                    ])
                ],
                required: ["settings"])),
        ToolDefinition(
            name: "valcast_settings_file",
            description:
                "Manage the ~/.config/valcast/settings.json mirror: check status, start (with "
                + "optional import of existing file), stop, or force reload from disk.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        ["status", "start", "stop", "reload"],
                        "Operation to perform on the settings.json mirror."),
                    "importing": prop(
                        "boolean",
                        "When action is 'start' and a file exists, true imports it, false replaces it.")
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_launcher_items",
            description:
                "Inspect and configure launcher items, global shortcuts, aliases, visibility, "
                + "favorites, HyperKey, fallbacks, and ranking.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        [
                            "list", "search", "configure", "list_hotkeys", "set_hotkey",
                            "clear_hotkey", "hyperkey_status", "hyperkey_restart",
                            "list_fallbacks", "set_fallbacks", "reset_ranking"
                        ],
                        "Launcher/hotkey action to execute."),
                    "query": prop("string", "Search query for list or ranked search."),
                    "kind": prop("string", "Optional AppEntry.Kind filter for list or search."),
                    "limit": prop("integer", "Maximum items to return (default 100)."),
                    "entryID": prop("string", "Target launcher entry ID."),
                    "shortcut": prop(
                        "string",
                        "Shortcut chord (e.g. 'cmd+shift+v', 'hyper+k', 'double-tap cmd') or null."),
                    "clearShortcut": prop("boolean", "Set true to clear the shortcut."),
                    "alias": prop("string", "Alias text, or empty string to clear."),
                    "clearAlias": prop("boolean", "Set true to clear the alias."),
                    "visible": prop("boolean", "Show or hide the entry in the launcher."),
                    "favorite": prop("boolean", "Pin or unpin the entry as a favorite."),
                    "hotkeyAction": prop(
                        "string",
                        "HotKey defaultsKey (e.g. 'hotkey.togglePalette', 'hotkey.dictation', "
                            + "'hotkey.clipboard-history', 'hotkey.app.com.apple.Safari')."),
                    "fallbackIDs": arrayProp(
                        "string", "Ordered list of fallback IDs for set_fallbacks.")
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_run_command",
            description:
                "Execute any Valcast built-in command, system action, app, deep link, settings "
                + "tab, or launcher entry immediately.",
            inputSchema: schema(
                properties: [
                    "query": prop(
                        "string",
                        "Fuzzy launcher query whose top match is launched immediately."),
                    "kind": prop("string", "Optional AppEntry.Kind filter when running by query."),
                    "commandID": prop("string", "Built-in CommandID rawValue (e.g. clipboard-history)."),
                    "systemActionID": prop("string", "SystemAction.ID rawValue (e.g. lockScreen)."),
                    "bundleID": prop("string", "Application bundle ID to open/activate."),
                    "entryID": prop("string", "Any AppEntry.id to run."),
                    "deepLink": prop("string", "Full valcast:// or valcast:// URL to dispatch."),
                    "settingsTab": prop("string", "SettingsTab slug to open Settings on.")
                ])),
        ToolDefinition(
            name: "valcast_quicklinks",
            description:
                "Full CRUD and execution for Quicklinks: list, get, create, update, delete, "
                + "duplicate, open, set_enabled, toggle_pinned.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        [
                            "list", "get", "create", "update", "delete", "duplicate",
                            "open", "set_enabled", "toggle_pinned"
                        ],
                        "Quicklink operation."),
                    "id": prop("string", "Quicklink UUID."),
                    "name": prop("string", "Quicklink display name."),
                    "link": prop("string", "URL or path template (supports {Query}, {clipboard})."),
                    "openWithBundleID": prop("string", "Optional target app bundle ID."),
                    "iconSymbol": prop("string", "Optional SF Symbol name."),
                    "isEnabled": prop("boolean", "Enable/disable this quicklink."),
                    "showsInRootSearch": prop("boolean", "Show in root launcher search."),
                    "arguments": .object([
                        "type": .string("object"),
                        "description": .string("Placeholder argument values when action is 'open'."),
                        "additionalProperties": .object(["type": .string("string")])
                    ])
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_snippets",
            description:
                "Full CRUD and pasting for Snippets: list, get, create, update, delete, paste.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        ["list", "get", "create", "update", "delete", "paste"],
                        "Snippet operation."),
                    "id": prop("string", "Snippet file path ID."),
                    "query": prop("string", "Optional filter query for list."),
                    "name": prop("string", "Snippet title."),
                    "text": prop("string", "Snippet body text (supports dynamic placeholders)."),
                    "keyword": prop("string", "Optional auto-expansion keyword (empty clears)."),
                    "isEnabled": prop("boolean", "Enable/disable auto-expansion."),
                    "showsConfirmation": prop("boolean", "Show HUD confirmation on expansion."),
                    "isPinned": prop("boolean", "Pin snippet to top.")
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_custom_commands",
            description:
                "Full CRUD and execution for Custom Shell Commands: list, get, create, update, "
                + "delete, run.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        ["list", "get", "create", "update", "delete", "run"],
                        "Custom command operation."),
                    "id": prop("string", "Custom command UUID."),
                    "name": prop("string", "Command display name."),
                    "command": prop("string", "Shell script/command to run."),
                    "isEnabled": prop("boolean", "Enable/disable command."),
                    "showsInRootSearch": prop("boolean", "Show in root launcher search."),
                    "loadsShellEnvironment": prop("boolean", "Load login shell profile."),
                    "requiresConfirmation": prop("boolean", "Ask before running."),
                    "showsConfirmation": prop("boolean", "Show HUD after running."),
                    "showsOutput": prop("boolean", "Show output screen."),
                    "workingDirectory": prop("string", "Optional working directory path."),
                    "iconSymbol": prop("string", "Optional SF Symbol name."),
                    "argumentValues": .object([
                        "type": .string("object"),
                        "description": .string("Named argument values when running."),
                        "additionalProperties": .object(["type": .string("string")])
                    ])
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_notes",
            description:
                "Full CRUD and window control for Notes: list, get, create, update, rename, "
                + "trash, select, show, hide.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        ["list", "get", "create", "update", "rename", "trash", "select", "show", "hide"],
                        "Notes operation."),
                    "id": prop("string", "Note ID (filename)."),
                    "source": prop("string", "Markdown note content for create/update."),
                    "title": prop("string", "New title for rename.")
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_window_management",
            description:
                "Control window commands, custom window sizes, window layouts, and rooms.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        [
                            "list_commands", "run_command", "list_sizes", "create_size",
                            "update_size", "delete_size", "apply_size", "list_layouts",
                            "create_layout", "update_layout", "delete_layout", "run_layout",
                            "list_rooms", "create_room", "update_room", "delete_room", "enter_room"
                        ],
                        "Window management operation."),
                    "commandID": prop("string", "WindowCommand.ID rawValue (e.g. leftHalf, maximize)."),
                    "id": prop("string", "Size, layout, or room UUID."),
                    "name": prop("string", "Name for custom size, layout, or room."),
                    "width": prop("string", "Custom size width ('60%' or '900pt')."),
                    "height": prop("string", "Custom size height ('80%' or '700pt')."),
                    "payload": .object([
                        "type": .string("object"),
                        "description": .string("Full JSON payload for creating/updating layouts or rooms.")
                    ])
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_folder_rules",
            description:
                "Manage Folder Rules: list watched folders and rules, create/update/delete "
                + "folders, replace rules, run rules now, inspect/undo/clear activity log.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        [
                            "list", "get", "create_folder", "update_folder", "delete_folder",
                            "run_all", "run_folder", "run_rule", "list_activity",
                            "undo_activity", "clear_activity"
                        ],
                        "Folder rules operation."),
                    "folderID": prop("string", "WatchedFolder UUID."),
                    "ruleID": prop("string", "FolderRule UUID."),
                    "activityID": prop("string", "Activity entry UUID to undo."),
                    "folder": .object([
                        "type": .string("object"),
                        "description": .string("WatchedFolder JSON object for create_folder/update_folder.")
                    ])
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_quick_actions",
            description:
                "Manage AI Quick Actions: list built-in and custom quick actions, create/update/"
                + "delete custom quick actions, set target language.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        ["list", "create", "update", "delete", "set_target_language"],
                        "Quick actions operation."),
                    "id": prop("string", "CustomQuickAction UUID."),
                    "name": prop("string", "Custom quick action name."),
                    "prompt": prop("string", "System/instruction prompt."),
                    "iconSymbol": prop("string", "Optional SF Symbol name."),
                    "previewsResult": prop("boolean", "Preview result before replacing."),
                    "targetLanguage": prop("string", "Target translation language.")
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_ai_and_mcp",
            description:
                "Manage Valcast's AI providers, connections, default model, chat presets, saved "
                + "chats, installed CLIs, and outgoing MCP client servers (secrets go to Keychain).",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        [
                            "status", "list_connections", "save_connection", "delete_connection",
                            "set_default_model", "list_presets", "create_preset", "update_preset",
                            "delete_preset", "refresh_cli", "list_chats", "delete_chat",
                            "list_mcp_servers", "save_mcp_server", "remove_mcp_server",
                            "set_mcp_trust", "test_mcp_server", "sign_out_mcp_server"
                        ],
                        "AI or outgoing MCP client operation."),
                    "id": prop("string", "Connection, preset, chat, or MCP server UUID."),
                    "connection": .object([
                        "type": .string("object"),
                        "description": .string("AIConnection JSON payload.")
                    ]),
                    "apiKey": prop("string", "Optional API key saved in Keychain (never echoed)."),
                    "modelSelection": .object([
                        "type": .string("object"),
                        "description": .string("AIModelSelection JSON payload for set_default_model.")
                    ]),
                    "preset": .object([
                        "type": .string("object"),
                        "description": .string("ChatPreset JSON payload.")
                    ]),
                    "cli": enumProp(["codex", "claude", "openCode"], "Installed AI CLI kind."),
                    "mcpServer": .object([
                        "type": .string("object"),
                        "description": .string("MCPServer JSON payload for save_mcp_server.")
                    ]),
                    "mcpSecrets": .object([
                        "type": .string("object"),
                        "description": .string(
                            "Optional secrets: { headerValue?: string, environment?: {K: V} }.")
                    ]),
                    "trust": enumProp(["ask", "always", "never"], "MCPTrust value.")
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_extensions",
            description:
                "Manage Raycast extensions: list installed, install from folder or GitHub, "
                + "uninstall, update, refresh, check updates, configure appearance/background/"
                + "menu bar/preferences, and run extension commands.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        [
                            "list", "install_folder", "install_github", "uninstall", "update",
                            "refresh", "check_updates", "set_appearance", "set_background",
                            "set_menu_bar", "set_preference", "run_command"
                        ],
                        "Extensions operation."),
                    "extensionName": prop("string", "Extension manifest name."),
                    "commandName": prop("string", "Command name within the extension."),
                    "entryID": prop("string", "Extension command entryID for run_command."),
                    "folderPath": prop("string", "Local folder path for install_folder."),
                    "githubSource": prop("string", "GitHub owner/repo or URL for install_github."),
                    "names": arrayProp("string", "Extension names to update."),
                    "enabled": prop("boolean", "Enabled flag for set_background/set_menu_bar."),
                    "appearance": prop("string", "Appearance value ('system', 'light', 'dark') or null."),
                    "key": prop("string", "Preference key for set_preference."),
                    "value": .object([
                        "description": .string("Preference value (string, boolean, or null to clear).")
                    ])
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_clipboard",
            description:
                "Manage Clipboard History: list, search, get, add_text, copy item to pasteboard, "
                + "toggle_pin, delete, or clear all history.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        ["list", "search", "get", "add_text", "copy", "toggle_pin", "delete", "clear"],
                        "Clipboard operation."),
                    "id": prop("string", "Clipboard item UUID."),
                    "query": prop("string", "Search query."),
                    "filter": enumProp(["all", "text", "image", "link", "file"], "Filter kind."),
                    "limit": prop("integer", "Max items to return (default 50)."),
                    "text": prop("string", "Text to add for add_text.")
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_utilities",
            description:
                "Control live utility engines and UI surfaces: timers, keep awake, file search "
                + "index, calendar, dictation models, audio devices/volume/mic mute, bluetooth, "
                + "keystroke overlay, idle apps, menu bar dividers, keyboard clean, scratchpad "
                + "calc, disk usage, palette, settings window, onboarding, updates, and HUD.",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        [
                            "timer_list", "timer_start", "timer_toggle_pause", "timer_cancel",
                            "keep_awake_status", "keep_awake_start", "keep_awake_stop",
                            "keep_awake_toggle", "file_search_status", "file_search_rebuild",
                            "file_search_refresh_access", "calendar_reload", "calendar_upcoming",
                            "dictation_status", "dictation_download_model",
                            "dictation_remove_model", "dictation_cancel_download",
                            "dictation_refresh_models", "audio_list_devices", "audio_set_output",
                            "audio_set_input", "audio_set_volume", "audio_toggle_mic_mute",
                            "bluetooth_status", "bluetooth_refresh", "bluetooth_toggle_power",
                            "bluetooth_connect", "bluetooth_disconnect", "keystroke_toggle_casting",
                            "keystroke_preview", "keystroke_reset_position", "idle_apps_status",
                            "idle_apps_check_now", "idle_apps_reopen_last",
                            "menu_bar_reset_dividers", "keyboard_clean_start",
                            "scratchpad_open", "scratchpad_new_sheet", "disk_usage_open",
                            "palette_show", "palette_hide", "settings_open", "onboarding_show",
                            "updates_check", "show_hud"
                        ],
                        "Utility or live surface action."),
                    "id": prop("string", "Timer UUID or device UID."),
                    "seconds": prop("integer", "Duration in seconds (timer_start or keep_awake_start)."),
                    "label": prop("string", "Timer label or HUD message."),
                    "model": prop("string", "DictationModel rawValue."),
                    "deviceUID": prop("string", "Audio device UID."),
                    "volume": prop("number", "Output volume 0.0–1.0."),
                    "address": prop("string", "Bluetooth device address."),
                    "lockPointer": prop("boolean", "Lock pointer during keyboard_clean_start."),
                    "settingsTab": prop("string", "SettingsTab slug for settings_open."),
                    "tone": enumProp(["neutral", "positive", "danger"], "HUD tone for show_hud.")
                ],
                required: ["action"])),
        ToolDefinition(
            name: "valcast_backup_sync",
            description:
                "Export/import Valcast backups, import Raycast or Alfred configs, and control "
                + "iCloud Sync (status, enable/disable, categories, refresh, device management).",
            inputSchema: schema(
                properties: [
                    "action": enumProp(
                        [
                            "export_backup", "import_backup", "import_raycast", "import_alfred",
                            "icloud_status", "icloud_set_enabled", "icloud_set_category",
                            "icloud_refresh", "icloud_rename_mac", "icloud_remove_device"
                        ],
                        "Backup or iCloud Sync operation."),
                    "path": prop("string", "File or bundle path for backup/import."),
                    "categories": arrayProp("string", "BackupCategory rawValues (defaults to all)."),
                    "passphrase": prop("string", "Passphrase for encrypted Raycast export."),
                    "enabled": prop("boolean", "Enabled state for icloud_set_enabled / category."),
                    "category": prop("string", "SyncCategory rawValue for icloud_set_category."),
                    "name": prop("string", "Device name for icloud_rename_mac."),
                    "deviceID": prop("string", "Device ID for icloud_remove_device.")
                ],
                required: ["action"]))
    ]

    private static func schema(
        properties: [String: JSONValue], required: [String] = []
    ) -> JSONValue {
        var object: [String: JSONValue] = [
            "type": .string("object"),
            "properties": .object(properties)
        ]
        if !required.isEmpty {
            object["required"] = .array(required.map(JSONValue.string))
        }
        return .object(object)
    }

    private static func prop(_ type: String, _ description: String) -> JSONValue {
        .object(["type": .string(type), "description": .string(description)])
    }

    private static func enumProp(_ values: [String], _ description: String) -> JSONValue {
        .object([
            "type": .string("string"),
            "enum": .array(values.map(JSONValue.string)),
            "description": .string(description)
        ])
    }

    private static func arrayProp(_ itemType: String, _ description: String) -> JSONValue {
        .object([
            "type": .string("array"),
            "items": .object(["type": .string(itemType)]),
            "description": .string(description)
        ])
    }
}
