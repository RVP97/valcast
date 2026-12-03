import SwiftUI

struct NotchBatteryView: View {
    let status: NotchBatteryStatus

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.12), lineWidth: 5.5)
                Circle()
                    .trim(from: 0, to: CGFloat(status.percentage) / 100)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: status.symbolName)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(accentColor)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 60, height: 60)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if status.hasBattery {
                        Text(verbatim: "\(status.percentage)%")
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .contentTransition(.numericText(value: Double(status.percentage)))
                    }
                    Text(verbatim: status.statusLabel)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(status.isCharging ? .green : .white.opacity(0.75))
                }
                if let timeLabel = status.timeRemainingLabel {
                    Text(verbatim: timeLabel)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                } else if !status.hasBattery {
                    Text("Connected to wall power.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
            ZStack {
                shape.fill(.white.opacity(0.05))
                RadialGradient(
                    colors: [accentColor.opacity(0.16), .clear],
                    center: .leading,
                    startRadius: 8,
                    endRadius: 160)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.09), lineWidth: 0.5))
        }
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.state), value: status)
    }

    private var accentColor: Color {
        if !status.hasBattery || status.isCharging || status.isCharged { return .green }
        if status.percentage <= 20 { return .red }
        if status.percentage <= 35 { return .orange }
        return .white
    }
}
