import AppKit
import Foundation

/// Listens for coding-agent hooks while the switch is on, and owns the sessions the notch shows.
@MainActor
@Observable
final class AIAgentsCoordinator {
    private(set) var board = AgentSessionBoard()

    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private var server: AgentMCPSocketServer?
    @ObservationIgnored private var waiters: [UUID: CheckedContinuation<AgentPermissionDecision?, Never>] = [:]
    @ObservationIgnored private var deadlines: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var promptConnections: [UInt64: UUID] = [:]
    @ObservationIgnored private var completionTasks: [AgentSessionKey: Task<Void, Never>] = [:]
    @ObservationIgnored private var t3Code: T3CodeMonitor?
    @ObservationIgnored private var t3CodeEnvironmentID: String?

    init(core: AppCore) {
        self.core = core
    }

    var isRunning: Bool { server?.isRunning == true }
    var homePath: String { FileManager.default.homeDirectoryForCurrentUser.path }

    // MARK: - Lifecycle

    func applyEnabled() {
        if core.settings.notchEnabled && core.settings.notchAIAgentsEnabled {
            start()
        } else {
            stop()
        }
    }

    func prepareForTermination() {
        stop()
    }

    private func start() {
        guard server == nil else { return }
        let server = AgentMCPSocketServer(
            socketURL: AppPaths.agentHookSocket(),
            connectionHandler: { [weak self] line, connection in
                await self?.handle(line, connection: connection)
            },
            onDisconnect: { [weak self] connection in
                self?.clientDisconnected(connection)
            })
        server.start()
        self.server = server
        let t3Code = T3CodeMonitor(home: FileManager.default.homeDirectoryForCurrentUser) { [weak self] in
            self?.t3CodeDidRead($0)
        }
        self.t3Code = t3Code
        t3Code.start()
    }

    private func stop() {
        guard let server else { return }
        self.server = nil
        server.stop()
        t3Code?.stop()
        t3Code = nil
        t3CodeEnvironmentID = nil
        for id in Array(waiters.keys) { finish(promptID: id, with: nil, decided: false) }
        for task in completionTasks.values { task.cancel() }
        completionTasks.removeAll()
        promptConnections.removeAll()
        board = AgentSessionBoard()
        core.notchCoordinator.agentsDidChange()
    }

    // MARK: - Hook events

    private func handle(_ line: Data, connection: UInt64) async -> Data? {
        guard server != nil, let envelope = AgentHookWire.decodeEnvelope(line),
            let event = AgentHookEvent.decode(agent: envelope.agent, payload: envelope.payload)
        else { return AgentHookWire.encodeReply(nil) }
        let outcome = board.apply(
            event, ancestry: envelope.ancestry, termProgram: envelope.termProgram, host: envelope.host,
            now: .now)
        core.notchCoordinator.agentsDidChange()
        switch outcome {
        case .awaitDecision(let prompt):
            promptConnections[connection] = prompt.id
            core.notchCoordinator.presentAgentPrompt()
            let decision = await waitForDecision(prompt)
            promptConnections[connection] = nil
            return AgentHookWire.encodeReply(decision)
        case .finished(let completion):
            announce(completion)
        case .updated, .ignored:
            break
        }
        return event.awaitsDecision ? AgentHookWire.encodeReply(nil) : nil
    }

    private func waitForDecision(_ prompt: AgentPermissionPrompt) async -> AgentPermissionDecision? {
        await withCheckedContinuation { continuation in
            waiters[prompt.id] = continuation
            deadlines[prompt.id] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, prompt.deadline.timeIntervalSinceNow)))
                guard !Task.isCancelled else { return }
                self?.finish(promptID: prompt.id, with: nil, decided: false)
            }
        }
    }

    /// The relay gave up, as when Claude Code's own prompt was answered; the card has nothing to ask.
    private func clientDisconnected(_ connection: UInt64) {
        guard let promptID = promptConnections.removeValue(forKey: connection) else { return }
        finish(promptID: promptID, with: nil, decided: false)
    }

    private func finish(promptID: UUID, with decision: AgentPermissionDecision?, decided: Bool) {
        deadlines.removeValue(forKey: promptID)?.cancel()
        board.resolvePrompt(id: promptID, decided: decided, now: .now)
        waiters.removeValue(forKey: promptID)?.resume(returning: decision)
        core.notchCoordinator.agentsDidChange()
        if board.activePrompt == nil { core.notchCoordinator.agentPromptsCleared() }
    }

    // MARK: - T3 Code

    private func t3CodeDidRead(_ reading: T3CodeReading) {
        guard server != nil else { return }
        let threads: [T3CodeThread]?
        if case .snapshot(let snapshot) = reading {
            t3CodeEnvironmentID = snapshot.environmentID
            threads = T3CodeThreadEngine.threads(from: snapshot.rows, now: .now)
        } else {
            threads = nil
        }
        let before = board
        let completions = board.followT3Code(threads, now: .now)
        guard board != before else { return }
        core.notchCoordinator.agentsDidChange()
        for completion in completions { announce(completion) }
    }

    // MARK: - User actions

    func decide(_ prompt: AgentPermissionPrompt, _ decision: AgentPermissionDecision) {
        guard waiters[prompt.id] != nil else { return }
        finish(promptID: prompt.id, with: decision, decided: true)
    }

    /// Hands the prompt back to Claude Code's own and brings its terminal forward.
    func answerInTerminal(_ prompt: AgentPermissionPrompt) {
        finish(promptID: prompt.id, with: nil, decided: false)
        openTerminal(for: prompt.session)
    }

    func dismiss(_ key: AgentSessionKey) {
        guard !(board.sessions[key]?.hasPendingPrompt(in: board.prompts) ?? false) else { return }
        board.remove(key)
        core.notchCoordinator.agentsDidChange()
    }

    /// Best effort: the nearest app in the hook's parent chain, else the one `TERM_PROGRAM` names.
    func openTerminal(for key: AgentSessionKey) {
        guard let session = board.sessions[key] else { return }
        if let threadID = session.host.threadID {
            openT3Code(threadID: threadID)
            return
        }
        let fromChain = session.ancestry.lazy
            .compactMap { NSRunningApplication(processIdentifier: $0) }
            .first { $0.activationPolicy == .regular }
        let fromHint = (session.host.bundleIdentifier
            ?? AgentTerminalHint.bundleIdentifier(termProgram: session.termProgram))
            .flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
        guard let app = fromChain ?? fromHint, let url = app.bundleURL else { return }
        core.notchCoordinator.collapseAfterAgentAction()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    /// Opens the thread through T3 Code's own link, or just brings T3 Code forward without one.
    private func openT3Code(threadID: String) {
        let bundleID = T3CodeThreadEngine.bundleIdentifier
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return }
        core.notchCoordinator.collapseAfterAgentAction()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        if let link = T3CodeThreadEngine.threadLink(environmentID: t3CodeEnvironmentID, threadID: threadID) {
            NSWorkspace.shared.open([link], withApplicationAt: app, configuration: configuration)
        } else {
            NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        }
    }

    // MARK: - Completion banner

    private func announce(_ completion: AgentCompletion) {
        completionTasks[completion.session]?.cancel()
        let home = homePath
        let project =
            board.sessions[completion.session]?.projectName(home: home)
            ?? completion.session.agentName
        completionTasks[completion.session] = Task { [weak self] in
            let diff = await Self.diffStat(cwd: completion.cwd, home: home)
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.completionTasks[completion.session] = nil
            self.core.notchCoordinator.notifyAgentFinished(
                project: project, duration: completion.duration, diff: diff)
        }
    }

    nonisolated private static let gitCandidates = [
        "/opt/homebrew/bin/git", "/usr/local/bin/git",
        "/Library/Developer/CommandLineTools/usr/bin/git",
        "/Applications/Xcode.app/Contents/Developer/usr/bin/git"
    ]

    /// A real git only: `/usr/bin/git` is a stub that offers to install the developer tools.
    @concurrent
    private static func diffStat(cwd: String?, home: String) async -> AgentDiffStat? {
        guard let cwd, !cwd.isEmpty, cwd != home,
            let git = gitCandidates.first(where: FileManager.default.isExecutableFile(atPath:))
        else { return nil }
        let process = Process()
        process.executableURL = URL(filePath: git)
        process.arguments = ["-C", cwd, "--no-optional-locks", "diff", "HEAD", "--shortstat"]
        process.environment = ["GIT_TERMINAL_PROMPT": "0", "HOME": home]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard let exit = try? process.runObservingExit() else { return nil }
        guard exit.wait(timeout: .now() + 1.5) else {
            process.terminate()
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
        return String(data: data, encoding: .utf8).flatMap(AgentDiffStat.parse(shortstat:))
    }
}
