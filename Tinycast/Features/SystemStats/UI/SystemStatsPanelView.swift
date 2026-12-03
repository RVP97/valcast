import SwiftUI

struct SystemStatsPanelView: View {
    let monitor: SystemStatsMonitor
    let settings: AppSettings
    @State var selectedFilter: SystemStatsModule?
    let onSelectInterval: (SystemStatsUpdateInterval) -> Void
    let onOpenProcesses: () -> Void
    let onOpenSettings: () -> Void
    let onCopyIP: (String) -> Void
    let onResetNetworkSession: () -> Void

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
        VStack(spacing: 0) {
            header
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
        .frame(width: 396)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
                .strokeBorder(Theme.Colors.border, lineWidth: Theme.Size.hairline)
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.sm) {
            VStack(alignment: .leading, spacing: 1) {
                Text("System Stats")
                    .font(Theme.Typography.panelTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                if !monitor.topology.brand.isEmpty {
                    Text(verbatim: monitor.topology.brand)
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Spacing.sm)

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
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(String(localized: "Update Interval"))

            iconActionButton(
                symbol: "gearshape.fill",
                label: String(localized: "System Stats Settings"),
                action: onOpenSettings)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.top, Theme.Spacing.xl)
        .padding(.bottom, Theme.Spacing.md)
    }

    private var filterBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Spacing.xs) {
                filterChip(title: String(localized: "All"), module: nil)
                ForEach(enabledModules) { module in
                    filterChip(title: module.title, module: module)
                }
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.bottom, Theme.Spacing.md)
        }
        .scrollIndicators(.hidden)
    }

    private func filterChip(title: String, module: SystemStatsModule?) -> some View {
        let isSelected = selectedFilter == module
        return Button {
            selectedFilter = module
        } label: {
            Text(verbatim: title)
                .font(.caption.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
                .background(
                    isSelected ? Theme.Colors.controlHover : Theme.Colors.controlSurface,
                    in: Capsule())
        }
        .buttonStyle(.plain)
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
            Button(action: onOpenProcesses) {
                HStack(spacing: Theme.Spacing.xs) {
                    SymbolImage(name: "cpu.fill", size: 11, monochrome: true)
                    Text("Activity & Processes")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
                .background(Theme.Colors.controlSurface, in: Capsule())
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: onOpenSettings) {
                Text("Customize…")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
    }

    private func iconActionButton(
        symbol: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            SymbolImage(name: symbol, size: 12, monochrome: true)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 24, height: 24)
                .background(Theme.Colors.controlSurface, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
