import AppKit
import os

@MainActor
@Observable
final class UpdateCoordinator {
    enum Stage: Equatable {
        case idle
        case checking
        case available(AvailableRelease)
        case installing(AvailableRelease, UpdateInstaller.Phase)
        case readyToRelaunch
        case failed(UpdateFailure)
        /// A check asked for from the launcher answers in its pill, so the launcher stays put.
        case checked(upToDate: Bool)
    }

    private(set) var stage: Stage = .idle

    private let store: UpdateCheckStore
    /// For other features only — never for state this type owns.
    private unowned let core: AppCore
    @ObservationIgnored private var installTask: Task<Void, Never>?
    @ObservationIgnored private var staged: UpdateInstaller.Staged?
    @ObservationIgnored private var clearCheckedTask: Task<Void, Never>?
    @ObservationIgnored private var whatsNewWindow: AppWindowController?
    private static let checkedLinger = Duration.seconds(4)
    private static let logger = Logger(subsystem: "com.rovapin.valcast", category: "Updates")

    init(store: UpdateCheckStore, core: AppCore) {
        self.store = store
        self.core = core
    }

    /// A local build has no release stream, so it does not advertise the command either.
    func applyEnabled() {
        core.appIndex.setCommandsVisible([.checkForUpdates], store.channel.updatesItself)
    }

    func applyAutomaticChecking() {
        if core.settings.automaticallyCheckForUpdates {
            store.start()
        } else {
            store.stop()
        }
    }

    // MARK: - Status

    var updatesItself: Bool { store.channel.updatesItself }
    var isChecking: Bool { store.isChecking }
    var lastCheckedAt: Date? { store.lastCheckedAt }
    var availableVersion: AppVersion? { store.update?.version }
    var whatsNew: AppVersion? { store.whatsNew }

    // MARK: - Entry points

    /// Never re-offers an update under way: that would discard it.
    func checkForUpdates() {
        guard store.channel.updatesItself else {
            core.showMessage(
                String(localized: "This is a local build — rebuild it to move it forward."),
                tone: .neutral)
            return
        }
        if staged != nil { stage = .readyToRelaunch }
        switch stage {
        case .installing, .readyToRelaunch:
            showPill()
        case .checking:
            break
        case .idle, .available, .failed, .checked:
            check()
        }
    }

    func openWhatsNew() {
        let target = store.whatsNew ?? store.runningVersion
        store.clearWhatsNew()
        showWhatsNew(version: target)
    }

    func showWhatsNew(version: AppVersion? = nil) {
        if core.paletteCoordinator.isVisible {
            core.paletteCoordinator.hidePalette()
        }
        let live = [store.latest].compactMap(\.self)
        let entries = ReleaseNotesCatalog.entries(including: live)
        guard !entries.isEmpty else { return }
        let controller = ensureWhatsNewWindow()
        controller.close()
        controller.show {
            WhatsNewView(
                entries: entries,
                runningVersion: store.runningVersion,
                availableRelease: store.update,
                initialVersion: version ?? store.whatsNew ?? store.runningVersion,
                onInstallUpdate: { [weak self] in self?.install() },
                onClose: { [weak self] in self?.whatsNewWindow?.close() }
            )
        }
    }

    func closeWhatsNewIfKey() -> Bool {
        guard let key = NSApp.keyWindow, key.frameAutosaveName == "WhatsNewWindow" else {
            return false
        }
        whatsNewWindow?.close()
        return true
    }

    func dismissWhatsNew() {
        store.clearWhatsNew()
    }

    /// The automatic path: the pill waits for the next palette open and never interrupts.
    func offer(_ release: AvailableRelease) {
        guard core.settings.automaticallyCheckForUpdates, staged == nil else { return }
        switch stage {
        case .checking, .installing, .readyToRelaunch:
            break
        case .idle, .available, .failed, .checked:
            stage = .available(release)
        }
    }

    // MARK: - Actions

    func install() {
        guard let release = pendingRelease else { return }
        stage = .installing(release, .downloading(received: 0, expected: release.assetSize))
        staged = nil
        let installer = self.installer
        // Hoisted: nesting the hop inside the task body would re-capture its weak `self`.
        let onProgress: @Sendable (UpdateInstaller.Phase) -> Void = { [weak self] phase in
            Task { @MainActor in self?.report(phase, for: release) }
        }
        installTask = Task { [weak self] in
            do {
                let staged = try await installer.prepare(release, onProgress: onProgress)
                self?.staged = staged
                self?.store.recordInstall(of: release.version)
                self?.stage = .readyToRelaunch
            } catch is CancellationError {
                self?.stage = .available(release)
            } catch let failure as UpdateFailure {
                self?.stage = .failed(failure)
            } catch {
                self?.stage = .failed(.downloadFailed(error.localizedDescription))
            }
        }
    }

    func dismiss() {
        switch stage {
        case .installing:
            installTask?.cancel()
            installTask = nil
        case .available, .readyToRelaunch, .failed, .checked:
            stage = .idle
        case .idle, .checking:
            break
        }
    }

    func showFailure() {
        guard case .failed(let failure) = stage else { return }
        let message = [failure.errorDescription, failure.recoverySuggestion]
            .compactMap(\.self)
            .joined(separator: " ")
        Task {
            let retry = await core.reportFailure(
                title: String(localized: "Update failed"), message: message,
                symbol: "arrow.down.circle", recovery: String(localized: "Try Again"))
            if retry, case .failed = stage { install() }
        }
    }

    func relaunch() {
        core.relaunch()
    }

    func installStagedUpdate() {
        guard let staged else { return }
        self.staged = nil
        do {
            try installer.install(staged)
        } catch {
            Self.logger.error(
                "Installing the staged update failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Private

    private func check() {
        clearCheckedTask?.cancel()
        let inLauncher = core.paletteCoordinator.isVisible
        stage = .checking
        if !inLauncher { core.showProgress(String(localized: "Checking for updates…")) }
        Task { [weak self] in
            guard let self else { return }
            let answered = await store.check()
            if let release = store.update {
                if !inLauncher { core.hideProgress() }
                stage = .available(release)
                showPill()
                return
            }
            if core.paletteCoordinator.isVisible {
                if !inLauncher { core.hideProgress() }
                showChecked(upToDate: answered)
                return
            }
            stage = .idle
            if answered {
                core.showMessage(
                    String(localized: "\(Bundle.main.appDisplayName) is up to date"))
            } else {
                core.showMessage(
                    String(localized: "Valcast could not reach GitHub."), tone: .danger)
            }
        }
    }

    private func showChecked(upToDate: Bool) {
        let outcome = Stage.checked(upToDate: upToDate)
        stage = outcome
        clearCheckedTask = Task { [weak self] in
            try? await Task.sleep(for: Self.checkedLinger)
            guard let self, !Task.isCancelled, stage == outcome else { return }
            stage = .idle
        }
    }

    private func showPill() {
        guard !core.paletteCoordinator.isVisible else { return }
        core.paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: true)
    }

    private func report(_ phase: UpdateInstaller.Phase, for release: AvailableRelease) {
        guard case .installing = stage else { return }
        stage = .installing(release, phase)
    }

    private var pendingRelease: AvailableRelease? {
        switch stage {
        case .available(let release), .installing(let release, _):
            return release
        case .idle, .checking, .readyToRelaunch, .failed, .checked:
            return store.update
        }
    }

    private func ensureWhatsNewWindow() -> AppWindowController {
        if let whatsNewWindow { return whatsNewWindow }
        let controller = AppWindowController(
            title: String(localized: "What’s New"),
            contentSize: CGSize(width: 560, height: 600),
            minimumSize: CGSize(width: 480, height: 460),
            resizable: true,
            autosaveName: "WhatsNewWindow",
            activation: core.activationPolicy,
            closesOnEscape: true
        )
        whatsNewWindow = controller
        return controller
    }

    private var installer: UpdateInstaller {
        UpdateInstaller(
            bundleURL: Bundle.main.bundleURL,
            stagingDirectory: AppPaths.caches().appendingPathComponent("Updates", isDirectory: true))
    }
}
