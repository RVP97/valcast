import Darwin
import Foundation
import OSLog

/// Local user-only UNIX domain socket server speaking newline-delimited JSON-RPC 2.0 MCP.
@MainActor
final class AgentMCPSocketServer {
    typealias Handler = @MainActor @Sendable (Data) async -> Data?
    /// The connection number lets a handler drop work its client hung up on.
    typealias ConnectionHandler = @MainActor @Sendable (Data, UInt64) async -> Data?

    private static let logger = Logger(subsystem: "Valcast", category: "AgentMCP")
    private let socketURL: URL
    private let handler: ConnectionHandler
    private let onDisconnect: (@MainActor @Sendable (UInt64) -> Void)?
    private let queue = DispatchQueue(label: "com.rovapin.valcast.agent-mcp.socket")
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var clients: [Int32: ClientConnection] = [:]
    private var lastConnectionID: UInt64 = 0

    private(set) var isRunning = false
    private(set) var lastError: String?

    convenience init(socketURL: URL = AppPaths.agentMCPSocket(), handler: @escaping Handler) {
        self.init(
            socketURL: socketURL, connectionHandler: { line, _ in await handler(line) },
            onDisconnect: nil)
    }

    init(
        socketURL: URL, connectionHandler: @escaping ConnectionHandler,
        onDisconnect: (@MainActor @Sendable (UInt64) -> Void)?
    ) {
        self.socketURL = socketURL
        self.handler = connectionHandler
        self.onDisconnect = onDisconnect
    }

    isolated deinit { stop() }

    func start() {
        guard !isRunning else { return }
        lastError = nil
        do {
            try FileManager.default.createDirectory(
                at: socketURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let path = socketURL.path
            guard path.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
                throw Failure.pathTooLong(path)
            }
            unlink(path)
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { throw Failure.posix("socket", errno) }
            var noSigPipe: Int32 = 1
            _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(fd, F_GETFL, 0)
            if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK) }

            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            withUnsafeMutableBytes(of: &addr.sun_path) { dest in
                let bytes = Array(path.utf8)
                dest.copyBytes(from: bytes)
                dest[bytes.count] = 0
            }
            let bound = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            guard bound == 0 else {
                let code = errno
                close(fd)
                throw Failure.posix("bind", code)
            }
            chmod(path, 0o600)
            guard listen(fd, 16) == 0 else {
                let code = errno
                close(fd)
                unlink(path)
                throw Failure.posix("listen", code)
            }

            let source = Self.makeAcceptSource(fd: fd, queue: queue) { [weak self] in
                self?.acceptPending(listenFD: fd)
            }
            listenFD = fd
            acceptSource = source
            isRunning = true
            source.resume()
            Self.logger.info("Agent MCP socket listening at \(path, privacy: .public)")
        } catch {
            lastError = error.localizedDescription
            Self.logger.error("Agent MCP socket failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        guard isRunning || acceptSource != nil || !clients.isEmpty else { return }
        isRunning = false
        acceptSource?.cancel()
        acceptSource = nil
        listenFD = -1
        for client in clients.values { client.close() }
        clients.removeAll()
        unlink(socketURL.path)
    }

    nonisolated private static func makeAcceptSource(
        fd: Int32, queue: DispatchQueue, onReadable: @escaping @Sendable () -> Void
    ) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler(handler: onReadable)
        source.setCancelHandler { Darwin.close(fd) }
        return source
    }

    nonisolated private func acceptPending(listenFD: Int32) {
        while true {
            let clientFD = accept(listenFD, nil, nil)
            if clientFD < 0 {
                if errno == EWOULDBLOCK || errno == EAGAIN || errno == EINTR { break }
                break
            }
            var noSigPipe: Int32 = 1
            _ = setsockopt(
                clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(clientFD, F_GETFL, 0)
            if flags >= 0 { _ = fcntl(clientFD, F_SETFL, flags | O_NONBLOCK) }
            Task { @MainActor [weak self] in
                self?.registerClient(fd: clientFD)
            }
        }
    }

    private func registerClient(fd: Int32) {
        guard isRunning else {
            close(fd)
            return
        }
        lastConnectionID += 1
        let connectionID = lastConnectionID
        let connection = ClientConnection(
            fd: fd, connectionID: connectionID, queue: queue, handler: handler,
            onClose: { [weak self] closedFD in
                guard let self else { return }
                if self.clients[closedFD]?.connectionID == connectionID {
                    self.clients.removeValue(forKey: closedFD)
                }
                self.onDisconnect?(connectionID)
            })
        clients[fd] = connection
        connection.start()
    }

    enum Failure: LocalizedError {
        case pathTooLong(String)
        case posix(String, Int32)

        var errorDescription: String? {
            switch self {
            case .pathTooLong(let path): "Socket path exceeds macOS limit: \(path)"
            case .posix(let call, let code): "\(call) failed: \(String(cString: strerror(code)))"
            }
        }
    }
}

private final class ClientConnection: @unchecked Sendable {
    private let fd: Int32
    let connectionID: UInt64
    private let queue: DispatchQueue
    private let handler: AgentMCPSocketServer.ConnectionHandler
    private let onClose: @MainActor @Sendable (Int32) -> Void
    private var readSource: DispatchSourceRead?
    private var lineBuffer = AgentMCPLineBuffer()
    private var closed = false
    private let writeLock = NSLock()

    init(
        fd: Int32, connectionID: UInt64, queue: DispatchQueue,
        handler: @escaping AgentMCPSocketServer.ConnectionHandler,
        onClose: @escaping @MainActor @Sendable (Int32) -> Void
    ) {
        self.fd = fd
        self.connectionID = connectionID
        self.queue = queue
        self.handler = handler
        self.onClose = onClose
    }

    func start() {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.setCancelHandler { [fd] in Darwin.close(fd) }
        readSource = source
        source.resume()
    }

    func close() {
        queue.async { [weak self] in self?.closeOnQueue() }
    }

    private func closeOnQueue() {
        guard !closed else { return }
        closed = true
        readSource?.cancel()
        readSource = nil
        let fd = self.fd
        let onClose = self.onClose
        Task { @MainActor in onClose(fd) }
    }

    private func readAvailable() {
        guard !closed else { return }
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count > 0 {
                let data = Data(chunk[..<count])
                do {
                    let lines = try lineBuffer.append(data)
                    for line in lines { dispatch(line) }
                } catch {
                    write(
                        AgentMCPProtocol.encodeError(
                            id: nil, code: -32_600, message: "Request exceeds size limit.",
                            newlineTerminated: true))
                    closeOnQueue()
                    return
                }
            } else if count == 0 {
                if let rest = lineBuffer.flushRemainder() { dispatch(rest) }
                closeOnQueue()
                return
            } else {
                if errno == EAGAIN || errno == EWOULDBLOCK { return }
                closeOnQueue()
                return
            }
        }
    }

    private func dispatch(_ line: Data) {
        let handler = self.handler
        let connectionID = self.connectionID
        Task { @MainActor [weak self] in
            guard let response = await handler(line, connectionID) else { return }
            self?.write(response)
        }
    }

    private func write(_ data: Data) {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard !closed else { return }
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < data.count {
                let written = Darwin.write(fd, base.advanced(by: sent), data.count - sent)
                if written > 0 {
                    sent += written
                } else if written < 0, errno == EINTR {
                    continue
                } else if written < 0, errno == EAGAIN || errno == EWOULDBLOCK {
                    usleep(1_000)
                } else {
                    break
                }
            }
        }
    }
}
