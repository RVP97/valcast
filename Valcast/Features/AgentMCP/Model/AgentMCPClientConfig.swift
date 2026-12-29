import Foundation

/// Ready-to-paste client snippets for connecting local AI agents to Valcast's MCP server.
enum AgentMCPClientConfig {
    static func stdioCommand(executablePath: String, autoLaunch: Bool = true) -> [String] {
        var args = [executablePath, ProcessRole.mcp.argument]
        if autoLaunch { args.append("--launch") }
        return args
    }

    static func claudeCodeCLI(executablePath: String) -> String {
        let escaped = shellQuoted(executablePath)
        return "claude mcp add valcast -- \(escaped) \(ProcessRole.mcp.argument) --launch"
    }

    static func ctlAlias(executablePath: String) -> String {
        // Double-quote so the alias value retains quotes when expanded on paths containing spaces.
        "alias valcast=\(shellQuoted(shellQuoted(executablePath)))"
    }

    static func mcpServersJSON(executablePath: String) -> String {
        let payload: [String: Any] = [
            "mcpServers": [
                "valcast": [
                    "command": executablePath,
                    "args": [ProcessRole.mcp.argument, "--launch"]
                ]
            ]
        ]
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
            let text = String(bytes: data, encoding: .utf8)
        else { return "{}" }
        return text
    }

    static func codexTOML(executablePath: String) -> String {
        let escaped = executablePath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
            [mcp_servers.valcast]
            command = "\(escaped)"
            args = ["\(ProcessRole.mcp.argument)", "--launch"]
            """
    }

    static func httpEndpointURL(port: Int) -> String {
        "http://127.0.0.1:\(port)/mcp"
    }

    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
