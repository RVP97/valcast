import SwiftUI

private enum SystemStatsCardChrome {
    static let specularStroke = LinearGradient(
        colors: [
            Theme.Colors.ramp(dark: 0.16, light: 0.15),
            Theme.Colors.ramp(dark: 0.06, light: 0.07)
        ],
        startPoint: .top,
        endPoint: .bottom)
}

extension View {
    /// Eases a live reading to its new value well inside one sample, so a tick never snaps.
    func systemStatsTween(_ value: some Equatable) -> some View {
        modifier(SystemStatsTween(value: value))
    }

    /// The panel's hover fill and tint changes, eased so a sweep across tiles reads as one glide.
    func systemStatsHover(_ hovered: Bool) -> some View {
        animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
    }
}

private struct SystemStatsTween<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .smooth(duration: 0.35), value: value)
    }
}

struct SystemStatsCardContainer<HeaderTrailing: View, Content: View>: View {
    let module: SystemStatsModule
    let iconTint: IconTint
    @ViewBuilder let headerTrailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.emojiCell, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                IconTile(symbol: module.sfSymbol, tint: iconTint)
                    .frame(width: 22, height: 22)
                Text(verbatim: module.title)
                    .font(Theme.Typography.sectionHeader)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: Theme.Spacing.xs)
                headerTrailing()
            }
            content()
        }
        .padding(Theme.Spacing.xl)
        .background(shape.fill(Theme.Colors.cardFill))
        .overlay(shape.strokeBorder(SystemStatsCardChrome.specularStroke, lineWidth: Theme.Size.hairline))
    }
}

struct SystemStatsCPUCard: View {
    let monitor: SystemStatsMonitor
    let onOpenProcesses: () -> Void

    var body: some View {
        let snap = monitor.cpu
        SystemStatsCardContainer(module: .cpu, iconTint: .cyan) {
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
                    .fixedSize(horizontal: true, vertical: false)
            }
        } content: {
            SystemStatsGraphCanvas(
                primary: monitor.cpuHistory.values,
                secondary: monitor.cpuSystemHistory.values,
                maxValue: 100,
                primaryColor: .cyan,
                secondaryColor: .orange)
                .frame(height: 60)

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
                SystemStatsProcessSection(
                    title: String(localized: "Top CPU Processes"),
                    processes: monitor.topCPUProcesses,
                    mode: .cpu,
                    accent: .cyan,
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
                                .lineLimit(1)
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
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Theme.Colors.controlSurface)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.cyan, Color.cyan.opacity(0.65)],
                            startPoint: .top,
                            endPoint: .bottom)
                    )
                    .frame(height: max(totalH, totalH > 0 ? 2 : 0))
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color.orange.opacity(0.92))
                    .frame(height: max(sysH, sysH > 0 ? 1.5 : 0))
            }
            .systemStatsTween(core.totalPercent)
        }
        .frame(maxWidth: .infinity)
    }
}

struct SystemStatsMemoryCard: View {
    let monitor: SystemStatsMonitor
    let onOpenProcesses: () -> Void

    var body: some View {
        let snap = monitor.memory
        let pressure = snap?.pressure ?? .normal
        let pressureColor = memoryPressureColor(pressure)
        SystemStatsCardContainer(module: .memory, iconTint: memoryIconTint(pressure)) {
            HStack(spacing: Theme.Spacing.sm) {
                if let snap {
                    Text(verbatim: snap.pressure.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(pressureColor)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.xxs)
                        .background(pressureColor.opacity(0.16), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(pressureColor.opacity(0.28), lineWidth: Theme.Size.hairline)
                        )
                    let usedText = SystemStatsFormatting.memoryBytes(snap.usedBytes)
                    let totalText = SystemStatsFormatting.memoryBytes(snap.totalBytes)
                    Text(verbatim: "\(usedText) / \(totalText)")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        } content: {
            SystemStatsGraphCanvas(
                primary: monitor.memoryHistory.values,
                maxValue: 100,
                primaryColor: pressureColor)
                .frame(height: 54)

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
                HStack(spacing: Theme.Spacing.xs) {
                    Text("Swap")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: Theme.Spacing.xs)
                    let swapUsed = SystemStatsFormatting.memoryBytes(snap.swapUsedBytes)
                    let swapTotal = SystemStatsFormatting.memoryBytes(snap.swapTotalBytes)
                    Text(verbatim: "\(swapUsed) / \(swapTotal)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            if !monitor.topMemoryProcesses.isEmpty {
                SystemStatsProcessSection(
                    title: String(localized: "Top Memory Processes"),
                    processes: monitor.topMemoryProcesses,
                    mode: .memory,
                    accent: pressureColor,
                    onOpenProcesses: onOpenProcesses)
            }
        }
    }

    private func segmentedMemoryBar(_ snap: SystemStatsMemorySnapshot) -> some View {
        let total = max(Double(snap.totalBytes), 1)
        return GeometryReader { geo in
            let width = geo.size.width
            HStack(spacing: 1) {
                Rectangle().fill(Color.blue.opacity(0.88))
                    .frame(width: max(0, width * CGFloat(Double(snap.appBytes) / total)))
                Rectangle().fill(Color.orange.opacity(0.92))
                    .frame(width: max(0, width * CGFloat(Double(snap.wiredBytes) / total)))
                Rectangle().fill(Color.purple.opacity(0.88))
                    .frame(width: max(0, width * CGFloat(Double(snap.compressedBytes) / total)))
                Rectangle().fill(Color.green.opacity(0.50))
                    .frame(width: max(0, width * CGFloat(Double(snap.cachedBytes) / total)))
                Spacer(minLength: 0)
            }
            .systemStatsTween([snap.appBytes, snap.wiredBytes, snap.compressedBytes, snap.cachedBytes])
            .background(Theme.Colors.controlSurface)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline))
        }
        .frame(height: 7)
    }

    private func memoryLegendRow(color: Color, label: String, bytes: UInt64) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(verbatim: label)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text(verbatim: SystemStatsFormatting.memoryBytes(bytes))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
    }

    private func memoryPressureColor(_ pressure: SystemStatsMemoryPressure) -> Color {
        switch pressure {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    private func memoryIconTint(_ pressure: SystemStatsMemoryPressure) -> IconTint {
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
        SystemStatsCardContainer(module: .network, iconTint: .indigo) {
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
                .frame(height: 54)

            if let snap {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("Session")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: Theme.Spacing.xs)
                        let downTotal = SystemStatsFormatting.storageBytes(snap.sessionDownloadedBytes)
                        let upTotal = SystemStatsFormatting.storageBytes(snap.sessionUploadedBytes)
                        Text(verbatim: "↓ \(downTotal)  ↑ \(upTotal)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        ResetSessionButton(action: onResetSession)
                    }

                    if let interface = snap.activeInterfaceName {
                        detailRow(label: String(localized: "Interface"), value: interface)
                    }
                    if let ipv4 = snap.ipv4 {
                        CopyableStatRow(label: "IPv4", value: ipv4, onCopy: onCopyIP)
                    }
                    if let ipv6 = snap.ipv6 {
                        CopyableStatRow(label: "IPv6", value: ipv6, onCopy: onCopyIP)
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
                .fixedSize(horizontal: true, vertical: false)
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
        SystemStatsCardContainer(module: .disk, iconTint: .blue) {
            HStack(spacing: Theme.Spacing.md) {
                HStack(spacing: 3) {
                    Text(verbatim: "R")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.blue)
                    Text(verbatim: SystemStatsFormatting.rate(snap?.readBytesPerSec ?? 0))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .fixedSize(horizontal: true, vertical: false)
                }
                HStack(spacing: 3) {
                    Text(verbatim: "W")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                    Text(verbatim: SystemStatsFormatting.rate(snap?.writeBytesPerSec ?? 0))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        } content: {
            SystemStatsGraphCanvas(
                primary: monitor.diskReadHistory.values,
                secondary: monitor.diskWriteHistory.values,
                maxValue: peak,
                primaryColor: .blue,
                secondaryColor: .orange)
                .frame(height: 54)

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
            HStack(spacing: Theme.Spacing.sm) {
                Text(verbatim: volume.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                let freeText = SystemStatsFormatting.storageBytes(volume.availableBytes)
                let totalText = SystemStatsFormatting.storageBytes(volume.totalBytes)
                Text(verbatim: String(localized: "\(freeText) free · \(totalText)"))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.Colors.controlSurface)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [barColor, barColor.opacity(0.75)],
                                startPoint: .leading,
                                endPoint: .trailing)
                        )
                        .frame(width: max(4, geo.size.width * CGFloat(volume.usedFraction)))
                }
                .systemStatsTween(volume.usedFraction)
            }
            .frame(height: 5)
        }
    }
}

struct SystemStatsBatteryCard: View {
    let monitor: SystemStatsMonitor

    var body: some View {
        let snap = monitor.battery
        let charge = snap?.chargePercent ?? 100
        let accent: Color =
            snap?.powerState == .charging
            ? .green
            : (charge < 15 ? .red : (charge <= 30 ? .orange : .mint))
        let iconTint: IconTint =
            snap?.powerState == .charging
            ? .green
            : (charge < 15 ? .red : (charge <= 30 ? .orange : .mint))
        SystemStatsCardContainer(module: .battery, iconTint: iconTint) {
            HStack(spacing: Theme.Spacing.sm) {
                if let snap {
                    Text(verbatim: snap.powerState.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.xxs)
                        .background(accent.opacity(0.16), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(accent.opacity(0.28), lineWidth: Theme.Size.hairline)
                        )
                    if snap.hasBattery {
                        Text(verbatim: "\(snap.chargePercent)%")
                            .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .fixedSize(horizontal: true, vertical: false)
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
                        .frame(height: 46)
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
                        let adapterText = snap.adapterName.map { "\(adapterWatts) W · \($0)" } ?? "\(adapterWatts) W"
                        detailRow(label: String(localized: "Adapter"), value: adapterText)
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
            .fixedSize(horizontal: true, vertical: false)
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
            .lineLimit(1)
    }
}

@MainActor
private func detailRow(label: String, value: String) -> some View {
    HStack(spacing: Theme.Spacing.xs) {
        Text(verbatim: label)
            .font(.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        Text(verbatim: value)
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.Colors.textPrimary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
    }
}

private struct ResetSessionButton: View {
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            SymbolImage(name: "arrow.counterclockwise", size: 10, monochrome: true)
                .foregroundStyle(hovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .frame(width: 18, height: 18)
                .background(hovered ? Theme.Colors.controlHover : Theme.Colors.controlSurface, in: Circle())
                .systemStatsHover(hovered)
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovered = $0 }
        .accessibilityLabel(String(localized: "Reset Session Totals"))
    }
}

private struct CopyableStatRow: View {
    let label: String
    let value: String
    let onCopy: (String) -> Void
    @State private var hovered = false
    @State private var copyCount = 0
    @State private var showsCopied = false

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(verbatim: label)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: Theme.Spacing.sm)
            Button {
                onCopy(value)
                copyCount += 1
            } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(verbatim: value)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    SymbolImage(name: showsCopied ? "checkmark" : "doc.on.doc", size: 9, monochrome: true)
                        .foregroundStyle(
                            showsCopied
                                ? Color.green
                                : (hovered ? Theme.Colors.textPrimary : Theme.Colors.textTertiary))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 11)
                }
                .padding(.horizontal, Theme.Spacing.xs)
                .padding(.vertical, 2)
                .background(
                    hovered ? Theme.Colors.rowHover : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous))
                .systemStatsHover(hovered)
            }
            .buttonStyle(PressableButtonStyle())
            .onHover { hovered = $0 }
            .task(id: copyCount) {
                guard copyCount > 0 else { return }
                withAnimation(.snappy(duration: 0.2)) { showsCopied = true }
                try? await Task.sleep(for: .seconds(Theme.Duration.copyFeedback))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy(duration: 0.2)) { showsCopied = false }
            }
            .accessibilityLabel(String(localized: "Copy \(label)"))
        }
    }
}

private struct SystemStatsProcessSection: View {
    let title: String
    let processes: [RunningProcess]
    let mode: ProcessSort
    let accent: Color
    let onOpenProcesses: () -> Void

    @State private var hoveredLink = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Divider()
                .overlay(Theme.Colors.separator)
                .padding(.bottom, Theme.Spacing.xxs)

            HStack(spacing: Theme.Spacing.sm) {
                Text(verbatim: title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: Theme.Spacing.xs)
                Button(action: onOpenProcesses) {
                    Text("All Processes")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(hoveredLink ? Color.accentColor : Color.accentColor.opacity(0.85))
                        .systemStatsHover(hoveredLink)
                }
                .buttonStyle(PressableButtonStyle())
                .onHover { hoveredLink = $0 }
            }

            VStack(spacing: 3) {
                ForEach(processes) { process in
                    HStack(spacing: Theme.Spacing.sm) {
                        Circle()
                            .fill(accent.opacity(0.75))
                            .frame(width: 4, height: 4)
                        Text(verbatim: process.name)
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        Text(verbatim: formattedProcessMetric(process, mode: mode))
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }
                    .padding(.vertical, 1)
                }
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
