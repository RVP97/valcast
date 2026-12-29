import Foundation

/// A part of Valcast run as this executable with its identity, so only Valcast's code runs as one.
nonisolated enum ProcessRole: String, Sendable {
    case main
    case settings
    case mcp
    case ctl
    case agentHook = "agent-hook"

    static let current: ProcessRole = {
        let args = Array(CommandLine.arguments.dropFirst())
        if let explicit = args.lazy.compactMap({
            $0.hasPrefix(prefix) ? ProcessRole(rawValue: String($0.dropFirst(prefix.count))) : nil
        }).first {
            return explicit
        }
        if args.first == Self.ctl.rawValue { return .ctl }
        return .main
    }()

    var argument: String { Self.prefix + rawValue }

    private static let prefix = "--role="
}
