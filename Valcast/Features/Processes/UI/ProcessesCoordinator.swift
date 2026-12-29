import AppKit

/// Search Processes and Free Port: open the screens, and quit what they list once confirmed.
@MainActor
final class ProcessesCoordinator {
    let session = ProcessSession()
    let ports = PortSession()
    let launcherPorts = PortSession()
    let localServers = LocalServersSession()
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func show() {
        paletteCoordinator.togglePalette(mode: .processes)
    }

    func showFreePort() {
        paletteCoordinator.togglePalette(mode: .freePort)
    }

    func showFreePort(port: UInt16) {
        paletteCoordinator.showPalette(mode: .freePort, seeding: String(port))
    }

    func showLocalServers() {
        paletteCoordinator.togglePalette(mode: .localServers)
    }

    func openLocalServer(_ entry: LocalServerEntry) {
        guard let url = URL(string: entry.urlString) else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(url)
    }

    func copyLocalServerURL(_ entry: LocalServerEntry) {
        guard Paster.copyPlainText(entry.urlString) else { return }
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(String(localized: "Copied \(entry.urlString)"))
    }

    func quit(_ process: RunningProcess) {
        Task { await end(process, force: false) }
    }

    func forceQuit(_ process: RunningProcess) {
        Task { await end(process, force: true) }
    }

    func reveal(_ process: RunningProcess) {
        let bundle = NSRunningApplication(processIdentifier: process.pid)?.bundleURL
        guard let url = bundle ?? process.path.map(URL.init(fileURLWithPath:)) else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copyPID(_ process: RunningProcess) {
        guard Paster.copyPlainText(String(process.pid)) else { return }
        core.showMessage(String(localized: "Copied PID \(String(process.pid))"))
    }

    /// Asks the listener to quit, and kills it if it still holds the port a moment later.
    func freePort(_ process: RunningProcess, port: UInt16) {
        Task {
            guard !process.isProtected else { return reportProtected(process) }
            guard
                await core.confirm(
                    title: String(localized: "Free Port \(String(port))?"),
                    message: String(
                        localized: "“\(process.name)” (PID \(String(process.pid))) is listening on it and will be quit."),
                    symbol: CommandID.freePort.sfSymbol,
                    confirmTitle: String(localized: "Quit Process"))
            else { return }
            guard ProcessRunner.quit(process) else { return reportFailure(process) }
            if await !exited(process.pid), !ProcessRunner.forceQuit(process) {
                return reportFailure(process)
            }
            core.showMessage(String(localized: "Port \(String(port)) Freed"))
            await ports.refresh()
            await launcherPorts.refresh()
            await localServers.refresh()
        }
    }

    private func end(_ process: RunningProcess, force: Bool) async {
        guard !process.isProtected else { return reportProtected(process) }
        let confirmed = await core.confirm(
            title: force
                ? String(localized: "Force Quit “\(process.name)”?")
                : String(localized: "Quit “\(process.name)”?"),
            message: force
                ? String(localized: "It stops at once, and any unsaved changes are lost.")
                : String(localized: "It is asked to quit, so it can save its work first."),
            symbol: force ? "xmark.octagon.fill" : "power",
            confirmTitle: force ? String(localized: "Force Quit") : String(localized: "Quit"))
        guard confirmed else { return }
        guard force ? ProcessRunner.forceQuit(process) : ProcessRunner.quit(process) else {
            return reportFailure(process)
        }
        core.showMessage(String(localized: "Quit “\(process.name)”"))
        await session.refresh()
    }

    /// Polls for two seconds; a graceful quit that is still running then gets SIGKILL.
    private func exited(_ pid: Int32) async -> Bool {
        for _ in 0..<20 {
            if !ProcessRunner.isRunning(pid) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return !ProcessRunner.isRunning(pid)
    }

    private func reportProtected(_ process: RunningProcess) {
        core.showMessage(String(localized: "macOS Needs “\(process.name)” to Keep Running"), tone: .danger)
    }

    private func reportFailure(_ process: RunningProcess) {
        core.showMessage(String(localized: "Couldn't Quit “\(process.name)”"), tone: .danger)
    }
}
