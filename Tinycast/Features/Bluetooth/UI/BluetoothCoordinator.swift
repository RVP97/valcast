import AppKit
import Foundation
import SwiftUI

/// Owns Bluetooth monitoring, device connection actions, menu bar icons, HUDs and battery alerts.
@MainActor
@Observable
final class BluetoothCoordinator {
    static let commands: Set<CommandID> = [
        .bluetoothDevices,
        .connectFavoriteBluetooth1,
        .connectFavoriteBluetooth2,
        .connectFavoriteBluetooth3,
        .disconnectAllBluetooth
    ]

    private static let batteryPollInterval: Duration = .seconds(60)
    private static let postConnectBatteryDelay: Duration = .seconds(2.5)

    private(set) var devices: [BluetoothDevice] = []
    private(set) var macBattery: MacBatteryStatus?
    private(set) var isPoweredOn = false
    private(set) var busyAddresses: Set<String> = []
    private(set) var isRefreshing = false

    private let settings: AppSettings
    private let appIndex: AppIndex
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    @ObservationIgnored private var monitor: BluetoothMonitor?
    @ObservationIgnored private var menuBar: BluetoothMenuBarController?
    @ObservationIgnored private var hudPresenter: HUDPresenter?
    @ObservationIgnored private var alertPolicy = BluetoothBatteryAlertPolicy()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var batteryPollTask: Task<Void, Never>?
    @ObservationIgnored private var postConnectTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var actionTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var suppressedEventAddresses: Set<String> = []

    init(
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    var lowBatteryThreshold: Int {
        settings.bluetoothLowBatteryThreshold
    }

    var pinnedDevices: [BluetoothPinnedDevice] {
        BluetoothPinnedDevice.decodeList(from: settings.bluetoothPinnedDevices)
    }

    var pinnedAddresses: Set<String> {
        Set(pinnedDevices.map(\.address))
    }

    var favoriteAddresses: [String] {
        [
            settings.bluetoothFavorite1Address,
            settings.bluetoothFavorite2Address,
            settings.bluetoothFavorite3Address
        ].filter { !$0.isEmpty }
    }

    var sortedDevices: [BluetoothDevice] {
        BluetoothDeviceQuery.sort(
            devices,
            pinnedAddresses: pinnedAddresses,
            favoriteAddresses: favoriteAddresses
        )
    }

    func isPinned(address: String) -> Bool {
        pinnedAddresses.contains(BluetoothBattery.normalizeAddress(address))
    }

    func isBusy(address: String) -> Bool {
        busyAddresses.contains(BluetoothBattery.normalizeAddress(address))
    }

    // MARK: - Lifecycle

    func applyEnabled() {
        appIndex.setCommandsVisible(Self.commands, settings.bluetoothEnabled)
        guard settings.bluetoothEnabled else {
            teardown()
            return
        }

        if monitor == nil {
            let newMonitor = BluetoothMonitor()
            newMonitor.start(
                onConnect: { [weak self] address in self?.handleDeviceConnectedEvent(address: address) },
                onDisconnect: { [weak self] address in self?.handleDeviceDisconnectedEvent(address: address) },
                onSystemChange: { [weak self] in self?.refresh(includeRSSI: false) }
            )
            monitor = newMonitor
        }

        reconcileMenuBar()
        refresh(includeRSSI: false)
    }

    func reconcileMenuBar() {
        guard settings.bluetoothEnabled else {
            menuBar?.removeAll()
            menuBar = nil
            reconcileBatteryPoll()
            return
        }
        let pinned = pinnedDevices
        let needsController = settings.bluetoothShowsMenuBarOverview || !pinned.isEmpty
        if needsController {
            let controller = menuBar ?? BluetoothMenuBarController(coordinator: self)
            menuBar = controller
            controller.reconcile(
                showsOverview: settings.bluetoothShowsMenuBarOverview,
                overviewStyle: settings.bluetoothOverviewStyle,
                pinned: pinned,
                devices: devices,
                busyAddresses: busyAddresses,
                isPoweredOn: isPoweredOn
            )
        } else {
            menuBar?.removeAll()
            menuBar = nil
        }
        reconcileBatteryPoll()
    }

    func prepareForTermination() {
        teardown()
    }

    private func teardown() {
        monitor?.stop()
        monitor = nil
        refreshTask?.cancel()
        refreshTask = nil
        batteryPollTask?.cancel()
        batteryPollTask = nil
        for task in postConnectTasks.values { task.cancel() }
        postConnectTasks.removeAll()
        for task in actionTasks.values { task.cancel() }
        actionTasks.removeAll()
        suppressedEventAddresses.removeAll()
        menuBar?.removeAll()
        menuBar = nil
        hudPresenter?.dismiss()
        hudPresenter = nil
        alertPolicy.reset()
        devices = []
        macBattery = nil
        isPoweredOn = false
        busyAddresses = []
        isRefreshing = false
    }

    // MARK: - Refresh & Polling

    func refresh(includeRSSI: Bool = false) {
        guard settings.bluetoothEnabled else { return }
        refreshTask?.cancel()
        isRefreshing = true
        refreshTask = Task { [weak self] in
            let snapshot = await BluetoothDeviceScanner.captureSnapshot(includeRSSI: includeRSSI)
            guard let self, !Task.isCancelled, self.settings.bluetoothEnabled else { return }
            self.applySnapshot(snapshot)
        }
    }

    private func applySnapshot(_ snapshot: BluetoothDeviceScanner.Snapshot) {
        isRefreshing = false
        isPoweredOn = snapshot.isPoweredOn
        devices = snapshot.devices
        macBattery = snapshot.macBattery
        syncPinnedMetadata(with: snapshot.devices)
        evaluateLowBatteryAlerts()
        reconcileMenuBar()
    }

    private func reconcileBatteryPoll() {
        let hasConnected = devices.contains(where: \.isConnected)
        let needsMonitoring =
            settings.bluetoothShowsMenuBarOverview
            || !pinnedDevices.isEmpty
            || settings.bluetoothLowBatteryAlertEnabled
        let shouldPoll = settings.bluetoothEnabled && hasConnected && needsMonitoring

        guard shouldPoll else {
            batteryPollTask?.cancel()
            batteryPollTask = nil
            return
        }
        guard batteryPollTask == nil else { return }

        batteryPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.batteryPollInterval)
                guard let self, !Task.isCancelled, self.settings.bluetoothEnabled else { break }
                let snapshot = await BluetoothDeviceScanner.captureSnapshot(includeRSSI: false)
                guard !Task.isCancelled, self.settings.bluetoothEnabled else { break }
                self.applySnapshot(snapshot)
                if !self.devices.contains(where: \.isConnected) { break }
            }
            self?.batteryPollTask = nil
        }
    }

    private func evaluateLowBatteryAlerts() {
        let alerts = alertPolicy.evaluate(
            devices: devices,
            threshold: settings.bluetoothLowBatteryThreshold,
            alertsEnabled: settings.bluetoothLowBatteryAlertEnabled
        )
        guard let first = alerts.first else { return }
        let badge = first.componentLabel ?? "\(first.level)%"
        BluetoothSoundPlayer.play(.lowBattery, mode: settings.bluetoothSoundMode)
        showBluetoothHUD(
            symbol: first.category.connectedSymbol,
            title: first.deviceName,
            subtitle: String(localized: "Low Battery"),
            batteryBadge: badge,
            kind: .lowBattery
        )
    }

    // MARK: - Connection Events

    private func handleDeviceConnectedEvent(address: String) {
        guard settings.bluetoothEnabled else { return }
        let normalized = BluetoothBattery.normalizeAddress(address)
        let suppressHUD = suppressedEventAddresses.remove(normalized) != nil

        Task { [weak self] in
            let snapshot = await BluetoothDeviceScanner.captureSnapshot(includeRSSI: false)
            guard let self, self.settings.bluetoothEnabled else { return }
            self.applySnapshot(snapshot)
            if !suppressHUD, let device = snapshot.devices.first(where: { $0.address == normalized }) {
                self.notifyConnectionChange(device: device, connected: true)
            }
        }

        // AirPods and HID devices often populate IORegistry battery keys ~1–2s after connect.
        postConnectTasks[normalized]?.cancel()
        postConnectTasks[normalized] = Task { [weak self] in
            try? await Task.sleep(for: Self.postConnectBatteryDelay)
            guard let self, !Task.isCancelled, self.settings.bluetoothEnabled else { return }
            self.postConnectTasks.removeValue(forKey: normalized)
            let snapshot = await BluetoothDeviceScanner.captureSnapshot(includeRSSI: false)
            guard !Task.isCancelled, self.settings.bluetoothEnabled else { return }
            self.applySnapshot(snapshot)
        }
    }

    private func handleDeviceDisconnectedEvent(address: String) {
        guard settings.bluetoothEnabled else { return }
        let normalized = BluetoothBattery.normalizeAddress(address)
        postConnectTasks[normalized]?.cancel()
        postConnectTasks.removeValue(forKey: normalized)
        let suppressHUD = suppressedEventAddresses.remove(normalized) != nil
        let previous = devices.first(where: { $0.address == normalized })

        Task { [weak self] in
            let snapshot = await BluetoothDeviceScanner.captureSnapshot(includeRSSI: false)
            guard let self, self.settings.bluetoothEnabled else { return }
            self.applySnapshot(snapshot)
            if !suppressHUD, let device = snapshot.devices.first(where: { $0.address == normalized }) ?? previous {
                self.notifyConnectionChange(device: device, connected: false)
            }
        }
    }

    // MARK: - User Actions

    func toggleConnection(address: String, allowDisconnectIfProtected: Bool = true) {
        guard settings.bluetoothEnabled else { return }
        let normalized = BluetoothBattery.normalizeAddress(address)
        guard !busyAddresses.contains(normalized) else { return }
        let device = devices.first(where: { $0.address == normalized })
        if device?.isConnected == true {
            guard allowDisconnectIfProtected else {
                let name = device?.name ?? pinnedDevices.first(where: { $0.address == normalized })?.cachedName
                    ?? normalized
                showBluetoothHUD(
                    symbol: device?.category.connectedSymbol ?? "dot.radiowaves.left.and.right",
                    title: name,
                    subtitle: String(localized: "Already connected · Option-click to disconnect"),
                    batteryBadge: device?.battery?.menuBarBadge,
                    kind: .info
                )
                return
            }
            disconnect(address: normalized)
        } else {
            connect(address: normalized)
        }
    }

    func connect(address: String) {
        guard settings.bluetoothEnabled else { return }
        let normalized = BluetoothBattery.normalizeAddress(address)
        guard !busyAddresses.contains(normalized) else { return }

        busyAddresses.insert(normalized)
        reconcileMenuBar()
        actionTasks[normalized]?.cancel()
        actionTasks[normalized] = Task { [weak self] in
            let result = await BluetoothDeviceScanner.connect(address: normalized)
            guard let self, !Task.isCancelled, self.settings.bluetoothEnabled else { return }
            self.busyAddresses.remove(normalized)
            self.actionTasks.removeValue(forKey: normalized)

            let snapshot = await BluetoothDeviceScanner.captureSnapshot(includeRSSI: false)
            guard !Task.isCancelled, self.settings.bluetoothEnabled else { return }
            self.applySnapshot(snapshot)

            let device = snapshot.devices.first(where: { $0.address == normalized })
            switch result {
            case .succeeded:
                self.suppressedEventAddresses.insert(normalized)
                if let device {
                    self.notifyConnectionChange(device: device, connected: true)
                }
            case .notFound:
                self.core.showMessage(String(localized: "Bluetooth device not found"), tone: .danger)
            case .failed:
                let name = device?.name ?? normalized
                self.core.showMessage(
                    String(localized: "Could not connect to \(name)"),
                    tone: .danger
                )
            }
        }
    }

    func disconnect(address: String) {
        guard settings.bluetoothEnabled else { return }
        let normalized = BluetoothBattery.normalizeAddress(address)
        guard !busyAddresses.contains(normalized) else { return }

        let previous = devices.first(where: { $0.address == normalized })
        busyAddresses.insert(normalized)
        reconcileMenuBar()
        actionTasks[normalized]?.cancel()
        actionTasks[normalized] = Task { [weak self] in
            let result = await BluetoothDeviceScanner.disconnect(address: normalized)
            guard let self, !Task.isCancelled, self.settings.bluetoothEnabled else { return }
            self.busyAddresses.remove(normalized)
            self.actionTasks.removeValue(forKey: normalized)

            let snapshot = await BluetoothDeviceScanner.captureSnapshot(includeRSSI: false)
            guard !Task.isCancelled, self.settings.bluetoothEnabled else { return }
            self.applySnapshot(snapshot)

            let device = snapshot.devices.first(where: { $0.address == normalized }) ?? previous
            switch result {
            case .succeeded:
                self.suppressedEventAddresses.insert(normalized)
                if let device {
                    self.notifyConnectionChange(device: device, connected: false)
                }
            case .notFound:
                self.core.showMessage(String(localized: "Bluetooth device not found"), tone: .danger)
            case .failed:
                let name = device?.name ?? normalized
                self.core.showMessage(
                    String(localized: "Could not disconnect \(name)"),
                    tone: .danger
                )
            }
        }
    }

    func toggleFavorite(slot: Int) {
        guard settings.bluetoothEnabled else { return }
        let address: String = switch slot {
        case 1: settings.bluetoothFavorite1Address
        case 2: settings.bluetoothFavorite2Address
        case 3: settings.bluetoothFavorite3Address
        default: ""
        }
        guard !address.isEmpty else {
            core.showMessage(
                String(localized: "Assign Favorite Bluetooth \(slot) in Settings first"),
                tone: .neutral
            )
            return
        }
        let normalized = BluetoothBattery.normalizeAddress(address)
        let protect = pinnedDevices.first(where: { $0.address == normalized })?.preventAccidentalDisconnect ?? false
        toggleConnection(address: normalized, allowDisconnectIfProtected: !protect)
    }

    func disconnectAll() {
        guard settings.bluetoothEnabled else { return }
        let connected = devices.filter(\.isConnected)
        guard !connected.isEmpty else {
            core.showMessage(String(localized: "No Bluetooth devices connected"), tone: .neutral)
            return
        }
        for device in connected {
            disconnect(address: device.address)
        }
    }

    func toggleBluetoothPower() {
        core.systemActionCoordinator.runSystemAction(id: .toggleBluetooth)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, self.settings.bluetoothEnabled else { return }
            self.refresh(includeRSSI: false)
        }
    }

    func togglePinned(device: BluetoothDevice) {
        var list = pinnedDevices
        if let index = list.firstIndex(where: { $0.address == device.address }) {
            list.remove(at: index)
        } else {
            list.append(
                BluetoothPinnedDevice(
                    address: device.address,
                    cachedName: device.name,
                    cachedCategory: device.category
                )
            )
        }
        settings.bluetoothPinnedDevices = BluetoothPinnedDevice.encodeList(list)
        reconcileMenuBar()
    }

    func updatePinned(_ updated: BluetoothPinnedDevice) {
        var list = pinnedDevices
        if let index = list.firstIndex(where: { $0.address == updated.address }) {
            list[index] = updated
            settings.bluetoothPinnedDevices = BluetoothPinnedDevice.encodeList(list)
            reconcileMenuBar()
        }
    }

    func unpin(address: String) {
        let normalized = BluetoothBattery.normalizeAddress(address)
        var list = pinnedDevices
        list.removeAll { $0.address == normalized }
        settings.bluetoothPinnedDevices = BluetoothPinnedDevice.encodeList(list)
        reconcileMenuBar()
    }

    func copyAddress(_ address: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
        core.showMessage(String(localized: "Copied Bluetooth Address"))
    }

    func openSystemBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    func showDevicesScreen() {
        guard settings.bluetoothEnabled else { return }
        refresh(includeRSSI: true)
        if paletteCoordinator.isVisible {
            core.palette.push(mode: .bluetooth)
        } else {
            paletteCoordinator.showPalette(mode: .bluetooth)
        }
    }

    func openSettings() {
        core.settingsCoordinator.showSettings(tab: .bluetooth)
    }

    // MARK: - HUD & Helpers

    private func notifyConnectionChange(device: BluetoothDevice, connected: Bool) {
        BluetoothSoundPlayer.play(
            connected ? .connected : .disconnected,
            mode: settings.bluetoothSoundMode
        )
        guard settings.bluetoothConnectionHUDEnabled else { return }
        showBluetoothHUD(
            symbol: connected ? device.category.connectedSymbol : device.category.disconnectedSymbol,
            title: device.name,
            subtitle: connected ? String(localized: "Connected") : String(localized: "Disconnected"),
            batteryBadge: connected ? device.battery?.compactLabel : nil,
            kind: connected ? .connected : .disconnected
        )
    }

    private func showBluetoothHUD(
        symbol: String,
        title: String,
        subtitle: String,
        batteryBadge: String?,
        kind: BluetoothHUDView.Kind
    ) {
        let presenter = hudPresenter ?? HUDPresenter(
            anchor: .edgeInset(Theme.Size.hudEdgeOffset),
            dwell: Theme.Duration.messageHUD,
            screen: { [settings] in settings.openOnCursorScreen ? .underCursor : .primary }
        )
        hudPresenter = presenter
        presenter.show(
            BluetoothHUDView(
                symbol: symbol,
                title: title,
                subtitle: subtitle,
                batteryBadge: batteryBadge,
                kind: kind
            ).environment(\.metrics, settings.interfaceSize.metrics)
        )
    }

    private func syncPinnedMetadata(with liveDevices: [BluetoothDevice]) {
        var list = pinnedDevices
        guard !list.isEmpty else { return }
        let byAddress = Dictionary(uniqueKeysWithValues: liveDevices.map { ($0.address, $0) })
        var changed = false
        for index in list.indices {
            if let live = byAddress[list[index].address],
                list[index].cachedName != live.name || list[index].cachedCategory != live.category
            {
                list[index].cachedName = live.name
                list[index].cachedCategory = live.category
                changed = true
            }
        }
        if changed {
            settings.bluetoothPinnedDevices = BluetoothPinnedDevice.encodeList(list)
        }
    }
}
