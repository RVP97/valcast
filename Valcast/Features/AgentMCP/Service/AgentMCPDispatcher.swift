import AppKit
import Foundation

/// Dispatches JSON-RPC 2.0 MCP requests against the live `AppCore` on `@MainActor`.
@MainActor
final class AgentMCPDispatcher {
    unowned let core: AppCore

    init(core: AppCore) {
        self.core = core
    }

    func handle(_ rawRequest: Data) async -> Data? {
        switch AgentMCPProtocol.parseRequest(rawRequest) {
        case .error(let id, let code, let message):
            return AgentMCPProtocol.encodeError(
                id: id, code: code, message: message, newlineTerminated: true)
        case .request(let request):
            if request.isNotification { return nil }
            guard let id = request.id else { return nil }
            return await dispatch(request, id: id)
        }
    }

    private func dispatch(_ request: AgentMCPProtocol.Request, id: JSONValue) async -> Data {
        switch request.method {
        case "initialize":
            let version = AgentMCPProtocol.negotiatedVersion(from: request.params)
            let appVersion =
                Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
            let result: JSONValue = .object([
                "protocolVersion": .string(version),
                "capabilities": .object([
                    "tools": .object(["listChanged": .bool(false)]),
                    "resources": .object(["subscribe": .bool(false), "listChanged": .bool(false)])
                ]),
                "serverInfo": .object([
                    "name": .string("valcast"),
                    "version": .string(appVersion)
                ])
            ])
            return AgentMCPProtocol.encodeResult(id: id, result: result, newlineTerminated: true)

        case "ping":
            return AgentMCPProtocol.encodeResult(id: id, result: .object([:]), newlineTerminated: true)

        case "tools/list":
            let result: JSONValue = .object([
                "tools": .array(AgentMCPToolCatalog.tools.map(\.mcpObject))
            ])
            return AgentMCPProtocol.encodeResult(id: id, result: result, newlineTerminated: true)

        case "resources/list":
            let result: JSONValue = .object([
                "resources": .array(AgentMCPToolCatalog.resources.map(\.mcpObject))
            ])
            return AgentMCPProtocol.encodeResult(id: id, result: result, newlineTerminated: true)

        case "resources/read":
            guard let uri = AgentMCPCodec.string("uri", in: request.params) else {
                return AgentMCPProtocol.encodeError(
                    id: id, code: -32_602, message: "Missing resource uri.", newlineTerminated: true)
            }
            guard let content = readResource(uri: uri) else {
                return AgentMCPProtocol.encodeError(
                    id: id, code: -32_002, message: "Unknown resource: \(uri)",
                    newlineTerminated: true)
            }
            let result: JSONValue = .object([
                "contents": .array([
                    .object([
                        "uri": .string(uri),
                        "mimeType": .string("application/json"),
                        "text": .string(AgentMCPProtocol.prettyJSONString(content))
                    ])
                ])
            ])
            return AgentMCPProtocol.encodeResult(id: id, result: result, newlineTerminated: true)

        case "tools/call":
            guard let name = AgentMCPCodec.string("name", in: request.params) else {
                return AgentMCPProtocol.encodeError(
                    id: id, code: -32_602, message: "Missing tool name.", newlineTerminated: true)
            }
            let args: [String: JSONValue]
            if let rawArgs = request.params["arguments"], rawArgs != .null {
                guard let dict = rawArgs.objectValue else {
                    return AgentMCPProtocol.encodeError(
                        id: id, code: -32_602, message: "Tool arguments must be a JSON object.",
                        newlineTerminated: true)
                }
                args = dict
            } else {
                args = [:]
            }
            let toolResult = await callTool(name: name, args: args)
            return AgentMCPProtocol.encodeResult(id: id, result: toolResult, newlineTerminated: true)

        default:
            return AgentMCPProtocol.encodeError(
                id: id, code: -32_601, message: "Method not found: \(request.method)",
                newlineTerminated: true)
        }
    }

    private func readResource(uri: String) -> JSONValue? {
        switch uri {
        case "valcast://status": return buildStatus()
        case "valcast://features": return buildFeatures(query: nil)
        case "valcast://settings": return buildSettings(sections: nil, keys: nil, query: nil)
        case "valcast://commands": return buildCommandsCatalog()
        default: return nil
        }
    }

    private func callTool(name: String, args: [String: JSONValue]) async -> JSONValue {
        switch name {
        case "valcast_get_status": return ok(buildStatus())
        case "valcast_list_features":
            return ok(buildFeatures(query: AgentMCPCodec.string("query", in: args)))
        case "valcast_set_features": return handleSetFeatures(args)
        case "valcast_get_settings": return handleGetSettings(args)
        case "valcast_set_settings": return handleSetSettings(args)
        case "valcast_settings_file": return handleSettingsFile(args)
        case "valcast_launcher_items": return handleLauncherItems(args)
        case "valcast_run_command": return handleRunCommand(args)
        case "valcast_quicklinks": return await handleQuicklinks(args)
        case "valcast_snippets": return await handleSnippets(args)
        case "valcast_custom_commands": return handleCustomCommands(args)
        case "valcast_notes": return await handleNotes(args)
        case "valcast_window_management": return handleWindowManagement(args)
        case "valcast_folder_rules": return handleFolderRules(args)
        case "valcast_quick_actions": return handleQuickActions(args)
        case "valcast_ai_and_mcp": return await handleAIAndMCP(args)
        case "valcast_extensions": return await handleExtensions(args)
        case "valcast_clipboard": return handleClipboard(args)
        case "valcast_utilities": return await handleUtilities(args)
        case "valcast_backup_sync": return await handleBackupSync(args)
        default: return fail("Unknown tool: \(name)")
        }
    }

    // MARK: - Helpers

    func ok(_ value: JSONValue) -> JSONValue {
        AgentMCPProtocol.toolResult(json: value, isError: false)
    }

    func fail(_ message: String) -> JSONValue {
        AgentMCPProtocol.toolResult(text: message, isError: true)
    }

    func hotKeySpelling() -> HotKeySpelling {
        HotKeySpelling(
            characters: ASCIIKeyboardLayout.baseCharacters(for: 0..<128),
            hyperModifiers: KeyShortcut.displayedHyperChord().map(KeyShortcut.carbonModifiers(from:)))
    }

    // MARK: - Status & Catalog

    func buildStatus() -> JSONValue {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.rovapin.valcast"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let permissions: JSONValue = .object([
            "accessibility": .bool(Permissions.isAccessibilityTrusted()),
            "inputMonitoring": .bool(Permissions.hasInputMonitoring()),
            "screenRecording": .bool(Permissions.hasScreenRecording()),
            "fullDiskAccess": .bool(Permissions.hasFullDiskAccess()),
            "calendar": .string(String(describing: Permissions.calendarAccess())),
            "camera": .string(String(describing: Permissions.cameraAccess())),
            "microphone": .string(String(describing: Permissions.microphoneAccess().rawValue))
        ])
        let enabledCount = AgentMCPFeatureRegistry.features.filter { $0.get(core) }.count
        var countMap: [String: JSONValue] = [:]
        countMap["enabledFeatures"] = .number(Double(enabledCount))
        countMap["totalFeatures"] = .number(Double(AgentMCPFeatureRegistry.features.count))
        countMap["apps"] = .number(Double(core.appIndex.apps.count))
        countMap["quicklinks"] = .number(Double(core.quicklinks.quicklinks.count))
        countMap["snippets"] = .number(Double(core.snippetsStore.snippets.count))
        countMap["customCommands"] = .number(Double(core.customCommands.commands.count))
        countMap["notes"] = .number(Double(core.notesStore.summaries.count))
        countMap["windowSizes"] = .number(Double(core.customWindowSizes.sizes.count))
        countMap["windowLayouts"] = .number(Double(core.windowLayouts.layouts.count))
        countMap["rooms"] = .number(Double(core.rooms.rooms.count))
        countMap["clipboardItems"] = .number(Double(core.clipboardStore.items.count))
        countMap["aiConnections"] = .number(Double(core.aiSettings.connections.count))
        countMap["chatPresets"] = .number(Double(core.chatPresets.presets.count))
        countMap["mcpClientServers"] = .number(Double(core.mcpSettings.servers.count))
        countMap["extensions"] = .number(Double(core.extensions.installed.count))
        countMap["folderRuleFolders"] = .number(Double(core.folderRulesStore.library.folders.count))
        countMap["activeHotKeys"] = .number(Double(core.hotKeys.allBindings.count))
        let counts: JSONValue = .object(countMap)

        var engineMap: [String: JSONValue] = [:]
        engineMap["hyperKeyStatus"] = .string(String(describing: core.hyperKey.status))
        engineMap["fileIndexStatus"] = .string(String(describing: core.fileIndexer.status))
        engineMap["cloudSyncStatus"] = .string(String(describing: core.cloudSyncCoordinator.status))
        engineMap["keepAwakeActive"] = .bool(core.keepAwakeCoordinator.activeSource != nil)
        engineMap["paletteVisible"] = .bool(core.paletteCoordinator.isVisible)
        engineMap["activeTimers"] = .number(Double(core.timerCoordinator.store.timers.count))
        let engines: JSONValue = .object(engineMap)

        var root: [String: JSONValue] = [:]
        root["appName"] = .string(Bundle.main.appDisplayName)
        root["bundleID"] = .string(bundleID)
        root["version"] = .string(version)
        root["executablePath"] = .string(core.agentMCPCoordinator.executablePath)
        root["socketPath"] = .string(core.agentMCPCoordinator.socketPath)
        root["socketRunning"] = .bool(core.agentMCPCoordinator.isSocketRunning)
        root["httpEnabled"] = .bool(core.settings.agentMCPHTTPEnabled)
        root["httpRunning"] = .bool(core.agentMCPCoordinator.isHTTPRunning)
        root["httpEndpoint"] = .string(core.agentMCPCoordinator.httpEndpointURL)
        root["settingsFilePath"] = .string(AppPaths.settingsFile().path)
        root["settingsFileEnabled"] = .bool(core.settings.settingsFileEnabled)
        root["permissions"] = permissions
        root["counts"] = counts
        root["engines"] = engines
        return .object(root)
    }

    func buildFeatures(query: String?) -> JSONValue {
        let needle = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let items: [JSONValue] = AgentMCPFeatureRegistry.features.compactMap { entry in
            if let needle, !needle.isEmpty,
                !entry.key.lowercased().contains(needle),
                !entry.title.lowercased().contains(needle),
                !entry.settingsTab.lowercased().contains(needle)
            {
                return nil
            }
            var obj: [String: JSONValue] = [
                "key": .string(entry.key),
                "title": .string(entry.title),
                "enabled": .bool(entry.get(core)),
                "settingsTab": .string(entry.settingsTab)
            ]
            if let permission = entry.permission { obj["permission"] = .string(permission) }
            return .object(obj)
        }
        return .object(["count": .number(Double(items.count)), "features": .array(items)])
    }

    func buildCommandsCatalog() -> JSONValue {
        .object([
            "commands": .array(
                CommandID.allCases.map { id in
                    .object([
                        "id": .string(id.rawValue),
                        "entryID": .string("command:\(id.rawValue)")
                    ])
                }),
            "systemActions": .array(
                SystemAction.ID.allCases.map { .string($0.rawValue) }),
            "windowCommands": .array(
                WindowCommand.ID.allCases.map { .string($0.rawValue) }),
            "settingsTabs": .array(
                SettingsTab.allCases.map { tab in
                    .object(["slug": .string(tab.slug), "title": .string(tab.title)])
                })
        ])
    }

    // MARK: - Features & Settings

    private func handleSetFeatures(_ args: [String: JSONValue]) -> JSONValue {
        guard let map = args["features"]?.objectValue, !map.isEmpty else {
            return fail("Provide a non-empty 'features' object mapping feature key to boolean.")
        }
        var applied: [String: JSONValue] = [:]
        var errors: [String] = []
        for (key, value) in map.sorted(by: { $0.key < $1.key }) {
            guard let entry = AgentMCPFeatureRegistry.featuresByKey[key] else {
                errors.append("Unknown feature key '\(key)'. Call valcast_list_features to see valid keys.")
                continue
            }
            guard let flag = value.boolValue else {
                errors.append("Feature '\(key)' requires a boolean value.")
                continue
            }
            entry.set(core, flag)
            applied[key] = .bool(entry.get(core))
        }
        return ok(.object([
            "applied": .object(applied),
            "errors": .array(errors.map(JSONValue.string))
        ]))
    }

    private func handleGetSettings(_ args: [String: JSONValue]) -> JSONValue {
        let sections = AgentMCPCodec.stringArray("sections", in: args).map(Set.init)
        let keys = AgentMCPCodec.stringArray("keys", in: args).map(Set.init)
        let query = AgentMCPCodec.string("query", in: args)
        return ok(buildSettings(sections: sections, keys: keys, query: query))
    }

    func buildSettings(sections: Set<String>?, keys: Set<String>?, query: String?) -> JSONValue {
        let needle = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var values: [String: JSONValue] = [:]
        var allSections = Set<String>()

        func include(_ fullKey: String, _ value: JSONValue) {
            let section = fullKey.split(separator: ".").first.map(String.init) ?? ""
            allSections.insert(section)
            if let sections, !sections.contains(section) { return }
            if let keys, !keys.contains(fullKey) { return }
            if let needle, !needle.isEmpty, !fullKey.lowercased().contains(needle) { return }
            values[fullKey] = value
        }

        for binding in core.settingsBindings.bindings {
            include(binding.key.rawValue, AgentMCPCodec.fromSettingsFileJSON(binding.read()))
        }
        for binding in AgentMCPFeatureRegistry.extraSettings {
            include(binding.key, binding.read(core))
        }
        return .object([
            "count": .number(Double(values.count)),
            "sections": .array(allSections.sorted().map(JSONValue.string)),
            "settings": .object(values)
        ])
    }

    private func handleSetSettings(_ args: [String: JSONValue]) -> JSONValue {
        guard let rawMap = args["settings"]?.objectValue, !rawMap.isEmpty else {
            return fail("Provide a non-empty 'settings' object.")
        }
        let flat = AgentMCPCodec.flattenSettingsMap(rawMap)
        let schemaByKey = Dictionary(
            uniqueKeysWithValues: core.settingsBindings.bindings.map { ($0.key.rawValue, $0) })
        var applied: [String] = []
        var issues: [String] = []
        var touchedSchema = false

        for (key, value) in flat.sorted(by: { $0.key < $1.key }) {
            if let binding = schemaByKey[key] {
                touchedSchema = true
                let writeIssues = binding.write(AgentMCPCodec.toSettingsFileJSON(value))
                if writeIssues.isEmpty {
                    applied.append(key)
                } else {
                    issues.append(contentsOf: writeIssues.map(\.message))
                }
            } else if let extra = AgentMCPFeatureRegistry.extraSettingsByKey[key] {
                if let error = extra.write(core, value) {
                    issues.append(error)
                } else {
                    applied.append(key)
                }
            } else {
                issues.append("Unknown setting '\(key)'. Call valcast_get_settings to discover valid keys.")
            }
        }
        if touchedSchema {
            let commitIssues = core.settingsBindings.commit()
            issues.append(contentsOf: commitIssues.map(\.message))
        }
        return ok(.object([
            "applied": .array(applied.map(JSONValue.string)),
            "issues": .array(issues.map(JSONValue.string))
        ]))
    }

    private func handleSettingsFile(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        let path = AppPaths.settingsFile().path
        let exists = FileManager.default.fileExists(atPath: path)
        switch action {
        case "status":
            return ok(.object([
                "enabled": .bool(core.settings.settingsFileEnabled),
                "path": .string(path),
                "exists": .bool(exists)
            ]))
        case "start":
            let importing = AgentMCPCodec.bool("importing", in: args) ?? false
            core.startSettingsFile(importing: importing)
            return ok(.object([
                "enabled": .bool(core.settings.settingsFileEnabled),
                "path": .string(path),
                "imported": .bool(importing && exists)
            ]))
        case "stop":
            core.stopSettingsFile()
            return ok(.object(["enabled": .bool(core.settings.settingsFileEnabled)]))
        case "reload":
            guard core.settings.settingsFileEnabled else {
                return fail("Settings File mirror is currently disabled. Start it first.")
            }
            core.startSettingsFile(importing: true)
            return ok(.object(["reloaded": .bool(true), "path": .string(path)]))
        default:
            return fail("Unknown settings_file action: \(action)")
        }
    }

    // MARK: - Launcher, HotKeys, Fallbacks, Run Command

    private func handleLauncherItems(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list": return listLauncherItems(args)
        case "search": return searchLauncherItems(args)
        case "configure": return configureLauncherItem(args)
        case "list_hotkeys": return listHotKeys()
        case "set_hotkey": return setHotKey(args)
        case "clear_hotkey": return clearHotKey(args)
        case "hyperkey_status":
            let diagnostics = core.hyperKey.diagnostics()
            return ok(.object([
                "key": .string(core.settings.hyperKey.rawValue),
                "status": .string(String(describing: core.hyperKey.status)),
                "route": .string(String(describing: core.hotKeys.capture.hyperRoute)),
                "diagnostics": AgentMCPCodec.encode(diagnostics)
            ]))
        case "hyperkey_restart":
            core.hyperKey.restart()
            return ok(.object([
                "restarted": .bool(true),
                "status": .string(String(describing: core.hyperKey.status))
            ]))
        case "list_fallbacks":
            let ordered = core.fallbackCoordinator.available
            let items: [JSONValue] = ordered.map { fallback in
                let title = core.fallbackCoordinator.entry(for: fallback)?.name ?? fallback.id
                return .object([
                    "id": .string(fallback.id),
                    "title": .string(title),
                    "enabled": .bool(core.fallbacks.isEnabled(fallback))
                ])
            }
            return ok(.object(["fallbacks": .array(items)]))
        case "set_fallbacks":
            guard let orderedIDs = AgentMCPCodec.stringArray("fallbackIDs", in: args) else {
                return fail("Provide 'fallbackIDs' as an array of fallback IDs.")
            }
            let disabled = Set(AgentMCPCodec.stringArray("disabledIDs", in: args) ?? [])
            core.fallbacks.replace(order: orderedIDs, disabled: disabled)
            return ok(.object([
                "orderedIDs": .array(core.fallbacks.orderedIDs.map(JSONValue.string)),
                "disabledIDs": .array(core.fallbacks.disabledIDs.sorted().map(JSONValue.string))
            ]))
        case "reset_ranking":
            core.launcherRanking.resetAll()
            return ok(.object(["reset": .bool(true)]))
        default:
            return fail("Unknown launcher_items action: \(action)")
        }
    }

    private func searchLauncherItems(_ args: [String: JSONValue]) -> JSONValue {
        let query = AgentMCPCodec.string("query", in: args) ?? ""
        let kindFilter: AppEntry.Kind?
        if let rawKind = AgentMCPCodec.string("kind", in: args), !rawKind.isEmpty {
            guard let parsed = AppEntry.Kind(rawValue: rawKind) else {
                let valid = AppEntry.Kind.allCases.map(\.rawValue).joined(separator: ", ")
                return fail("Unknown kind '\(rawKind)'. Valid kinds: \(valid)")
            }
            kindFilter = parsed
        } else {
            kindFilter = nil
        }
        let limit = max(1, min(AgentMCPCodec.int("limit", in: args) ?? 20, 200))
        let ordered = core.appIndex.orderedResults(
            query: query, visibility: core.visibility, favorites: core.favorites,
            hotKeys: core.hotKeys)
        let filtered = ordered.entries.filter { entry in
            kindFilter == nil || entry.kind == kindFilter
        }
        let spelling = hotKeySpelling()
        let sliced = filtered.prefix(limit).map { entry -> JSONValue in
            let hkAction = hotKeyAction(for: entry)
            let shortcut = hkAction.flatMap { core.hotKeys.binding(for: $0) }.map(spelling.text(for:))
            var obj: [String: JSONValue] = [
                "id": .string(entry.id),
                "name": .string(entry.name),
                "kind": .string(entry.kind.rawValue),
                "favorite": .bool(core.favorites.isFavorite(entry))
            ]
            if let subtitle = entry.subtitle { obj["subtitle"] = .string(subtitle) }
            if let bundleID = entry.bundleID { obj["bundleID"] = .string(bundleID) }
            if let alias = core.aliases.alias(for: entry.preferenceKey) {
                obj["alias"] = .string(alias)
            }
            if let shortcut { obj["shortcut"] = .string(shortcut) }
            return .object(obj)
        }
        return ok(.object([
            "query": .string(query),
            "total": .number(Double(filtered.count)),
            "returned": .number(Double(sliced.count)),
            "items": .array(Array(sliced))
        ]))
    }

    private func listLauncherItems(_ args: [String: JSONValue]) -> JSONValue {
        let query = AgentMCPCodec.string("query", in: args)?.lowercased()
        let kindFilter = AgentMCPCodec.string("kind", in: args).flatMap(AppEntry.Kind.init(rawValue:))
        let limit = max(1, min(AgentMCPCodec.int("limit", in: args) ?? 100, 1000))
        let spelling = hotKeySpelling()
        let entries = core.appIndex.apps.filter { entry in
            if let kindFilter, entry.kind != kindFilter { return false }
            if let query, !query.isEmpty {
                return entry.name.lowercased().contains(query)
                    || entry.id.lowercased().contains(query)
                    || (core.aliases.alias(for: entry.preferenceKey)?.lowercased().contains(query) == true)
            }
            return true
        }
        let sliced = entries.prefix(limit).map { entry -> JSONValue in
            let hkAction = hotKeyAction(for: entry)
            let shortcut = hkAction.flatMap { core.hotKeys.binding(for: $0) }.map(spelling.text(for:))
            var obj: [String: JSONValue] = [
                "id": .string(entry.id),
                "preferenceKey": .string(entry.preferenceKey),
                "name": .string(entry.name),
                "kind": .string(entry.kind.rawValue),
                "visible": .bool(core.visibility.isItemVisible(entry)),
                "favorite": .bool(core.favorites.isFavorite(entry))
            ]
            if let alias = core.aliases.alias(for: entry.preferenceKey) {
                obj["alias"] = .string(alias)
            }
            if let shortcut { obj["shortcut"] = .string(shortcut) }
            if let hkAction { obj["hotkeyAction"] = .string(hkAction.defaultsKey) }
            return .object(obj)
        }
        return ok(.object([
            "total": .number(Double(entries.count)),
            "returned": .number(Double(sliced.count)),
            "items": .array(Array(sliced))
        ]))
    }

    private func configureLauncherItem(_ args: [String: JSONValue]) -> JSONValue {
        guard let entryID = AgentMCPCodec.string("entryID", in: args) else {
            return fail("Missing 'entryID'.")
        }
        guard let entry = core.appIndex.apps.first(where: { $0.id == entryID }) else {
            return fail("Launcher entry not found: \(entryID)")
        }
        if let visible = AgentMCPCodec.bool("visible", in: args) {
            core.visibility.setItemVisible(visible, for: entry)
        }
        if let favorite = AgentMCPCodec.bool("favorite", in: args),
            core.favorites.isFavorite(entry) != favorite
        {
            core.favorites.toggle(entry)
        }
        if AgentMCPCodec.bool("clearAlias", in: args) == true {
            core.aliases.setAlias("", for: entry.preferenceKey)
        } else if let alias = AgentMCPCodec.string("alias", in: args) {
            core.aliases.setAlias(alias, for: entry.preferenceKey)
        }
        if AgentMCPCodec.bool("clearShortcut", in: args) == true {
            guard let action = hotKeyAction(for: entry) else {
                return fail("Entry '\(entryID)' cannot hold a shortcut.")
            }
            core.hotKeys.setBinding(nil, for: action)
        } else if let chord = AgentMCPCodec.string("shortcut", in: args) {
            guard let action = hotKeyAction(for: entry) else {
                return fail("Entry '\(entryID)' cannot hold a shortcut.")
            }
            guard let binding = hotKeySpelling().binding(from: chord) else {
                return fail("Invalid shortcut chord '\(chord)'.")
            }
            if let owner = core.hotKeys.conflictOwner(of: binding, excluding: action) {
                return fail("Shortcut '\(chord)' is already bound to \(owner).")
            }
            core.hotKeys.setBinding(binding, for: action)
        }
        let spelling = hotKeySpelling()
        let currentShortcut = hotKeyAction(for: entry)
            .flatMap { core.hotKeys.binding(for: $0) }
            .map(spelling.text(for:))
        return ok(.object([
            "id": .string(entry.id),
            "name": .string(entry.name),
            "visible": .bool(core.visibility.isItemVisible(entry)),
            "favorite": .bool(core.favorites.isFavorite(entry)),
            "alias": core.aliases.alias(for: entry.preferenceKey).map(JSONValue.string) ?? .null,
            "shortcut": currentShortcut.map(JSONValue.string) ?? .null
        ]))
    }

    private func listHotKeys() -> JSONValue {
        let spelling = hotKeySpelling()
        let items: [JSONValue] = core.hotKeys.allBindings
            .sorted { $0.key.defaultsKey < $1.key.defaultsKey }
            .map { action, binding in
                .object([
                    "action": .string(action.defaultsKey),
                    "shortcut": .string(spelling.text(for: binding)),
                    "label": .string(core.hotKeys.displayName?(action) ?? action.defaultsKey)
                ])
            }
        return ok(.object(["count": .number(Double(items.count)), "hotkeys": .array(items)]))
    }

    private func setHotKey(_ args: [String: JSONValue]) -> JSONValue {
        guard let actionKey = AgentMCPCodec.string("hotkeyAction", in: args),
            let action = parseHotKeyAction(defaultsKey: actionKey)
        else {
            return fail("Unknown or missing 'hotkeyAction'.")
        }
        guard let chord = AgentMCPCodec.string("shortcut", in: args) else {
            return fail("Missing 'shortcut' string.")
        }
        guard let binding = hotKeySpelling().binding(from: chord) else {
            return fail("Invalid shortcut chord '\(chord)'.")
        }
        if let owner = core.hotKeys.conflictOwner(of: binding, excluding: action) {
            return fail("Shortcut '\(chord)' is already bound to \(owner).")
        }
        core.hotKeys.setBinding(binding, for: action)
        return ok(.object([
            "action": .string(action.defaultsKey),
            "shortcut": .string(hotKeySpelling().text(for: binding))
        ]))
    }

    private func clearHotKey(_ args: [String: JSONValue]) -> JSONValue {
        guard let actionKey = AgentMCPCodec.string("hotkeyAction", in: args),
            let action = parseHotKeyAction(defaultsKey: actionKey)
        else {
            return fail("Unknown or missing 'hotkeyAction'.")
        }
        core.hotKeys.setBinding(nil, for: action)
        return ok(.object(["action": .string(action.defaultsKey), "shortcut": .null]))
    }

    private func handleRunCommand(_ args: [String: JSONValue]) -> JSONValue {
        if let raw = AgentMCPCodec.string("commandID", in: args) {
            guard let id = CommandID(rawValue: raw) else {
                return fail("Unknown commandID '\(raw)'. Read valcast://commands for valid IDs.")
            }
            core.launcherCoordinator.runCommand(id)
            return ok(.object(["ran": .string("command"), "id": .string(id.rawValue)]))
        }
        if let raw = AgentMCPCodec.string("systemActionID", in: args) {
            guard let id = SystemAction.ID(rawValue: raw) else {
                return fail("Unknown systemActionID '\(raw)'.")
            }
            core.systemActionCoordinator.runSystemAction(id: id)
            return ok(.object(["ran": .string("systemAction"), "id": .string(id.rawValue)]))
        }
        if let tabSlug = AgentMCPCodec.string("settingsTab", in: args) {
            guard let tab = SettingsTab.allCases.first(where: { $0.slug == tabSlug }) else {
                return fail("Unknown settingsTab '\(tabSlug)'.")
            }
            core.settingsCoordinator.show(SettingsRequest(tab: tab))
            return ok(.object(["openedSettingsTab": .string(tab.slug)]))
        }
        if let bundleID = AgentMCPCodec.string("bundleID", in: args) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return fail("Application not found for bundleID '\(bundleID)'.")
            }
            AppLauncher.open(url)
            return ok(.object(["openedApp": .string(bundleID)]))
        }
        if let deepLink = AgentMCPCodec.string("deepLink", in: args) {
            guard let url = URL(string: deepLink) else { return fail("Invalid URL '\(deepLink)'.") }
            core.handleOpenURL(url)
            return ok(.object(["dispatchedDeepLink": .string(deepLink)]))
        }
        if let entryID = AgentMCPCodec.string("entryID", in: args) {
            guard let entry = core.appIndex.apps.first(where: { $0.id == entryID }) else {
                return fail("Entry not found: \(entryID)")
            }
            core.launcherCoordinator.launch(entry)
            return ok(.object(["ranEntry": .string(entry.id), "name": .string(entry.name)]))
        }
        if let query = AgentMCPCodec.string("query", in: args) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return fail("Query must not be empty.") }
            let kindFilter: AppEntry.Kind?
            if let rawKind = AgentMCPCodec.string("kind", in: args), !rawKind.isEmpty {
                guard let parsed = AppEntry.Kind(rawValue: rawKind) else {
                    let valid = AppEntry.Kind.allCases.map(\.rawValue).joined(separator: ", ")
                    return fail("Unknown kind '\(rawKind)'. Valid kinds: \(valid)")
                }
                kindFilter = parsed
            } else {
                kindFilter = nil
            }
            let ordered = core.appIndex.orderedResults(
                query: trimmed, visibility: core.visibility, favorites: core.favorites,
                hotKeys: core.hotKeys)
            guard let match = ordered.entries.first(where: {
                kindFilter == nil || $0.kind == kindFilter
            }) else {
                return fail("No launcher item matched '\(trimmed)'.")
            }
            core.launcherCoordinator.launch(match, searchQuery: trimmed)
            return ok(.object([
                "ran": .string("query"),
                "query": .string(trimmed),
                "entryID": .string(match.id),
                "name": .string(match.name),
                "kind": .string(match.kind.rawValue)
            ]))
        }
        return fail(
            "Provide one of: query, commandID, systemActionID, settingsTab, bundleID, deepLink, or entryID."
        )
    }

    func hotKeyAction(for entry: AppEntry) -> HotKeyAction? {
        switch entry.kind {
        case .application:
            return entry.bundleID.map { .app(bundleID: $0) }
        case .systemSettings:
            return entry.bundleID.map { .settingsPane(bundleID: $0) }
        case .command:
            return CommandCatalog.command(for: entry)?.hotKeyAction
        case .systemAction:
            return SystemActionCatalog.action(forEntryID: entry.id).map { .systemAction(id: $0.id) }
        case .customCommand:
            return CustomCommand.id(fromEntryID: entry.id).map { .customCommand(id: $0) }
        case .quicklink:
            return Quicklink.id(fromEntryID: entry.id).map { .quicklink(id: $0) }
        case .quickAction:
            if let command = CommandCatalog.command(for: entry) { return command.hotKeyAction }
            return CustomQuickAction.id(fromEntryID: entry.id).map { .quickAction(id: $0) }
        case .windowCommand:
            if let id = WindowCommand.ID(rawValue: String(entry.id.dropFirst("window:".count))) {
                return .windowCommand(id: id)
            }
            if let id = CustomWindowSize.id(fromEntryID: entry.id) {
                return .customWindowSize(id: id)
            }
            return nil
        case .windowLayout:
            return WindowLayout.id(fromEntryID: entry.id).map { .windowLayout(id: $0) }
        case .windowRoom:
            return Room.id(fromEntryID: entry.id).map { .windowRoom(id: $0) }
        case .appleShortcut:
            return UUID(uuidString: String(entry.id.dropFirst("shortcut:".count)))
                .map { .appleShortcut(id: $0) }
        case .snippet:
            return StoredSnippet.id(fromEntryID: entry.id).map { .snippet(id: $0) }
        case .extensionCommand:
            return .extensionCommand(entryID: entry.id)
        case .scriptCommand:
            return .scriptCommand(entryID: entry.id)
        case .meeting:
            return nil
        }
    }

    private func parseHotKeyAction(defaultsKey: String) -> HotKeyAction? {
        if defaultsKey == "hotkey.togglePalette" { return .togglePalette }
        if defaultsKey == "hotkey.dictation" { return .dictation }
        let prefixes: [(String, (String) -> HotKeyAction?)] = [
            ("hotkey.app.", { .app(bundleID: $0) }),
            ("hotkey.pane.", { .settingsPane(bundleID: $0) }),
            ("hotkey.customCommand.", { UUID(uuidString: $0).map { .customCommand(id: $0) } }),
            ("hotkey.systemAction.", { SystemAction.ID(rawValue: $0).map { .systemAction(id: $0) } }),
            ("hotkey.windowCommand.", { WindowCommand.ID(rawValue: $0).map { .windowCommand(id: $0) } }),
            ("hotkey.windowLayout.", { UUID(uuidString: $0).map { .windowLayout(id: $0) } }),
            ("hotkey.windowRoom.", { UUID(uuidString: $0).map { .windowRoom(id: $0) } }),
            ("hotkey.customWindowSize.", { UUID(uuidString: $0).map { .customWindowSize(id: $0) } }),
            ("hotkey.quicklink.", { UUID(uuidString: $0).map { .quicklink(id: $0) } }),
            ("hotkey.quickAction.", { UUID(uuidString: $0).map { .quickAction(id: $0) } }),
            ("hotkey.appleShortcut.", { UUID(uuidString: $0).map { .appleShortcut(id: $0) } }),
            ("hotkey.snippet.", { .snippet(id: $0) }),
            ("hotkey.extensionCommand.", { .extensionCommand(entryID: $0) }),
            ("hotkey.scriptCommand.", { .scriptCommand(entryID: $0) })
        ]
        for (prefix, builder) in prefixes where defaultsKey.hasPrefix(prefix) {
            return builder(String(defaultsKey.dropFirst(prefix.count)))
        }
        if defaultsKey.hasPrefix("hotkey."),
            let id = CommandID(rawValue: String(defaultsKey.dropFirst("hotkey.".count)))
        {
            return .command(id)
        }
        return nil
    }
}
