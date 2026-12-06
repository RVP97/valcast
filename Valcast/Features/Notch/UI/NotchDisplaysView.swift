import SwiftUI

/// The Displays page: brightness, contrast and input for each external display on DDC/CI.
struct NotchDisplaysView: View {
    let coordinator: NotchDisplayControlCoordinator

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        Group {
            if coordinator.monitors.isEmpty {
                placeholder
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: Theme.Spacing.md) {
                        ForEach(coordinator.monitors) { monitor in
                            NotchMonitorControls(monitor: monitor, coordinator: coordinator)
                        }
                    }
                }
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.05), in: shape)
        .overlay(shape.stroke(.white.opacity(0.09), lineWidth: 0.5))
        .onAppear { coordinator.pageBecameVisible() }
    }

    private var placeholder: some View {
        HStack(spacing: Theme.Spacing.xl) {
            Image(systemName: "display")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                if coordinator.phase == .ready {
                    Text("No Controllable Displays")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Connect an external display that supports DDC/CI over USB-C, DisplayPort or HDMI.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(2)
                } else {
                    Text("Looking for displays…")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            Spacer(minLength: 0)
            if coordinator.phase == .ready {
                Button("Refresh") { coordinator.rescan() }
                    .buttonStyle(NotchTactileButtonStyle())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, Theme.Spacing.xs)
                    .background(.white, in: Capsule())
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct NotchMonitorControls: View {
    let monitor: NotchDisplayControlCoordinator.Monitor
    let coordinator: NotchDisplayControlCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(verbatim: monitor.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
            if !monitor.isLoaded {
                Text("Reading settings…")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
            } else if !monitor.answers {
                Text("This display didn’t answer over DDC/CI.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
            } else {
                if let brightness = monitor.brightness {
                    slider(
                        symbol: "sun.max.fill", label: String(localized: "Brightness"),
                        reading: brightness, feature: .brightness)
                }
                if let contrast = monitor.contrast {
                    slider(
                        symbol: "circle.lefthalf.filled", label: String(localized: "Contrast"),
                        reading: contrast, feature: .contrast)
                }
                inputs
            }
        }
        .padding(.horizontal, Theme.Spacing.xs)
    }

    private func slider(
        symbol: String, label: String, reading: NotchDDCReading, feature: NotchDDCFeature
    ) -> some View {
        let percent = Int((reading.fraction * 100).rounded())
        return HStack(spacing: Theme.Spacing.lg) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 16)
                .accessibilityHidden(true)
            NotchVolumeBar(
                fraction: reading.fraction,
                isMuted: false,
                marksMidpoint: false,
                onChanged: { coordinator.setFraction($0, for: feature, on: monitor.id) })
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityValue(Text(verbatim: "\(percent)%"))
            Text(verbatim: "\(percent)%")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 36, alignment: .trailing)
        }
    }

    private var inputs: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "rectangle.connected.to.line.below")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 16)
                .accessibilityHidden(true)
            ForEach(NotchDDCInputSource.allCases) { source in
                let isCurrent = monitor.input == source.rawValue
                Button {
                    coordinator.selectInput(source, on: monitor.id)
                } label: {
                    Text(verbatim: source.name)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(isCurrent ? .black : .white.opacity(0.75))
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.xxs)
                        .background(isCurrent ? .white : .white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(NotchTactileButtonStyle())
                .accessibilityLabel(Text("Switch to \(source.name)"))
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }
}
