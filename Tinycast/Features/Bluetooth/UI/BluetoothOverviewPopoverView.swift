import SwiftUI

struct BluetoothOverviewPopoverView: View {
    let coordinator: BluetoothCoordinator
    let onDismiss: () -> Void

    private var connectedDevices: [BluetoothDevice] {
        coordinator.sortedDevices.filter(\.isConnected)
    }

    private var disconnectedDevices: [BluetoothDevice] {
        coordinator.sortedDevices.filter { !$0.isConnected }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.Colors.separator)

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    if let macBattery = coordinator.macBattery {
                        MacBatteryCard(battery: macBattery)
                    }

                    if !coordinator.isPoweredOn {
                        bluetoothOffCard
                    } else if coordinator.sortedDevices.isEmpty {
                        emptyCard
                    } else {
                        if !connectedDevices.isEmpty {
                            sectionHeader(String(localized: "Connected"))
                            VStack(spacing: Theme.Spacing.sm) {
                                ForEach(connectedDevices) { device in
                                    ConnectedDeviceCard(
                                        device: device,
                                        isPinned: coordinator.isPinned(address: device.address),
                                        isBusy: coordinator.isBusy(address: device.address),
                                        lowThreshold: coordinator.lowBatteryThreshold,
                                        onToggleConnection: {
                                            coordinator.toggleConnection(address: device.address)
                                        },
                                        onTogglePin: {
                                            coordinator.togglePinned(device: device)
                                        }
                                    )
                                }
                            }
                        }

                        if !disconnectedDevices.isEmpty {
                            sectionHeader(String(localized: "Paired Devices"))
                            VStack(spacing: Theme.Spacing.xs) {
                                ForEach(disconnectedDevices) { device in
                                    DisconnectedDeviceRow(
                                        device: device,
                                        isPinned: coordinator.isPinned(address: device.address),
                                        isBusy: coordinator.isBusy(address: device.address),
                                        onConnect: {
                                            coordinator.connect(address: device.address)
                                        },
                                        onTogglePin: {
                                            coordinator.togglePinned(device: device)
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(Theme.Spacing.lg)
            }
            .frame(maxHeight: 400)

            Divider().overlay(Theme.Colors.separator)
            footer
        }
        .frame(width: 324)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
                .strokeBorder(Theme.Colors.border, lineWidth: Theme.Size.hairline)
        )
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.md) {
            SymbolImage(name: "bluetooth", size: 14, monochrome: true)
                .foregroundStyle(coordinator.isPoweredOn ? Color.accentColor : Theme.Colors.textSecondary)
            Text("Bluetooth")
                .font(.headline)
                .foregroundStyle(Color.primary)

            Spacer()

            Button {
                coordinator.refresh(includeRSSI: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Refresh Devices & Batteries"))
            .accessibilityLabel(String(localized: "Refresh Devices & Batteries"))

            Toggle(
                isOn: Binding(
                    get: { coordinator.isPoweredOn },
                    set: { _ in coordinator.toggleBluetoothPower() }
                )
            ) {
                EmptyView()
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .accessibilityLabel(String(localized: "Bluetooth Power"))
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.md)
    }

    private var bluetoothOffCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            SymbolImage(name: "bluetooth", size: 22, monochrome: true)
                .foregroundStyle(Theme.Colors.textTertiary)
            Text("Bluetooth is Off")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.Colors.textSecondary)
            Button(String(localized: "Turn On Bluetooth")) {
                coordinator.toggleBluetoothPower()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.xxl)
    }

    private var emptyCard: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Text("No Paired Bluetooth Devices")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.Colors.textSecondary)
            Button(String(localized: "Open macOS Bluetooth Settings")) {
                onDismiss()
                coordinator.openSystemBluetoothSettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.xxl)
    }

    private var footer: some View {
        HStack {
            Button {
                onDismiss()
                coordinator.showDevicesScreen()
            } label: {
                Label(String(localized: "Search Devices…"), systemImage: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                onDismiss()
                coordinator.openSettings()
            } label: {
                Label(String(localized: "Settings…"), systemImage: "gearshape")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.md)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.horizontal, Theme.Spacing.xs)
    }
}

private struct MacBatteryCard: View {
    let battery: MacBatteryStatus

    private var barColor: Color {
        if battery.isCharging { return .green }
        if battery.percentage <= 10 { return .red }
        if battery.percentage <= 20 { return .orange }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.primary)
                    .frame(width: 26, height: 26)
                    .background(Theme.Colors.controlSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(battery.deviceName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(battery.statusDescription)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 4) {
                    if battery.isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    }
                    Text(verbatim: "\(battery.percentage)%")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
            }

            BatteryGaugeBar(level: battery.percentage, tint: barColor)
        }
        .padding(Theme.Spacing.md)
        .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        )
    }
}

private struct ConnectedDeviceCard: View {
    let device: BluetoothDevice
    let isPinned: Bool
    let isBusy: Bool
    let lowThreshold: Int
    let onToggleConnection: () -> Void
    let onTogglePin: () -> Void

    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: device.category.connectedSymbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(device.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(device.category.localizedTitle)
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                        if let quality = device.signalQuality {
                            Text(verbatim: "· \(quality.localizedTitle)")
                                .font(.caption)
                                .foregroundStyle(Theme.Colors.textTertiary)
                        }
                    }
                }

                Spacer(minLength: 4)

                Button(action: onTogglePin) {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isPinned ? Color.accentColor : Theme.Colors.textTertiary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isPinned ? String(localized: "Unpin from Menu Bar") : String(localized: "Pin to Menu Bar"))
                .accessibilityLabel(
                    isPinned ? String(localized: "Unpin from Menu Bar") : String(localized: "Pin to Menu Bar"))

                Button(action: onToggleConnection) {
                    if isBusy {
                        ProgressView()
                            .controlSize(.mini)
                            .frame(width: 68, height: 22)
                    } else {
                        Text("Disconnect")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                hovered ? Theme.Colors.controlHover : Theme.Colors.controlSurface,
                                in: Capsule()
                            )
                    }
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
            }

            if let battery = device.battery, battery.hasAnyLevel {
                if battery.isSplit {
                    HStack(spacing: Theme.Spacing.sm) {
                        if let left = battery.left {
                            SplitBatteryChip(label: String(localized: "L"), level: left, lowThreshold: lowThreshold)
                        }
                        if let right = battery.right {
                            SplitBatteryChip(label: String(localized: "R"), level: right, lowThreshold: lowThreshold)
                        }
                        if let caseLevel = battery.caseLevel {
                            SplitBatteryChip(
                                label: String(localized: "Case"), level: caseLevel, lowThreshold: lowThreshold)
                        }
                    }
                } else if let level = battery.primaryLevel {
                    HStack(spacing: Theme.Spacing.md) {
                        BatteryGaugeBar(level: level, tint: batteryColor(level))
                        Text(verbatim: "\(level)%")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            }
        }
        .padding(Theme.Spacing.md)
        .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        )
        .onHover { hovered = $0 }
    }

    private func batteryColor(_ level: Int) -> Color {
        if level <= 10 { return .red }
        if level <= lowThreshold { return .orange }
        return .green
    }
}

private struct SplitBatteryChip: View {
    let label: String
    let level: Int
    let lowThreshold: Int

    private var tint: Color {
        if level <= 10 { return .red }
        if level <= lowThreshold { return .orange }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer(minLength: 2)
                Text(verbatim: "\(level)%")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.primary)
            }
            BatteryGaugeBar(level: level, tint: tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(Theme.Colors.controlSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct DisconnectedDeviceRow: View {
    let device: BluetoothDevice
    let isPinned: Bool
    let isBusy: Bool
    let onConnect: () -> Void
    let onTogglePin: () -> Void

    @State private var hovered = false

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: device.category.disconnectedSymbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Text(device.category.localizedTitle)
                    .font(.caption2)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button(action: onTogglePin) {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isPinned ? Color.accentColor : Theme.Colors.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isPinned ? String(localized: "Unpin from Menu Bar") : String(localized: "Pin to Menu Bar"))
            .accessibilityLabel(
                isPinned ? String(localized: "Unpin from Menu Bar") : String(localized: "Pin to Menu Bar"))

            Button(action: onConnect) {
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 56, height: 22)
                } else {
                    Text("Connect")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Color.accentColor.opacity(hovered ? 0.20 : 0.12),
                            in: Capsule()
                        )
                }
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(hovered ? Theme.Colors.rowHover : .clear)
        )
        .onHover { hovered = $0 }
    }
}

private struct BatteryGaugeBar: View {
    let level: Int
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let fraction = CGFloat(max(0, min(100, level))) / 100.0
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Colors.controlSurface)
                Capsule()
                    .fill(tint)
                    .frame(width: max(4, proxy.size.width * fraction))
            }
        }
        .frame(height: 5)
    }
}
