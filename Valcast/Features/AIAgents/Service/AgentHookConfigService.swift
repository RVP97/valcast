import Foundation

/// Reads and edits each agent's own config file so it runs this executable as its hook.
enum AgentHookConfigService {
    struct Preview: Equatable, Sendable {
        let agent: AgentKind
        let path: String
        let isInstall: Bool
        /// Claude Code hook events, or Codex's single `notify` line.
        let changes: [String]
    }

    enum Failure: LocalizedError {
        case unreadable(String)
        case conflict

        var errorDescription: String? {
            switch self {
            case .unreadable(let path):
                String(localized: "Valcast can't safely edit \(path), so it left the file untouched.")
            case .conflict:
                String(localized: "Codex already runs another notify program. Remove it from config.toml first.")
            }
        }
    }

    static var executablePath: String {
        Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
    }

    /// Followed through a symlink, so a config kept in a dotfiles repo stays linked.
    static func configURL(for agent: AgentKind) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let url =
            switch agent {
            case .claude: home.appending(path: ".claude/settings.json", directoryHint: .notDirectory)
            case .codex: home.appending(path: ".codex/config.toml", directoryHint: .notDirectory)
            }
        return url.resolvingSymlinksInPath()
    }

    static func displayPath(for agent: AgentKind) -> String {
        switch agent {
        case .claude: "~/.claude/settings.json"
        case .codex: "~/.codex/config.toml"
        }
    }

    static func status(of agent: AgentKind) -> AgentHookInstallStatus {
        let data = try? Data(contentsOf: configURL(for: agent))
        switch agent {
        case .claude:
            guard let root = try? ClaudeHookSettingsEngine.parse(data) else { return .unreadable }
            return ClaudeHookSettingsEngine.status(
                of: root, command: AgentHookCommand.shellLine(executablePath: executablePath, agent: .claude))
        case .codex:
            return CodexNotifyConfigEngine.status(
                of: data.flatMap { String(data: $0, encoding: .utf8) } ?? "", executablePath: executablePath)
        }
    }

    static func preview(_ agent: AgentKind, install: Bool) throws(Failure) -> Preview {
        let (_, changes) = try planned(agent, install: install)
        return Preview(agent: agent, path: displayPath(for: agent), isInstall: install, changes: changes)
    }

    static func apply(_ agent: AgentKind, install: Bool) throws -> AgentHookInstallStatus {
        let (data, changes) = try planned(agent, install: install)
        if let data, !changes.isEmpty {
            let url = configURL(for: agent)
            let files = FileManager.default
            try files.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let permissions = (try? files.attributesOfItem(atPath: url.path))?[.posixPermissions]
            try data.write(to: url, options: .atomic)
            if let permissions {
                try? files.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
            }
        }
        return status(of: agent)
    }

    private static func planned(_ agent: AgentKind, install: Bool) throws(Failure) -> (Data?, [String]) {
        let url = configURL(for: agent)
        let existing = try? Data(contentsOf: url)
        switch agent {
        case .claude:
            let command = AgentHookCommand.shellLine(executablePath: executablePath, agent: .claude)
            do {
                let root = try ClaudeHookSettingsEngine.parse(existing)
                let plan =
                    install
                    ? try ClaudeHookSettingsEngine.install(into: root, command: command)
                    : try ClaudeHookSettingsEngine.remove(from: root)
                return (ClaudeHookSettingsEngine.render(plan.updated), plan.changedEvents)
            } catch {
                throw .unreadable(displayPath(for: agent))
            }
        case .codex:
            let text = existing.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if install {
                do {
                    let updated = try CodexNotifyConfigEngine.install(
                        into: text, executablePath: executablePath)
                    let line = CodexNotifyConfigEngine.line(executablePath: executablePath)
                    return (Data(updated.utf8), updated == text ? [] : [line])
                } catch {
                    throw .conflict
                }
            }
            let updated = CodexNotifyConfigEngine.remove(from: text)
            return (Data(updated.utf8), updated == text ? [] : ["notify"])
        }
    }
}
