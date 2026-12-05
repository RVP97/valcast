import SwiftUI

struct SystemStatsPanelView: View {
    static let width: CGFloat = 460

    private static let panelRim = LinearGradient(
        colors: [
            Theme.Colors.ramp(dark: 0.24, light: 0.26),
            Theme.Colors.ramp(dark: 0.10, light: 0.12)
        ],
        startPoint: .top,
        endPoint: .bottom)

    let monitor: SystemStatsMonitor
    let settings: AppSettings
    @State var selectedFilter: SystemStatsModule?
    let onSelectInterval: (SystemStatsUpdateInterval) -> Void
    let onOpenProcesses: () -> Void
    let onOpenSettings: () -> Void
    let onCopyIP: (String) -> Void
    let onResetNetworkSession: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var enabledModules: [SystemStatsModule] {
        SystemStatsConfiguration.enabledModules(in: settings.systemStatsSensors)
    }

    private var currentInterval: SystemStatsUpdateInterval {
        settings.systemStatsUpdateInterval
    }

    private var visibleModules: [SystemStatsModule] {
        if let selectedFilter, enabledModules.contains(selectedFilter) {
            return [selectedFilter]
        }
        return enabledModules
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
        VStack(spacing: 0) {
            header
            if !enabledModules.isEmpty {
                summaryStrip
            }
            if enabledModules.count > 1 {
                filterBar
            }
            Divider()
                .overlay(Theme.Colors.separator)

            ScrollView {
                LazyVStack(spacing: Theme.Spacing.md) {
                    if visibleModules.isEmpty {
                        emptyState
                    } else {
                        ForEach(visibleModules) { module in
                            moduleCard(for: module)
                                .transition(.opacity)
                        }
                    }
                }
                .padding(Theme.Spacing.xl)
            }
            .scrollIndicators(.hidden)

            Divider()
                .overlay(Theme.Colors.separator)
            footer
        }
        .frame(width: Self.width)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(shape)
        .overlay(shape.strokeBorder(Self.panelRim, lineWidth: Theme.Size.hairline))
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.sm) {
            IconTile(symbol: "waveform.path.ecg", tint: .cyan)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text("System Stats")
                    .font(Theme.Typography.panelTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                if !monitor.topology.brand.isEmpty {
                    Text(verbatim: monitor.topology.brand)
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Menu {
                ForEach(SystemStatsUpdateInterval.allCases) { interval in
                    Button {
                        onSelectInterval(interval)
                    } label: {
                        HStack {
                            Text(verbatim: interval.title)
                            if interval == currentInterval {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(verbatim: currentInterval.shortTitle)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.xs)
                    .background(Theme.Colors.controlSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(String(localized: "Update Interval"))

            PanelIconButton(
                symbol: "gearshape.fill",
                label: String(localized: "System Stats Settings"),
                action: onOpenSettings)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.top, Theme.Spacing.xl)
        .padding(.bottom, Theme.Spacing.md)
    }

    private var summaryStrip: some View {
        HStack(spacing: Theme.Spacing.sm) {
            let cpuPercent = monitor.cpu?.totalPercent ?? 0
            SummaryGaugeTile(
                label: SystemStatsModule.cpu.shortLabel,
                value: SystemStatsFormatting.wholePercent(cpuPercent),
                fraction: cpuPercent / 100,
                tint: .cyan,
                isCharging: false,
                isSelected: selectedFilter == .cpu,
                isEnabled: enabledModules.contains(.cpu),
                onTap: { toggleFilter(.cpu) })

            let memPercent = monitor.memory?.usedPercent ?? 0
            SummaryGaugeTile(
                label: SystemStatsModule.memory.shortLabel,
                value: SystemStatsFormatting.wholePercent(memPercent),
                fraction: memPercent / 100,
                tint: memoryTint,
                isCharging: false,
                isSelected: selectedFilter == .memory,
                isEnabled: enabledModules.contains(.memory),
                onTap: { toggleFilter(.memory) })

            SummaryNetworkTile(
                label: SystemStatsModule.network.shortLabel,
                downRate: SystemStatsFormatting.menuBarRate(monitor.network?.downloadBytesPerSec ?? 0),
                upRate: SystemStatsFormatting.menuBarRate(monitor.network?.uploadBytesPerSec ?? 0),
                isSelected: selectedFilter == .network,
                isEnabled: enabledModules.contains(.network),
                onTap: { toggleFilter(.network) })

            if let battery = monitor.battery, battery.hasBattery {
                let charge = Double(battery.chargePercent)
                SummaryGaugeTile(
                    label: SystemStatsModule.battery.shortLabel,
                    value: "\(battery.chargePercent)%",
                    fraction: charge / 100,
                    tint: batteryTint(for: battery),
                    isCharging: battery.powerState == .charging,
                    isSelected: selectedFilter == .battery,
                    isEnabled: enabledModules.contains(.battery),
                    onTap: { toggleFilter(.battery) })
            } else {
                let diskFraction = monitor.disk?.volumes.first?.usedFraction ?? 0
                SummaryGaugeTile(
                    label: SystemStatsModule.disk.shortLabel,
                    value: SystemStatsFormatting.wholePercent(diskFraction * 100),
                    fraction: diskFraction,
                    tint: diskFraction >= 0.92 ? .red : (diskFraction >= 0.80 ? .orange : .blue),
                    isCharging: false,
                    isSelected: selectedFilter == .disk,
                    isEnabled: enabledModules.contains(.disk),
                    onTap: { toggleFilter(.disk) })
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.bottom, Theme.Spacing.md)
    }

    private var memoryTint: Color {
        switch monitor.memory?.pressure ?? .normal {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    private func batteryTint(for snap: SystemStatsBatterySnapshot) -> Color {
        if snap.powerState == .charging { return .green }
        if snap.chargePercent < 15 { return .red }
        if snap.chargePercent <= 30 { return .orange }
        return .green
    }

    private func toggleFilter(_ module: SystemStatsModule) {
        guard enabledModules.contains(module) else { return }
        applyFilter(selectedFilter == module ? nil : module)
    }

    /// Cards cross-fade rather than slide: the list reflows, and motion there would only distract.
    private func applyFilter(_ next: SystemStatsModule?) {
        guard next != selectedFilter else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
            selectedFilter = next
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Spacing.xs) {
                FilterChipButton(
                    title: String(localized: "All"),
                    isSelected: selectedFilter == nil,
                    action: { applyFilter(nil) })
                ForEach(enabledModules) { module in
                    FilterChipButton(
                        title: module.title,
                        isSelected: selectedFilter == module,
                        action: { applyFilter(module) })
                }
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.bottom, Theme.Spacing.md)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func moduleCard(for module: SystemStatsModule) -> some View {
        switch module {
        case .cpu:
            SystemStatsCPUCard(monitor: monitor, onOpenProcesses: onOpenProcesses)
        case .memory:
            SystemStatsMemoryCard(monitor: monitor, onOpenProcesses: onOpenProcesses)
        case .network:
            SystemStatsNetworkCard(
                monitor: monitor,
                onCopyIP: onCopyIP,
                onResetSession: onResetNetworkSession)
        case .disk:
            SystemStatsDiskCard(monitor: monitor)
        case .battery:
            SystemStatsBatteryCard(monitor: monitor)
        }
    }

    private var emptyState: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SymbolImage(name: "waveform.path.ecg", size: 22, monochrome: true)
                .foregroundStyle(Theme.Colors.textTertiary)
            Text("No sensors enabled")
                .font(Theme.Typography.sectionHeader)
                .foregroundStyle(Theme.Colors.textSecondary)
            Button("Configure Sensors…", action: onOpenSettings)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.xxl)
    }

    private var footer: some View {
        HStack {
            FooterPillButton(
                symbol: "cpu.fill",
                title: String(localized: "Activity & Processes"),
                action: onOpenProcesses)

            Spacer()

            FooterTextButton(
                title: String(localized: "Customize…"),
                action: onOpenSettings)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
    }
}

private struct SummaryGaugeTile: View {
    let label: String
    let value: String
    let fraction: Double
    let tint: Color
    let isCharging: Bool
    let isSelected: Bool
    let isEnabled: Bool
    let onTap: () -> Void

    @State private var hovered = false

    private var clampedFraction: CGFloat {
        CGFloat(min(max(fraction, 0), 1))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Button(action: onTap) {
            HStack(spacing: Theme.Spacing.sm) {
                ZStack {
                    Circle()
                        .stroke(Theme.Colors.controlSurface, lineWidth: 2.5)
                    Circle()
                        .trim(from: 0, to: clampedFraction)
                        .stroke(
                            tint,
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .systemStatsTween(clampedFraction)
                    if isCharging {
                        SymbolImage(name: "bolt.fill", size: 8, monochrome: true)
                            .foregroundStyle(tint)
                    }
                }
                .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: label)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                    Text(verbatim: value)
                        .font(.system(.caption, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(isSelected || hovered ? Theme.Colors.controlSurface : Theme.Colors.cardFill)
            )
            .overlay(
                shape.strokeBorder(
                    isSelected ? tint.opacity(0.65) : Theme.Colors.cardStroke,
                    lineWidth: Theme.Size.hairline)
            )
        }
        .buttonStyle(PressableButtonStyle())
        .systemStatsHover(hovered || isSelected)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.55)
        .onHover { hovered = $0 }
    }
}

private struct SummaryNetworkTile: View {
    let label: String
    let downRate: String
    let upRate: String
    let isSelected: Bool
    let isEnabled: Bool
    let onTap: () -> Void

    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    Text(verbatim: "↓")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.cyan)
                    Text(verbatim: downRate)
                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                HStack(spacing: 3) {
                    Text(verbatim: "↑")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.purple)
                    Text(verbatim: upRate)
                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(isSelected || hovered ? Theme.Colors.controlSurface : Theme.Colors.cardFill)
            )
            .overlay(
                shape.strokeBorder(
                    isSelected ? Color.cyan.opacity(0.65) : Theme.Colors.cardStroke,
                    lineWidth: Theme.Size.hairline)
            )
        }
        .buttonStyle(PressableButtonStyle())
        .systemStatsHover(hovered || isSelected)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.55)
        .onHover { hovered = $0 }
        .accessibilityLabel(Text(verbatim: "\(label) ↓ \(downRate) ↑ \(upRate)"))
    }
}

private struct FilterChipButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.caption.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
                .background(
                    isSelected
                        ? Theme.Colors.controlHover
                        : (hovered ? Theme.Colors.controlSurface : Theme.Colors.cardFill),
                    in: Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        isSelected ? Theme.Colors.border : Theme.Colors.cardStroke,
                        lineWidth: Theme.Size.hairline)
                )
        }
        .buttonStyle(PressableButtonStyle())
        .systemStatsHover(hovered)
        .onHover { hovered = $0 }
    }
}

private struct PanelIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            SymbolImage(name: symbol, size: 12, monochrome: true)
                .foregroundStyle(hovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .frame(width: 24, height: 24)
                .background(hovered ? Theme.Colors.controlHover : Theme.Colors.controlSurface, in: Circle())
                .overlay(Circle().strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline))
        }
        .buttonStyle(PressableButtonStyle())
        .systemStatsHover(hovered)
        .onHover { hovered = $0 }
        .accessibilityLabel(label)
    }
}

private struct FooterPillButton: View {
    let symbol: String
    let title: String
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
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.xs)
            .background(hovered ? Theme.Colors.controlHover : Theme.Colors.controlSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline))
        }
        .buttonStyle(PressableButtonStyle())
        .systemStatsHover(hovered)
        .onHover { hovered = $0 }
    }
}

private struct FooterTextButton: View {
    let title: String
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.caption.weight(.medium))
                .foregroundStyle(hovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
        }
        .buttonStyle(PressableButtonStyle())
        .systemStatsHover(hovered)
        .onHover { hovered = $0 }
    }
}
