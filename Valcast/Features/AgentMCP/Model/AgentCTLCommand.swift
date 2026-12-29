import Foundation

/// Pure argument parser and JSON-RPC adapter for `valcast ctl` (`--role=ctl`).
enum AgentCTLCommand: Equatable, Sendable {
    enum RunTarget: Equatable, Sendable {
        case query(String, kind: String?)
        case commandID(String)
        case systemActionID(String)
        case settingsTab(String)
        case bundleID(String)
        case deepLink(String)
        case entryID(String)
    }

    case help
    case search(query: String, kind: String?, limit: Int?, autoLaunch: Bool)
    case run(target: RunTarget, autoLaunch: Bool)
    case status(autoLaunch: Bool)
    case commands(autoLaunch: Bool)

    enum ParseResult: Equatable, Sendable {
        case command(AgentCTLCommand)
        case error(String)
    }

    enum ResponseResult: Equatable, Sendable {
        case ok(String)
        case error(String)
    }

    static let usage = """
        Usage:
          valcast ctl search <query> [--kind <kind>] [--limit <n>] [--launch]
          valcast ctl run <query> [--kind <kind>] [--launch]
          valcast ctl run --command <id> | --action <id> | --settings <tab> [--launch]
          valcast ctl run --app <bundleID> | --deeplink <url> | --entry <entryID> [--launch]
          valcast ctl status [--launch]
          valcast ctl commands [--launch]
        """

    var autoLaunch: Bool {
        switch self {
        case .help: false
        case .search(_, _, _, let launch), .run(_, let launch), .status(let launch),
            .commands(let launch):
            launch
        }
    }

    static func parse(_ rawArguments: [String]) -> ParseResult {
        var tokens = Array(rawArguments.dropFirst())
        tokens.removeAll { $0 == "--role=ctl" }
        if tokens.first == "ctl" { tokens.removeFirst() }
        guard let subcommand = tokens.first else { return .command(.help) }
        if subcommand == "help" || subcommand == "--help" || subcommand == "-h" {
            return .command(.help)
        }
        let rest = Array(tokens.dropFirst())
        switch subcommand {
        case "search": return parseSearch(rest)
        case "run": return parseRun(rest)
        case "status": return parseFlagOnly(rest) { .status(autoLaunch: $0) }
        case "commands": return parseFlagOnly(rest) { .commands(autoLaunch: $0) }
        default:
            return .error("Unknown subcommand '\(subcommand)'. Run 'valcast ctl help' for usage.")
        }
    }

    func jsonRPCRequest() -> Data? {
        let object: [String: Any]
        switch self {
        case .help:
            return nil
        case .search(let query, let kind, let limit, _):
            var args: [String: Any] = ["action": "search", "query": query]
            if let kind { args["kind"] = kind }
            if let limit { args["limit"] = limit }
            object = [
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": ["name": "valcast_launcher_items", "arguments": args]
            ]
        case .run(let target, _):
            var args: [String: Any] = [:]
            switch target {
            case .query(let query, let kind):
                args["query"] = query
                if let kind { args["kind"] = kind }
            case .commandID(let id): args["commandID"] = id
            case .systemActionID(let id): args["systemActionID"] = id
            case .settingsTab(let tab): args["settingsTab"] = tab
            case .bundleID(let id): args["bundleID"] = id
            case .deepLink(let url): args["deepLink"] = url
            case .entryID(let id): args["entryID"] = id
            }
            object = [
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": ["name": "valcast_run_command", "arguments": args]
            ]
        case .status:
            object = [
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": ["name": "valcast_get_status", "arguments": [:]]
            ]
        case .commands:
            object = [
                "jsonrpc": "2.0", "id": 1, "method": "resources/read",
                "params": ["uri": "valcast://commands"]
            ]
        }
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        data.append(0x0A)
        return data
    }

    static func unwrapResponse(_ data: Data) -> ResponseResult {
        guard let root = JSONValue(data: data)?.objectValue else {
            return .error("Received invalid JSON from Valcast.")
        }
        if let error = root["error"]?.objectValue {
            let message = error["message"]?.stringValue ?? "Request failed."
            return .error(message)
        }
        guard let result = root["result"]?.objectValue else {
            return .error("Missing result in response from Valcast.")
        }
        if let contents = result["contents"]?.arrayValue,
            let text = contents.first?.objectValue?["text"]?.stringValue
        {
            return .ok(text)
        }
        if result["isError"]?.boolValue == true {
            let message =
                result["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue
                ?? "Command failed."
            return .error(message)
        }
        if let structured = result["structuredContent"] {
            return .ok(AgentMCPProtocol.prettyJSONString(structured))
        }
        if let text = result["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue {
            return .ok(text)
        }
        return .ok(AgentMCPProtocol.prettyJSONString(.object(result)))
    }

    private static func parseSearch(_ tokens: [String]) -> ParseResult {
        var positional: [String] = []
        var kind: String?
        var limit: Int?
        var autoLaunch = false
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            switch token {
            case "--help", "-h": return .command(.help)
            case "--launch": autoLaunch = true
            case "--kind":
                guard index + 1 < tokens.count else { return .error("Missing value for --kind.") }
                index += 1
                kind = tokens[index]
            case "--limit":
                guard index + 1 < tokens.count, let parsed = Int(tokens[index + 1]), parsed > 0
                else { return .error("Provide a positive integer for --limit.") }
                index += 1
                limit = parsed
            default:
                if token.hasPrefix("--") { return .error("Unknown option '\(token)'.") }
                positional.append(token)
            }
            index += 1
        }
        let query = positional.joined(separator: " ")
        return .command(.search(query: query, kind: kind, limit: limit, autoLaunch: autoLaunch))
    }

    private static func parseRun(_ tokens: [String]) -> ParseResult {
        var positional: [String] = []
        var kind: String?
        var explicit: RunTarget?
        var autoLaunch = false
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            switch token {
            case "--help", "-h": return .command(.help)
            case "--launch": autoLaunch = true
            case "--kind":
                guard index + 1 < tokens.count else { return .error("Missing value for --kind.") }
                index += 1
                kind = tokens[index]
            case "--command", "--action", "--settings", "--app", "--deeplink", "--entry":
                guard index + 1 < tokens.count else { return .error("Missing value for \(token).") }
                guard explicit == nil else {
                    return .error("Specify only one target flag for 'ctl run'.")
                }
                index += 1
                let value = tokens[index]
                explicit = switch token {
                case "--command": .commandID(value)
                case "--action": .systemActionID(value)
                case "--settings": .settingsTab(value)
                case "--app": .bundleID(value)
                case "--deeplink": .deepLink(value)
                default: .entryID(value)
                }
            default:
                if token.hasPrefix("--") { return .error("Unknown option '\(token)'.") }
                positional.append(token)
            }
            index += 1
        }
        if let explicit {
            guard positional.isEmpty else {
                return .error("Pass either a query or an explicit target flag, not both.")
            }
            return .command(.run(target: explicit, autoLaunch: autoLaunch))
        }
        let query = positional.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return .error("Provide a query or target flag for 'valcast ctl run'.")
        }
        return .command(.run(target: .query(query, kind: kind), autoLaunch: autoLaunch))
    }

    private static func parseFlagOnly(
        _ tokens: [String], build: (Bool) -> AgentCTLCommand
    ) -> ParseResult {
        var autoLaunch = false
        for token in tokens {
            if token == "--help" || token == "-h" { return .command(.help) }
            if token == "--launch" {
                autoLaunch = true
            } else {
                return .error("Unknown option '\(token)'.")
            }
        }
        return .command(build(autoLaunch))
    }
}
