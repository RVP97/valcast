import AppKit

/// Ends one process. Refuses a protected one outright, whatever the caller confirmed.
@MainActor
enum ProcessRunner {
    /// An app gets `terminate()`, so it can save or ask first; anything else gets SIGTERM.
    static func quit(_ process: RunningProcess) -> Bool {
        guard mayEnd(process) else { return false }
        if let app = NSRunningApplication(processIdentifier: process.pid) { return app.terminate() }
        return send(SIGTERM, to: process.pid)
    }

    static func forceQuit(_ process: RunningProcess) -> Bool {
        guard mayEnd(process) else { return false }
        return send(SIGKILL, to: process.pid)
    }

    /// Below 2 a signal reaches launchd or a whole process group, never one listed process.
    private static func mayEnd(_ process: RunningProcess) -> Bool {
        !process.isProtected && process.pid > 1 && process.pid != getpid()
    }

    /// A process that exited before the signal landed has done what was asked.
    private static func send(_ signal: Int32, to pid: Int32) -> Bool {
        kill(pid, signal) == 0 || errno == ESRCH
    }

    static func isRunning(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }
}
