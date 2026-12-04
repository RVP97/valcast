import SwiftUI

/// DaisyDisk-style bottom Collector Tray where items are staged before safe Trash removal.
struct DiskCollectorTrayView: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    @State private var isDropTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var session: DiskUsageSession { coordinator.session }

    var body: some View {
        let collector = session.collector
        let total = collector.totalBytes(metric: session.sizeMetric)

        VStack(spacing: 0) {
            Divider()
            HStack(spacing: Theme.Spacing.xl) {
                HStack(spacing: Theme.Spacing.sm) {
                    SymbolImage(
                        name: collector.isEmpty ? "tray.and.arrow.down" : "trash.fill",
                        size: 15)
                        .foregroundStyle(
                            isDropTargeted
                                ? Theme.Colors.dropTarget
                                : (collector.isEmpty ? Theme.Colors.textSecondary : Theme.Colors.destructive))
                        .contentTransition(.symbolEffect(.replace))
                        .scaleEffect(isDropTargeted && !reduceMotion ? 1.12 : 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Collector")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.Colors.textPrimary)
                        if collector.isEmpty {
                            Text("Drag items here or press ⌘⌫ to stage for Trash")
                                .font(.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        } else {
                            Text("\(collector.count) staged · \(DiskSizeFormat.bytes(total)) reclaimable")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                }

                if !collector.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Theme.Spacing.sm) {
                            ForEach(collector.entries) { entry in
                                collectorChip(entry)
                                    .transition(
                                        reduceMotion
                                            ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    Spacer()
                }

                if !collector.isEmpty {
                    Button("Clear") {
                        session.collector.clear()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(session.isTrashing)

                    Button(role: .destructive) {
                        coordinator.requestTrashCollector()
                    } label: {
                        if session.isTrashing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Move to Trash (\(DiskSizeFormat.bytes(total)))")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.Colors.destructive)
                    .controlSize(.small)
                    .disabled(session.isTrashing)
                }
            }
            .padding(.horizontal, Theme.Spacing.xxl)
            .padding(.vertical, Theme.Spacing.lg)
            .background(isDropTargeted ? Theme.Colors.dropTarget.opacity(0.10) : Color.clear)
            .animation(.smooth(duration: 0.28), value: collector.entries.map(\.id))
            .animation(.easeOut(duration: Theme.Duration.hover), value: isDropTargeted)
        }
        .dropDestination(for: String.self) { items, _ in
            var stagedAny = false
            for raw in items {
                if let index = Int(raw) {
                    if coordinator.stage(nodeIndex: index) { stagedAny = true }
                }
            }
            return stagedAny
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
    }

    private func collectorChip(_ entry: DiskCollectorEntry) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            SymbolImage(name: entry.isDirectory ? "folder.fill" : "doc.fill", size: 11)
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(entry.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
            Text(DiskSizeFormat.bytes(entry.size(for: session.sizeMetric)))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)
            Button {
                coordinator.unstage(path: entry.path)
            } label: {
                SymbolImage(name: "xmark.circle.fill", size: 12)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(String(localized: "Remove \(entry.name) from Collector"))
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.Colors.controlSurface, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        }
        .help(entry.path)
    }
}
