import Foundation

/// The app an agent session runs inside, read from the environment its hooks inherit.
enum AgentHost: Equatable, Sendable {
    case terminal
    /// T3 Code runs Claude Code and Codex itself; `threadID` names its thread when it says so.
    case t3Code(threadID: String?)

    static let t3CodeBundleIdentifier = "com.t3tools.t3code"

    static func detect(environment: [String: String]) -> AgentHost {
        let threadID = environment["T3CODE_THREAD_ID"].flatMap { $0.isEmpty ? nil : $0 }
        if threadID != nil || environment["T3CODE_CLI_PATH"] != nil { return .t3Code(threadID: threadID) }
        return .terminal
    }

    /// T3 Code shows its own approval card, so holding the hook would only delay that one.
    var ownsApprovals: Bool {
        if case .t3Code = self { return true }
        return false
    }

    var bundleIdentifier: String? {
        if case .t3Code = self { return Self.t3CodeBundleIdentifier }
        return nil
    }

    var wireName: String? {
        if case .t3Code = self { return "t3code" }
        return nil
    }

    static func decode(wireName: String?, threadID: String?) -> AgentHost {
        wireName == "t3code" ? .t3Code(threadID: threadID) : .terminal
    }

    var threadID: String? {
        if case .t3Code(let threadID) = self { return threadID }
        return nil
    }
}
