import SwiftUI

struct BluetoothHUDView: View {
    enum Kind {
        case connected
        case disconnected
        case lowBattery
        case info

        var tint: Color {
            switch self {
            case .connected: Color.accentColor
            case .disconnected: Theme.Colors.textSecondary
            case .lowBattery: Color.orange
            case .info: Color.accentColor
            }
        }
    }

    private static let glowOpacity = 0.16
    private static let glowRadius: CGFloat = 150
    private static let rimOpacity = 0.28

    let symbol: String
    let title: String
    let subtitle: String
    let batteryBadge: String?
    let kind: Kind

    @Environment(\.metrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(kind.tint)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(metrics.typography.bar)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }

            if let batteryBadge, !batteryBadge.isEmpty {
                Text(batteryBadge)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(kind == .lowBattery ? Color.orange : Color.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(
                                kind == .lowBattery
                                    ? Color.orange.opacity(0.18)
                                    : Theme.Colors.controlSurface)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                kind == .lowBattery
                                    ? Color.orange.opacity(0.35)
                                    : Theme.Colors.border,
                                lineWidth: Theme.Size.hairline)
                    )
            }
        }
        .padding(.horizontal, metrics.spacing.xl)
        .padding(.vertical, metrics.spacing.md)
        .frame(maxWidth: metrics.size.hudMaxWidth, alignment: .leading)
        .fixedSize()
        .background { glow }
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(Capsule())
        .overlay { rim }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(title), \(subtitle)"))
    }

    private var glow: some View {
        GeometryReader { proxy in
            Capsule().fill(
                RadialGradient(
                    colors: [kind.tint.opacity(Self.glowOpacity), kind.tint.opacity(0.03), .clear],
                    center: UnitPoint(x: 28 / max(proxy.size.width, 1), y: 0.5),
                    startRadius: 0,
                    endRadius: Self.glowRadius
                )
            )
        }
    }

    private var rim: some View {
        Capsule().strokeBorder(
            LinearGradient(
                colors: [kind.tint.opacity(Self.rimOpacity), kind.tint.opacity(0.08), .clear],
                startPoint: .leading,
                endPoint: .trailing
            ),
            lineWidth: Theme.Size.hairline
        )
    }
}
