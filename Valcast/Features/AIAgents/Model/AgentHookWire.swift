import Foundation

/// The user's answer to a permission prompt shown in the notch.
enum AgentPermissionDecision: String, Equatable, Sendable {
    case allow
    case deny
    case alwaysAllow
}

/// The one-line frames the hook relay and the main app exchange over the agent-hooks socket.
enum AgentHookWire {
    static let version = 1
    /// Longest the relay holds a permission prompt before Claude Code shows its own.
    static let decisionWindow: TimeInterval = 40
    /// Claude Code's own kill switch for the hook, past the relay's window so ours always wins.
    static let hookTimeoutSeconds = 60
    static let maxPayloadBytes = 4 << 20

    struct Envelope: Equatable, Sendable {
        let agent: AgentKind
        /// The hook's ancestors, nearest first, so the app can find the terminal that owns it.
        let ancestry: [Int32]
        let termProgram: String?
        let payload: AgentJSON
        var host: AgentHost = .terminal
    }

    static func encode(_ envelope: Envelope) -> Data {
        var members: [AgentJSON.Member] = [
            .init(key: "v", value: .int(version)),
            .init(key: "agent", value: .string(envelope.agent.rawValue)),
            .init(key: "ancestry", value: .array(envelope.ancestry.map { .int(Int($0)) }))
        ]
        if let term = envelope.termProgram { members.append(.init(key: "term", value: .string(term))) }
        if let host = envelope.host.wireName { members.append(.init(key: "host", value: .string(host))) }
        if let thread = envelope.host.threadID {
            members.append(.init(key: "thread", value: .string(thread)))
        }
        members.append(.init(key: "payload", value: envelope.payload))
        return Data((AgentJSON.object(members).compact() + "\n").utf8)
    }

    static func decodeEnvelope(_ line: Data) -> Envelope? {
        guard let root = try? AgentJSON.parse(line),
            root["v"] == .int(version),
            let agent = root["agent"]?.string.flatMap(AgentKind.init(rawValue:)),
            let payload = root["payload"]
        else { return nil }
        let ancestry = (root["ancestry"]?.items ?? []).compactMap { item -> Int32? in
            guard case .number(let literal) = item else { return nil }
            return Int32(literal)
        }
        return Envelope(
            agent: agent, ancestry: ancestry, termProgram: root["term"]?.string, payload: payload,
            host: AgentHost.decode(wireName: root["host"]?.string, threadID: root["thread"]?.string))
    }

    /// `nil` tells the relay to print nothing, which leaves Claude Code's own prompt in charge.
    static func encodeReply(_ decision: AgentPermissionDecision?) -> Data {
        let body: AgentJSON =
            if let decision {
                .object([.init(key: "decision", value: .string(decision.rawValue))])
            } else {
                .object([])
            }
        return Data((body.compact() + "\n").utf8)
    }

    static func decodeReply(_ line: Data) -> AgentPermissionDecision? {
        guard let root = try? AgentJSON.parse(line) else { return nil }
        return root["decision"]?.string.flatMap(AgentPermissionDecision.init(rawValue:))
    }

    /// The PermissionRequest hook's stdout, as documented under `hookSpecificOutput.decision`.
    static func claudePermissionOutput(
        _ decision: AgentPermissionDecision, suggestions: [AgentJSON]
    ) -> String {
        var verdict: [AgentJSON.Member]
        switch decision {
        case .allow:
            verdict = [.init(key: "behavior", value: .string("allow"))]
        case .alwaysAllow:
            verdict = [.init(key: "behavior", value: .string("allow"))]
            if let suggestion = preferredSuggestion(in: suggestions) {
                verdict.append(.init(key: "updatedPermissions", value: .array([suggestion])))
            }
        case .deny:
            verdict = [
                .init(key: "behavior", value: .string("deny")),
                .init(key: "message", value: .string("The user denied this tool call from Valcast."))
            ]
        }
        let output: AgentJSON = .object([
            .init(
                key: "hookSpecificOutput",
                value: .object([
                    .init(key: "hookEventName", value: .string("PermissionRequest")),
                    .init(key: "decision", value: .object(verdict))
                ]))
        ])
        return output.compact()
    }

    /// Only an allow suggestion stops the asking; a rule beats a mode change, being narrower.
    static func preferredSuggestion(in suggestions: [AgentJSON]) -> AgentJSON? {
        suggestions.first { $0["behavior"]?.string == "allow" && $0["type"]?.string == "addRules" }
            ?? suggestions.first { $0["behavior"]?.string == "allow" }
    }
}
