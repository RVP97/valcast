import SwiftUI

struct BluetoothSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var pairedDevices: [BluetoothDevice] = []
    @State private var isLoadingDevices = false

    private var pinnedDevices: [BluetoothPinnedDevice] {
        BluetoothPinnedDevice.decodeList(from: settings.bluetoothPinnedDevices)
    }

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.bluetoothEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .bluetoothEnable,
                        title: "Enable Bluetooth",
                        subtitle: "One-click device connections, battery overview, menu bar icons and low-battery alerts."
                    )
                }
            }
            .settingsAnchor(.bluetoothEnable)

            Section {
                Toggle(isOn: $settings.bluetoothShowsMenuBarOverview) {
                    SettingsRowTitle(.bluetoothMenuBar, "Show Battery Overview in Menu Bar")
                    Text("Display Mac and connected Bluetooth device batteries with one-click connect controls.")
                }
                .settingsEnabled(settings.bluetoothEnabled)

                Picker(selection: $settings.bluetoothOverviewStyle) {
                    ForEach(BluetoothOverviewStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                } label: {
                    SettingsRowTitle(.bluetoothMenuBar, "Overview Button Style")
                }
                .settingsEnabled(settings.bluetoothEnabled && settings.bluetoothShowsMenuBarOverview)
            } header: {
                SettingsSectionHeader(.bluetoothMenuBar)
            }

            Section {
                HStack {
                    Text("Pin favorite devices for dedicated one-click ToothFairy-style menu bar buttons.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        loadPairedDevices()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .disabled(isLoadingDevices)
                }

                if pairedDevices.isEmpty, pinnedDevices.isEmpty {
                    Text(isLoadingDevices ? "Loading paired devices…" : "No paired Bluetooth devices found.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(pairedDevices) { device in
                        PinnedDeviceSettingsRow(
                            device: device,
                            pinned: pinnedConfig(for: device.address),
                            onTogglePin: { togglePin(device: device) },
                            onUpdateConfig: { updatePinnedConfig($0) }
                        )
                    }

                    let liveAddresses = Set(pairedDevices.map(\.address))
                    let orphanedPins = pinnedDevices.filter { !liveAddresses.contains($0.address) }
                    ForEach(orphanedPins) { pin in
                        HStack {
                            Image(systemName: pin.cachedCategory.disconnectedSymbol)
                                .foregroundStyle(.secondary)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pin.cachedName)
                                Text(pin.address)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Unpin") {
                                removePin(address: pin.address)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.bluetoothPinned)
            }
            .settingsEnabled(settings.bluetoothEnabled)

            Section {
                Picker(selection: $settings.bluetoothFavorite1Address) {
                    favoriteOptions(current: settings.bluetoothFavorite1Address)
                } label: {
                    SettingsRowTitle(.bluetoothFavorites, "Favorite Device 1")
                }

                Picker(selection: $settings.bluetoothFavorite2Address) {
                    favoriteOptions(current: settings.bluetoothFavorite2Address)
                } label: {
                    SettingsRowTitle(.bluetoothFavorites, "Favorite Device 2")
                }

                Picker(selection: $settings.bluetoothFavorite3Address) {
                    favoriteOptions(current: settings.bluetoothFavorite3Address)
                } label: {
                    SettingsRowTitle(.bluetoothFavorites, "Favorite Device 3")
                }
            } header: {
                SettingsSectionHeader(.bluetoothFavorites)
            } footer: {
                Text("Bind a global hotkey to Connect Favorite Bluetooth 1–3 below for instant hands-free toggling.")
            }
            .settingsEnabled(settings.bluetoothEnabled)

            Section {
                Toggle(isOn: $settings.bluetoothConnectionHUDEnabled) {
                    SettingsRowTitle(.bluetoothAlerts, "Connection HUD")
                    Text("Show a brief HUD with device icon and battery level on connect or disconnect.")
                }
                .settingsEnabled(settings.bluetoothEnabled)

                Picker(selection: $settings.bluetoothSoundMode) {
                    ForEach(BluetoothSoundMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    SettingsRowTitle(.bluetoothAlerts, "Connection Sound")
                }
                .settingsEnabled(settings.bluetoothEnabled)

                Toggle(isOn: $settings.bluetoothLowBatteryAlertEnabled) {
                    SettingsRowTitle(.bluetoothAlerts, "Low-Battery Alerts")
                    Text("Warn once per charge cycle when a connected device drops below the threshold.")
                }
                .settingsEnabled(settings.bluetoothEnabled)

                Picker(selection: $settings.bluetoothLowBatteryThreshold) {
                    ForEach(BluetoothBatteryAlertPolicy.thresholdChoices, id: \.self) { level in
                        Text(verbatim: "\(level)%").tag(level)
                    }
                } label: {
                    SettingsRowTitle(.bluetoothAlerts, "Low-Battery Threshold")
                }
                .settingsEnabled(settings.bluetoothEnabled && settings.bluetoothLowBatteryAlertEnabled)
            } header: {
                SettingsSectionHeader(.bluetoothAlerts)
            }

            FeatureCommandsSection(owner: .bluetooth, anchor: .bluetoothCommands)
                .settingsEnabled(settings.bluetoothEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.bluetooth)
        .task(id: settings.bluetoothEnabled) {
            if settings.bluetoothEnabled {
                loadPairedDevices()
            } else {
                pairedDevices = []
            }
        }
    }

    @ViewBuilder
    private func favoriteOptions(current: String) -> some View {
        let knownAddresses = Set(pairedDevices.map(\.address))
        Text("None").tag("")
        if !current.isEmpty, !knownAddresses.contains(current) {
            Text(current).tag(current)
        }
        ForEach(pairedDevices) { device in
            Text(device.name).tag(device.address)
        }
    }

    private func loadPairedDevices() {
        guard settings.bluetoothEnabled else { return }
        isLoadingDevices = true
        Task {
            let snapshot = await BluetoothDeviceScanner.captureSnapshot(includeRSSI: false)
            pairedDevices = BluetoothDeviceQuery.sort(
                snapshot.devices,
                pinnedAddresses: Set(pinnedDevices.map(\.address))
            )
            isLoadingDevices = false
        }
    }

    private func pinnedConfig(for address: String) -> BluetoothPinnedDevice? {
        pinnedDevices.first { $0.address == address }
    }

    private func togglePin(device: BluetoothDevice) {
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
    }

    private func updatePinnedConfig(_ config: BluetoothPinnedDevice) {
        var list = pinnedDevices
        if let index = list.firstIndex(where: { $0.address == config.address }) {
            list[index] = config
            settings.bluetoothPinnedDevices = BluetoothPinnedDevice.encodeList(list)
        }
    }

    private func removePin(address: String) {
        var list = pinnedDevices
        list.removeAll { $0.address == address }
        settings.bluetoothPinnedDevices = BluetoothPinnedDevice.encodeList(list)
    }
}

private struct PinnedDeviceSettingsRow: View {
    let device: BluetoothDevice
    let pinned: BluetoothPinnedDevice?
    let onTogglePin: () -> Void
    let onUpdateConfig: (BluetoothPinnedDevice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: device.symbolName)
                    .foregroundStyle(device.isConnected ? Color.accentColor : Color.secondary)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 1) {
                    Text(device.name)
                    HStack(spacing: 6) {
                        Text(device.isConnected ? "Connected" : "Disconnected")
                            .font(.caption)
                            .foregroundStyle(device.isConnected ? Color.accentColor : Color.secondary)
                        if let battery = device.battery?.compactLabel {
                            Text(verbatim: "· \(battery)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                Toggle(
                    "Pin to Menu Bar",
                    isOn: Binding(
                        get: { pinned != nil },
                        set: { _ in onTogglePin() }
                    )
                )
                .toggleStyle(.switch)
                .labelsHidden()
                .accessibilityLabel(String(localized: "Pin \(device.name) to Menu Bar"))
            }

            if let pinned {
                HStack(spacing: 16) {
                    Toggle(
                        "Show Battery %",
                        isOn: Binding(
                            get: { pinned.showBatteryPercent },
                            set: { newValue in
                                var copy = pinned
                                copy.showBatteryPercent = newValue
                                onUpdateConfig(copy)
                            }
                        )
                    )
                    .controlSize(.small)

                    Toggle(
                        "Prevent Accidental Disconnect",
                        isOn: Binding(
                            get: { pinned.preventAccidentalDisconnect },
                            set: { newValue in
                                var copy = pinned
                                copy.preventAccidentalDisconnect = newValue
                                onUpdateConfig(copy)
                            }
                        )
                    )
                    .controlSize(.small)
                }
                .padding(.leading, 30)
            }
        }
        .padding(.vertical, 2)
    }
}
