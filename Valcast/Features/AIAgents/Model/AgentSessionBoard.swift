import Foundation

struct AgentSessionKey: Hashable, Sendable {
    let agent: AgentKind
    let sessionID: String
}

/// Why a session is waiting on the user.
enum AgentAttention: Equatable, Sendable {
    /// A tool permission the notch can answer.
    case permission
    /// A question, plan or prompt Claude Code raised that only the terminal can answer.
    case terminal(message: String?)
}

enum AgentSessionPhase: Equatable, Sendable {
    case idle
    case working
    case needsYou(AgentAttention)
    case done
    /// An API error ended the turn; the message is the error line Claude Code showed.
    case failed(message: String?)
}

/// A permission prompt waiting in the notch until the user answers or its window closes.
struct AgentPermissionPrompt: Identifiable, Equatable, Sendable {
    let id: UUID
    let session: AgentSessionKey
    let summary: AgentToolSummary
    let canAlwaysAllow: Bool
    let deadline: Date
}

struct AgentSession: Identifiable, Equatable, Sendable {
    let key: AgentSessionKey
    var cwd: String?
    var phase: AgentSessionPhase = .idle
    var currentFile: String?
    var turnStartedAt: Date?
    var lastEventAt: Date
    var ancestry: [Int32] = []
    var termProgram: String?
    var host: AgentHost = .terminal

    var id: AgentSessionKey { key }

    /// The folder's own name; a session started in the home folder reads as `~`.
    func projectName(home: String) -> String {
        guard let cwd, !cwd.isEmpty else { return key.agent.displayName }
        let trimmed = cwd.hasSuffix("/") && cwd.count > 1 ? String(cwd.dropLast()) : cwd
        if trimmed == home { return "~" }
        return (trimmed as NSString).lastPathComponent
    }
}

/// Sessions by what they are doing, with when the next recent turn stops counting as recent.
struct AgentBoardTally: Equatable, Sendable {
    var sessions = 0
    var needsYou = 0
    var working = 0
    var recentlyDone = 0
    var recentlyFailed = 0
    var changesAt: Date?
}

/// A finished turn, ready for the notch's completion banner.
struct AgentCompletion: Equatable, Sendable {
    let session: AgentSessionKey
    let cwd: String?
    let duration: TimeInterval?
}

/// Every live agent session and the one prompt at a time the notch can ask about.
struct AgentSessionBoard: Equatable, Sendable {
    private(set) var sessions: [AgentSessionKey: AgentSession] = [:]
    private(set) var prompts: [AgentPermissionPrompt] = []

    static let doneLifetime: TimeInterval = 60 * 60
    static let staleLifetime: TimeInterval = 12 * 60 * 60

    enum Outcome: Equatable, Sendable {
        case updated
        /// Hold the hook open until the user answers this prompt or its deadline passes.
        case awaitDecision(AgentPermissionPrompt)
        case finished(AgentCompletion)
        case ignored
    }

    /// Newest activity first, with sessions that need the user above the rest.
    var orderedSessions: [AgentSession] {
        sessions.values.sorted { lhs, rhs in
            let lhsUrgent = lhs.isNeedingYou
            let rhsUrgent = rhs.isNeedingYou
            if lhsUrgent != rhsUrgent { return lhsUrgent }
            if lhs.lastEventAt != rhs.lastEventAt { return lhs.lastEventAt > rhs.lastEventAt }
            return lhs.key.sessionID < rhs.key.sessionID
        }
    }

    var activePrompt: AgentPermissionPrompt? { prompts.first }
    var needsYouCount: Int { sessions.values.filter(\.isNeedingYou).count }
    var workingCount: Int { sessions.values.filter { $0.phase == .working }.count }

    /// How long a finished or failed turn still counts as news for the notch's face.
    static let recentDoneWindow: TimeInterval = 30
    static let recentFailureWindow: TimeInterval = 5 * 60

    func tally(now: Date) -> AgentBoardTally {
        var tally = AgentBoardTally(sessions: sessions.count)
        for session in sessions.values {
            switch session.phase {
            case .needsYou: tally.needsYou += 1
            case .working: tally.working += 1
            case .idle: break
            case .done:
                guard let expiry = Self.expiry(session, window: Self.recentDoneWindow, now: now) else { break }
                tally.recentlyDone += 1
                tally.changesAt = min(tally.changesAt ?? expiry, expiry)
            case .failed:
                guard let expiry = Self.expiry(session, window: Self.recentFailureWindow, now: now)
                else { break }
                tally.recentlyFailed += 1
                tally.changesAt = min(tally.changesAt ?? expiry, expiry)
            }
        }
        return tally
    }

    private static func expiry(_ session: AgentSession, window: TimeInterval, now: Date) -> Date? {
        let expiry = session.lastEventAt.addingTimeInterval(window)
        return expiry > now ? expiry : nil
    }

    mutating func apply(
        _ event: AgentHookEvent, ancestry: [Int32], termProgram: String?, host: AgentHost = .terminal,
        now: Date, promptID: UUID = UUID(),
        decisionWindow: TimeInterval = AgentHookWire.decisionWindow
    ) -> Outcome {
        prune(now: now)
        let key = AgentSessionKey(agent: event.agent, sessionID: event.sessionID)
        if event.kind == .sessionEnd {
            sessions[key] = nil
            prompts.removeAll { $0.session == key }
            return .updated
        }
        var session = sessions[key] ?? AgentSession(key: key, cwd: event.cwd, lastEventAt: now)
        session.lastEventAt = now
        if let cwd = event.cwd, !cwd.isEmpty { session.cwd = cwd }
        if !ancestry.isEmpty { session.ancestry = ancestry }
        if let termProgram { session.termProgram = termProgram }
        session.host = host
        defer { sessions[key] = session }

        switch event.kind {
        case .sessionStart:
            if session.phase != .working { session.phase = .idle }
            return .updated
        case .userPromptSubmit:
            prompts.removeAll { $0.session == key }
            session.phase = .working
            session.turnStartedAt = now
            session.currentFile = nil
            return .updated
        case .preToolUse:
            prompts.removeAll { $0.session == key }
            session.phase = .working
            if session.turnStartedAt == nil { session.turnStartedAt = now }
            if let tool = event.toolName {
                let summary = AgentToolSummary(toolName: tool, input: event.toolInput)
                if let path = summary.filePath { session.currentFile = path }
            }
            return .updated
        case .permissionRequest:
            if session.turnStartedAt == nil { session.turnStartedAt = now }
            let summary = AgentToolSummary(toolName: event.toolName ?? "", input: event.toolInput)
            guard summary.interaction == .permission, !summary.toolName.isEmpty, !host.ownsApprovals
            else {
                session.phase = .needsYou(.terminal(message: nil))
                return .updated
            }
            prompts.removeAll { $0.session == key }
            let prompt = AgentPermissionPrompt(
                id: promptID, session: key, summary: summary,
                canAlwaysAllow: AgentHookWire.preferredSuggestion(in: event.permissionSuggestions)
                    != nil,
                deadline: now.addingTimeInterval(decisionWindow))
            prompts.append(prompt)
            session.phase = .needsYou(.permission)
            return .awaitDecision(prompt)
        case .notification(let type):
            guard Self.attentionTypes.contains(type ?? ""), !session.hasPendingPrompt(in: prompts)
            else { return .ignored }
            session.phase = .needsYou(.terminal(message: event.message))
            return .updated
        case .stop, .turnComplete:
            prompts.removeAll { $0.session == key }
            let duration = session.turnStartedAt.map { now.timeIntervalSince($0) }
            session.phase = .done
            session.turnStartedAt = nil
            return .finished(AgentCompletion(session: key, cwd: session.cwd, duration: duration))
        case .stopFailure:
            prompts.removeAll { $0.session == key }
            session.phase = .failed(message: event.message)
            session.turnStartedAt = nil
            return .updated
        case .sessionEnd:
            return .updated
        }
    }

    /// An answer puts the session back to work; a lapsed prompt leaves it to the terminal's own.
    @discardableResult
    mutating func resolvePrompt(id: UUID, decided: Bool, now: Date) -> AgentPermissionPrompt? {
        guard let index = prompts.firstIndex(where: { $0.id == id }) else { return nil }
        let prompt = prompts.remove(at: index)
        if decided, var session = sessions[prompt.session] {
            session.phase = .working
            session.lastEventAt = now
            sessions[prompt.session] = session
        } else if var session = sessions[prompt.session] {
            session.phase = .needsYou(.terminal(message: nil))
            sessions[prompt.session] = session
        }
        return prompt
    }

    mutating func remove(_ key: AgentSessionKey) {
        sessions[key] = nil
        prompts.removeAll { $0.session == key }
    }

    mutating func prune(now: Date) {
        sessions = sessions.filter { _, session in
            let age = now.timeIntervalSince(session.lastEventAt)
            let lifetime = session.isSettled ? Self.doneLifetime : Self.staleLifetime
            return age < lifetime || session.hasPendingPrompt(in: prompts)
        }
    }

    /// Notification types that mean Claude Code is blocked on the user, from the hooks reference.
    private static let attentionTypes: Set<String> = ["permission_prompt", "elicitation_dialog"]
}

extension AgentSession {
    var isSettled: Bool {
        switch phase {
        case .done, .failed: true
        case .idle, .working, .needsYou: false
        }
    }

    var isNeedingYou: Bool {
        if case .needsYou = phase { return true }
        return false
    }

    func hasPendingPrompt(in prompts: [AgentPermissionPrompt]) -> Bool {
        prompts.contains { $0.session == key }
    }
}

/// `git diff --shortstat`'s one line, read as the lines the working tree has changed.
struct AgentDiffStat: Equatable, Sendable {
    let insertions: Int
    let deletions: Int

    static func parse(shortstat: String) -> AgentDiffStat? {
        let text = shortstat.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains("changed") else { return text.isEmpty ? .init(insertions: 0, deletions: 0) : nil }
        var insertions = 0
        var deletions = 0
        for clause in text.split(separator: ",") {
            let words = clause.split(separator: " ")
            guard let count = words.first.flatMap({ Int($0) }) else { return nil }
            if clause.contains("insertion") { insertions = count }
            if clause.contains("deletion") { deletions = count }
        }
        return AgentDiffStat(insertions: insertions, deletions: deletions)
    }
}

/// Maps `TERM_PROGRAM` to the terminal app that sets it, for when the parent chain finds none.
enum AgentTerminalHint {
    static func bundleIdentifier(termProgram: String?) -> String? {
        switch termProgram {
        case "Apple_Terminal": "com.apple.Terminal"
        case "iTerm.app": "com.googlecode.iterm2"
        case "ghostty": "com.mitchellh.ghostty"
        case "WezTerm": "com.github.wez.wezterm"
        case "WarpTerminal": "dev.warp.Warp-Stable"
        case "vscode": "com.microsoft.VSCode"
        default: nil
        }
    }
}
