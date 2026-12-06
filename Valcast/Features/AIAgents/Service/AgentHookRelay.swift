import Darwin
import Foundation

/// `--role=agent-hook`: relays one hook event; any failure exits 0 silently, as if no hook ran.
enum AgentHookRelay {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        let arguments = CommandLine.arguments
        guard
            let agent = arguments.lazy
                .compactMap({ $0.hasPrefix("--agent=") ? AgentKind(rawValue: String($0.dropFirst(8))) : nil })
                .first,
            let payload = payload(for: agent, arguments: arguments),
            let event = AgentHookEvent.decode(agent: agent, payload: payload),
            let fd = AgentMCPBridge.connectSocket(at: AppPaths.agentHookSocket().path)
        else { exit(0) }
        defer { Darwin.close(fd) }

        let environment = ProcessInfo.processInfo.environment
        let envelope = AgentHookWire.Envelope(
            agent: agent, ancestry: ancestry(), termProgram: environment["TERM_PROGRAM"],
            payload: payload, host: AgentHost.detect(environment: environment))
        guard AgentMCPBridge.writeAll(fd: fd, data: AgentHookWire.encode(envelope)),
            event.awaitsDecision, !envelope.host.ownsApprovals,
            let reply = readLine(fd: fd, timeout: AgentHookWire.decisionWindow),
            let decision = AgentHookWire.decodeReply(reply)
        else { return }
        let output = AgentHookWire.claudePermissionOutput(
            decision, suggestions: event.permissionSuggestions)
        _ = AgentMCPBridge.writeAll(fd: STDOUT_FILENO, data: Data((output + "\n").utf8))
    }

    /// Claude Code pipes the event on stdin; Codex's `notify` passes it as the last argument.
    private static func payload(for agent: AgentKind, arguments: [String]) -> AgentJSON? {
        switch agent {
        case .claude:
            return readStdinObject(timeout: 3)
        case .codex:
            guard let last = arguments.last, last.hasPrefix("{") else { return nil }
            return try? AgentJSON.parse(Data(last.utf8))
        }
    }

    /// Stops at the first complete object, so a writer that never closes stdin cannot hold us.
    private static func readStdinObject(timeout: TimeInterval) -> AgentJSON? {
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while buffer.count < AgentHookWire.maxPayloadBytes {
            guard waitReadable(fd: STDIN_FILENO, until: deadline) else { return nil }
            let count = Darwin.read(STDIN_FILENO, &chunk, chunk.count)
            if count > 0 {
                buffer.append(contentsOf: chunk[..<count])
                if let parsed = try? AgentJSON.parse(buffer), parsed.members != nil { return parsed }
            } else if count == 0 {
                return try? AgentJSON.parse(buffer)
            } else if errno != EINTR {
                return nil
            }
        }
        return nil
    }

    private static func readLine(fd: Int32, timeout: TimeInterval) -> Data? {
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while buffer.count < 65_536 {
            guard waitReadable(fd: fd, until: deadline) else { return nil }
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count > 0 {
                buffer.append(contentsOf: chunk[..<count])
                if let newline = buffer.firstIndex(of: 0x0A) { return buffer[..<newline] }
            } else if count == 0 || errno != EINTR {
                return nil
            }
        }
        return nil
    }

    private static func waitReadable(fd: Int32, until deadline: Date) -> Bool {
        while true {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { return false }
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, Int32(min(remaining, 60) * 1000))
            if ready > 0 { return true }
            if ready < 0, errno == EINTR { continue }
            if ready < 0 { return false }
        }
    }

    /// Parent first; the app walks this chain to find the terminal app that owns the session.
    private static func ancestry() -> [Int32] {
        var pids: [Int32] = []
        var pid = getppid()
        while pid > 1, pids.count < 16 {
            pids.append(pid)
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { break }
            pid = info.kp_eproc.e_ppid
        }
        return pids
    }
}
