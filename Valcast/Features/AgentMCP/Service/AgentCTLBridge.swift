import Darwin
import Foundation

/// One-shot CLI companion (`--role=ctl` / `valcast ctl`): talks to the live app's UNIX socket.
enum AgentCTLBridge {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        switch AgentCTLCommand.parse(CommandLine.arguments) {
        case .error(let message):
            writeLine(message, to: STDERR_FILENO)
            Darwin.exit(2)
        case .command(.help):
            writeLine(AgentCTLCommand.usage, to: STDOUT_FILENO)
            Darwin.exit(0)
        case .command(let command):
            guard let request = command.jsonRPCRequest() else {
                writeLine("Failed to encode request.", to: STDERR_FILENO)
                Darwin.exit(1)
            }
            let socketURL = AppPaths.agentMCPSocket()
            guard let fd = connect(socketPath: socketURL.path, autoLaunch: command.autoLaunch) else {
                writeLine(
                    "Valcast is not running or its Agent MCP server is disabled "
                        + "(socket: \(socketURL.path)). Pass --launch or enable Agent MCP Server "
                        + "in Settings.",
                    to: STDERR_FILENO)
                Darwin.exit(1)
            }
            defer { Darwin.close(fd) }
            guard AgentMCPBridge.writeAll(fd: fd, data: request),
                let response = readLine(fd: fd)
            else {
                writeLine("Lost connection to Valcast before receiving a response.", to: STDERR_FILENO)
                Darwin.exit(1)
            }
            switch AgentCTLCommand.unwrapResponse(response) {
            case .ok(let json):
                writeLine(json, to: STDOUT_FILENO)
                Darwin.exit(0)
            case .error(let message):
                writeLine(message, to: STDERR_FILENO)
                Darwin.exit(1)
            }
        }
    }

    private static func connect(socketPath: String, autoLaunch: Bool) -> Int32? {
        if let fd = AgentMCPBridge.connectSocket(at: socketPath) { return fd }
        guard autoLaunch else { return nil }
        launchHostApp()
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            usleep(100_000)
            if let fd = AgentMCPBridge.connectSocket(at: socketPath) { return fd }
        }
        return nil
    }

    private static func launchHostApp() {
        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else { return }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/open")
        process.arguments = ["-g", bundleURL.path]
        try? process.run()
    }

    private static func readLine(fd: Int32) -> Data? {
        var timeout = timeval(tv_sec: 15, tv_usec: 0)
        _ = setsockopt(
            fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var buffer = AgentMCPLineBuffer()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count > 0 {
                guard let lines = try? buffer.append(Data(chunk[..<count])) else { return nil }
                if let first = lines.first { return first }
            } else if count == 0 {
                return buffer.flushRemainder()
            } else if errno == EINTR {
                continue
            } else {
                return nil
            }
        }
    }

    private static func writeLine(_ text: String, to fd: Int32) {
        var data = Data(text.utf8)
        if !text.hasSuffix("\n") { data.append(0x0A) }
        _ = AgentMCPBridge.writeAll(fd: fd, data: data)
    }
}
