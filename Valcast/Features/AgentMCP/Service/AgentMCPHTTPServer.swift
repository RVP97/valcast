import Darwin
import Foundation
import Network
import OSLog

/// Optional loopback Streamable HTTP MCP server (`127.0.0.1:<port>/mcp`) with bearer auth.
@MainActor
final class AgentMCPHTTPServer {
    typealias Handler = @MainActor @Sendable (Data) async -> Data?

    private static let logger = Logger(subsystem: "Valcast", category: "AgentMCPHTTP")
    private let handler: Handler
    private let tokenURL: URL
    private var task: Task<Void, Never>?
    private var stopped = true

    private(set) var isRunning = false
    private(set) var activePort: UInt16?
    private(set) var bearerToken: String
    private(set) var lastError: String?

    init(tokenURL: URL = AppPaths.agentMCPToken(), handler: @escaping Handler) {
        self.tokenURL = tokenURL
        self.handler = handler
        self.bearerToken = Self.loadOrCreateToken(at: tokenURL)
    }

    isolated deinit { stop() }

    func start(port: UInt16) {
        if isRunning, activePort == port { return }
        stop()
        stopped = false
        lastError = nil
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            lastError = "Invalid port \(port)."
            return
        }
        do {
            let listener = try NetworkListener(
                using: .parameters { TCP() }
                    .localEndpoint(.hostPort(host: .ipv4(.loopback), port: nwPort)))
            listener.newConnectionLimit = 32
            task = Task { [weak self] in
                do {
                    try await listener.onStateUpdate { [weak self] listener, state in
                        Task { @MainActor [weak self] in
                            guard let self, !self.stopped else { return }
                            switch state {
                            case .ready:
                                self.isRunning = true
                                self.activePort = listener.port?.rawValue ?? port
                                self.lastError = nil
                            case .failed(let error):
                                self.isRunning = false
                                self.activePort = nil
                                self.lastError = error.localizedDescription
                            default: break
                            }
                        }
                    }.run { [weak self] connection in
                        defer { listener.newConnectionLimit += 1 }
                        await self?.handle(connection)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    self?.isRunning = false
                    self?.activePort = nil
                    self?.lastError = error.localizedDescription
                    Self.logger.error("Agent MCP HTTP failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        } catch {
            lastError = error.localizedDescription
            Self.logger.error("Agent MCP HTTP start failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        stopped = true
        isRunning = false
        activePort = nil
        task?.cancel()
        task = nil
    }

    func regenerateToken() -> String {
        let token = Self.generateToken()
        Self.writeToken(token, to: tokenURL)
        bearerToken = token
        return token
    }

    private func handle(_ connection: NetworkConnection<TCP>) async {
        do {
            let request = try await withThrowingTaskGroup(of: AgentMCPProtocol.HTTPRequest.self) { group in
                group.addTask { [weak self] in
                    guard let self else { throw CancellationError() }
                    return try await self.readRequest(connection)
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(10))
                    throw HTTPFailure(status: "408 Request Timeout")
                }
                defer { group.cancelAll() }
                guard let parsed = try await group.next() else {
                    throw HTTPFailure(status: "400 Bad Request")
                }
                return parsed
            }
            guard !stopped else { return }
            guard request.path == "/mcp" || request.path == "/mcp/" else {
                try await send(connection, status: "404 Not Found", body: nil)
                return
            }
            guard request.headers["origin"] == nil,
                request.headers["authorization"] == "Bearer " + bearerToken
            else {
                try await send(connection, status: "403 Forbidden", body: nil)
                return
            }
            switch request.method {
            case "POST":
                guard !request.body.isEmpty else {
                    try await send(connection, status: "400 Bad Request", body: nil)
                    return
                }
                let response = await handler(request.body)
                guard !stopped else { return }
                let trimmed = response.map { $0.last == 0x0A ? Data($0.dropLast()) : $0 }
                try await send(
                    connection, status: trimmed == nil ? "202 Accepted" : "200 OK", body: trimmed)
            case "DELETE":
                try await send(connection, status: "204 No Content", body: nil)
            default:
                try await send(connection, status: "405 Method Not Allowed", body: nil)
            }
        } catch let failure as HTTPFailure {
            try? await send(connection, status: failure.status, body: nil)
        } catch {
            return
        }
    }

    private struct HTTPFailure: Error {
        let status: String
    }

    private func readRequest(_ connection: NetworkConnection<TCP>) async throws -> AgentMCPProtocol.HTTPRequest {
        var buffer = Data()
        while true {
            let chunk = try await connection.receive(atLeast: 1, atMost: 16_384)
            buffer.append(chunk.content)
            switch AgentMCPProtocol.parseHTTPRequest(from: buffer) {
            case .complete(let request): return request
            case .failure(let status): throw HTTPFailure(status: status)
            case .incomplete:
                if chunk.metadata.endOfStream { throw HTTPFailure(status: "400 Bad Request") }
            }
        }
    }

    private func send(_ connection: NetworkConnection<TCP>, status: String, body: Data?) async throws {
        let bytes = AgentMCPProtocol.encodeHTTPResponse(status: status, body: body)
        try await connection.send(bytes)
    }

    private static func loadOrCreateToken(at url: URL) -> String {
        if let data = try? Data(contentsOf: url),
            let text = String(bytes: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            text.count >= 32
        {
            return text
        }
        let token = generateToken()
        writeToken(token, to: url)
        return token
    }

    private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func writeToken(_ token: String, to url: URL) {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data((token + "\n").utf8).write(to: url, options: .atomic)
        chmod(url.path, 0o600)
    }
}
