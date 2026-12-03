import SwiftUI

struct NotchBatteryView: View {
    let status: NotchBatteryStatus

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.12), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: CGFloat(status.percentage) / 100)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: status.symbolName)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(accentColor)
            }
            .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if status.hasBattery {
                        Text(verbatim: "\(status.percentage)%")
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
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
        .padding(.horizontal, 6)
    }

    private var accentColor: Color {
        if !status.hasBattery || status.isCharging || status.isCharged { return .green }
        if status.percentage <= 20 { return .red }
        if status.percentage <= 35 { return .orange }
        return .white
    }
}
