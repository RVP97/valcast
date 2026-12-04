import SwiftUI

/// Observable display model bridging the coordinator to every active cleaning lock overlay panel.
@MainActor
@Observable
final class KeyboardCleanDisplayState {
    var snapshot = KeyboardCleanSessionSnapshot()
    var pulseGeneration: UInt64 = 0
    var isBlackout = false
}

/// Centered Liquid Glass lock card with wipe pulse, countdown ring, and unlock controls.
struct KeyboardCleanOverlayView: View {
    private static let cardWidth: CGFloat = 336
    private static let badgeSize: CGFloat = 76
    private static let ringLineWidth: CGFloat = 3.5
    private static let warningThresholdSeconds: TimeInterval = 10

    let state: KeyboardCleanDisplayState
    let onUnlock: () -> Void
    let onExtend: () -> Void
    let onToggleBlackout: () -> Void
    let onControlsFrameChange: (CGRect) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseActive = false
    @State private var pulseResetTask: Task<Void, Never>?
    @State private var unlockHovered = false
    @State private var extendHovered = false
    @State private var blackoutHovered = false
    @State private var cardHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
        TimelineView(
            .animation(
                minimumInterval: 1.0 / 30,
                paused: state.snapshot.deadline == nil
            )
        ) { timeline in
            let now = timeline.date
            let remaining = state.snapshot.remainingSeconds(at: now)
            let progress = state.snapshot.progressFraction(at: now)
            let isUrgent = (remaining ?? .infinity) <= Self.warningThresholdSeconds

            VStack(spacing: Theme.Spacing.xl) {
                badge(progress: progress, isUrgent: isUrgent)

                VStack(spacing: Theme.Spacing.xs) {
                    Text(titleText)
                        .font(Theme.Typography.panelTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)

                    statusLine(remaining: remaining, isUrgent: isUrgent)
                }

                blockedCounterPill

                actionButtons(now: now)

                shortcutHint
            }
            .padding(.horizontal, Theme.Spacing.xxl)
            .padding(.vertical, Theme.Spacing.xxl)
            .frame(width: Self.cardWidth)
            .background { auraGlow(isUrgent: isUrgent) }
            .background(Theme.Colors.panelScrim, in: shape)
            .background { Color.clear.glassEffect(.regular, in: shape) }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    pulseActive ? Color.cyan.opacity(0.45) : Theme.Colors.border,
                    lineWidth: Theme.Size.hairline
                )
            }
        }
        .coordinateSpace(name: "keyboardCleanCard")
        .opacity(state.isBlackout && !cardHovered ? 0.28 : 1)
        .onHover { cardHovered = $0 }
        .animation(.easeOut(duration: 0.2), value: cardHovered)
        .animation(.easeOut(duration: 0.2), value: state.isBlackout)
        .onChange(of: state.pulseGeneration) { _, _ in
            triggerPulse()
        }
        .onDisappear {
            pulseResetTask?.cancel()
            pulseResetTask = nil
        }
    }

    private var titleText: String {
        state.snapshot.lockPointer
            ? String(localized: "Keyboard & Trackpad Locked")
            : String(localized: "Keyboard Locked")
    }

    private func auraGlow(isUrgent: Bool) -> some View {
        let accent: Color = isUrgent ? Theme.Colors.warning : .cyan
        return RadialGradient(
            colors: [
                accent.opacity(pulseActive ? 0.22 : 0.10),
                accent.opacity(0.02),
                .clear
            ],
            center: UnitPoint(x: 0.5, y: 0.24),
            startRadius: 8,
            endRadius: 170
        )
        .animation(.easeOut(duration: 0.22), value: pulseActive)
    }

    private func badge(progress: Double?, isUrgent: Bool) -> some View {
        let ringColor: Color = isUrgent ? Theme.Colors.warning : .cyan
        return ZStack {
            Circle()
                .fill(Theme.Colors.cardFill)
                .frame(width: Self.badgeSize, height: Self.badgeSize)

            Circle()
                .stroke(Theme.Colors.controlSurface, lineWidth: Self.ringLineWidth)
                .frame(width: Self.badgeSize, height: Self.badgeSize)

            if let progress {
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        ringColor,
                        style: StrokeStyle(lineWidth: Self.ringLineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: Self.badgeSize, height: Self.badgeSize)
            } else {
                Circle()
                    .stroke(
                        ringColor.opacity(0.65),
                        style: StrokeStyle(lineWidth: Self.ringLineWidth, lineCap: .round)
                    )
                    .frame(width: Self.badgeSize, height: Self.badgeSize)
            }

            if pulseActive && !reduceMotion {
                Circle()
                    .stroke(ringColor.opacity(0.45), lineWidth: 2)
                    .frame(width: Self.badgeSize + 10, height: Self.badgeSize + 10)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            Image(systemName: state.snapshot.lockPointer ? "lock.shield.fill" : "lock.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(pulseActive ? ringColor : Theme.Colors.textPrimary)
                .scaleEffect(pulseActive && !reduceMotion ? 1.12 : 1.0)
                .animation(.spring(duration: 0.24, bounce: 0.35), value: pulseActive)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func statusLine(remaining: TimeInterval?, isUrgent: Bool) -> some View {
        if let remaining {
            let formatted = KeyboardCleanFormatting.countdown(remainingSeconds: remaining)
            Text("Auto-unlocks in \(formatted)")
                .font(Theme.Typography.rowTitle)
                .monospacedDigit()
                .foregroundStyle(isUrgent ? Theme.Colors.warning : Theme.Colors.textSecondary)
        } else {
            Text("Wipe safely — keys are blocked")
                .font(Theme.Typography.rowTitle)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var blockedCounterPill: some View {
        let count = state.snapshot.totalBlockedCount
        return HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(count > 0 ? Color.cyan : Theme.Colors.textTertiary)
            Text(KeyboardCleanFormatting.blockedCountLabel(count))
                .font(Theme.Typography.keyCap.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(count > 0 ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(Theme.Colors.cardFill, in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                pulseActive ? Color.cyan.opacity(0.4) : Theme.Colors.cardStroke,
                lineWidth: Theme.Size.hairline
            )
        }
        .accessibilityElement(children: .combine)
    }

    private func actionButtons(now: Date) -> some View {
        let canExtend: Bool = {
            guard let deadline = state.snapshot.deadline else { return false }
            return deadline.timeIntervalSince(now)
                < TimeInterval(KeyboardCleanSafetyPolicy.maximumSessionSeconds - 1)
        }()

        return HStack(spacing: Theme.Spacing.md) {
            Button(action: onUnlock) {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "lock.open.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Unlock")
                        .font(Theme.Typography.bar.weight(.semibold))
                }
                .foregroundStyle(Theme.Colors.composerSendInk)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(
                    Theme.Colors.composerSend.opacity(unlockHovered ? 1.0 : 0.92),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .onHover { unlockHovered = $0 }
            .accessibilityLabel(String(localized: "Unlock Keyboard"))

            Button(action: onToggleBlackout) {
                Image(systemName: state.isBlackout ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(state.isBlackout ? Color.black : Theme.Colors.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(
                        state.isBlackout
                            ? Color.white.opacity(blackoutHovered ? 1 : 0.9)
                            : (blackoutHovered ? Theme.Colors.controlHover : Theme.Colors.controlSurface),
                        in: Circle()
                    )
                    .overlay {
                        Circle().strokeBorder(Theme.Colors.border, lineWidth: Theme.Size.hairline)
                    }
            }
            .buttonStyle(.plain)
            .onHover { blackoutHovered = $0 }
            .help(state.isBlackout ? "Exit black screen wipe mode" : "Black out screen to spot dust and smudges")
            .accessibilityLabel(String(localized: "Blackout Screen"))

            if state.snapshot.deadline != nil {
                Button(action: onExtend) {
                    Text("+30s")
                        .font(Theme.Typography.bar.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(
                            canExtend ? Theme.Colors.textPrimary : Theme.Colors.textTertiary
                        )
                        .padding(.horizontal, Theme.Spacing.xl)
                        .frame(height: 36)
                        .background(
                            extendHovered && canExtend
                                ? Theme.Colors.controlHover : Theme.Colors.controlSurface,
                            in: Capsule()
                        )
                        .overlay {
                            Capsule().strokeBorder(
                                Theme.Colors.border, lineWidth: Theme.Size.hairline)
                        }
                }
                .buttonStyle(.plain)
                .disabled(!canExtend)
                .onHover { extendHovered = $0 }
                .accessibilityLabel(String(localized: "Extend lock by 30 seconds"))
            }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named("keyboardCleanCard"))
        } action: { rect in
            onControlsFrameChange(rect)
        }
    }

    private var shortcutHint: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Text(state.snapshot.unlockShortcut.hint)
                .font(Theme.Typography.keyCap)
                .foregroundStyle(Theme.Colors.textTertiary)
                .multilineTextAlignment(.center)

            if state.snapshot.unlockShortcut == .rapidEscape,
                state.snapshot.rapidEscapeProgress > 0
            {
                let required = KeyboardCleanUnlockDetector.rapidEscapeRequiredCount
                let progress = state.snapshot.rapidEscapeProgress
                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(0..<required, id: \.self) { index in
                        Circle()
                            .fill(index < progress ? Color.cyan : Theme.Colors.controlSurface)
                            .frame(width: 6, height: 6)
                    }
                }
                .accessibilityLabel(String(localized: "\(progress) of \(required) Escape presses"))
            }
        }
    }

    private func triggerPulse() {
        pulseResetTask?.cancel()
        pulseActive = true
        pulseResetTask = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            pulseActive = false
        }
    }
}
