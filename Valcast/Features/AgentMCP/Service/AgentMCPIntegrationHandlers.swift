import Foundation

/// AI, outgoing MCP clients, extensions, utilities, backup, and iCloud Sync handlers.
extension AgentMCPDispatcher {
    // MARK: - AI & Outgoing MCP Client Servers

    func handleAIAndMCP(_ args: [String: JSONValue]) async -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "status":
            return ok(.object([
                "aiEnabled": .bool(core.settings.aiEnabled),
                "mcpEnabled": .bool(core.settings.mcpEnabled),
                "defaultModel": core.aiSettings.defaultModel.map(AgentMCPCodec.encode) ?? .null,
                "connectionsCount": .number(Double(core.aiSettings.connections.count)),
                "presetsCount": .number(Double(core.chatPresets.presets.count)),
                "mcpServersCount": .number(Double(core.mcpSettings.servers.count)),
                "enabledInstalledProviders": .array(
                    core.aiSettings.enabledInstalledProviders.map(\.rawValue).sorted().map(JSONValue.string))
            ]))
        case "list_connections":
            return ok(.object([
                "connections": .array(core.aiSettings.connections.map(AgentMCPCodec.encode))
            ]))
        case "save_connection":
            guard let raw = args["connection"],
                let connection = AgentMCPCodec.decode(AIConnection.self, from: raw)
            else { return fail("Provide valid AIConnection JSON in 'connection'.") }
            if let apiKey = AgentMCPCodec.string("apiKey", in: args), !apiKey.isEmpty {
                do {
                    try KeychainSecretStore.aiAPIKeys.setSecret(apiKey, for: connection.id)
                } catch {
                    return fail("Couldn't save API key in Keychain: \(error.localizedDescription)")
                }
            }
            core.aiSettings.save(connection)
            return ok(AgentMCPCodec.encode(connection))
        case "delete_connection":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            try? KeychainSecretStore.aiAPIKeys.removeSecret(for: id)
            core.aiSettings.removeConnection(id: id)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "set_default_model":
            guard let raw = args["modelSelection"],
                let selection = AgentMCPCodec.decode(AIModelSelection.self, from: raw)
            else { return fail("Provide valid AIModelSelection JSON in 'modelSelection'.") }
            core.aiSettings.select(selection)
            return ok(AgentMCPCodec.encode(selection))
        case "list_presets":
            return ok(.object(["presets": .array(core.chatPresets.presets.map(AgentMCPCodec.encode))]))
        case "create_preset":
            guard let raw = args["preset"],
                let preset = AgentMCPCodec.decode(ChatPreset.self, from: raw)
            else { return fail("Provide valid ChatPreset JSON in 'preset'.") }
            do {
                let saved = try core.chatPresets.add(preset)
                return ok(AgentMCPCodec.encode(saved))
            } catch {
                return fail(error.localizedDescription)
            }
        case "update_preset":
            guard let raw = args["preset"],
                let preset = AgentMCPCodec.decode(ChatPreset.self, from: raw)
            else { return fail("Provide valid ChatPreset JSON in 'preset'.") }
            do {
                try core.chatPresets.update(preset)
                return ok(AgentMCPCodec.encode(preset))
            } catch {
                return fail(error.localizedDescription)
            }
        case "delete_preset":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            do {
                _ = try core.chatPresets.remove(id: id)
                return ok(.object(["deleted": .string(id.uuidString)]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "refresh_cli":
            guard let raw = AgentMCPCodec.string("cli", in: args),
                let kind = InstalledAIKind(rawValue: raw)
            else { return fail("Provide 'cli' as codex, claude, or openCode.") }
            if kind == .codex {
                core.chatGPTSubscription.refresh()
            } else {
                core.installedAI.refresh(kind: kind)
            }
            return ok(.object(["refreshed": .string(kind.rawValue)]))
        case "list_chats":
            let chats = core.chatHistory.conversations.map { conversation -> JSONValue in
                .object([
                    "id": .string(conversation.id.uuidString),
                    "title": .string(conversation.displayTitle),
                    "updatedAt": AgentMCPCodec.encode(conversation.updatedAt)
                ])
            }
            return ok(.object(["count": .number(Double(chats.count)), "chats": .array(chats)]))
        case "delete_chat":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.chatHistory.remove(id: id)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "list_mcp_servers":
            let servers = core.mcpSettings.servers.map { server -> JSONValue in
                .object([
                    "server": AgentMCPCodec.encode(server),
                    "status": .string(String(describing: core.mcpCoordinator.status(of: server.id)))
                ])
            }
            return ok(.object(["count": .number(Double(servers.count)), "servers": .array(servers)]))
        case "save_mcp_server":
            guard let raw = args["mcpServer"],
                let server = AgentMCPCodec.decode(MCPServer.self, from: raw)
            else { return fail("Provide valid MCPServer JSON in 'mcpServer'.") }
            let secrets = parseMCPSecrets(args["mcpSecrets"]?.objectValue)
            do {
                try core.mcpCoordinator.save(server, secrets: secrets)
                return ok(AgentMCPCodec.encode(core.mcpSettings.server(id: server.id) ?? server))
            } catch {
                return fail(error.localizedDescription)
            }
        case "remove_mcp_server":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            do {
                try core.mcpCoordinator.remove(id)
                return ok(.object(["removed": .string(id.uuidString)]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "set_mcp_trust":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let rawTrust = AgentMCPCodec.string("trust", in: args),
                let trust = MCPTrust(rawValue: rawTrust)
            else { return fail("Provide 'id' and 'trust' (ask, always, never).") }
            core.mcpSettings.setTrust(trust, for: id)
            return ok(.object(["id": .string(id.uuidString), "trust": .string(trust.rawValue)]))
        case "test_mcp_server":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let server = core.mcpSettings.server(id: id)
            else { return fail("MCP server not found.") }
            let status = await core.mcpCoordinator.test(server, secrets: parseMCPSecrets(nil))
            return ok(.object(["id": .string(id.uuidString), "status": .string(String(describing: status))]))
        case "sign_out_mcp_server":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            do {
                try core.mcpCoordinator.signOut(id)
                return ok(.object(["signedOut": .string(id.uuidString)]))
            } catch {
                return fail(error.localizedDescription)
            }
        default:
            return fail("Unknown ai_and_mcp action: \(action)")
        }
    }

    private func parseMCPSecrets(_ map: [String: JSONValue]?) -> MCPSecretStore.Secrets {
        let headerValue = map?["headerValue"]?.stringValue ?? ""
        var env: [String: String] = [:]
        if let rawEnv = map?["environment"]?.objectValue {
            for (key, value) in rawEnv {
                if let text = value.stringValue { env[key] = text }
            }
        }
        return MCPSecretStore.Secrets(headerValue: headerValue, environment: env, oauth: nil)
    }

    // MARK: - Extensions

    func handleExtensions(_ args: [String: JSONValue]) async -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        let ext = core.extensions
        switch action {
        case "list":
            let installed: [JSONValue] = ext.installed.map { item in
                let name = item.manifest.name
                let commands: [JSONValue] = item.manifest.commands.map { cmd in
                    let ref = ExtensionCommandRef(extensionName: name, commandName: cmd.name)
                    let meta = ext.backgroundInfo(extension: name, command: cmd.name)
                    return .object([
                        "name": .string(cmd.name),
                        "title": .string(cmd.title),
                        "entryID": .string(ref.entryID),
                        "mode": .string(cmd.mode.rawValue),
                        "backgroundEnabled": .bool(meta.backgroundEnabled),
                        "menuBarEnabled": .bool(meta.menuBarEnabled)
                    ])
                }
                return .object([
                    "name": .string(name),
                    "title": .string(item.manifest.title),
                    "description": .string(item.manifest.description),
                    "appearance": ext.appearances.appearance(for: name).map { .string($0.symbol) } ?? .null,
                    "commands": .array(commands)
                ])
            }
            return ok(.object([
                "enabled": .bool(core.settings.extensionsEnabled),
                "count": .number(Double(installed.count)),
                "extensions": .array(installed)
            ]))
        case "refresh":
            await ext.refresh()
            return ok(.object(["refreshed": .bool(true), "count": .number(Double(ext.installed.count))]))
        case "check_updates":
            await ext.checkForUpdates()
            return ok(.object(["updates": .object(ext.updates.mapValues { .string($0.title) })]))
        case "install_folder":
            guard let path = AgentMCPCodec.string("folderPath", in: args) else {
                return fail("Provide 'folderPath'.")
            }
            do {
                try await ext.install(from: URL(filePath: (path as NSString).expandingTildeInPath))
                return ok(.object(["installed": .string(path)]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "install_github":
            guard let rawSource = AgentMCPCodec.string("githubSource", in: args),
                let source = ExtensionGitHubSource(rawSource)
            else { return fail("Provide a valid GitHub 'githubSource' (owner/repo or URL).") }
            do {
                let installed = try await ext.install(
                    source, packageManager: core.settings.extensionPackageManager,
                    additionalSearchPaths: core.settings.extensionCustomSearchPaths,
                    onProgress: { _ in })
                return ok(.object(["installedTitle": .string(installed.title)]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "uninstall":
            guard let name = AgentMCPCodec.string("extensionName", in: args),
                let owner = ext.installed.first(where: { $0.manifest.name == name })
            else { return fail("Extension not found.") }
            await ext.uninstall(owner)
            return ok(.object(["uninstalled": .string(name)]))
        case "update":
            let names = AgentMCPCodec.stringArray("names", in: args) ?? Array(ext.updates.keys)
            let failures = await ext.update(names)
            return ok(.object([
                "updated": .array(names.map(JSONValue.string)),
                "failures": .array(failures.map(JSONValue.string))
            ]))
        case "set_appearance":
            guard let name = AgentMCPCodec.string("extensionName", in: args) else {
                return fail("Provide 'extensionName'.")
            }
            let appearance = AgentMCPCodec.string("appearance", in: args)
                .map { ExtensionAppearance(symbol: $0) }
            ext.setAppearance(appearance, for: name)
            return ok(.object([
                "extensionName": .string(name),
                "appearance": appearance.map { .string($0.symbol) } ?? .null
            ]))
        case "set_background":
            guard let extName = AgentMCPCodec.string("extensionName", in: args),
                let cmdName = AgentMCPCodec.string("commandName", in: args),
                let enabled = AgentMCPCodec.bool("enabled", in: args)
            else { return fail("Provide 'extensionName', 'commandName', and 'enabled'.") }
            ext.setBackgroundEnabled(enabled, extension: extName, command: cmdName)
            return ok(.object(["enabled": .bool(enabled)]))
        case "set_menu_bar":
            guard let extName = AgentMCPCodec.string("extensionName", in: args),
                let cmdName = AgentMCPCodec.string("commandName", in: args),
                let enabled = AgentMCPCodec.bool("enabled", in: args)
            else { return fail("Provide 'extensionName', 'commandName', and 'enabled'.") }
            let ref = ExtensionCommandRef(extensionName: extName, commandName: cmdName)
            core.extensionCoordinator.setMenuBarEnabled(enabled, reference: ref)
            return ok(.object(["enabled": .bool(enabled)]))
        case "set_preference":
            guard let extName = AgentMCPCodec.string("extensionName", in: args),
                let key = AgentMCPCodec.string("key", in: args)
            else { return fail("Provide 'extensionName' and 'key'.") }
            let pref: ExtensionPreferenceValue?
            switch args["value"] {
            case .none, .some(.null): pref = nil
            case .some(.string(let value)): pref = .string(value)
            case .some(.bool(let value)): pref = .bool(value)
            case .some(.number(let value)): pref = .number(value)
            default: return fail("Preference 'value' must be string, boolean, number, or null.")
            }
            ext.storage.setPreference(extension: extName, key: key, value: pref)
            return ok(.object(["extensionName": .string(extName), "key": .string(key)]))
        case "run_command":
            let entryID: String
            if let explicit = AgentMCPCodec.string("entryID", in: args) {
                entryID = explicit
            } else if let extName = AgentMCPCodec.string("extensionName", in: args),
                let cmdName = AgentMCPCodec.string("commandName", in: args)
            {
                entryID = ExtensionCommandRef(extensionName: extName, commandName: cmdName).entryID
            } else {
                return fail("Provide 'entryID' or both 'extensionName' and 'commandName'.")
            }
            core.extensionCoordinator.runExtensionCommand(entryID: entryID)
            return ok(.object(["started": .string(entryID)]))
        default:
            return fail("Unknown extensions action: \(action)")
        }
    }

    // MARK: - Utilities

    func handleUtilities(_ args: [String: JSONValue]) async -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "timer_list":
            let now = Date()
            let timers: [JSONValue] = core.timerCoordinator.store.timers.map { item in
                .object([
                    "id": .string(item.id.uuidString),
                    "title": .string(TimerCoordinator.title(item)),
                    "remainingSeconds": .number(item.remaining(at: now)),
                    "isPaused": .bool(item.isPaused)
                ])
            }
            return ok(.object(["timers": .array(timers)]))
        case "timer_start":
            guard let seconds = AgentMCPCodec.int("seconds", in: args), seconds > 0 else {
                return fail("Provide positive integer 'seconds'.")
            }
            let label = AgentMCPCodec.string("label", in: args)
            let spec = label.map { "\(seconds)s \($0)" } ?? "\(seconds)s"
            guard let request = TimerRequest.parse(spec) else {
                return fail("Invalid timer duration \(seconds)s.")
            }
            core.timerCoordinator.start(request)
            return ok(.object(["started": .bool(true), "seconds": .number(Double(seconds))]))
        case "timer_toggle_pause":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let timer = core.timerCoordinator.store.timers.first(where: { $0.id == id })
            else { return fail("Timer not found.") }
            core.timerCoordinator.togglePause(timer)
            return ok(.object(["toggled": .string(id.uuidString)]))
        case "timer_cancel":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let timer = core.timerCoordinator.store.timers.first(where: { $0.id == id })
            else { return fail("Timer not found.") }
            core.timerCoordinator.cancel(timer)
            return ok(.object(["cancelled": .string(id.uuidString)]))
        case "keep_awake_status":
            return ok(.object([
                "enabled": .bool(core.settings.keepAwakeEnabled),
                "active": .bool(core.keepAwakeCoordinator.activeSource != nil),
                "closedLidActive": .bool(core.keepAwakeCoordinator.isClosedLidActive),
                "statusLine": .string(core.keepAwakeCoordinator.statusLine)
            ]))
        case "keep_awake_start":
            if let seconds = AgentMCPCodec.int("seconds", in: args), seconds > 0 {
                core.keepAwakeCoordinator.keepAwake(for: seconds)
            } else {
                core.keepAwakeCoordinator.keepAwake(until: nil)
            }
            return ok(.object(["active": .bool(true)]))
        case "keep_awake_stop":
            core.keepAwakeCoordinator.turnOff()
            return ok(.object(["active": .bool(false)]))
        case "keep_awake_toggle":
            core.keepAwakeCoordinator.toggle()
            return ok(.object(["active": .bool(core.keepAwakeCoordinator.activeSource != nil)]))
        case "file_search_status":
            return ok(.object([
                "enabled": .bool(core.settings.fileSearchEnabled),
                "status": .string(String(describing: core.fileIndexer.status))
            ]))
        case "file_search_rebuild":
            core.fileSearchCoordinator.rebuildIndex()
            return ok(.object(["rebuilding": .bool(true)]))
        case "file_search_refresh_access":
            core.fileIndexer.refreshAccess()
            return ok(.object(["refreshed": .bool(true)]))
        case "calendar_reload":
            core.calendarCoordinator.applyEnabled()
            return ok(.object(["reloaded": .bool(true)]))
        case "calendar_upcoming":
            let events: [JSONValue] = core.calendarStore.events.prefix(30).map { event in
                .object([
                    "id": .string(event.id),
                    "title": .string(event.title),
                    "startDate": AgentMCPCodec.encode(event.start),
                    "endDate": AgentMCPCodec.encode(event.end),
                    "calendar": .string(event.calendarName)
                ])
            }
            return ok(.object(["events": .array(events)]))
        case "dictation_status":
            return ok(.object([
                "enabled": .bool(core.settings.dictationEnabled),
                "selectedModel": .string(core.settings.dictationModel.rawValue),
                "installedModels": .array(
                    core.dictationModels.installedModels.map(\.rawValue).sorted().map(JSONValue.string)),
                "downloading": core.dictationModels.downloading.map { .string($0.rawValue) } ?? .null
            ]))
        case "dictation_download_model":
            guard let raw = AgentMCPCodec.string("model", in: args),
                let model = DictationModel(rawValue: raw)
            else { return fail("Invalid or missing 'model'.") }
            Task { await core.dictationCoordinator.downloadModel(model) }
            return ok(.object(["downloading": .string(model.rawValue)]))
        case "dictation_remove_model":
            guard let raw = AgentMCPCodec.string("model", in: args),
                let model = DictationModel(rawValue: raw)
            else { return fail("Invalid or missing 'model'.") }
            await core.dictationCoordinator.removeModel(model)
            return ok(.object(["removed": .string(model.rawValue)]))
        case "dictation_cancel_download":
            core.dictationModels.cancelDownload()
            return ok(.object(["cancelled": .bool(true)]))
        case "dictation_refresh_models":
            core.dictationModels.refreshInstalledModels()
            return ok(.object(["refreshed": .bool(true)]))
        case "audio_list_devices":
            let snap = core.audioCoordinator.snapshot
            return ok(.object([
                "isMicMuted": .bool(core.audioCoordinator.isMicMuted),
                "defaultOutputUID": snap.defaultOutputUID.map(JSONValue.string) ?? .null,
                "defaultInputUID": snap.defaultInputUID.map(JSONValue.string) ?? .null,
                "devices": .array(
                    snap.devices.map { dev in
                        .object([
                            "uid": .string(dev.id),
                            "name": .string(dev.name),
                            "hasOutput": .bool(dev.hasOutput),
                            "hasInput": .bool(dev.hasInput)
                        ])
                    })
            ]))
        case "audio_set_output":
            guard let uid = AgentMCPCodec.string("deviceUID", in: args),
                let device = core.audioCoordinator.snapshot.devices.first(where: { $0.id == uid })
            else { return fail("Audio device not found.") }
            core.audioCoordinator.setDefaultOutput(device)
            return ok(.object(["defaultOutputUID": .string(uid)]))
        case "audio_set_input":
            guard let uid = AgentMCPCodec.string("deviceUID", in: args),
                let device = core.audioCoordinator.snapshot.devices.first(where: { $0.id == uid })
            else { return fail("Audio device not found.") }
            core.audioCoordinator.setDefaultInput(device)
            return ok(.object(["defaultInputUID": .string(uid)]))
        case "audio_set_volume":
            guard let volume = AgentMCPCodec.double("volume", in: args) else {
                return fail("Provide 'volume' (0.0 to 1.0).")
            }
            let uid = AgentMCPCodec.string("deviceUID", in: args)
                ?? core.audioCoordinator.snapshot.defaultOutputUID
            guard let uid,
                let device = core.audioCoordinator.snapshot.devices.first(where: { $0.id == uid })
            else { return fail("No output audio device available.") }
            core.audioCoordinator.setOutputVolume(min(1, max(0, volume)), for: device)
            return ok(.object(["deviceUID": .string(uid), "volume": .number(min(1, max(0, volume)))]))
        case "audio_toggle_mic_mute":
            core.audioCoordinator.toggleMicrophoneMute()
            return ok(.object(["isMicMuted": .bool(core.audioCoordinator.isMicMuted)]))
        case "bluetooth_status":
            let devices: [JSONValue] = core.bluetoothCoordinator.sortedDevices.map { dev in
                .object([
                    "address": .string(dev.address),
                    "name": .string(dev.name),
                    "connected": .bool(dev.isConnected)
                ])
            }
            return ok(.object([
                "enabled": .bool(core.settings.bluetoothEnabled),
                "poweredOn": .bool(core.bluetoothCoordinator.isPoweredOn),
                "devices": .array(devices)
            ]))
        case "bluetooth_refresh":
            core.bluetoothCoordinator.refresh()
            return ok(.object(["refreshed": .bool(true)]))
        case "bluetooth_toggle_power":
            core.bluetoothCoordinator.toggleBluetoothPower()
            return ok(.object(["toggled": .bool(true)]))
        case "bluetooth_connect":
            guard let address = AgentMCPCodec.string("address", in: args) else {
                return fail("Provide 'address'.")
            }
            core.bluetoothCoordinator.connect(address: address)
            return ok(.object(["connecting": .string(address)]))
        case "bluetooth_disconnect":
            guard let address = AgentMCPCodec.string("address", in: args) else {
                return fail("Provide 'address'.")
            }
            core.bluetoothCoordinator.disconnect(address: address)
            return ok(.object(["disconnecting": .string(address)]))
        case "keystroke_toggle_casting":
            core.keystrokeOverlayCoordinator.toggleCasting()
            return ok(.object(["casting": .bool(core.keystrokeOverlayCoordinator.isCasting)]))
        case "keystroke_preview":
            core.keystrokeOverlayCoordinator.previewOverlay()
            return ok(.object(["previewed": .bool(true)]))
        case "keystroke_reset_position":
            core.keystrokeOverlayCoordinator.resetCustomPosition()
            return ok(.object(["reset": .bool(true)]))
        case "idle_apps_status":
            return ok(AgentMCPCodec.encode(core.idleAppsCoordinator.mainAppStatus()))
        case "idle_apps_check_now":
            core.idleAppsCoordinator.runCheckNow()
            return ok(.object(["checked": .bool(true)]))
        case "idle_apps_reopen_last":
            core.idleAppsCoordinator.reopenLastAutoQuitApp()
            return ok(.object(["reopened": .bool(true)]))
        case "menu_bar_reset_dividers":
            core.menuBarCoordinator.resetDividerPositions()
            return ok(.object(["reset": .bool(true)]))
        case "keyboard_clean_start":
            let lockPointer = AgentMCPCodec.bool("lockPointer", in: args) ?? false
            core.keyboardCleanCoordinator.startCleaning(lockPointer: lockPointer)
            return ok(.object(["started": .bool(true)]))
        case "scratchpad_open":
            core.scratchpadCalcCoordinator.showWindow()
            return ok(.object(["opened": .bool(true)]))
        case "scratchpad_new_sheet":
            core.scratchpadCalcCoordinator.createNewSheet(openWindow: true)
            return ok(.object(["created": .bool(true)]))
        case "disk_usage_open":
            core.diskUsageCoordinator.showHome()
            return ok(.object(["opened": .bool(true)]))
        case "palette_show":
            core.paletteCoordinator.showPalette(mode: .launcher)
            return ok(.object(["visible": .bool(true)]))
        case "palette_hide":
            core.paletteCoordinator.hidePalette(restoreFocus: false)
            return ok(.object(["visible": .bool(false)]))
        case "settings_open":
            let tab = AgentMCPCodec.string("settingsTab", in: args)
                .flatMap { slug in SettingsTab.allCases.first { $0.slug == slug } }
            core.settingsCoordinator.show(SettingsRequest(tab: tab))
            return ok(.object(["opened": .bool(true), "tab": tab.map { .string($0.slug) } ?? .null]))
        case "onboarding_show":
            core.onboardingCoordinator.showOnboarding()
            return ok(.object(["shown": .bool(true)]))
        case "updates_check":
            core.updateCoordinator.checkForUpdates()
            return ok(.object(["checking": .bool(true)]))
        case "show_hud":
            guard let label = AgentMCPCodec.string("label", in: args), !label.isEmpty else {
                return fail("Provide 'label'.")
            }
            let tone: DialogTone =
                switch AgentMCPCodec.string("tone", in: args) {
                case "positive": .success
                case "danger": .danger
                default: .neutral
                }
            core.showMessage(label, tone: tone)
            return ok(.object(["shown": .string(label)]))
        default:
            return fail("Unknown utilities action: \(action)")
        }
    }

    // MARK: - Backup & iCloud Sync

    func handleBackupSync(_ args: [String: JSONValue]) async -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "export_backup":
            guard let rawPath = AgentMCPCodec.string("path", in: args) else {
                return fail("Provide 'path' for export destination.")
            }
            let categories = parseBackupCategories(AgentMCPCodec.stringArray("categories", in: args))
            let url = URL(filePath: (rawPath as NSString).expandingTildeInPath)
            do {
                let result = try await BackupActions.exportBackup(
                    core: core, categories: categories, to: url)
                return ok(.object([
                    "path": .string(url.path),
                    "summary": .string(BackupActions.exportText(result))
                ]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "import_backup":
            guard let rawPath = AgentMCPCodec.string("path", in: args) else {
                return fail("Provide 'path' to .valcast backup file.")
            }
            let url = URL(filePath: (rawPath as NSString).expandingTildeInPath)
            do {
                let (staging, preview) = try await BackupActions.openBackup(at: url, id: UUID())
                defer { staging.discard() }
                let wanted = parseBackupCategories(AgentMCPCodec.stringArray("categories", in: args))
                let selected = wanted.intersection(preview.manifest.categories)
                let summary = await BackupApplier.apply(selected, from: staging.bundle, to: core)
                return ok(.object(["summary": .string(BackupActions.summaryText(summary))]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "import_raycast":
            guard let rawPath = AgentMCPCodec.string("path", in: args) else {
                return fail("Provide 'path' to .rayconfig file.")
            }
            let url = URL(filePath: (rawPath as NSString).expandingTildeInPath)
            let passphrase = AgentMCPCodec.string("passphrase", in: args) ?? ""
            do {
                let result = try await BackupActions.importRaycast(
                    core: core, file: url, passphrase: passphrase, options: .all)
                return ok(.object(["summary": .string(BackupActions.raycastText(result))]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "import_alfred":
            guard let rawPath = AgentMCPCodec.string("path", in: args) else {
                return fail("Provide 'path' to Alfred.alfredpreferences bundle.")
            }
            let url = URL(filePath: (rawPath as NSString).expandingTildeInPath)
            let result = await BackupActions.importAlfred(core: core, bundle: url, options: .all)
            return ok(.object(["summary": .string(BackupActions.alfredText(result))]))
        case "icloud_status":
            let cloud = core.cloudSyncCoordinator
            return ok(.object([
                "enabled": .bool(core.settings.iCloudSyncEnabled),
                "status": .string(String(describing: cloud.status)),
                "thisMac": .string(cloud.devices.name),
                "otherDevices": .array(cloud.otherDevices.map(AgentMCPCodec.encode))
            ]))
        case "icloud_set_enabled":
            guard let enabled = AgentMCPCodec.bool("enabled", in: args) else {
                return fail("Provide boolean 'enabled'.")
            }
            core.cloudSyncCoordinator.setEnabled(enabled)
            return ok(.object(["enabled": .bool(core.settings.iCloudSyncEnabled)]))
        case "icloud_set_category":
            guard let raw = AgentMCPCodec.string("category", in: args),
                let category = SyncCategory(rawValue: raw),
                let enabled = AgentMCPCodec.bool("enabled", in: args)
            else { return fail("Provide valid 'category' and boolean 'enabled'.") }
            core.cloudSyncCoordinator.setIncluded(enabled, for: category)
            return ok(.object(["category": .string(category.rawValue), "enabled": .bool(enabled)]))
        case "icloud_refresh":
            core.cloudSyncCoordinator.refresh()
            return ok(.object(["refreshed": .bool(true)]))
        case "icloud_rename_mac":
            guard let name = AgentMCPCodec.string("name", in: args), !name.isEmpty else {
                return fail("Provide 'name'.")
            }
            core.cloudSyncCoordinator.renameThisMac(name)
            return ok(.object(["name": .string(name)]))
        case "icloud_remove_device":
            guard let deviceID = AgentMCPCodec.string("deviceID", in: args) else {
                return fail("Provide 'deviceID'.")
            }
            core.cloudSyncCoordinator.removeDevice(deviceID)
            return ok(.object(["removed": .string(deviceID)]))
        default:
            return fail("Unknown backup_sync action: \(action)")
        }
    }

    private func parseBackupCategories(_ raw: [String]?) -> Set<BackupCategory> {
        guard let raw, !raw.isEmpty else { return BackupCategory.all }
        let parsed = Set(raw.compactMap(BackupCategory.init(rawValue:)))
        return parsed.isEmpty ? BackupCategory.all : parsed
    }
}
