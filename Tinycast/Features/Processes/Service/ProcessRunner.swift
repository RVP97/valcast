import AppKit

/// Ends one process. Refuses a protected one outright, whatever the caller confirmed.
@MainActor
enum ProcessRunner {
    /// An app gets `terminate()`, so it can save or ask first; anything else gets SIGTERM.
    static func quit(_ process: RunningProcess) -> Bool {
        guard !process.isProtected else { return false }
        if let app = NSRunningApplication(processIdentifier: process.pid) { return app.terminate() }
        return kill(process.pid, SIGTERM) == 0
    }

    static func forceQuit(_ process: RunningProcess) -> Bool {
        guard !process.isProtected else { return false }
        return kill(process.pid, SIGKILL) == 0
    }

    static func isRunning(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }
}
