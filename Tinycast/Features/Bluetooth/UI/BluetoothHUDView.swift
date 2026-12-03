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

    private static let glowOpacity = 0.18
    private static let glowRadius: CGFloat = 150
    private static let rimOpacity = 0.34
    private static let specularRim = LinearGradient(
        colors: [
            Theme.Colors.ramp(dark: 0.24, light: 0.28),
            Theme.Colors.ramp(dark: 0.06, light: 0.08)
        ],
        startPoint: .top,
        endPoint: .bottom)

    let symbol: String
    let title: String
    let subtitle: String
    let batteryBadge: String?
    let kind: Kind

    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    private var bounces: Bool {
        kind == .connected && Motion.isEnabled && !reduceMotion
    }

    private var singleBatteryLevel: Int? {
        guard let badge = batteryBadge?.trimmingCharacters(in: .whitespaces),
            badge.hasSuffix("%"),
            let value = Int(badge.dropLast()),
            (0...100).contains(value)
        else { return nil }
        return value
    }

    private func ringColor(for level: Int) -> Color {
        if level < 15 { return .red }
        if level <= 30 { return .orange }
        return .green
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            SymbolImage(name: symbol, size: 16, monochrome: true)
                .foregroundStyle(kind.tint)
                .frame(width: 30, height: 30)
                .background(kind.tint.opacity(0.16), in: Circle())
                .overlay(Circle().strokeBorder(kind.tint.opacity(0.32), lineWidth: Theme.Size.hairline))
                .symbolEffect(.bounce, value: bounces && revealed)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(metrics.typography.bar)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if let batteryBadge, !batteryBadge.isEmpty {
                batteryPill(text: batteryBadge)
            }
        }
        .padding(.leading, metrics.spacing.md)
        .padding(.trailing, metrics.spacing.xl)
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
        .onAppear {
            guard !reduceMotion else {
                revealed = true
                return
            }
            withAnimation(.smooth(duration: 0.55).delay(0.06)) { revealed = true }
        }
    }

    private func batteryPill(text: String) -> some View {
        let level = singleBatteryLevel
        let pillTint: Color = level.map(ringColor(for:)) ?? (kind == .lowBattery ? .orange : Theme.Colors.textPrimary)
        return HStack(spacing: 5) {
            if let level {
                ZStack {
                    Circle()
                        .stroke(Theme.Colors.controlSurface, lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: revealed ? CGFloat(level) / 100.0 : 0)
                        .stroke(
                            pillTint,
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 14, height: 14)
            }
            Text(verbatim: text)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(kind == .lowBattery ? Color.orange : Theme.Colors.textPrimary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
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
        ZStack {
            Capsule().strokeBorder(Self.specularRim, lineWidth: Theme.Size.hairline)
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
}
