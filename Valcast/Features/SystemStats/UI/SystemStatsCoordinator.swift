import AppKit
import Foundation

/// System Stats action surface: owns monitor lifecycle, menu bar status items, and stats panel.
@MainActor
@Observable
final class SystemStatsCoordinator {
    let monitor = SystemStatsMonitor()

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private unowned let core: AppCore

    @ObservationIgnored private var menuBar: SystemStatsMenuBarController?
    @ObservationIgnored private var panel: SystemStatsPanelController?
    @ObservationIgnored private var isObservingMonitor = false
    @ObservationIgnored private var lastFocusedModule: SystemStatsModule?

    init(settings: AppSettings, appIndex: AppIndex, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.core = core
    }

    // MARK: - Lifecycle

    func applyEnabled() {
        let enabled = settings.systemStatsEnabled
        appIndex.setCommandsVisible(Set(SettingsTab.systemStats.ownedCommands), enabled)
        guard enabled else {
            teardownEverything()
            return
        }
        applyConfiguration()
    }

    func applyConfiguration() {
        guard settings.systemStatsEnabled else {
            teardownEverything()
            return
        }
        let entries = configuredMenuBarEntries()
        let activeModules = Set(entries.map(\.module))
        let panelVisible = panel?.isVisible ?? false
        let showMenuBar = settings.systemStatsMenuBarVisible && !entries.isEmpty

        if showMenuBar {
            let controller = ensureMenuBar()
            controller.sync(
                entries: entries,
                combined: settings.systemStatsCombinedMenuBar,
                interval: settings.systemStatsUpdateInterval,
                monitor: monitor)
            startObservingMonitorIfNeeded()
        } else {
            menuBar?.removeAll()
            menuBar = nil
            isObservingMonitor = false
        }

        // Zero background sampling when neither menu bar nor panel needs live updates.
        let shouldRun = showMenuBar || panelVisible
        monitor.configure(
            modules: activeModules,
            interval: settings.systemStatsUpdateInterval,
            detailActive: panelVisible,
            shouldRun: shouldRun)
    }

    func prepareForTermination() {
        teardownEverything()
    }

    // MARK: - User Actions

    func showStatsPanel(from anchorButton: NSStatusBarButton? = nil, focusedModule: SystemStatsModule? = nil) {
        guard settings.systemStatsEnabled else {
            core.showMessage(String(localized: "Enable System Stats in Settings"), tone: .neutral)
            openSettings()
            return
        }
        let panelController = ensurePanel()
        lastFocusedModule = focusedModule
        let enabledModules = SystemStatsConfiguration.enabledModules(in: settings.systemStatsSensors)

        monitor.configure(
            modules: Set(enabledModules),
            interval: settings.systemStatsUpdateInterval,
            detailActive: true,
            shouldRun: true)

        let view = SystemStatsPanelView(
            monitor: monitor,
            settings: settings,
            selectedFilter: focusedModule,
            onSelectInterval: { [weak self] interval in
                self?.settings.systemStatsUpdateInterval = interval
            },
            onOpenProcesses: { [weak self] in
                self?.openProcesses()
            },
            onOpenSettings: { [weak self] in
                self?.openSettings()
            },
            onCopyIP: { [weak self] ip in
                self?.copyIPAddress(ip)
            },
            onResetNetworkSession: { [weak self] in
                self?.monitor.resetNetworkSession()
            })

        panelController.show(content: view, anchorButton: anchorButton)
    }

    func toggleStatsPanel(from anchorButton: NSStatusBarButton? = nil, focusedModule: SystemStatsModule? = nil) {
        if let panel, panel.isVisible, focusedModule == lastFocusedModule {
            panel.hide()
            return
        }
        showStatsPanel(from: anchorButton, focusedModule: focusedModule)
    }

    func toggleMenuBar() {
        guard settings.systemStatsEnabled else {
            core.showMessage(String(localized: "Enable System Stats in Settings"), tone: .neutral)
            openSettings()
            return
        }
        settings.systemStatsMenuBarVisible.toggle()
        core.showMessage(
            settings.systemStatsMenuBarVisible
                ? String(localized: "System Stats Menu Bar Shown")
                : String(localized: "System Stats Menu Bar Hidden"))
    }

    func openProcesses() {
        panel?.hide()
        core.processesCoordinator.show()
    }

    func openSettings() {
        panel?.hide()
        core.settingsCoordinator.showSettings(tab: .systemStats)
    }

    func copyIPAddress(_ address: String) {
        guard Paster.copyPlainText(address) else { return }
        core.showMessage(String(localized: "Copied \(address)"))
    }

    // MARK: - Internals

    private func configuredMenuBarEntries() -> [(module: SystemStatsModule, style: SystemStatsDisplayStyle)] {
        let sensors = SystemStatsConfiguration.sanitize(settings.systemStatsSensors)
        return sensors.filter(\.isEnabled).map { sensor in
            let style = sensor.style ?? settings.systemStatsDisplayStyle
            return (module: sensor.module, style: style)
        }
    }

    private func ensureMenuBar() -> SystemStatsMenuBarController {
        if let menuBar { return menuBar }
        let controller = SystemStatsMenuBarController()
        controller.onSelectModule = { [weak self] module, button in
            self?.toggleStatsPanel(from: button, focusedModule: module)
        }
        controller.onOpenProcesses = { [weak self] in
            self?.openProcesses()
        }
        controller.onSelectInterval = { [weak self] interval in
            self?.settings.systemStatsUpdateInterval = interval
        }
        controller.onToggleCombined = { [weak self] in
            self?.settings.systemStatsCombinedMenuBar.toggle()
        }
        controller.onHideMenuBar = { [weak self] in
            self?.settings.systemStatsMenuBarVisible = false
        }
        controller.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        menuBar = controller
        return controller
    }

    private func ensurePanel() -> SystemStatsPanelController {
        if let panel { return panel }
        let controller = SystemStatsPanelController()
        controller.onClose = { [weak self] in
            self?.panelDidClose()
        }
        panel = controller
        return controller
    }

    private func panelDidClose() {
        lastFocusedModule = nil
        applyConfiguration()
    }

    private func startObservingMonitorIfNeeded() {
        guard !isObservingMonitor else { return }
        isObservingMonitor = true
        observeMonitor()
    }

    private func observeMonitor() {
        guard isObservingMonitor, let menuBar else { return }
        withObservationTracking {
            _ = monitor.cpu
            _ = monitor.memory
            _ = monitor.network
            _ = monitor.disk
            _ = monitor.battery
            menuBar.render(monitor: monitor)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeMonitor()
            }
        }
    }

    private func teardownEverything() {
        isObservingMonitor = false
        lastFocusedModule = nil
        panel?.tearDown()
        panel = nil
        menuBar?.removeAll()
        menuBar = nil
        monitor.stop()
    }
}
