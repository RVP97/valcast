import Foundation

/// Which coding agent a hook came from; the raw value is the relay's `--agent=` argument.
enum AgentKind: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case claude
    case codex

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }
}

/// One hook invocation, decoded from the JSON Claude Code writes to the hook's stdin.
struct AgentHookEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case sessionStart
        case userPromptSubmit
        case preToolUse
        case permissionRequest
        case notification(type: String?)
        case stop
        /// A turn an API error ended; Claude Code sends it instead of `Stop`.
        case stopFailure
        case sessionEnd
        /// Codex's `notify` program, which fires only when a turn completes.
        case turnComplete
    }

    let agent: AgentKind
    let kind: Kind
    let sessionID: String
    let cwd: String?
    let toolName: String?
    let toolInput: AgentJSON?
    let message: String?
    /// Echoed back verbatim as `updatedPermissions`, the documented way to stop asking.
    let permissionSuggestions: [AgentJSON]

    /// Claude Code's stdin payload; nil when it names no session or an event we never install.
    static func claude(_ payload: AgentJSON) -> AgentHookEvent? {
        guard let sessionID = payload["session_id"]?.string, !sessionID.isEmpty,
            let name = payload["hook_event_name"]?.string
        else { return nil }
        let kind: Kind
        switch name {
        case "SessionStart": kind = .sessionStart
        case "UserPromptSubmit": kind = .userPromptSubmit
        case "PreToolUse": kind = .preToolUse
        case "PermissionRequest": kind = .permissionRequest
        case "Notification": kind = .notification(type: payload["notification_type"]?.string)
        case "Stop": kind = .stop
        case "StopFailure": kind = .stopFailure
        case "SessionEnd": kind = .sessionEnd
        default: return nil
        }
        return AgentHookEvent(
            agent: .claude,
            kind: kind,
            sessionID: sessionID,
            cwd: payload["cwd"]?.string,
            toolName: payload["tool_name"]?.string,
            toolInput: payload["tool_input"],
            message: kind == .stopFailure
                ? payload["last_assistant_message"]?.string ?? payload["error"]?.string
                : payload["message"]?.string,
            permissionSuggestions: payload["permission_suggestions"]?.items ?? [])
    }

    /// Codex's `notify` argument: only `agent-turn-complete` exists, keyed by `thread-id`.
    static func codex(_ payload: AgentJSON) -> AgentHookEvent? {
        guard payload["type"]?.string == "agent-turn-complete",
            let threadID = payload["thread-id"]?.string, !threadID.isEmpty
        else { return nil }
        return AgentHookEvent(
            agent: .codex,
            kind: .turnComplete,
            sessionID: threadID,
            cwd: payload["cwd"]?.string,
            toolName: nil,
            toolInput: nil,
            message: payload["last-assistant-message"]?.string,
            permissionSuggestions: [])
    }

    static func decode(agent: AgentKind, payload: AgentJSON) -> AgentHookEvent? {
        switch agent {
        case .claude: claude(payload)
        case .codex: codex(payload)
        }
    }

    /// Only a tool permission can be answered from the notch; everything else is fire-and-forget.
    var awaitsDecision: Bool { kind == .permissionRequest }
}

/// What a permission prompt is about, reduced to a line the notch can show.
struct AgentToolSummary: Equatable, Sendable {
    /// The prompt's tool can only be answered in the terminal: hooks document no way to reply.
    enum Interaction: Equatable, Sendable {
        case permission
        case question
        case planApproval
    }

    let toolName: String
    let detail: String?
    /// The file the tool touches, for the Agents page's "editing" line.
    let filePath: String?
    let interaction: Interaction

    private static let fileTools: Set<String> = ["Edit", "MultiEdit", "Write", "Read", "NotebookEdit"]

    init(toolName: String, input: AgentJSON?) {
        self.toolName = toolName
        let path = input?["file_path"]?.string ?? input?["notebook_path"]?.string
        filePath = Self.fileTools.contains(toolName) ? path : nil
        switch toolName {
        case "AskUserQuestion": interaction = .question
        case "ExitPlanMode": interaction = .planApproval
        default: interaction = .permission
        }
        detail = Self.detail(toolName: toolName, input: input, path: path)
    }

    private static func detail(toolName: String, input: AgentJSON?, path: String?) -> String? {
        let raw: String? =
            switch toolName {
            case "Bash": input?["command"]?.string
            case "WebFetch": input?["url"]?.string
            case "WebSearch": input?["query"]?.string
            case "Grep", "Glob": input?["pattern"]?.string
            case "Task", "Agent": input?["description"]?.string
            default: path ?? firstString(in: input)
            }
        guard let raw else { return nil }
        let line = raw.split(whereSeparator: \.isNewline).first.map(String.init) ?? raw
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.count > 160 ? String(trimmed.prefix(159)) + "…" : trimmed
    }

    private static func firstString(in input: AgentJSON?) -> String? {
        input?.members?.lazy.compactMap(\.value.string).first
    }

    /// `mcp__server__tool` reads as `server · tool`; built-in tools keep their own name.
    var displayToolName: String {
        let parts = toolName.components(separatedBy: "__")
        guard parts.count >= 3, parts[0] == "mcp" else { return toolName }
        return parts[1] + " · " + parts[2...].joined(separator: "__")
    }
}
