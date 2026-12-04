import SwiftUI

/// Fuzzy-searchable palette screen for all paired Bluetooth devices, batteries and quick actions.
struct BluetoothDevicesScreen: PaletteScreen {
    let coordinator: BluetoothCoordinator
    let query: String

    var rows: [BluetoothDevice] {
        BluetoothDeviceQuery.filter(
            coordinator.devices,
            query: query,
            pinnedAddresses: coordinator.pinnedAddresses,
            favoriteAddresses: coordinator.favoriteAddresses
        )
    }

    var primaryActionTitle: String { String(localized: "Toggle Connection") }

    private func row(at selection: Int) -> BluetoothDevice? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        row(at: selection) != nil
    }

    func hasActions(at selection: Int) -> Bool {
        row(at: selection) != nil
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let device = row(at: selection) else { return nil }
        let isPinned = coordinator.isPinned(address: device.address)
        let togglePowerTitle = coordinator.isPoweredOn
            ? String(localized: "Turn Bluetooth Off")
            : String(localized: "Turn Bluetooth On")

        return PopoverMenuContent(
            header: device.name,
            items: [
                PopoverMenuItem(
                    title: device.isConnected ? String(localized: "Disconnect") : String(localized: "Connect"),
                    systemImage: device.isConnected ? "bolt.slash.fill" : "bolt.fill",
                    shortcut: "↵"
                ) {
                    coordinator.toggleConnection(address: device.address, allowDisconnectIfProtected: true)
                },
                PopoverMenuItem(
                    title: isPinned
                        ? String(localized: "Unpin from Menu Bar")
                        : String(localized: "Pin to Menu Bar"),
                    systemImage: isPinned ? "pin.slash" : "pin"
                ) {
                    coordinator.togglePinned(device: device)
                },
                PopoverMenuItem(
                    title: String(localized: "Copy Address"),
                    systemImage: "doc.on.doc",
                    startsSection: true
                ) {
                    coordinator.copyAddress(device.address)
                },
                PopoverMenuItem(
                    title: String(localized: "Refresh Devices & Batteries"),
                    systemImage: "arrow.clockwise"
                ) {
                    coordinator.refresh(includeRSSI: true)
                },
                PopoverMenuItem(
                    title: togglePowerTitle,
                    systemImage: "power",
                    startsSection: true
                ) {
                    coordinator.toggleBluetoothPower()
                },
                PopoverMenuItem(
                    title: String(localized: "Open macOS Bluetooth Settings"),
                    systemImage: "gearshape"
                ) {
                    coordinator.openSystemBluetoothSettings()
                },
                PopoverMenuItem(
                    title: String(localized: "Bluetooth Settings…"),
                    systemImage: "slider.horizontal.3"
                ) {
                    coordinator.openSettings()
                }
            ]
        )
    }

    func activate(at selection: Int) {
        guard let device = row(at: selection) else { return }
        coordinator.toggleConnection(address: device.address, allowDisconnectIfProtected: true)
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool { false }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let items = rows
        guard !items.isEmpty else {
            let emptyText: String
            if !coordinator.isPoweredOn {
                emptyText = String(localized: "Bluetooth is turned off")
            } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                emptyText = String(localized: "No paired Bluetooth devices found")
            } else {
                emptyText = String(localized: "No matching Bluetooth devices")
            }
            return AnyView(EmptyResults(text: emptyText))
        }

        let selectedID = items.indices.contains(selection) ? items[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: items,
                selectedID: selectedID,
                scroll: scroll,
                onActivate: { device in
                    if let index = items.firstIndex(of: device) { activate(at: index) }
                }
            ) { device, selected in
                BluetoothDeviceRowView(
                    device: device,
                    isPinned: coordinator.isPinned(address: device.address),
                    isBusy: coordinator.isBusy(address: device.address),
                    selected: selected
                )
            }
        )
    }
}

private struct BluetoothDeviceRowView: View {
    let device: BluetoothDevice
    let isPinned: Bool
    let isBusy: Bool
    let selected: Bool

    private var detailText: String {
        if isBusy {
            return device.isConnected
                ? String(localized: "Disconnecting…")
                : String(localized: "Connecting…")
        }
        var parts: [String] = []
        if let battery = device.battery?.compactLabel {
            parts.append(battery)
        } else {
            parts.append(device.category.localizedTitle)
        }
        if let quality = device.signalQuality {
            parts.append(quality.localizedTitle)
        }
        return parts.joined(separator: " · ")
    }

    private var trailingText: String {
        if isBusy { return String(localized: "Working…") }
        let state = device.isConnected ? String(localized: "Connected") : String(localized: "Disconnected")
        return isPinned ? "\(String(localized: "Pinned")) · \(state)" : state
    }

    var body: some View {
        PaletteListRow(
            title: device.name,
            detail: detailText,
            trailing: trailingText,
            selected: selected
        ) {
            IconTile(symbol: device.symbolName, tint: device.isConnected ? .blue : .gray)
        }
    }
}
