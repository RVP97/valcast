import SwiftUI

struct NotchKeepAwakeView: View {
    let coordinator: KeepAwakeCoordinator

    private static let presetSeconds = [15 * 60, 3600, 2 * 3600]

    var body: some View {
        let active = coordinator.session.isActive
        let end = coordinator.session.end
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: active ? "cup.and.heat.waves.fill" : "cup.and.saucer")
                    .font(.title2)
                    .foregroundStyle(active ? .orange : .white.opacity(0.55))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .background(
                        (active ? Color.orange.opacity(0.18) : Color.white.opacity(0.07)),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(active ? "Keep Awake Active" : "Keep Awake Off")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(verbatim: subtitle(active: active, end: end))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Button(active ? "Turn Off" : "Keep Awake") {
                    coordinator.toggle()
                }
                .buttonStyle(NotchTactileButtonStyle())
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? .white : .black)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Color.white.opacity(0.14) : Color.white, in: Capsule())
            }

            HStack(spacing: 6) {
                ForEach(Self.presetSeconds, id: \.self) { seconds in
                    Button(TimerFormatting.duration(seconds, locale: .current)) {
                        coordinator.keepAwake(for: seconds)
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.09), in: Capsule())
                }
                Spacer()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
            ZStack {
                shape.fill(.white.opacity(0.05))
                if active {
                    RadialGradient(
                        colors: [.orange.opacity(0.18), .clear],
                        center: .topLeading,
                        startRadius: 6,
                        endRadius: 170)
                }
            }
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    active ? Color.orange.opacity(0.28) : Color.white.opacity(0.09),
                    lineWidth: 0.5))
        }
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.pop), value: active)
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.state), value: end)
    }

    private func subtitle(active: Bool, end: Date?) -> String {
        guard active else { return String(localized: "Prevent your Mac from going to sleep.") }
        guard let end else { return String(localized: "Keeping awake indefinitely") }
        let formatted = Calendar.current.isDate(end, inSameDayAs: .now)
            ? end.formatted(date: .omitted, time: .shortened)
            : end.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return String(localized: "Until \(formatted)")
    }
}
