import Foundation

/// Whether an agent's config already runs Valcast's hook, judged by the role argument it carries.
enum AgentHookInstallStatus: Equatable, Sendable {
    case notInstalled
    case installed
    /// Ours is there but points elsewhere, as after the app moved; installing again repairs it.
    case outdated
    /// Codex runs one `notify` program and the user's own is already set.
    case conflict
    case unreadable
}

/// The relay's argument; `ProcessRole.agentHook` spells the same flag, as `AIAgentsTests` checks.
enum AgentHookCommand {
    static let roleArgument = "--role=agent-hook"

    static func arguments(for agent: AgentKind) -> [String] {
        [roleArgument, "--agent=" + agent.rawValue]
    }

    /// One shell line: Claude Code runs a hook's `command` through `sh -c`.
    static func shellLine(executablePath: String, agent: AgentKind) -> String {
        ([shellQuoted(executablePath)] + arguments(for: agent)).joined(separator: " ")
    }

    static func shellQuoted(_ value: String) -> String {
        let safe = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+=:,@")
        if !value.isEmpty, value.allSatisfy(safe.contains) { return value }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func isOurs(_ command: String) -> Bool {
        command.contains(roleArgument)
    }
}

/// Merges Valcast's entries into `~/.claude/settings.json` and takes exactly those back out.
enum ClaudeHookSettingsEngine {
    struct Hook: Equatable, Sendable {
        let event: String
        /// Tool events match every tool; the rest take no matcher.
        let matcher: String?
    }

    static let hooks: [Hook] = [
        Hook(event: "SessionStart", matcher: nil),
        Hook(event: "UserPromptSubmit", matcher: nil),
        Hook(event: "PreToolUse", matcher: "*"),
        Hook(event: "PermissionRequest", matcher: "*"),
        Hook(event: "Notification", matcher: nil),
        Hook(event: "Stop", matcher: nil),
        Hook(event: "StopFailure", matcher: nil),
        Hook(event: "SessionEnd", matcher: nil)
    ]

    struct Plan: Equatable, Sendable {
        let updated: AgentJSON
        /// Hook events whose Valcast entry this plan adds, replaces or removes, in file order.
        let changedEvents: [String]

        var isNoChange: Bool { changedEvents.isEmpty }
    }

    enum Failure: Error, Equatable {
        case notAnObject
        case hooksNotAnObject
    }

    /// Empty or whitespace-only text reads as an empty file; anything else must be a JSON object.
    static func parse(_ data: Data?) throws(AgentJSON.ParseError) -> AgentJSON {
        guard let data, data.contains(where: { ![0x20, 0x09, 0x0A, 0x0D].contains($0) }) else {
            return .object([])
        }
        return try AgentJSON.parse(data)
    }

    static func render(_ root: AgentJSON) -> Data {
        Data((root.pretty() + "\n").utf8)
    }

    static func status(of root: AgentJSON, command: String) -> AgentHookInstallStatus {
        guard let hooksObject = root["hooks"], hooksObject.members != nil else {
            return root.members == nil ? .unreadable : .notInstalled
        }
        var exact = 0
        var anyOurs = false
        for hook in hooks {
            let groups = hooksObject[hook.event]?.items ?? []
            if groups.contains(group(for: hook, command: command)) { exact += 1 }
            if groups.contains(where: containsOurs) { anyOurs = true }
        }
        if exact == hooks.count { return .installed }
        let strayEvents = (hooksObject.members ?? []).contains { member in
            (member.value.items ?? []).contains(where: containsOurs)
        }
        return anyOurs || strayEvents ? .outdated : .notInstalled
    }

    static func install(into root: AgentJSON, command: String) throws(Failure) -> Plan {
        guard root.members != nil else { throw .notAnObject }
        let hooksObject = root["hooks"] ?? .object([])
        guard hooksObject.members != nil else { throw .hooksNotAnObject }
        var updatedHooks = hooksObject
        var changed: [String] = []
        for hook in hooks {
            let existing = hooksObject[hook.event]?.items ?? []
            let ours = group(for: hook, command: command)
            let oursCount = existing.filter(containsOurs).count
            if oursCount == 1, existing.contains(ours) { continue }
            let kept = strippingOurs(existing)
            updatedHooks = updatedHooks.setting(hook.event, to: .array(kept + [ours]))
            changed.append(hook.event)
        }
        guard !changed.isEmpty else { return Plan(updated: root, changedEvents: []) }
        return Plan(updated: root.setting("hooks", to: updatedHooks), changedEvents: changed)
    }

    /// Takes out every Valcast handler and only the containers that removing it emptied.
    static func remove(from root: AgentJSON) throws(Failure) -> Plan {
        guard root.members != nil else { throw .notAnObject }
        guard let hooksObject = root["hooks"] else { return Plan(updated: root, changedEvents: []) }
        guard let members = hooksObject.members else { throw .hooksNotAnObject }
        var updatedHooks = hooksObject
        var changed: [String] = []
        for member in members {
            guard let groups = member.value.items, groups.contains(where: containsOurs) else {
                continue
            }
            let kept = strippingOurs(groups)
            updatedHooks = updatedHooks.setting(member.key, to: kept.isEmpty ? nil : .array(kept))
            changed.append(member.key)
        }
        guard !changed.isEmpty else { return Plan(updated: root, changedEvents: []) }
        let emptied = updatedHooks.members?.isEmpty == true
        return Plan(
            updated: root.setting("hooks", to: emptied ? nil : updatedHooks), changedEvents: changed)
    }

    static func group(for hook: Hook, command: String) -> AgentJSON {
        var members: [AgentJSON.Member] = []
        if let matcher = hook.matcher { members.append(.init(key: "matcher", value: .string(matcher))) }
        let handler: AgentJSON = .object([
            .init(key: "type", value: .string("command")),
            .init(key: "command", value: .string(command)),
            .init(key: "timeout", value: .int(AgentHookWire.hookTimeoutSeconds))
        ])
        members.append(.init(key: "hooks", value: .array([handler])))
        return .object(members)
    }

    private static func isOurHandler(_ handler: AgentJSON) -> Bool {
        handler["command"]?.string.map(AgentHookCommand.isOurs) ?? false
    }

    private static func containsOurs(_ group: AgentJSON) -> Bool {
        (group["hooks"]?.items ?? []).contains(where: isOurHandler)
    }

    /// A group keeps its other handlers; one left with none existed only for ours, so it goes.
    private static func strippingOurs(_ groups: [AgentJSON]) -> [AgentJSON] {
        groups.compactMap { group in
            guard containsOurs(group), let handlers = group["hooks"]?.items else { return group }
            let kept = handlers.filter { !isOurHandler($0) }
            return kept.isEmpty ? nil : group.setting("hooks", to: .array(kept))
        }
    }
}

/// Sets and clears Codex's top-level `notify` line in `~/.codex/config.toml`, as plain text.
enum CodexNotifyConfigEngine {
    enum Failure: Error, Equatable {
        /// The user already runs their own `notify` program, and Codex takes only one.
        case foreignNotify
    }

    static func line(executablePath: String) -> String {
        let items = ([executablePath] + AgentHookCommand.arguments(for: .codex)).map(tomlQuoted)
        return "notify = [" + items.joined(separator: ", ") + "]"
    }

    static func status(of text: String, executablePath: String) -> AgentHookInstallStatus {
        let found = topLevelNotifyLines(in: text)
        guard !found.isEmpty else { return .notInstalled }
        let lines = text.components(separatedBy: "\n")
        let ours = found.filter { AgentHookCommand.isOurs(lines[$0]) }
        if ours.count < found.count { return .conflict }
        let wanted = line(executablePath: executablePath)
        return ours.count == 1 && lines[ours[0]].trimmingCharacters(in: .whitespaces) == wanted
            ? .installed : .outdated
    }

    /// The new line goes first: a TOML key after a `[table]` header would belong to that table.
    static func install(into text: String, executablePath: String) throws(Failure) -> String {
        switch status(of: text, executablePath: executablePath) {
        case .installed: return text
        case .conflict: throw .foreignNotify
        default: break
        }
        let stripped = remove(from: text)
        let wanted = line(executablePath: executablePath)
        return stripped.isEmpty ? wanted + "\n" : wanted + "\n" + stripped
    }

    static func remove(from text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        let ours = topLevelNotifyLines(in: text).filter { AgentHookCommand.isOurs(lines[$0]) }
        for index in ours.reversed() { lines.remove(at: index) }
        return lines.joined(separator: "\n")
    }

    private static func topLevelNotifyLines(in text: String) -> [Int] {
        var found: [Int] = []
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { break }
            guard trimmed.hasPrefix("notify") else { continue }
            let rest = trimmed.dropFirst("notify".count).drop { $0 == " " || $0 == "\t" }
            if rest.first == "=" { found.append(index) }
        }
        return found
    }

    private static func tomlQuoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
