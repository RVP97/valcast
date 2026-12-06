import AppKit
import SwiftUI

/// The Sound page: one row per app playing audio, each with its own 0–200% level and mute.
struct NotchVolumeMixerView: View {
    let coordinator: NotchAppVolumeCoordinator

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if coordinator.needsCapturePermission { permissionBanner }
            if coordinator.apps.isEmpty {
                emptyView
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: Theme.Spacing.xs) {
                        ForEach(coordinator.apps) { app in
                            NotchAppVolumeRow(
                                app: app,
                                level: coordinator.level(for: app.bundleID),
                                icon: coordinator.icon(for: app.bundleID),
                                onGain: { coordinator.setGain($0, for: app.bundleID) },
                                onToggleMute: { coordinator.toggleMute(for: app.bundleID) })
                        }
                    }
                }
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.05), in: shape)
        .overlay(shape.stroke(.white.opacity(0.09), lineWidth: 0.5))
    }

    private var permissionBanner: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "waveform.badge.exclamationmark")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Allow System Audio Recording so Valcast can change app volumes.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(2)
            Spacer(minLength: Theme.Spacing.xs)
            Button("Open Settings") {
                coordinator.openCapturePermissionSettings()
            }
            .buttonStyle(NotchTactileButtonStyle())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.xs)
            .background(.white, in: Capsule())
        }
    }

    private var emptyView: some View {
        HStack(spacing: Theme.Spacing.xl) {
            Image(systemName: "speaker.wave.2.fill")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("No Apps Playing")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Apps appear here while they play audio, each with its own volume.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }
}

private struct NotchAppVolumeRow: View {
    let app: NotchAudioApp
    let level: NotchAppVolumeLevel
    let icon: NSImage?
    let onGain: (Double) -> Void
    let onToggleMute: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Button(action: onToggleMute) {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let icon {
                            Image(nsImage: icon).resizable().scaledToFit()
                        } else {
                            Image(systemName: "app.fill")
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .frame(width: 22, height: 22)
                    .opacity(level.isMuted ? 0.4 : 1)
                    if level.isMuted {
                        Image(systemName: "speaker.slash.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(2)
                            .background(.red, in: Circle())
                            .offset(x: 3, y: 3)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(NotchTactileButtonStyle())
            .help(level.isMuted ? String(localized: "Unmute") : String(localized: "Mute"))
            .accessibilityLabel(
                level.isMuted
                    ? String(localized: "Unmute \(app.name)") : String(localized: "Mute \(app.name)"))

            Text(verbatim: app.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(level.isMuted ? 0.5 : 0.9))
                .lineLimit(1)
                .frame(width: 104, alignment: .leading)

            NotchVolumeBar(
                fraction: level.gain / NotchAppVolumeLevel.maximumGain,
                isMuted: level.isMuted,
                onChanged: { onGain($0 * NotchAppVolumeLevel.maximumGain) })
                .accessibilityLabel(String(localized: "\(app.name) Volume"))
                .accessibilityValue(Text(verbatim: "\(level.percent)%"))

            Text(verbatim: "\(level.percent)%")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(level.isNeutral ? 0.45 : 0.85))
                .frame(width: 36, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.xxs)
    }
}

/// A drag bar like the media scrubber; the mixer's midpoint tick marks 100%, untouched.
struct NotchVolumeBar: View {
    let fraction: Double
    let isMuted: Bool
    var marksMidpoint = true
    let onChanged: (Double) -> Void

    @State private var isHovering = false
    @State private var isDragging = false

    var body: some View {
        let active = isHovering || isDragging
        let trackHeight: CGFloat = active ? 5.5 : 3.5
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let clamped = min(1, max(0, fraction))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(active ? 0.22 : 0.16))
                    .frame(height: trackHeight)
                Capsule()
                    .fill(.white.opacity(isMuted ? 0.35 : 0.95))
                    .frame(width: max(trackHeight, width * clamped), height: trackHeight)
                if marksMidpoint {
                    Rectangle()
                        .fill(.white.opacity(0.5))
                        .frame(width: 1, height: trackHeight + 4)
                        .offset(x: width / 2 - 0.5)
                }
                if active {
                    Circle()
                        .fill(.white)
                        .frame(width: 9, height: 9)
                        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                        .offset(x: min(max(0, width * clamped - 4.5), width - 9))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        onChanged(min(1, max(0, value.location.x / width)))
                    }
                    .onEnded { _ in isDragging = false })
        }
        .frame(height: 14)
        .animation(Motion.isEnabled ? .spring(response: 0.2, dampingFraction: 0.8) : nil, value: active)
        .accessibilityElement()
        .accessibilityAdjustableAction { direction in
            let step = 0.05
            switch direction {
            case .increment: onChanged(min(1, fraction + step))
            case .decrement: onChanged(max(0, fraction - step))
            @unknown default: break
            }
        }
    }
}
