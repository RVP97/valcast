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
                columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: Theme.Spacing.xl)],
                spacing: Theme.Spacing.xl
            ) {
                ForEach(session.quickLocations) { location in
                    Button {
                        coordinator.startScan(path: location.path)
                    } label: {
                        HStack(spacing: Theme.Spacing.xl) {
                            IconTile(symbol: location.symbol, tint: location.tint)
                                .frame(width: 34, height: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(location.title)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(Theme.Colors.textPrimary)
                                Text(location.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Theme.Colors.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            SymbolImage(name: "chevron.right", size: 11)
                                .foregroundStyle(Theme.Colors.textTertiary)
                        }
                        .padding(Theme.Spacing.xl)
                        .background(
                            Theme.Colors.cardFill,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
                        }
                    }
                    .buttonStyle(.plain)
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

private struct DiskVolumeCard: View {
    let volume: DiskVolumeInfo
    let onScan: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xl) {
            Image(nsImage: DiskVolumeProvider.icon(forPath: volume.mountPath))
                .resizable()
                .scaledToFit()
                .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(alignment: .firstTextBaseline) {
                    Text(volume.name)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(volume.mountPath)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                    Spacer()
                    Text("\(DiskSizeFormat.bytes(volume.usedBytes)) used of \(DiskSizeFormat.bytes(volume.totalBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textSecondary)
                }

                GeometryReader { bar in
                    let usedW = bar.size.width * CGFloat(volume.usedFraction)
                    let purgeW = bar.size.width * CGFloat(volume.purgeableFraction)
                    HStack(spacing: 1) {
                        if usedW > 0 {
                            Rectangle()
                                .fill(Theme.Colors.primaryAction)
                                .frame(width: usedW)
                        }
                        if purgeW > 0 {
                            Rectangle()
                                .fill(Theme.Colors.warning.opacity(0.8))
                                .frame(width: purgeW)
                        }
                        Rectangle()
                            .fill(Theme.Colors.controlSurface)
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 8)

                HStack(spacing: Theme.Spacing.xl) {
                    legendDot(
                        color: Theme.Colors.primaryAction,
                        label: String(localized: "Used \(DiskSizeFormat.bytes(volume.nonPurgeableUsedBytes))"))
                    if volume.purgeableBytes > 0 {
                        legendDot(
                            color: Theme.Colors.warning.opacity(0.8),
                            label: String(localized: "Purgeable \(DiskSizeFormat.bytes(volume.purgeableBytes))"))
                    }
                    legendDot(
                        color: Theme.Colors.controlSurface,
                        label: String(localized: "Free \(DiskSizeFormat.bytes(volume.availableBytes))"))
                }
            }

            Button("Scan") { onScan() }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
        }
        .padding(Theme.Spacing.xl)
        .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}
