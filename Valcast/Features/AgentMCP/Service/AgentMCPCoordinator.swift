import Foundation

/// Owns Valcast's local Agent MCP servers (UNIX socket + optional loopback HTTP) and status.
@MainActor
@Observable
final class AgentMCPCoordinator {
    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private lazy var dispatcher = AgentMCPDispatcher(core: core)
    @ObservationIgnored private var socketServer: AgentMCPSocketServer?
    @ObservationIgnored private var httpServer: AgentMCPHTTPServer?

    private(set) var isSocketRunning = false
    private(set) var isHTTPRunning = false
    private(set) var activeHTTPPort: Int?
    private(set) var lastError: String?

    init(core: AppCore) {
        self.core = core
    }

    var socketPath: String { AppPaths.agentMCPSocket().path }
    var executablePath: String { Bundle.main.executableURL?.path ?? CommandLine.arguments[0] }
    var httpEndpointURL: String { AgentMCPClientConfig.httpEndpointURL(port: core.settings.agentMCPHTTPPort) }

    var httpBearerToken: String {
        if let httpServer { return httpServer.bearerToken }
        let server = AgentMCPHTTPServer { [weak self] data in
            guard let self else { return nil }
            return await self.dispatcher.handle(data)
        }
        httpServer = server
        return server.bearerToken
    }

    func applySettings() {
        if core.settings.agentMCPEnabled {
            startSocketIfNeeded()
        } else {
            socketServer?.stop()
            socketServer = nil
            isSocketRunning = false
        }

        if core.settings.agentMCPEnabled && core.settings.agentMCPHTTPEnabled {
            let port = UInt16(clamping: core.settings.agentMCPHTTPPort)
            let server = httpServer ?? makeHTTPServer()
            httpServer = server
            server.start(port: port)
            isHTTPRunning = true
            activeHTTPPort = Int(port)
        } else {
            httpServer?.stop()
            isHTTPRunning = false
            activeHTTPPort = nil
        }
        lastError = socketServer?.lastError ?? httpServer?.lastError
    }

    func regenerateHTTPToken() -> String {
        let server = httpServer ?? makeHTTPServer()
        httpServer = server
        return server.regenerateToken()
    }

    func prepareForTermination() {
        socketServer?.stop()
        socketServer = nil
        httpServer?.stop()
        httpServer = nil
        isSocketRunning = false
        isHTTPRunning = false
        activeHTTPPort = nil
    }

    private func startSocketIfNeeded() {
        if socketServer == nil {
            socketServer = AgentMCPSocketServer { [weak self] data in
                guard let self else { return nil }
                return await self.dispatcher.handle(data)
            }
        }
        socketServer?.start()
        isSocketRunning = socketServer?.isRunning ?? false
    }

    private func makeHTTPServer() -> AgentMCPHTTPServer {
        AgentMCPHTTPServer { [weak self] data in
            guard let self else { return nil }
            return await self.dispatcher.handle(data)
        }
    }
}
