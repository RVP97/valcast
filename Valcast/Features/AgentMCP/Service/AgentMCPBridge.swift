import Darwin
import Foundation

/// Stdio MCP bridge (`--role=mcp`): relays JSON-RPC lines to the running main app's UNIX socket.
enum AgentMCPBridge {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        let args = Set(CommandLine.arguments)
        let autoLaunch = args.contains("--launch")
        let socketURL = AppPaths.agentMCPSocket()

        var stdinBuffer = AgentMCPLineBuffer()
        var socketBuffer = AgentMCPLineBuffer()
        var pendingSocketLines: [Data] = []
        var socketFD: Int32 = -1
        var readChunk = [UInt8](repeating: 0, count: 16_384)

        func closeSocket() {
            if socketFD >= 0 {
                Darwin.close(socketFD)
                socketFD = -1
            }
            socketBuffer = AgentMCPLineBuffer()
            pendingSocketLines.removeAll()
        }

        func readNextSocketLine(fd: Int32) -> Data? {
            if !pendingSocketLines.isEmpty {
                return pendingSocketLines.removeFirst() + Data([0x0A])
            }
            var chunk = [UInt8](repeating: 0, count: 16_384)
            while true {
                let count = Darwin.read(fd, &chunk, chunk.count)
                if count > 0 {
                    guard let lines = try? socketBuffer.append(Data(chunk[..<count])) else {
                        return nil
                    }
                    if !lines.isEmpty {
                        pendingSocketLines.append(contentsOf: lines.dropFirst())
                        return lines[0] + Data([0x0A])
                    }
                } else if count == 0 {
                    return socketBuffer.flushRemainder().map { $0 + Data([0x0A]) }
                } else if errno == EINTR {
                    continue
                } else {
                    return nil
                }
            }
        }

        func ensureConnected() -> Int32? {
            if socketFD >= 0 { return socketFD }
            if let fd = connectSocket(at: socketURL.path) {
                socketFD = fd
                return fd
            }
            guard autoLaunch else { return nil }
            launchHostApp()
            let deadline = Date().addingTimeInterval(6)
            while Date() < deadline {
                usleep(100_000)
                if let fd = connectSocket(at: socketURL.path) {
                    socketFD = fd
                    return fd
                }
            }
            return nil
        }

        func forward(_ line: Data) {
            let parsed = AgentMCPProtocol.parseRequest(line)
            if case .error(let id, let code, let message) = parsed {
                writeStdout(
                    AgentMCPProtocol.encodeError(
                        id: id, code: code, message: message, newlineTerminated: true))
                return
            }
            guard case .request(let request) = parsed else { return }

            for attempt in 0..<2 {
                guard let fd = ensureConnected() else {
                    if !request.isNotification {
                        writeStdout(
                            AgentMCPProtocol.encodeError(
                                id: request.id, code: -32_000,
                                message:
                                    "Valcast is not running or its Agent MCP server is disabled "
                                    + "(socket: \(socketURL.path)). Launch Valcast and ensure "
                                    + "Agent MCP Server is enabled in Settings.",
                                newlineTerminated: true))
                    }
                    return
                }
                var outbound = line
                outbound.append(0x0A)
                guard writeAll(fd: fd, data: outbound) else {
                    closeSocket()
                    if attempt == 0 { continue }
                    if !request.isNotification {
                        writeStdout(
                            AgentMCPProtocol.encodeError(
                                id: request.id, code: -32_000,
                                message: "Lost connection to Valcast while sending request.",
                                newlineTerminated: true))
                    }
                    return
                }
                if request.isNotification { return }
                if let responseLine = readNextSocketLine(fd: fd) {
                    writeStdout(responseLine)
                    return
                }
                closeSocket()
                if attempt == 1 {
                    writeStdout(
                        AgentMCPProtocol.encodeError(
                            id: request.id, code: -32_000,
                            message: "Valcast closed the connection before answering.",
                            newlineTerminated: true))
                }
            }
        }

        while true {
            let count = Darwin.read(STDIN_FILENO, &readChunk, readChunk.count)
            if count > 0 {
                do {
                    let lines = try stdinBuffer.append(Data(readChunk[..<count]))
                    for line in lines { forward(line) }
                } catch {
                    writeStdout(
                        AgentMCPProtocol.encodeError(
                            id: nil, code: -32_600, message: "Input line exceeds size limit.",
                            newlineTerminated: true))
                    break
                }
            } else if count == 0 {
                if let rest = stdinBuffer.flushRemainder() { forward(rest) }
                break
            } else if errno == EINTR {
                continue
            } else {
                break
            }
        }
        closeSocket()
    }

    private static func connectSocket(at path: String) -> Int32? {
        guard path.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
            return nil
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { dest in
            let bytes = Array(path.utf8)
            dest.copyBytes(from: bytes)
            dest[bytes.count] = 0
        }
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(fd)
            return nil
        }
        return fd
    }

    private static func launchHostApp() {
        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else { return }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/open")
        process.arguments = ["-g", bundleURL.path]
        try? process.run()
    }

    private static func writeAll(fd: Int32, data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return true }
            var sent = 0
            while sent < data.count {
                let written = Darwin.write(fd, base.advanced(by: sent), data.count - sent)
                if written > 0 {
                    sent += written
                } else if written < 0, errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
    }

    private static func writeStdout(_ data: Data) {
        _ = writeAll(fd: STDOUT_FILENO, data: data)
    }
}
