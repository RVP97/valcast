import SwiftUI

struct SystemStatsCardContainer<HeaderTrailing: View, Content: View>: View {
    let module: SystemStatsModule
    let accent: Color
    @ViewBuilder let headerTrailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                SymbolImage(name: module.sfSymbol, size: 13, monochrome: true)
                    .foregroundStyle(accent)
                Text(verbatim: module.title)
                    .font(Theme.Typography.sectionHeader)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer(minLength: Theme.Spacing.xs)
                headerTrailing()
            }
            content()
        }
        .padding(Theme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        )
    }
}

struct SystemStatsCPUCard: View {
    let monitor: SystemStatsMonitor
    let onOpenProcesses: () -> Void

    var body: some View {
        let snap = monitor.cpu
        SystemStatsCardContainer(module: .cpu, accent: .cyan) {
            HStack(spacing: Theme.Spacing.md) {
                if let snap {
                    metricPill(
                        label: String(localized: "User"),
                        value: SystemStatsFormatting.wholePercent(snap.userPercent),
                        color: .cyan)
                    metricPill(
                        label: String(localized: "System"),
                        value: SystemStatsFormatting.wholePercent(snap.systemPercent),
                        color: .orange)
                }
                Text(verbatim: SystemStatsFormatting.wholePercent(snap?.totalPercent ?? 0))
                    .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        } content: {
            SystemStatsGraphCanvas(
                primary: monitor.cpuHistory.values,
                secondary: monitor.cpuSystemHistory.values,
                maxValue: 100,
                primaryColor: .cyan,
                secondaryColor: .orange)
                .frame(height: 56)

            if let snap, !snap.cores.isEmpty {
                coreGrid(cores: snap.cores, clusters: snap.clusters)
            }

            if let snap {
                HStack(spacing: Theme.Spacing.xl) {
                    statPair(
                        title: String(localized: "Load Avg"),
                        value: SystemStatsFormatting.loadAverage(snap.loadAverage))
                    Spacer(minLength: Theme.Spacing.sm)
                    statPair(
                        title: String(localized: "Uptime"),
                        value: SystemStatsFormatting.uptime(snap.uptimeSeconds),
                        alignment: .trailing)
                }
            }

            if !monitor.topCPUProcesses.isEmpty {
                processSection(
                    title: String(localized: "Top CPU Processes"),
                    processes: monitor.topCPUProcesses,
                    mode: .cpu,
                    onOpenProcesses: onOpenProcesses)
            }
        }
    }

    @ViewBuilder
    private func coreGrid(cores: [SystemStatsCoreLoad], clusters: [SystemStatsClusterLoad]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if !clusters.isEmpty {
                HStack(spacing: Theme.Spacing.md) {
                    ForEach(clusters) { cluster in
                        HStack(spacing: Theme.Spacing.xs) {
                            Text(verbatim: "\(cluster.name) (\(cluster.coreCount))")
                                .font(.caption2)
                                .foregroundStyle(Theme.Colors.textSecondary)
                            Text(verbatim: SystemStatsFormatting.wholePercent(cluster.averagePercent))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Theme.Colors.textPrimary)
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(cores) { core in
                    coreBar(core)
                }
            }
            .frame(height: 28)
        }
    }

    private func coreBar(_ core: SystemStatsCoreLoad) -> some View {
        GeometryReader { geo in
            let height = geo.size.height
            let totalH = height * CGFloat(min(max(core.totalPercent / 100, 0), 1))
            let sysH = height * CGFloat(min(max(core.systemPercent / 100, 0), 1))
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Theme.Colors.controlSurface)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.cyan.opacity(0.85))
                    .frame(height: max(totalH, totalH > 0 ? 1.5 : 0))
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.orange.opacity(0.9))
                    .frame(height: max(sysH, sysH > 0 ? 1 : 0))
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct SystemStatsMemoryCard: View {
    let monitor: SystemStatsMonitor
    let onOpenProcesses: () -> Void

    var body: some View {
        let snap = monitor.memory
        let pressureColor = memoryPressureColor(snap?.pressure ?? .normal)
        SystemStatsCardContainer(module: .memory, accent: pressureColor) {
            HStack(spacing: Theme.Spacing.sm) {
                if let snap {
                    Text(verbatim: snap.pressure.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(pressureColor)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.xxs)
                        .background(pressureColor.opacity(0.16), in: Capsule())
                    let usedText = SystemStatsFormatting.memoryBytes(snap.usedBytes)
                    let totalText = SystemStatsFormatting.memoryBytes(snap.totalBytes)
                    Text(verbatim: "\(usedText) / \(totalText)")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
            }
        } content: {
            SystemStatsGraphCanvas(
                primary: monitor.memoryHistory.values,
                maxValue: 100,
                primaryColor: pressureColor)
                .frame(height: 52)

            if let snap {
                segmentedMemoryBar(snap)
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    alignment: .leading,
                    spacing: Theme.Spacing.xs
                ) {
                    memoryLegendRow(color: .blue, label: String(localized: "App"), bytes: snap.appBytes)
                    memoryLegendRow(color: .orange, label: String(localized: "Wired"), bytes: snap.wiredBytes)
                    memoryLegendRow(color: .purple, label: String(localized: "Compressed"), bytes: snap.compressedBytes)
                    memoryLegendRow(color: .green, label: String(localized: "Cached"), bytes: snap.cachedBytes)
                }
                HStack {
                    Text("Swap")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Spacer()
                    let swapUsed = SystemStatsFormatting.memoryBytes(snap.swapUsedBytes)
                    let swapTotal = SystemStatsFormatting.memoryBytes(snap.swapTotalBytes)
                    Text(verbatim: "\(swapUsed) / \(swapTotal)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
            }

            if !monitor.topMemoryProcesses.isEmpty {
                processSection(
                    title: String(localized: "Top Memory Processes"),
                    processes: monitor.topMemoryProcesses,
                    mode: .memory,
                    onOpenProcesses: onOpenProcesses)
            }
        }
    }

    private func segmentedMemoryBar(_ snap: SystemStatsMemorySnapshot) -> some View {
        let total = max(Double(snap.totalBytes), 1)
        return GeometryReader { geo in
            let width = geo.size.width
            HStack(spacing: 1) {
                Rectangle().fill(Color.blue.opacity(0.85))
                    .frame(width: max(0, width * CGFloat(Double(snap.appBytes) / total)))
                Rectangle().fill(Color.orange.opacity(0.9))
                    .frame(width: max(0, width * CGFloat(Double(snap.wiredBytes) / total)))
                Rectangle().fill(Color.purple.opacity(0.85))
                    .frame(width: max(0, width * CGFloat(Double(snap.compressedBytes) / total)))
                Rectangle().fill(Color.green.opacity(0.45))
                    .frame(width: max(0, width * CGFloat(Double(snap.cachedBytes) / total)))
                Spacer(minLength: 0)
            }
            .background(Theme.Colors.controlSurface)
            .clipShape(Capsule())
        }
        .frame(height: 6)
    }

    private func memoryLegendRow(color: Color, label: String, bytes: UInt64) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(verbatim: label)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            Spacer(minLength: Theme.Spacing.xs)
            Text(verbatim: SystemStatsFormatting.memoryBytes(bytes))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.Colors.textPrimary)
        }
    }

    private func memoryPressureColor(_ pressure: SystemStatsMemoryPressure) -> Color {
        switch pressure {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }
}

struct SystemStatsNetworkCard: View {
    let monitor: SystemStatsMonitor
    let onCopyIP: (String) -> Void
    let onResetSession: () -> Void

    var body: some View {
        let snap = monitor.network
        let peak = max(
            monitor.networkDownloadHistory.peakValue(minimumFloor: 1024),
            monitor.networkUploadHistory.peakValue(minimumFloor: 1024))
        SystemStatsCardContainer(module: .network, accent: .cyan) {
            HStack(spacing: Theme.Spacing.md) {
                rateLabel(
                    symbol: "arrow.down",
                    value: SystemStatsFormatting.rate(snap?.downloadBytesPerSec ?? 0),
                    color: .cyan)
                rateLabel(
                    symbol: "arrow.up",
                    value: SystemStatsFormatting.rate(snap?.uploadBytesPerSec ?? 0),
                    color: .purple)
            }
        } content: {
            SystemStatsGraphCanvas(
                primary: monitor.networkDownloadHistory.values,
                secondary: monitor.networkUploadHistory.values,
                maxValue: peak,
                primaryColor: .cyan,
                secondaryColor: .purple)
                .frame(height: 52)

            if let snap {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack {
                        Text("Session")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                        Spacer()
                        let downTotal = SystemStatsFormatting.storageBytes(snap.sessionDownloadedBytes)
                        let upTotal = SystemStatsFormatting.storageBytes(snap.sessionUploadedBytes)
                        Text(verbatim: "↓ \(downTotal)  ↑ \(upTotal)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.Colors.textPrimary)
                        Button(action: onResetSession) {
                            SymbolImage(name: "arrow.counterclockwise", size: 10, monochrome: true)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "Reset Session Totals"))
                    }

                    if let interface = snap.activeInterfaceName {
                        detailRow(label: String(localized: "Interface"), value: interface)
                    }
                    if let ipv4 = snap.ipv4 {
                        copyableRow(label: "IPv4", value: ipv4, onCopy: onCopyIP)
                    }
                    if let ipv6 = snap.ipv6 {
                        copyableRow(label: "IPv6", value: ipv6, onCopy: onCopyIP)
                    }
                    if let wifi = snap.wifi {
                        let channelText = wifi.channel.map { " · Ch \($0)" } ?? ""
                        let rateText = "\(Int(wifi.transmitRateMbps.rounded())) Mbps"
                        detailRow(
                            label: String(localized: "Wi-Fi Link"),
                            value: "\(wifi.rssi) dBm · \(rateText)\(channelText)")
                    }
                }
            }
        }
    }

    private func rateLabel(symbol: String, value: String, color: Color) -> some View {
        HStack(spacing: 3) {
            SymbolImage(name: symbol, size: 9, monochrome: true)
                .foregroundStyle(color)
            Text(verbatim: value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.Colors.textPrimary)
        }
    }

    private func copyableRow(
        label: String, value: String, onCopy: @escaping (String) -> Void
    ) -> some View {
        HStack {
            Text(verbatim: label)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            Spacer()
            Button {
                onCopy(value)
            } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(verbatim: value)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    SymbolImage(name: "doc.on.doc", size: 9, monochrome: true)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Copy \(label)"))
        }
    }
}

struct SystemStatsDiskCard: View {
    let monitor: SystemStatsMonitor

    var body: some View {
        let snap = monitor.disk
        let peak = max(
            monitor.diskReadHistory.peakValue(minimumFloor: 65_536),
            monitor.diskWriteHistory.peakValue(minimumFloor: 65_536))
        SystemStatsCardContainer(module: .disk, accent: .blue) {
            HStack(spacing: Theme.Spacing.md) {
                HStack(spacing: 3) {
                    Text(verbatim: "R")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.blue)
                    Text(verbatim: SystemStatsFormatting.rate(snap?.readBytesPerSec ?? 0))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
                HStack(spacing: 3) {
                    Text(verbatim: "W")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                    Text(verbatim: SystemStatsFormatting.rate(snap?.writeBytesPerSec ?? 0))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
            }
        } content: {
            SystemStatsGraphCanvas(
                primary: monitor.diskReadHistory.values,
                secondary: monitor.diskWriteHistory.values,
                maxValue: peak,
                primaryColor: .blue,
                secondaryColor: .orange)
                .frame(height: 52)

            if let volumes = snap?.volumes, !volumes.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    ForEach(volumes) { volume in
                        volumeRow(volume)
                    }
                }
            }
        }
    }

    private func volumeRow(_ volume: SystemStatsVolume) -> some View {
        let barColor: Color =
            volume.usedFraction >= 0.92 ? .red : (volume.usedFraction >= 0.80 ? .orange : .blue)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text(verbatim: volume.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Spacer()
                let freeText = SystemStatsFormatting.storageBytes(volume.availableBytes)
                let totalText = SystemStatsFormatting.storageBytes(volume.totalBytes)
                Text(verbatim: String(localized: "\(freeText) free · \(totalText)"))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.Colors.controlSurface)
                    Capsule().fill(barColor.opacity(0.85))
                        .frame(width: geo.size.width * CGFloat(volume.usedFraction))
                }
            }
            .frame(height: 5)
        }
    }
}

struct SystemStatsBatteryCard: View {
    let monitor: SystemStatsMonitor

    var body: some View {
        let snap = monitor.battery
        let accent: Color =
            snap?.powerState == .charging
            ? .green
            : ((snap?.chargePercent ?? 100) <= 15 ? .red : .mint)
        SystemStatsCardContainer(module: .battery, accent: accent) {
            HStack(spacing: Theme.Spacing.sm) {
                if let snap {
                    Text(verbatim: snap.powerState.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.xxs)
                        .background(accent.opacity(0.16), in: Capsule())
                    if snap.hasBattery {
                        Text(verbatim: "\(snap.chargePercent)%")
                            .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.Colors.textPrimary)
                    }
                }
            }
        } content: {
            if let snap {
                if snap.hasBattery {
                    SystemStatsGraphCanvas(
                        primary: monitor.batteryHistory.values,
                        maxValue: 100,
                        primaryColor: accent)
                        .frame(height: 44)
                }

                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    alignment: .leading,
                    spacing: Theme.Spacing.xs
                ) {
                    if let watts = snap.watts {
                        detailRow(
                            label: String(localized: "Power"),
                            value: SystemStatsFormatting.watts(watts))
                    }
                    if let remaining = snap.timeRemainingMinutes {
                        detailRow(
                            label: snap.powerState == .charging
                                ? String(localized: "Until Full")
                                : String(localized: "Remaining"),
                            value: SystemStatsFormatting.timeRemaining(remaining))
                    }
                    if let health = snap.healthPercent {
                        detailRow(
                            label: String(localized: "Health"),
                            value: SystemStatsFormatting.precisePercent(health))
                    }
                    if let cycles = snap.cycleCount {
                        detailRow(label: String(localized: "Cycles"), value: "\(cycles)")
                    }
                    if let adapterWatts = snap.adapterWatts {
                        detailRow(label: String(localized: "Adapter"), value: "\(adapterWatts) W")
                    }
                    if let celsius = snap.temperatureCelsius {
                        detailRow(
                            label: String(localized: "Temperature"),
                            value: SystemStatsFormatting.temperature(celsius))
                    }
                    detailRow(label: String(localized: "Thermal"), value: snap.thermalState.title)
                }
            }
        }
    }
}

// MARK: - Shared Card Helpers

@MainActor
private func metricPill(label: String, value: String, color: Color) -> some View {
    HStack(spacing: Theme.Spacing.xs) {
        Circle().fill(color).frame(width: 6, height: 6)
        Text(verbatim: "\(label) \(value)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Theme.Colors.textSecondary)
    }
}

@MainActor
private func statPair(
    title: String,
    value: String,
    alignment: HorizontalAlignment = .leading
) -> some View {
    VStack(alignment: alignment, spacing: 1) {
        Text(verbatim: title)
            .font(.caption2)
            .foregroundStyle(Theme.Colors.textTertiary)
        Text(verbatim: value)
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.Colors.textSecondary)
    }
}

@MainActor
private func detailRow(label: String, value: String) -> some View {
    HStack(spacing: Theme.Spacing.xs) {
        Text(verbatim: label)
            .font(.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
        Spacer(minLength: Theme.Spacing.xs)
        Text(verbatim: value)
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.Colors.textPrimary)
            .lineLimit(1)
    }
}

@MainActor
private func processSection(
    title: String,
    processes: [RunningProcess],
    mode: ProcessSort,
    onOpenProcesses: @escaping () -> Void
) -> some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
        HStack {
            Text(verbatim: title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.Colors.textTertiary)
            Spacer()
            Button(action: onOpenProcesses) {
                Text("All Processes")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Spacing.xs)

        ForEach(processes) { process in
            HStack(spacing: Theme.Spacing.sm) {
                Text(verbatim: process.name)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: Theme.Spacing.sm)
                Text(verbatim: formattedProcessMetric(process, mode: mode))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}

private func formattedProcessMetric(_ process: RunningProcess, mode: ProcessSort) -> String {
    switch mode {
    case .cpu: ProcessFormatting.cpu(process.cpuPercent, locale: .current)
    case .memory: ProcessFormatting.memory(process.memory, locale: .current)
    }
}
