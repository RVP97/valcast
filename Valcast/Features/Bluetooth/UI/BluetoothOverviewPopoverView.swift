import SwiftUI

struct BluetoothOverviewPopoverView: View {
    private static let panelRim = LinearGradient(
        colors: [
            Theme.Colors.ramp(dark: 0.24, light: 0.26),
            Theme.Colors.ramp(dark: 0.10, light: 0.12)
        ],
        startPoint: .top,
        endPoint: .bottom)

    let coordinator: BluetoothCoordinator
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A device that connects moves between sections; the list glides rather than jumps.
    private var connectionSignature: [String] {
        coordinator.sortedDevices.map { "\($0.address)\($0.isConnected)" }
    }

    private var connectedDevices: [BluetoothDevice] {
        coordinator.sortedDevices.filter(\.isConnected)
    }

    private var disconnectedDevices: [BluetoothDevice] {
        coordinator.sortedDevices.filter { !$0.isConnected }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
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
                .padding(Theme.Spacing.xl)
                .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: connectionSignature)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 420)

            Divider().overlay(Theme.Colors.separator)
            footer
        }
        .frame(width: 340)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(shape)
        .overlay(shape.strokeBorder(Self.panelRim, lineWidth: Theme.Size.hairline))
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.sm) {
            IconTile(symbol: "bluetooth", tint: coordinator.isPoweredOn ? .blue : .graphite)
                .frame(width: 24, height: 24)
            Text("Bluetooth")
                .font(Theme.Typography.panelTitle)
                .foregroundStyle(Theme.Colors.textPrimary)

            Spacer()

            BluetoothCircleActionButton(
                symbol: "arrow.clockwise",
                label: String(localized: "Refresh Devices & Batteries"),
                action: { coordinator.refresh(includeRSSI: true) })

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
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.lg)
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
            BluetoothFooterButton(
                symbol: "magnifyingglass",
                title: String(localized: "Search Devices…"),
                isPill: true
            ) {
                onDismiss()
                coordinator.showDevicesScreen()
            }

            Spacer()

            BluetoothFooterButton(
                symbol: "gearshape",
                title: String(localized: "Settings…"),
                isPill: false
            ) {
                onDismiss()
                coordinator.openSettings()
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.Colors.textTertiary)
            .padding(.horizontal, Theme.Spacing.xxs)
    }
}

private enum BluetoothCardChrome {
    static let specularRim = LinearGradient(
        colors: [
            Theme.Colors.ramp(dark: 0.18, light: 0.18),
            Theme.Colors.ramp(dark: 0.06, light: 0.07)
        ],
        startPoint: .top,
        endPoint: .bottom)

    static let hoverRim = LinearGradient(
        colors: [
            Theme.Colors.ramp(dark: 0.26, light: 0.24),
            Theme.Colors.ramp(dark: 0.10, light: 0.10)
        ],
        startPoint: .top,
        endPoint: .bottom)

    static let recessedWell = Theme.Colors.adaptive(
        dark: .srgbInk(0, alpha: 0.22),
        light: .srgbInk(0, alpha: 0.04))

    static func batteryColor(level: Int, isCharging: Bool = false) -> Color {
        if isCharging { return .green }
        if level < 15 { return .red }
        if level <= 30 { return .orange }
        return .green
    }
}

private struct BluetoothBatteryRing<Center: View>: View {
    let level: Int
    let isCharging: Bool
    let size: CGFloat
    let lineWidth: CGFloat
    let showBoltBadge: Bool
    @ViewBuilder let center: () -> Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var progress: CGFloat {
        CGFloat(max(0, min(100, level))) / 100.0
    }

    private var tint: Color {
        BluetoothCardChrome.batteryColor(level: level, isCharging: isCharging)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.Colors.controlSurface, lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    tint.opacity(0.24),
                    style: StrokeStyle(lineWidth: lineWidth + 2, lineCap: .round))
                .rotationEffect(.degrees(-90))

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    tint,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(
                    Motion.isEnabled && !reduceMotion ? .easeOut(duration: 0.35) : nil,
                    value: level)

            center()

            if showBoltBadge, isCharging {
                SymbolImage(name: "bolt.fill", size: 8, monochrome: true)
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(tint, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.Colors.panelScrim, lineWidth: 1.5))
                    .offset(x: size * 0.34, y: size * 0.34)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct BluetoothSignalBars: View {
    let quality: BluetoothDevice.SignalQuality

    private var activeBars: Int {
        switch quality {
        case .excellent: 4
        case .good: 3
        case .fair: 2
        case .weak: 1
        }
    }

    private var activeColor: Color {
        switch quality {
        case .excellent, .good: .green
        case .fair: .orange
        case .weak: .red
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<4, id: \.self) { index in
                let barHeight = CGFloat(4 + index * 2)
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(index < activeBars ? activeColor.opacity(0.9) : Theme.Colors.controlSurface)
                    .frame(width: 2.2, height: barHeight)
            }
        }
        .help(quality.localizedTitle)
        .accessibilityLabel(quality.localizedTitle)
    }
}

private struct MacBatteryCard: View {
    let battery: MacBatteryStatus

    private var ringColor: Color {
        BluetoothCardChrome.batteryColor(level: battery.percentage, isCharging: battery.isCharging)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.emojiCell, style: .continuous)
        HStack(spacing: Theme.Spacing.md) {
            BluetoothBatteryRing(
                level: battery.percentage,
                isCharging: battery.isCharging,
                size: 44,
                lineWidth: 4,
                showBoltBadge: true
            ) {
                SymbolImage(name: "laptopcomputer", size: 16, monochrome: true)
                    .foregroundStyle(Theme.Colors.textPrimary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(battery.deviceName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(battery.statusDescription)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 3) {
                if battery.isCharging {
                    SymbolImage(name: "bolt.fill", size: 10, monochrome: true)
                        .foregroundStyle(ringColor)
                }
                Text(verbatim: "\(battery.percentage)%")
                    .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.lg)
        .background(shape.fill(Theme.Colors.cardFill))
        .overlay(shape.strokeBorder(BluetoothCardChrome.specularRim, lineWidth: Theme.Size.hairline))
    }
}

private struct ConnectedDeviceCard: View {
    let device: BluetoothDevice
    let isPinned: Bool
    let isBusy: Bool
    let onToggleConnection: () -> Void
    let onTogglePin: () -> Void

    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var singleBatteryLevel: Int? {
        guard let battery = device.battery, !battery.isSplit else { return nil }
        return battery.primaryLevel
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.emojiCell, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.md) {
                leadingBadge

                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    HStack(spacing: Theme.Spacing.sm) {
                        Text(device.category.localizedTitle)
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if let level = singleBatteryLevel {
                            let isCharging = device.battery?.isCharging ?? false
                            let tint = BluetoothCardChrome.batteryColor(level: level, isCharging: isCharging)
                            HStack(spacing: 2) {
                                if isCharging {
                                    SymbolImage(name: "bolt.fill", size: 8, monochrome: true)
                                        .foregroundStyle(tint)
                                }
                                Text(verbatim: "\(level)%")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(tint)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }

                        if let quality = device.signalQuality {
                            BluetoothSignalBars(quality: quality)
                        }
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                HStack(spacing: Theme.Spacing.xs) {
                    PinToggleButton(isPinned: isPinned, action: onTogglePin)

                    BluetoothActionPill(
                        title: String(localized: "Disconnect"),
                        isPrimary: false,
                        isBusy: isBusy,
                        cardHovered: hovered,
                        action: onToggleConnection)
                }
                .layoutPriority(1)
            }

            if let battery = device.battery, battery.isSplit {
                HStack(spacing: Theme.Spacing.sm) {
                    if let left = battery.left {
                        SplitBatteryRingCell(
                            label: String(localized: "L"),
                            level: left,
                            isCharging: battery.isCharging)
                    }
                    if let right = battery.right {
                        SplitBatteryRingCell(
                            label: String(localized: "R"),
                            level: right,
                            isCharging: battery.isCharging)
                    }
                    if let caseLevel = battery.caseLevel {
                        SplitBatteryRingCell(
                            label: String(localized: "Case"),
                            level: caseLevel,
                            isCharging: battery.isCharging)
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.lg)
        .background(
            shape.fill(hovered ? Theme.Colors.controlSurface.opacity(0.65) : Theme.Colors.cardFill)
        )
        .overlay(
            shape.strokeBorder(
                hovered ? BluetoothCardChrome.hoverRim : BluetoothCardChrome.specularRim,
                lineWidth: Theme.Size.hairline)
        )
        .onHover { isHovered in
            if Motion.isEnabled && !reduceMotion {
                withAnimation(.easeOut(duration: Theme.Duration.hover)) {
                    hovered = isHovered
                }
            } else {
                hovered = isHovered
            }
        }
    }

    @ViewBuilder
    private var leadingBadge: some View {
        if let level = singleBatteryLevel {
            BluetoothBatteryRing(
                level: level,
                isCharging: device.battery?.isCharging ?? false,
                size: 40,
                lineWidth: 3.5,
                showBoltBadge: true
            ) {
                SymbolImage(name: device.category.connectedSymbol, size: 15, monochrome: true)
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        } else {
            SymbolImage(name: device.category.connectedSymbol, size: 16, monochrome: true)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36, height: 36)
                .background(Color.accentColor.opacity(0.14), in: Circle())
                .overlay(Circle().strokeBorder(Color.accentColor.opacity(0.28), lineWidth: Theme.Size.hairline))
        }
    }
}

private struct SplitBatteryRingCell: View {
    let label: String
    let level: Int
    let isCharging: Bool

    private var tint: Color {
        BluetoothCardChrome.batteryColor(level: level, isCharging: isCharging)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
        VStack(spacing: Theme.Spacing.xs) {
            BluetoothBatteryRing(
                level: level,
                isCharging: isCharging,
                size: 38,
                lineWidth: 3.2,
                showBoltBadge: false
            ) {
                Text(verbatim: "\(level)%")
                    .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
            }

            HStack(spacing: 2) {
                Text(verbatim: label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                if isCharging {
                    SymbolImage(name: "bolt.fill", size: 8, monochrome: true)
                        .foregroundStyle(tint)
                }
            }
        }
        .padding(.vertical, Theme.Spacing.sm)
        .padding(.horizontal, Theme.Spacing.xs)
        .frame(maxWidth: .infinity)
        .background(shape.fill(BluetoothCardChrome.recessedWell))
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline))
    }
}

private struct DisconnectedDeviceRow: View {
    let device: BluetoothDevice
    let isPinned: Bool
    let isBusy: Bool
    let onConnect: () -> Void
    let onTogglePin: () -> Void

    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
        HStack(spacing: Theme.Spacing.md) {
            SymbolImage(name: device.category.disconnectedSymbol, size: 13, monochrome: true)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 28, height: 28)
                .background(Theme.Colors.controlSurface, in: Circle())

            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.subheadline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(device.category.localizedTitle)
                    .font(.caption2)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: Theme.Spacing.xs) {
                PinToggleButton(isPinned: isPinned, action: onTogglePin)
                    .opacity(isPinned || hovered ? 1 : 0.45)

                BluetoothActionPill(
                    title: String(localized: "Connect"),
                    isPrimary: true,
                    isBusy: isBusy,
                    cardHovered: hovered,
                    action: onConnect)
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(shape.fill(hovered ? Theme.Colors.rowHover : .clear))
        .overlay(
            shape.strokeBorder(
                hovered ? Theme.Colors.cardStroke : .clear,
                lineWidth: Theme.Size.hairline)
        )
        .onHover { isHovered in
            if Motion.isEnabled && !reduceMotion {
                withAnimation(.easeOut(duration: Theme.Duration.hover)) {
                    hovered = isHovered
                }
            } else {
                hovered = isHovered
            }
        }
    }
}

private struct PinToggleButton: View {
    let isPinned: Bool
    let action: () -> Void

    @State private var hovered = false

    private var label: String {
        isPinned ? String(localized: "Unpin from Menu Bar") : String(localized: "Pin to Menu Bar")
    }

    var body: some View {
        Button(action: action) {
            SymbolImage(name: isPinned ? "pin.fill" : "pin", size: 11, monochrome: true)
                .foregroundStyle(
                    isPinned
                        ? Color.accentColor
                        : (hovered ? Theme.Colors.textPrimary : Theme.Colors.textTertiary))
                .frame(width: 24, height: 24)
                .background(
                    isPinned
                        ? Color.accentColor.opacity(hovered ? 0.22 : 0.14)
                        : (hovered ? Theme.Colors.controlHover : .clear),
                    in: Circle())
                .overlay(
                    Circle().strokeBorder(
                        isPinned ? Color.accentColor.opacity(0.32) : .clear,
                        lineWidth: Theme.Size.hairline)
                )
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct BluetoothActionPill: View {
    let title: String
    let isPrimary: Bool
    let isBusy: Bool
    let cardHovered: Bool
    let action: () -> Void

    @State private var pillHovered = false

    private var highlighted: Bool { pillHovered || cardHovered }

    private var fillStyle: Color {
        if isPrimary {
            let alpha = pillHovered ? 0.26 : (highlighted ? 0.18 : 0.12)
            return Color.accentColor.opacity(alpha)
        }
        if pillHovered { return Theme.Colors.controlPressed }
        return highlighted ? Theme.Colors.controlHover : Theme.Colors.controlSurface
    }

    var body: some View {
        Button(action: action) {
            if isBusy {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: isPrimary ? 58 : 70, height: 22)
            } else {
                Text(verbatim: title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isPrimary ? Color.accentColor : Theme.Colors.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(fillStyle, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            isPrimary
                                ? Color.accentColor.opacity(highlighted ? 0.38 : 0.20)
                                : (highlighted ? Theme.Colors.border : Theme.Colors.cardStroke),
                            lineWidth: Theme.Size.hairline)
                    )
            }
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(isBusy)
        .onHover { pillHovered = $0 }
        .animation(.easeOut(duration: Theme.Duration.hover), value: pillHovered)
    }
}

private struct BluetoothCircleActionButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            SymbolImage(name: symbol, size: 11, monochrome: true)
                .foregroundStyle(hovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .frame(width: 24, height: 24)
                .background(hovered ? Theme.Colors.controlHover : Theme.Colors.controlSurface, in: Circle())
                .overlay(Circle().strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct BluetoothFooterButton: View {
    let symbol: String
    let title: String
    let isPill: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.xs) {
                SymbolImage(name: symbol, size: 11, monochrome: true)
                Text(verbatim: title)
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(hovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
            .padding(.horizontal, isPill ? Theme.Spacing.md : Theme.Spacing.xs)
            .padding(.vertical, isPill ? Theme.Spacing.xs : 2)
            .background(
                isPill
                    ? (hovered ? Theme.Colors.controlHover : Theme.Colors.controlSurface)
                    : .clear,
                in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    isPill ? Theme.Colors.cardStroke : .clear,
                    lineWidth: Theme.Size.hairline)
            )
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
    }
}
