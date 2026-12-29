import SwiftUI

struct LauncherPortCard: Equatable {
    let port: UInt16
    let listeners: [RunningProcess]
    let isSearching: Bool

    var actionableListener: RunningProcess? {
        listeners.first { !$0.isProtected }
    }
}

struct PortPreviewCard: View {
    @Environment(\.metrics) private var metrics
    let card: LauncherPortCard
    let selected: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
    }

    private var primaryListener: RunningProcess? {
        card.actionableListener ?? card.listeners.first
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            IconTile(symbol: CommandID.freePort.sfSymbol, tint: CommandID.freePort.tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: metrics.spacing.sm) {
                    Text(verbatim: ":\(card.port)")
                        .font(metrics.typography.rowTitle.monospacedDigit().weight(.semibold))
                    if let first = primaryListener {
                        Text(first.name)
                            .font(metrics.typography.rowTitle)
                            .lineLimit(1)
                    } else if card.isSearching {
                        Text("Checking port…")
                            .font(metrics.typography.rowTitle)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Nothing listening on port \(String(card.port))")
                            .font(metrics.typography.rowTitle)
                            .foregroundStyle(.secondary)
                    }
                }
                if let detail = detailLine {
                    Text(detail)
                        .font(metrics.typography.rowTrailing.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if card.listeners.count > 1 {
                Text("+\(card.listeners.count - 1) more")
                    .font(metrics.typography.keyCap)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, metrics.spacing.sm)
                    .padding(.vertical, 2)
                    .background(Theme.Colors.cardFill, in: Capsule())
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.md)
        .background {
            if selected {
                shape.fill(Theme.Colors.selection)
            } else {
                Color.clear.glassEffect(.regular, in: shape)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var detailLine: String? {
        guard let first = primaryListener else { return nil }
        var parts = ["PID \(first.pid)"]
        if let memory = first.memory {
            parts.append(ProcessFormatting.memory(memory, locale: .current))
        }
        if first.isProtected {
            parts.append(String(localized: "Protected"))
        }
        return parts.joined(separator: " · ")
    }
}
