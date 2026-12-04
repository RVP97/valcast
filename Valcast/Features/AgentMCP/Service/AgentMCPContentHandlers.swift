import Foundation

/// Content-store handlers for AgentMCPDispatcher: quicklinks, snippets, commands, notes, windows, etc.
extension AgentMCPDispatcher {
    // MARK: - Quicklinks

    func handleQuicklinks(_ args: [String: JSONValue]) async -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list":
            let items = core.quicklinks.quicklinks.map(AgentMCPCodec.encode)
            return ok(.object(["count": .number(Double(items.count)), "quicklinks": .array(items)]))
        case "get":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let item = core.quicklinks.quicklink(id: id)
            else { return fail("Quicklink not found.") }
            return ok(AgentMCPCodec.encode(item))
        case "create":
            guard let name = AgentMCPCodec.string("name", in: args),
                let link = AgentMCPCodec.string("link", in: args)
            else { return fail("Provide 'name' and 'link'.") }
            let draft = Quicklink(
                name: name, link: link,
                openWithBundleID: AgentMCPCodec.string("openWithBundleID", in: args),
                iconSymbol: AgentMCPCodec.string("iconSymbol", in: args),
                isEnabled: AgentMCPCodec.bool("isEnabled", in: args) ?? true,
                showsInRootSearch: AgentMCPCodec.bool("showsInRootSearch", in: args) ?? true)
            do {
                let saved = try core.quicklinks.add(draft)
                return ok(AgentMCPCodec.encode(saved))
            } catch {
                return fail(error.localizedDescription)
            }
        case "update":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                var item = core.quicklinks.quicklink(id: id)
            else { return fail("Quicklink not found.") }
            if let name = AgentMCPCodec.string("name", in: args) { item.name = name }
            if let link = AgentMCPCodec.string("link", in: args) { item.link = link }
            if args["openWithBundleID"] != nil {
                item.openWithBundleID = AgentMCPCodec.string("openWithBundleID", in: args)
            }
            if args["iconSymbol"] != nil {
                item.iconSymbol = AgentMCPCodec.string("iconSymbol", in: args)
            }
            if let enabled = AgentMCPCodec.bool("isEnabled", in: args) { item.isEnabled = enabled }
            if let shows = AgentMCPCodec.bool("showsInRootSearch", in: args) {
                item.showsInRootSearch = shows
            }
            do {
                try core.quicklinks.update(item)
                return ok(AgentMCPCodec.encode(core.quicklinks.quicklink(id: id) ?? item))
            } catch {
                return fail(error.localizedDescription)
            }
        case "delete":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            do {
                try core.quicklinks.remove(id: id)
                return ok(.object(["deleted": .string(id.uuidString)]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "duplicate":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            do {
                let copy = try core.quicklinks.duplicate(id: id)
                return ok(AgentMCPCodec.encode(copy))
            } catch {
                return fail(error.localizedDescription)
            }
        case "set_enabled":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let enabled = AgentMCPCodec.bool("isEnabled", in: args)
            else { return fail("Provide 'id' and 'isEnabled'.") }
            do {
                try core.quicklinks.setEnabled(enabled, id: id)
                return ok(.object(["id": .string(id.uuidString), "isEnabled": .bool(enabled)]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "toggle_pinned":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            do {
                try core.quicklinks.togglePinned(id: id)
                let pinned = core.quicklinks.quicklink(id: id)?.isPinned ?? false
                return ok(.object(["id": .string(id.uuidString), "isPinned": .bool(pinned)]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "open":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let item = core.quicklinks.quicklink(id: id)
            else { return fail("Quicklink not found.") }
            var values: [String: String] = [:]
            if let raw = args["arguments"]?.objectValue {
                for (key, value) in raw {
                    if let text = value.stringValue { values[key] = text }
                }
            }
            core.quicklinkCoordinator.openQuicklink(id: item.id, values: values)
            return ok(.object(["opened": .string(item.name)]))
        default:
            return fail("Unknown quicklinks action: \(action)")
        }
    }

    // MARK: - Snippets

    func handleSnippets(_ args: [String: JSONValue]) async -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list":
            let query = AgentMCPCodec.string("query", in: args) ?? ""
            let records = core.snippetsStore.browserRows(matching: query)
            return ok(.object([
                "count": .number(Double(records.count)),
                "snippets": .array(records.map(encodeSnippetRecord))
            ]))
        case "get":
            guard let id = AgentMCPCodec.string("id", in: args),
                let record = core.snippetsStore.record(id: id)
            else { return fail("Snippet not found.") }
            return ok(encodeSnippetRecord(record))
        case "create":
            guard let name = AgentMCPCodec.string("name", in: args),
                let text = AgentMCPCodec.string("text", in: args)
            else { return fail("Provide 'name' and 'text'.") }
            let rawKeyword = AgentMCPCodec.string("keyword", in: args)
            let keyword = rawKeyword?.isEmpty == true ? nil : rawKeyword
            let draft = Snippet(
                name: name, text: text, keyword: keyword,
                isEnabled: AgentMCPCodec.bool("isEnabled", in: args) ?? true,
                showsConfirmation: AgentMCPCodec.bool("showsConfirmation", in: args) ?? true,
                isPinned: AgentMCPCodec.bool("isPinned", in: args) ?? false)
            do {
                let record = try await core.snippetsStore.create(draft)
                return ok(encodeSnippetRecord(record))
            } catch {
                return fail(error.localizedDescription)
            }
        case "update":
            guard let id = AgentMCPCodec.string("id", in: args),
                var record = core.snippetsStore.record(id: id)
            else { return fail("Snippet not found.") }
            if let name = AgentMCPCodec.string("name", in: args) { record.snippet.name = name }
            if let text = AgentMCPCodec.string("text", in: args) { record.snippet.text = text }
            if args["keyword"] != nil {
                let value = AgentMCPCodec.string("keyword", in: args)
                record.snippet.keyword = value?.isEmpty == true ? nil : value
            }
            if let enabled = AgentMCPCodec.bool("isEnabled", in: args) {
                record.snippet.isEnabled = enabled
            }
            if let confirm = AgentMCPCodec.bool("showsConfirmation", in: args) {
                record.snippet.showsConfirmation = confirm
            }
            if let pinned = AgentMCPCodec.bool("isPinned", in: args) {
                record.snippet.isPinned = pinned
            }
            do {
                let saved = try await core.snippetsStore.save(record)
                return ok(encodeSnippetRecord(saved))
            } catch {
                return fail(error.localizedDescription)
            }
        case "delete":
            guard let id = AgentMCPCodec.string("id", in: args) else { return fail("Missing 'id'.") }
            do {
                try await core.snippetsStore.delete(id: id)
                return ok(.object(["deleted": .string(id)]))
            } catch {
                return fail(error.localizedDescription)
            }
        case "paste":
            guard let id = AgentMCPCodec.string("id", in: args),
                core.snippetsStore.record(id: id) != nil
            else { return fail("Snippet not found.") }
            core.snippetCoordinator.expandSnippetFromHotKey(id: id)
            return ok(.object(["pasted": .string(id)]))
        default:
            return fail("Unknown snippets action: \(action)")
        }
    }

    private func encodeSnippetRecord(_ record: StoredSnippet) -> JSONValue {
        .object([
            "id": .string(record.id),
            "entryID": .string(record.entryID),
            "name": .string(record.snippet.name),
            "text": .string(record.snippet.text),
            "keyword": record.snippet.keyword.map(JSONValue.string) ?? .null,
            "isEnabled": .bool(record.snippet.isEnabled),
            "showsConfirmation": .bool(record.snippet.showsConfirmation),
            "isPinned": .bool(record.snippet.isPinned)
        ])
    }

    // MARK: - Custom Commands

    func handleCustomCommands(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list":
            let items = core.customCommands.commands.map(AgentMCPCodec.encode)
            return ok(.object(["count": .number(Double(items.count)), "commands": .array(items)]))
        case "get":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let item = core.customCommands.command(id: id)
            else { return fail("Custom command not found.") }
            return ok(AgentMCPCodec.encode(item))
        case "create":
            guard let name = AgentMCPCodec.string("name", in: args),
                let command = AgentMCPCodec.string("command", in: args)
            else { return fail("Provide 'name' and 'command'.") }
            let draft = CustomCommand(
                name: name, command: command,
                isEnabled: AgentMCPCodec.bool("isEnabled", in: args) ?? true,
                showsInRootSearch: AgentMCPCodec.bool("showsInRootSearch", in: args) ?? true,
                loadsShellEnvironment: AgentMCPCodec.bool("loadsShellEnvironment", in: args) ?? true,
                requiresConfirmation: AgentMCPCodec.bool("requiresConfirmation", in: args) ?? false,
                showsConfirmation: AgentMCPCodec.bool("showsConfirmation", in: args) ?? true,
                showsOutput: AgentMCPCodec.bool("showsOutput", in: args) ?? false,
                workingDirectory: AgentMCPCodec.string("workingDirectory", in: args),
                iconSymbol: AgentMCPCodec.string("iconSymbol", in: args))
            do {
                let saved = try core.customCommands.add(draft)
                return ok(AgentMCPCodec.encode(saved))
            } catch {
                return fail(error.localizedDescription)
            }
        case "update":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                var item = core.customCommands.command(id: id)
            else { return fail("Custom command not found.") }
            if let name = AgentMCPCodec.string("name", in: args) { item.name = name }
            if let command = AgentMCPCodec.string("command", in: args) { item.command = command }
            if let enabled = AgentMCPCodec.bool("isEnabled", in: args) { item.isEnabled = enabled }
            if let shows = AgentMCPCodec.bool("showsInRootSearch", in: args) {
                item.showsInRootSearch = shows
            }
            if let loads = AgentMCPCodec.bool("loadsShellEnvironment", in: args) {
                item.loadsShellEnvironment = loads
            }
            if let req = AgentMCPCodec.bool("requiresConfirmation", in: args) {
                item.requiresConfirmation = req
            }
            if let confirm = AgentMCPCodec.bool("showsConfirmation", in: args) {
                item.showsConfirmation = confirm
            }
            if let output = AgentMCPCodec.bool("showsOutput", in: args) { item.showsOutput = output }
            if args["workingDirectory"] != nil {
                item.workingDirectory = AgentMCPCodec.string("workingDirectory", in: args)
            }
            if args["iconSymbol"] != nil {
                item.iconSymbol = AgentMCPCodec.string("iconSymbol", in: args)
            }
            do {
                try core.customCommands.update(item)
                return ok(AgentMCPCodec.encode(core.customCommands.command(id: id) ?? item))
            } catch {
                return fail(error.localizedDescription)
            }
        case "delete":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.customCommandCoordinator.removeCustomCommand(id: id)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "run":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                core.customCommands.command(id: id) != nil
            else { return fail("Custom command not found.") }
            var values: [String: String] = [:]
            if let raw = args["argumentValues"]?.objectValue {
                for (key, value) in raw {
                    if let text = value.stringValue { values[key] = text }
                }
            }
            core.customCommandCoordinator.runCustomCommand(id: id, values: values)
            return ok(.object(["started": .string(id.uuidString)]))
        default:
            return fail("Unknown custom_commands action: \(action)")
        }
    }

    // MARK: - Notes

    func handleNotes(_ args: [String: JSONValue]) async -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list":
            let summaries = core.notesStore.summaries.map { summary -> JSONValue in
                .object([
                    "id": .string(summary.id.rawValue),
                    "title": .string(summary.displayTitle),
                    "firstLine": summary.firstLine.map(JSONValue.string) ?? .null,
                    "modifiedAt": AgentMCPCodec.encode(summary.modifiedAt),
                    "isSelected": .bool(core.notesStore.activeID == summary.id)
                ])
            }
            return ok(.object(["count": .number(Double(summaries.count)), "notes": .array(summaries)]))
        case "get":
            let noteID = AgentMCPCodec.string("id", in: args).map(NoteID.init(rawValue:))
                ?? core.notesStore.activeID
            guard let noteID else { return fail("No note selected and no 'id' provided.") }
            guard let source = await core.notesStore.syncedSource(of: noteID) else {
                return fail("Note not found: \(noteID.rawValue)")
            }
            return ok(.object(["id": .string(noteID.rawValue), "source": .string(source)]))
        case "create":
            let source = AgentMCPCodec.string("source", in: args) ?? ""
            let created = await core.notesStore.create(source: source)
            guard created, let activeID = core.notesStore.activeID else {
                return fail("Couldn't create note.")
            }
            return ok(.object([
                "id": .string(activeID.rawValue),
                "source": .string(core.notesStore.source)
            ]))
        case "update":
            guard let source = AgentMCPCodec.string("source", in: args) else {
                return fail("Provide 'source'.")
            }
            if let rawID = AgentMCPCodec.string("id", in: args) {
                let noteID = NoteID(rawValue: rawID)
                if core.notesStore.activeID != noteID {
                    guard await core.notesStore.select(noteID) else {
                        return fail("Note not found: \(rawID)")
                    }
                }
            }
            core.notesStore.updateSource(source)
            let flushed = await core.notesStore.flush()
            return ok(.object([
                "id": .string(core.notesStore.activeID?.rawValue ?? ""),
                "saved": .bool(flushed)
            ]))
        case "rename":
            guard let rawID = AgentMCPCodec.string("id", in: args),
                let title = AgentMCPCodec.string("title", in: args)
            else { return fail("Provide 'id' and 'title'.") }
            guard let newID = await core.notesStore.rename(NoteID(rawValue: rawID), to: title) else {
                return fail("Couldn't rename note '\(rawID)'.")
            }
            return ok(.object(["id": .string(newID.rawValue)]))
        case "trash":
            guard let rawID = AgentMCPCodec.string("id", in: args) else { return fail("Missing 'id'.") }
            let trashed = await core.notesStore.trash(NoteID(rawValue: rawID))
            return trashed
                ? ok(.object(["trashed": .string(rawID)]))
                : fail("Couldn't trash note '\(rawID)'.")
        case "select":
            guard let rawID = AgentMCPCodec.string("id", in: args) else { return fail("Missing 'id'.") }
            let selected = await core.notesStore.select(NoteID(rawValue: rawID))
            return selected
                ? ok(.object(["selected": .string(rawID)]))
                : fail("Note not found: \(rawID)")
        case "show":
            if let rawID = AgentMCPCodec.string("id", in: args) {
                core.notesCoordinator.open(NoteID(rawValue: rawID))
            } else {
                core.launcherCoordinator.runCommand(.showNotes)
            }
            return ok(.object(["shown": .bool(true)]))
        case "hide":
            core.notesCoordinator.hide()
            return ok(.object(["hidden": .bool(true)]))
        default:
            return fail("Unknown notes action: \(action)")
        }
    }

    // MARK: - Window Management

    func handleWindowManagement(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list_commands":
            return ok(.object([
                "commands": .array(WindowCommand.ID.allCases.map { .string($0.rawValue) })
            ]))
        case "run_command":
            guard let raw = AgentMCPCodec.string("commandID", in: args),
                let id = WindowCommand.ID(rawValue: raw)
            else { return fail("Invalid or missing 'commandID'.") }
            core.windowCommandCoordinator.runWindowCommand(id: id)
            return ok(.object(["ran": .string(id.rawValue)]))
        case "list_sizes":
            return ok(.object([
                "sizes": .array(core.customWindowSizes.sizes.map(AgentMCPCodec.encode))
            ]))
        case "create_size":
            guard let name = AgentMCPCodec.string("name", in: args) else {
                return fail("Provide 'name'.")
            }
            let width = parseDimension(AgentMCPCodec.string("width", in: args) ?? "60%")
            let height = parseDimension(AgentMCPCodec.string("height", in: args) ?? "60%")
            guard let width, let height else {
                return fail("width/height must look like '60%' or '900pt'.")
            }
            do {
                let saved = try core.customWindowSizes.add(
                    CustomWindowSize(name: name, width: width, height: height))
                return ok(AgentMCPCodec.encode(saved))
            } catch {
                return fail(error.localizedDescription)
            }
        case "update_size":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                var size = core.customWindowSizes.size(id: id)
            else { return fail("Custom window size not found.") }
            if let name = AgentMCPCodec.string("name", in: args) { size.name = name }
            if let rawW = AgentMCPCodec.string("width", in: args) {
                guard let parsed = parseDimension(rawW) else { return fail("Invalid width '\(rawW)'.") }
                size.width = parsed
            }
            if let rawH = AgentMCPCodec.string("height", in: args) {
                guard let parsed = parseDimension(rawH) else { return fail("Invalid height '\(rawH)'.") }
                size.height = parsed
            }
            do {
                try core.customWindowSizes.update(size)
                return ok(AgentMCPCodec.encode(core.customWindowSizes.size(id: id) ?? size))
            } catch {
                return fail(error.localizedDescription)
            }
        case "delete_size":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.customWindowSizeCoordinator.removeCustomWindowSize(id: id)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "apply_size":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.windowCommandCoordinator.runCustomWindowSize(id: id)
            return ok(.object(["applied": .string(id.uuidString)]))
        case "list_layouts":
            return ok(.object([
                "layouts": .array(core.windowLayouts.layouts.map(AgentMCPCodec.encode))
            ]))
        case "create_layout":
            guard let payload = args["payload"],
                let layout = AgentMCPCodec.decode(WindowLayout.self, from: payload)
            else { return fail("Provide valid WindowLayout JSON in 'payload'.") }
            do {
                let saved = try core.windowLayouts.add(layout)
                return ok(AgentMCPCodec.encode(saved))
            } catch {
                return fail(error.localizedDescription)
            }
        case "update_layout":
            guard let payload = args["payload"],
                let layout = AgentMCPCodec.decode(WindowLayout.self, from: payload)
            else { return fail("Provide valid WindowLayout JSON in 'payload'.") }
            do {
                try core.windowLayouts.update(layout)
                return ok(AgentMCPCodec.encode(layout))
            } catch {
                return fail(error.localizedDescription)
            }
        case "delete_layout":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.windowLayoutCoordinator.deleteWindowLayout(id: id)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "run_layout":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.windowLayoutCoordinator.runWindowLayout(id: id)
            return ok(.object(["ran": .string(id.uuidString)]))
        case "list_rooms":
            return ok(.object(["rooms": .array(core.rooms.rooms.map(AgentMCPCodec.encode))]))
        case "create_room":
            guard let payload = args["payload"],
                let room = AgentMCPCodec.decode(Room.self, from: payload)
            else { return fail("Provide valid Room JSON in 'payload'.") }
            do {
                let saved = try core.rooms.add(room)
                return ok(AgentMCPCodec.encode(saved))
            } catch {
                return fail(error.localizedDescription)
            }
        case "update_room":
            guard let payload = args["payload"],
                let room = AgentMCPCodec.decode(Room.self, from: payload)
            else { return fail("Provide valid Room JSON in 'payload'.") }
            do {
                try core.rooms.update(room)
                return ok(AgentMCPCodec.encode(room))
            } catch {
                return fail(error.localizedDescription)
            }
        case "delete_room":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.roomCoordinator.removeRoom(id: id)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "enter_room":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.roomCoordinator.enterRoom(id: id)
            return ok(.object(["entered": .string(id.uuidString)]))
        default:
            return fail("Unknown window_management action: \(action)")
        }
    }

    private func parseDimension(_ raw: String) -> CustomWindowSize.Dimension? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasSuffix("%"), let value = Int(text.dropLast()) {
            return CustomWindowSize.Dimension(value, .percent)
        }
        if text.hasSuffix("pt"), let value = Int(text.dropLast(2)) {
            return CustomWindowSize.Dimension(value, .points)
        }
        if let value = Int(text) {
            return CustomWindowSize.Dimension(value, .points)
        }
        return nil
    }

    // MARK: - Folder Rules

    func handleFolderRules(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list":
            return ok(AgentMCPCodec.encode(core.folderRulesStore.library))
        case "get":
            guard let id = AgentMCPCodec.uuid("folderID", in: args),
                let folder = core.folderRulesStore.folder(id: id)
            else { return fail("Watched folder not found.") }
            return ok(AgentMCPCodec.encode(folder))
        case "create_folder":
            guard let raw = args["folder"],
                let folder = AgentMCPCodec.decode(WatchedFolder.self, from: raw)
            else { return fail("Provide valid WatchedFolder JSON in 'folder'.") }
            core.folderRulesStore.addFolder(folder)
            return ok(AgentMCPCodec.encode(folder))
        case "update_folder":
            guard let raw = args["folder"],
                let folder = AgentMCPCodec.decode(WatchedFolder.self, from: raw)
            else { return fail("Provide valid WatchedFolder JSON in 'folder'.") }
            core.folderRulesStore.updateFolder(folder)
            return ok(AgentMCPCodec.encode(folder))
        case "delete_folder":
            guard let id = AgentMCPCodec.uuid("folderID", in: args) else {
                return fail("Invalid 'folderID'.")
            }
            core.folderRulesStore.removeFolder(id: id)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "run_all":
            core.folderRulesCoordinator.runAllNow()
            return ok(.object(["ran": .string("all")]))
        case "run_folder":
            guard let id = AgentMCPCodec.uuid("folderID", in: args) else {
                return fail("Invalid 'folderID'.")
            }
            core.folderRulesCoordinator.runFolderNow(id: id)
            return ok(.object(["ranFolder": .string(id.uuidString)]))
        case "run_rule":
            guard let folderID = AgentMCPCodec.uuid("folderID", in: args),
                let ruleID = AgentMCPCodec.uuid("ruleID", in: args)
            else { return fail("Provide 'folderID' and 'ruleID'.") }
            core.folderRulesCoordinator.runRuleNow(folderID: folderID, ruleID: ruleID)
            return ok(.object(["ranRule": .string(ruleID.uuidString)]))
        case "list_activity":
            core.folderRulesStore.loadActivityIfNeeded()
            return ok(AgentMCPCodec.encode(core.folderRulesStore.activity))
        case "undo_activity":
            guard let id = AgentMCPCodec.uuid("activityID", in: args) else {
                return fail("Invalid 'activityID'.")
            }
            core.folderRulesCoordinator.undoActivity(id: id)
            return ok(.object(["undone": .string(id.uuidString)]))
        case "clear_activity":
            core.folderRulesCoordinator.clearActivity()
            return ok(.object(["cleared": .bool(true)]))
        default:
            return fail("Unknown folder_rules action: \(action)")
        }
    }

    // MARK: - Quick Actions

    func handleQuickActions(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list":
            return ok(.object([
                "enabled": .bool(core.settings.quickActionsEnabled),
                "targetLanguage": .string(core.quickActionSettings.settings.targetLanguage),
                "customActions": .array(core.customQuickActions.actions.map(AgentMCPCodec.encode))
            ]))
        case "create":
            guard let name = AgentMCPCodec.string("name", in: args),
                let prompt = AgentMCPCodec.string("prompt", in: args)
            else { return fail("Provide 'name' and 'prompt'.") }
            let draft = CustomQuickAction(
                name: name,
                iconSymbol: AgentMCPCodec.string("iconSymbol", in: args),
                instructions: prompt,
                previewsResult: AgentMCPCodec.bool("previewsResult", in: args) ?? false)
            do {
                let saved = try core.customQuickActions.add(draft)
                return ok(AgentMCPCodec.encode(saved))
            } catch {
                return fail(error.localizedDescription)
            }
        case "update":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                var item = core.customQuickActions.action(id: id)
            else { return fail("Custom quick action not found.") }
            if let name = AgentMCPCodec.string("name", in: args) { item.name = name }
            if let prompt = AgentMCPCodec.string("prompt", in: args) { item.instructions = prompt }
            if args["iconSymbol"] != nil {
                item.iconSymbol = AgentMCPCodec.string("iconSymbol", in: args)
            }
            if let previews = AgentMCPCodec.bool("previewsResult", in: args) {
                item.previewsResult = previews
            }
            do {
                try core.customQuickActions.update(item)
                return ok(AgentMCPCodec.encode(core.customQuickActions.action(id: id) ?? item))
            } catch {
                return fail(error.localizedDescription)
            }
        case "delete":
            guard let id = AgentMCPCodec.uuid("id", in: args) else { return fail("Invalid 'id'.") }
            core.quickActionCoordinator.removeCustomQuickAction(id: id)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "set_target_language":
            guard let language = AgentMCPCodec.string("targetLanguage", in: args) else {
                return fail("Provide 'targetLanguage'.")
            }
            core.quickActionSettings.settings.targetLanguage = language
            return ok(.object(["targetLanguage": .string(language)]))
        default:
            return fail("Unknown quick_actions action: \(action)")
        }
    }

    // MARK: - Clipboard

    func handleClipboard(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = AgentMCPCodec.string("action", in: args) else {
            return fail("Missing action.")
        }
        switch action {
        case "list", "search":
            let query = AgentMCPCodec.string("query", in: args) ?? ""
            let filter = parseClipboardFilter(AgentMCPCodec.string("filter", in: args))
            let limit = max(1, min(AgentMCPCodec.int("limit", in: args) ?? 50, 500))
            let matches = core.clipboardStore.search(query, filter: filter)
            let items = matches.prefix(limit).map(encodeClipboardItem)
            return ok(.object([
                "total": .number(Double(matches.count)),
                "items": .array(Array(items))
            ]))
        case "get":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let item = core.clipboardStore.item(id: id)
            else { return fail("Clipboard item not found.") }
            return ok(encodeClipboardItem(item))
        case "add_text":
            guard let text = AgentMCPCodec.string("text", in: args), !text.isEmpty else {
                return fail("Provide non-empty 'text'.")
            }
            core.clipboardStore.addText(text, sourceBundleID: Bundle.main.bundleIdentifier)
            return ok(.object(["added": .bool(true)]))
        case "copy":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let item = core.clipboardStore.item(id: id)
            else { return fail("Clipboard item not found.") }
            core.clipboardCoordinator.copyToClipboard(item)
            return ok(.object(["copied": .string(id.uuidString)]))
        case "toggle_pin":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let item = core.clipboardStore.item(id: id)
            else { return fail("Clipboard item not found.") }
            core.clipboardStore.togglePinned(item)
            let pinned = core.clipboardStore.item(id: id)?.isPinned ?? false
            return ok(.object(["id": .string(id.uuidString), "isPinned": .bool(pinned)]))
        case "delete":
            guard let id = AgentMCPCodec.uuid("id", in: args),
                let item = core.clipboardStore.item(id: id)
            else { return fail("Clipboard item not found.") }
            core.clipboardStore.remove(item)
            return ok(.object(["deleted": .string(id.uuidString)]))
        case "clear":
            core.clipboardCoordinator.clearHistory()
            return ok(.object(["cleared": .bool(true)]))
        default:
            return fail("Unknown clipboard action: \(action)")
        }
    }

    private func parseClipboardFilter(_ raw: String?) -> ClipboardFilter {
        switch raw {
        case "text": .text
        case "image": .image
        case "file": .file
        case "color": .color
        case "link": .link
        case "email": .email
        default: .all
        }
    }

    private func encodeClipboardItem(_ item: ClipboardItem) -> JSONValue {
        var obj: [String: JSONValue] = [
            "id": .string(item.id.uuidString),
            "kind": .string(item.kind.rawValue),
            "isPinned": .bool(item.isPinned),
            "createdAt": AgentMCPCodec.encode(item.createdAt)
        ]
        if let text = item.text { obj["text"] = .string(text) }
        if let source = item.sourceBundleID { obj["sourceBundleID"] = .string(source) }
        if let imagePath = item.imagePath { obj["imagePath"] = .string(imagePath) }
        return .object(obj)
    }
}
