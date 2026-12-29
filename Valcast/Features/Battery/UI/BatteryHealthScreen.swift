import SwiftUI

struct BatteryHealthScreen: PaletteScreen {
    let coordinator: BatteryCoordinator

    struct PlaceholderRow: Identifiable { let id = 0 }

    var rows: [PlaceholderRow] { [] }
    var hidesSearchField: Bool { true }
    var actsWithoutRows: Bool { coordinator.session.report != nil }
    var primaryActionTitle: String { String(localized: "Copy Battery Report") }

    func hasPrimaryAction(at selection: Int) -> Bool { coordinator.session.report != nil }
    func hasActions(at selection: Int) -> Bool { coordinator.session.report != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard coordinator.session.report != nil else { return nil }
        var items: [PopoverMenuItem] = [
            PopoverMenuItem(
                title: String(localized: "Copy Battery Report"), systemImage: "doc.on.doc",
                shortcut: "⌘↵"
            ) {
                coordinator.copyReport()
            },
            PopoverMenuItem(
                title: String(localized: "Refresh"), systemImage: "arrow.clockwise",
                shortcut: "⌘R"
            ) {
                coordinator.refresh()
            }
        ]
        for (index, target) in BatteryChargeGuardTarget.allCases.enumerated() {
            items.append(
                PopoverMenuItem(
                    title: target == .off
                        ? String(localized: "Charge Alert: Off")
                        : String(localized: "Alert at \(target.label)"),
                    systemImage: coordinator.session.chargeGuardTarget == target
                        ? "checkmark.circle.fill" : "bell",
                    sectionTitle: index == 0 ? String(localized: "Charge Guard") : nil,
                    startsSection: index == 0
                ) {
                    coordinator.setChargeGuardTarget(target)
                })
        }
        return PopoverMenuContent(header: String(localized: "Battery Health"), items: items)
    }

    func activate(at selection: Int) {
        coordinator.copyReport()
    }

    func secondary(at selection: Int) -> Bool {
        guard coordinator.session.report != nil else { return false }
        coordinator.copyReport()
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .restart else { return false }
        coordinator.refresh()
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(BatteryHealthBodyView(coordinator: coordinator))
    }
}

private struct BatteryHealthBodyView: View {
    @Environment(\.metrics) private var metrics
    let coordinator: BatteryCoordinator

    private var session: BatteryHealthSession { coordinator.session }

    var body: some View {
        Group {
            if let report = session.report {
                ScrollView {
                    VStack(alignment: .leading, spacing: metrics.spacing.lg) {
                        heroCard(report)
                        if report.snapshot.hasBattery {
                            metricsGrid(report)
                            chargeGuardCard
                        }
                    }
                    .padding(metrics.spacing.lg)
                    .hideNativeScrollers()
                }
                .edgeDissolve()
                .thinScrollbar()
            } else {
                VStack(spacing: metrics.spacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("Reading battery telemetry…")
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await session.refresh(checkGuard: false) }
    }

    private func heroCard(_ report: BatteryHealthReport) -> some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
        let snap = report.snapshot
        return HStack(spacing: metrics.spacing.lg) {
            Image(systemName: batterySymbol(for: snap))
                .font(.system(size: 34))
                .foregroundStyle(batteryTint(for: snap))
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: metrics.spacing.sm) {
                    Text(snap.hasBattery ? "\(snap.chargePercent)%" : snap.powerState.title)
                        .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    Text(snap.powerState.title)
                        .font(metrics.typography.keyCap)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, metrics.spacing.sm)
                        .padding(.vertical, 2)
                        .background(Theme.Colors.cardFill, in: Capsule())
                }
                HStack(spacing: metrics.spacing.sm) {
                    Text(report.formattedWatts)
                        .font(metrics.typography.rowTrailing.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let remaining = report.formattedTimeRemaining {
                        Text(verbatim: "·")
                            .foregroundStyle(.tertiary)
                        Text("\(remaining) remaining")
                            .font(metrics.typography.rowTrailing.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            if snap.hasBattery {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(report.condition.title)
                        .font(metrics.typography.menuRow.weight(.medium))
                    Text(report.formattedHealth)
                        .font(metrics.typography.rowTrailing.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(metrics.spacing.lg)
        .background(Color.clear.glassEffect(.regular, in: shape))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
    }

    private func metricsGrid(_ report: BatteryHealthReport) -> some View {
        let columns = [GridItem(.flexible(), spacing: metrics.spacing.md), GridItem(.flexible(), spacing: metrics.spacing.md)]
        return LazyVGrid(columns: columns, spacing: metrics.spacing.md) {
            metricCard(
                title: String(localized: "Maximum Capacity"),
                value: report.formattedHealth,
                subtitle: report.formattedCapacityDetail ?? report.condition.title,
                symbol: "heart.fill",
                tint: .green)
            metricCard(
                title: String(localized: "Cycle Count"),
                value: report.snapshot.cycleCount.map(String.init) ?? "–",
                subtitle: String(localized: "Rated for 1000 cycles"),
                symbol: "arrow.triangle.2.circlepath",
                tint: .blue)
            metricCard(
                title: String(localized: "Temperature"),
                value: report.formattedTemperature,
                subtitle: String(localized: "Thermal: \(report.snapshot.thermalState.title)"),
                symbol: "thermometer.medium",
                tint: .orange)
            metricCard(
                title: String(localized: "Power Source"),
                value: report.formattedWatts,
                subtitle: report.formattedAdapter,
                symbol: "bolt.fill",
                tint: .yellow)
        }
    }

    private func metricCard(
        title: String, value: String, subtitle: String, symbol: String, tint: Color
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: metrics.spacing.xs) {
                Image(systemName: symbol)
                    .font(.system(size: 11))
                    .foregroundStyle(tint)
                Text(title)
                    .font(metrics.typography.keyCap)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 18, weight: .semibold).monospacedDigit())
            Text(subtitle)
                .font(metrics.typography.keyCap)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(metrics.spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.clear.glassEffect(.regular, in: shape))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
    }

    private var chargeGuardCard: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
        return HStack(spacing: metrics.spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Charge Guard Alert")
                    .font(metrics.typography.menuRow.weight(.medium))
                Text("Notify when charging reaches your target to reduce battery wear.")
                    .font(metrics.typography.keyCap)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: metrics.spacing.sm)
            HStack(spacing: metrics.spacing.xs) {
                ForEach(BatteryChargeGuardTarget.allCases) { target in
                    let active = session.chargeGuardTarget == target
                    Button(target.label) {
                        coordinator.setChargeGuardTarget(target)
                    }
                    .font(metrics.typography.keyCap.monospacedDigit())
                    .foregroundStyle(active ? .primary : .secondary)
                    .padding(.horizontal, metrics.spacing.sm)
                    .padding(.vertical, 4)
                    .background(
                        active ? Theme.Colors.selection : Theme.Colors.cardFill, in: Capsule())
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(metrics.spacing.md)
        .background(Color.clear.glassEffect(.regular, in: shape))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
    }

    private func batterySymbol(for snap: SystemStatsBatterySnapshot) -> String {
        guard snap.hasBattery else { return "powerplug.fill" }
        if snap.powerState == .charging { return "battery.100percent.bolt" }
        switch snap.chargePercent {
        case 88...100: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private func batteryTint(for snap: SystemStatsBatterySnapshot) -> Color {
        if snap.powerState == .charging { return .green }
        return snap.chargePercent <= 20 ? .red : .primary
    }
}
