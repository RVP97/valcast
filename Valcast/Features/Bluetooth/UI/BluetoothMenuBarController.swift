import AppKit

/// Owns the unified Bluetooth/Battery overview status item and every pinned quick-connect status item.
@MainActor
final class BluetoothMenuBarController: NSObject {
    private static let badgeFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize(for: .small), weight: .medium)

    private unowned let coordinator: BluetoothCoordinator
    private var overviewItem: NSStatusItem?
    private let overviewPanel = BluetoothOverviewPanel()
    private var pinnedItems: [String: PinnedStatusItem] = [:]

    init(coordinator: BluetoothCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    func reconcile(
        showsOverview: Bool,
        overviewStyle: BluetoothOverviewStyle,
        pinned: [BluetoothPinnedDevice],
        devices: [BluetoothDevice],
        busyAddresses: Set<String>,
        isPoweredOn: Bool
    ) {
        reconcileOverview(
            shows: showsOverview,
            style: overviewStyle,
            devices: devices,
            isPoweredOn: isPoweredOn
        )
        reconcilePinned(
            pinned: pinned,
            devices: devices,
            busyAddresses: busyAddresses
        )
    }

    func removeAll() {
        overviewPanel.close()
        if let overviewItem {
            NSStatusBar.system.removeStatusItem(overviewItem)
            self.overviewItem = nil
        }
        for entry in pinnedItems.values {
            entry.remove()
        }
        pinnedItems.removeAll()
    }

    // MARK: - Unified Overview Status Item

    private func reconcileOverview(
        shows: Bool,
        style: BluetoothOverviewStyle,
        devices: [BluetoothDevice],
        isPoweredOn: Bool
    ) {
        guard shows else {
            overviewPanel.close()
            if let overviewItem {
                NSStatusBar.system.removeStatusItem(overviewItem)
                self.overviewItem = nil
            }
            return
        }

        let item: NSStatusItem
        if let existing = overviewItem {
            item = existing
        } else {
            let created = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            created.autosaveName = "BluetoothOverview"
            if let button = created.button {
                button.imagePosition = .imageLeading
                button.target = self
                button.action = #selector(handleOverviewClick(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            overviewItem = created
            item = created
        }

        guard let button = item.button else { return }
        if let image = NSImage(named: NSImage.Name("bluetooth")) {
            let resized = image.copy() as? NSImage ?? image
            resized.size = NSSize(width: 15, height: 15)
            resized.isTemplate = true
            button.image = resized
        } else {
            let fallback = NSImage(
                systemSymbolName: "dot.radiowaves.left.and.right",
                accessibilityDescription: String(localized: "Bluetooth"))
            fallback?.isTemplate = true
            button.image = fallback
        }
        button.alphaValue = isPoweredOn ? 1.0 : 0.45

        let connected = devices.filter(\.isConnected)
        let badgeText: String? = switch style {
        case .iconOnly:
            nil
        case .iconAndLowestBattery:
            connected.compactMap { $0.battery?.primaryLevel }.min().map { "\($0)%" }
        case .iconAndConnectedCount:
            connected.isEmpty ? nil : "\(connected.count)"
        }

        if let badgeText, isPoweredOn {
            item.length = NSStatusItem.variableLength
            button.attributedTitle = NSAttributedString(
                string: " " + badgeText,
                attributes: [.font: Self.badgeFont]
            )
        } else {
            item.length = NSStatusItem.squareLength
            button.title = ""
        }

        button.toolTip = overviewTooltip(connected: connected, isPoweredOn: isPoweredOn)
        button.setAccessibilityLabel(String(localized: "Bluetooth & Batteries"))
    }

    private func overviewTooltip(connected: [BluetoothDevice], isPoweredOn: Bool) -> String {
        guard isPoweredOn else { return String(localized: "Bluetooth is Off") }
        guard !connected.isEmpty else { return String(localized: "Bluetooth — No connected devices") }
        let lines = connected.map { device -> String in
            if let detail = device.battery?.detailLabel {
                return "\(device.name): \(detail)"
            }
            return device.name
        }
        return lines.joined(separator: "\n")
    }

    @objc private func handleOverviewClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary =
            event?.type == .rightMouseUp
            || !(event?.modifierFlags.isDisjoint(with: [.control, .option]) ?? true)
        if isSecondary {
            overviewPanel.close()
            guard let overviewItem else { return }
            let menu = buildOverviewContextMenu()
            // Attached only for this click so left-click always toggles the Liquid Glass panel.
            overviewItem.menu = menu
            sender.performClick(nil)
            overviewItem.menu = nil
            return
        }

        if !overviewPanel.isVisible {
            coordinator.refresh(includeRSSI: true)
        }
        overviewPanel.toggle(relativeTo: sender, coordinator: coordinator) {}
    }

    private func buildOverviewContextMenu() -> NSMenu {
        let menu = NSMenu()
        let powerTitle = coordinator.isPoweredOn
            ? String(localized: "Turn Bluetooth Off")
            : String(localized: "Turn Bluetooth On")
        menu.addItem(makeItem(powerTitle, action: #selector(togglePower)))
        menu.addItem(makeItem(String(localized: "Refresh Devices & Batteries"), action: #selector(refreshDevices)))
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Search Bluetooth Devices…"), action: #selector(openDevicesScreen)))
        menu.addItem(makeItem(String(localized: "Open macOS Bluetooth Settings…"), action: #selector(openSystemBluetooth)))
        menu.addItem(makeItem(String(localized: "Bluetooth Settings…"), action: #selector(openSettings)))
        return menu
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func togglePower() { coordinator.toggleBluetoothPower() }
    @objc private func refreshDevices() { coordinator.refresh(includeRSSI: true) }
    @objc private func openDevicesScreen() { coordinator.showDevicesScreen() }
    @objc private func openSystemBluetooth() { coordinator.openSystemBluetoothSettings() }
    @objc private func openSettings() { coordinator.openSettings() }

    // MARK: - ToothFairy-Style Pinned Device Status Items

    private func reconcilePinned(
        pinned: [BluetoothPinnedDevice],
        devices: [BluetoothDevice],
        busyAddresses: Set<String>
    ) {
        let desired = Set(pinned.map(\.address))
        for address in pinnedItems.keys where !desired.contains(address) {
            pinnedItems[address]?.remove()
            pinnedItems.removeValue(forKey: address)
        }

        let devicesByAddress = Dictionary(uniqueKeysWithValues: devices.map { ($0.address, $0) })
        for config in pinned {
            let item = pinnedItems[config.address] ?? {
                let created = PinnedStatusItem(address: config.address, coordinator: coordinator)
                pinnedItems[config.address] = created
                return created
            }()
            item.update(
                config: config,
                device: devicesByAddress[config.address],
                isBusy: busyAddresses.contains(config.address)
            )
        }
    }
}

@MainActor
private final class PinnedStatusItem: NSObject {
    private static let badgeFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize(for: .small), weight: .medium)

    let address: String
    private unowned let coordinator: BluetoothCoordinator
    private let status: NSStatusItem
    private var currentConfig: BluetoothPinnedDevice?
    private var currentDevice: BluetoothDevice?

    init(address: String, coordinator: BluetoothCoordinator) {
        self.address = address
        self.coordinator = coordinator
        self.status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        status.autosaveName = "BluetoothPinned.\(address)"
        if let button = status.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(handleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    func update(config: BluetoothPinnedDevice, device: BluetoothDevice?, isBusy: Bool) {
        currentConfig = config
        currentDevice = device
        guard let button = status.button else { return }

        let connected = device?.isConnected ?? false
        let name = device?.name ?? config.cachedName
        let category = device?.category ?? config.cachedCategory
        let symbol = config.resolvedSymbol(connected: connected, liveCategory: device?.category)

        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
        image?.isTemplate = true
        button.image = image

        // Hollow/dimmed when disconnected and solid when connected for instant ToothFairy clarity.
        if isBusy {
            button.alphaValue = 0.72
        } else if connected {
            button.alphaValue = 1.0
        } else {
            button.alphaValue = category.hasDistinctOutlineSymbol ? 0.65 : 0.40
        }

        let badge: String?
        if isBusy {
            badge = "…"
        } else if connected, config.showBatteryPercent, let percent = device?.battery?.menuBarBadge {
            badge = percent
        } else {
            badge = nil
        }

        if let badge {
            status.length = NSStatusItem.variableLength
            button.attributedTitle = NSAttributedString(
                string: " " + badge,
                attributes: [.font: Self.badgeFont]
            )
        } else {
            status.length = NSStatusItem.squareLength
            button.title = ""
        }

        button.toolTip = buildTooltip(name: name, device: device, config: config, isBusy: isBusy)
        button.setAccessibilityLabel(name)
    }

    func remove() {
        NSStatusBar.system.removeStatusItem(status)
    }

    private func buildTooltip(
        name: String, device: BluetoothDevice?, config: BluetoothPinnedDevice, isBusy: Bool
    ) -> String {
        if isBusy {
            let connected = device?.isConnected ?? false
            return connected
                ? String(localized: "\(name) — Disconnecting…")
                : String(localized: "\(name) — Connecting…")
        }
        guard let device, device.isConnected else {
            return String(localized: "\(name) — Disconnected\nClick to connect")
        }
        let batteryPart = device.battery?.detailLabel.map { " (\($0))" } ?? ""
        let hint = config.preventAccidentalDisconnect
            ? String(localized: "Option-click to disconnect")
            : String(localized: "Click to disconnect")
        return "\(name) — \(String(localized: "Connected"))\(batteryPart)\n\(hint)"
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let modifiers = event?.modifierFlags ?? []
        let isRightClick = event?.type == .rightMouseUp || modifiers.contains(.control)
        if isRightClick {
            let menu = buildContextMenu()
            status.menu = menu
            sender.performClick(nil)
            status.menu = nil
            return
        }

        let optionHeld = modifiers.contains(.option)
        let allowDisconnect = !(currentConfig?.preventAccidentalDisconnect ?? false) || optionHeld
        coordinator.toggleConnection(address: address, allowDisconnectIfProtected: allowDisconnect)
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        let name = currentDevice?.name ?? currentConfig?.cachedName ?? address
        let connected = currentDevice?.isConnected ?? false

        let header = NSMenuItem(
            title: connected
                ? "\(name) — \(String(localized: "Connected"))"
                : "\(name) — \(String(localized: "Disconnected"))",
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)

        if let detail = currentDevice?.battery?.detailLabel {
            let batteryItem = NSMenuItem(title: detail, action: nil, keyEquivalent: "")
            batteryItem.isEnabled = false
            menu.addItem(batteryItem)
        }

        menu.addItem(.separator())
        let toggleTitle = connected ? String(localized: "Disconnect") : String(localized: "Connect")
        menu.addItem(makeItem(toggleTitle, action: #selector(toggleDevice)))

        if let config = currentConfig {
            menu.addItem(.separator())
            let showBattery = makeItem(
                String(localized: "Show Battery Percentage"),
                action: #selector(toggleShowBattery)
            )
            showBattery.state = config.showBatteryPercent ? .on : .off
            menu.addItem(showBattery)

            let protect = makeItem(
                String(localized: "Prevent Accidental Disconnect"),
                action: #selector(toggleProtectDisconnect)
            )
            protect.state = config.preventAccidentalDisconnect ? .on : .off
            menu.addItem(protect)
        }

        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Unpin from Menu Bar"), action: #selector(unpin)))
        menu.addItem(makeItem(String(localized: "Bluetooth Settings…"), action: #selector(openSettings)))
        return menu
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleDevice() {
        coordinator.toggleConnection(address: address, allowDisconnectIfProtected: true)
    }

    @objc private func toggleShowBattery() {
        guard var config = currentConfig else { return }
        config.showBatteryPercent.toggle()
        coordinator.updatePinned(config)
    }

    @objc private func toggleProtectDisconnect() {
        guard var config = currentConfig else { return }
        config.preventAccidentalDisconnect.toggle()
        coordinator.updatePinned(config)
    }

    @objc private func unpin() {
        coordinator.unpin(address: address)
    }

    @objc private func openSettings() {
        coordinator.openSettings()
    }
}
