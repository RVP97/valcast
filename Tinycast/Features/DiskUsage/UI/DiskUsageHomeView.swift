import SwiftUI

struct DiskUsageHomeView: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator

    private var session: DiskUsageSession { coordinator.session }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxl) {
                header
                if !session.hasFullDiskAccess {
                    fullDiskAccessBanner
                }
                volumesSection
                quickLocationsSection
                apfsPurgeableNote
            }
            .padding(Theme.Spacing.xxxl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.xl) {
            IconTile(symbol: "chart.pie.fill", tint: .purple)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Disk Usage Map")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("Pick a volume or folder to scan with sunburst and treemap visualizations.")
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
            Button {
                session.refreshEnvironment()
            } label: {
                SymbolImage(name: "arrow.clockwise", size: 13)
            }
            .buttonStyle(.bordered)
            .help("Refresh Volumes")
            .accessibilityLabel(String(localized: "Refresh Volumes"))

            Button("Choose Folder…") {
                coordinator.chooseAndScanFolder()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var fullDiskAccessBanner: some View {
        HStack(spacing: Theme.Spacing.xl) {
            SymbolImage(name: "lock.shield.fill", size: 18)
                .foregroundStyle(Theme.Colors.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text("Full Disk Access Recommended for Whole-Drive Scans")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("Your Home folder scans without extra grants; system folders and Mail/Safari data need Full Disk Access.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
            Button("Open System Settings") {
                Permissions.openFullDiskAccessSettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(Theme.Spacing.xl)
        .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.warning.opacity(0.35), lineWidth: Theme.Size.hairline)
        }
    }

    private var volumesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Volumes")
                .font(.headline)
                .foregroundStyle(Theme.Colors.textPrimary)
            VStack(spacing: Theme.Spacing.md) {
                ForEach(session.volumes) { volume in
                    DiskVolumeCard(volume: volume) {
                        coordinator.startScan(path: volume.mountPath, volumeSummary: volume)
                    }
                }
            }
        }
    }

    private var quickLocationsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Quick Locations")
                .font(.headline)
                .foregroundStyle(Theme.Colors.textPrimary)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 215, maximum: 320), spacing: Theme.Spacing.xl)],
                spacing: Theme.Spacing.xl
            ) {
                ForEach(session.quickLocations) { location in
                    DiskQuickLocationCard(location: location) {
                        coordinator.startScan(path: location.path)
                    }
                }
            }
        }
    }

    private var apfsPurgeableNote: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            SymbolImage(name: "info.circle", size: 13)
                .foregroundStyle(Theme.Colors.textTertiary)
                .padding(.top, 1)
            Text(
                """
                APFS volumes separate strictly free blocks from purgeable space (local Time Machine \
                snapshots, caches and system files macOS reclaims automatically). Both are shown \
                honestly above.
                """
            )
                .font(.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
    }
}

private struct DiskQuickLocationCard: View {
    let location: DiskQuickLocation
    let onScan: () -> Void

    @State private var isHovered = false

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
    }

    var body: some View {
        Button(action: onScan) {
            HStack(spacing: Theme.Spacing.xl) {
                IconTile(symbol: location.symbol, tint: location.tint)
                    .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(location.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(location.subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: Theme.Spacing.xs)
                SymbolImage(name: "chevron.right", size: 11)
                    .foregroundStyle(isHovered ? Theme.Colors.textPrimary : Theme.Colors.textTertiary)
                    .offset(x: isHovered ? 2 : 0)
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.lg + 2)
            .background(isHovered ? Theme.Colors.selection : Theme.Colors.cardFill, in: cardShape)
            .overlay {
                cardShape.strokeBorder(
                    isHovered ? Theme.Colors.border : Theme.Colors.cardStroke,
                    lineWidth: Theme.Size.hairline)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Motion.isEnabled ? .easeOut(duration: 0.14) : nil) {
                isHovered = hovering
            }
        }
    }
}

private struct DiskVolumeCard: View {
    let volume: DiskVolumeInfo
    let onScan: () -> Void

    @State private var isHovered = false
    @State private var isScanHovered = false

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
    }

    private var usedTint: Color {
        let total = volume.usedFraction + volume.purgeableFraction
        if total >= 0.90 { return Theme.Colors.destructive }
        if total >= 0.78 { return Theme.Colors.warning }
        return Theme.Colors.primaryAction
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.xl) {
            Image(nsImage: DiskVolumeProvider.icon(forPath: volume.mountPath))
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
                .shadow(color: Theme.Colors.tooltipShadow, radius: 6, y: 2)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                    Text(volume.name)
                        .font(.headline)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                    Text(volume.mountPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(DiskSizeFormat.bytes(volume.usedBytes)) used of \(DiskSizeFormat.bytes(volume.totalBytes))")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textSecondary)
                }

                GeometryReader { bar in
                    let usedW = bar.size.width * CGFloat(volume.usedFraction)
                    let purgeW = bar.size.width * CGFloat(volume.purgeableFraction)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Theme.Colors.controlSurface)
                        HStack(spacing: 1.5) {
                            if usedW > 0 {
                                Rectangle()
                                    .fill(usedTint.gradient)
                                    .frame(width: usedW)
                            }
                            if purgeW > 0 {
                                Rectangle()
                                    .fill(Theme.Colors.warning.opacity(0.85).gradient)
                                    .frame(width: purgeW)
                            }
                        }
                        .clipShape(Capsule())
                    }
                    .overlay {
                        Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5)
                    }
                }
                .frame(height: 9)

                HStack(spacing: Theme.Spacing.xl) {
                    legendDot(
                        color: usedTint,
                        label: String(localized: "Used \(DiskSizeFormat.bytes(volume.nonPurgeableUsedBytes))"))
                    if volume.purgeableBytes > 0 {
                        legendDot(
                            color: Theme.Colors.warning.opacity(0.85),
                            label: String(localized: "Purgeable \(DiskSizeFormat.bytes(volume.purgeableBytes))"))
                    }
                    legendDot(
                        color: Theme.Colors.controlSurface,
                        label: String(localized: "Free \(DiskSizeFormat.bytes(volume.availableBytes))"))
                }
            }

            DiskUsageRingGauge(
                usedFraction: volume.usedFraction,
                purgeableFraction: volume.purgeableFraction,
                usedTint: usedTint)

            Button(action: onScan) {
                HStack(spacing: Theme.Spacing.sm) {
                    SymbolImage(name: "chart.pie.fill", size: 12)
                    Text("Scan")
                        .font(.callout.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.Spacing.xl + 2)
                .padding(.vertical, Theme.Spacing.md)
                .background(
                    (isScanHovered ? Color.accentColor.mix(with: .white, by: 0.12) : Color.accentColor)
                        .gradient,
                    in: Capsule()
                )
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                }
                .shadow(color: Color.accentColor.opacity(isScanHovered ? 0.38 : 0.22), radius: 8, y: 2)
            }
            .buttonStyle(.plain)
            .onHover { isScanHovered = $0 }
        }
        .padding(.horizontal, Theme.Spacing.xl + 4)
        .padding(.vertical, Theme.Spacing.xl)
        .background(isHovered ? Theme.Colors.selection.opacity(0.65) : Theme.Colors.cardFill, in: cardShape)
        .overlay {
            cardShape.strokeBorder(
                isHovered ? Theme.Colors.border : Theme.Colors.cardStroke,
                lineWidth: Theme.Size.hairline)
        }
        .onHover { hovering in
            withAnimation(Motion.isEnabled ? .easeOut(duration: 0.14) : nil) {
                isHovered = hovering
            }
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .overlay(Circle().strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5))
            Text(label)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}

private struct DiskUsageRingGauge: View {
    let usedFraction: Double
    let purgeableFraction: Double
    let usedTint: Color

    var body: some View {
        let clampedUsed = min(1, max(0, usedFraction))
        let clampedEnd = min(1, clampedUsed + max(0, purgeableFraction))
        let percent = Int((clampedUsed * 100).rounded())

        ZStack {
            Circle()
                .stroke(Theme.Colors.controlSurface, lineWidth: 5.5)

            if purgeableFraction > 0.002 {
                Circle()
                    .trim(from: clampedUsed, to: clampedEnd)
                    .stroke(
                        Theme.Colors.warning.opacity(0.85),
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }

            if clampedUsed > 0.002 {
                Circle()
                    .trim(from: 0, to: clampedUsed)
                    .stroke(
                        usedTint.gradient,
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            Text(verbatim: "\(percent)%")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.Colors.textPrimary)
        }
        .frame(width: 52, height: 52)
        .accessibilityHidden(true)
    }
}
