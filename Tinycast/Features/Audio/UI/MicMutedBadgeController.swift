import AppKit
import SwiftUI

/// Floating non-activating corner pill shown while the microphone is muted; click to unmute.
@MainActor
final class MicMutedBadgeController {
    private static let edgeInset: CGFloat = 18

    private var panel: HUDPanel?
    private var state: MicBadgeState?
    private var currentCorner: AudioBadgeCorner = .topRight
    private var shrinkTask: Task<Void, Never>?
    private let onUnmute: () -> Void

    init(onUnmute: @escaping () -> Void) {
        self.onUnmute = onUnmute
    }

    isolated deinit {
        hide(immediate: true)
    }

    func update(visible: Bool, corner: AudioBadgeCorner, micName: String?, metrics: InterfaceMetrics) {
        currentCorner = corner
        guard visible else {
            hide(immediate: false)
            return
        }

        if let panel, let state, panel.contentView != nil {
            state.micName = micName
            state.metrics = metrics
            state.corner = corner
            place(panel, size: panel.frame.size, corner: corner)
            if panel.isVisible {
                panel.cancelFade()
            } else {
                panel.fadeIn(duration: Theme.Duration.enter) { panel.orderFrontRegardless() }
            }
            return
        }

        let badgeState = MicBadgeState(micName: micName, metrics: metrics, corner: corner)
        state = badgeState
        let panel = panel ?? makePanel()
        let view = MicMutedBadgeView(
            state: badgeState,
            onUnmute: onUnmute,
            onSizeChange: { [weak self] newSize in
                self?.resize(to: newSize)
            }
        ).motionScope()

        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        let size = host.fittingSize
        host.setFrameSize(size)
        panel.contentView = host
        place(panel, size: size, corner: corner)

        if panel.isVisible {
            panel.cancelFade()
        } else {
            panel.fadeIn(duration: Theme.Duration.enter) { panel.orderFrontRegardless() }
        }
    }

    func hide(immediate: Bool) {
        shrinkTask?.cancel()
        shrinkTask = nil
        guard let panel else { return }
        if immediate {
            panel.orderOut(nil)
            panel.contentView = nil
            self.panel = nil
            state = nil
        } else if panel.isVisible {
            panel.fadeOut(duration: Theme.Duration.exit)
        }
    }

    private func makePanel() -> HUDPanel {
        let panel = HUDPanel(acceptsMouseEvents: true)
        panel.level = .floating
        self.panel = panel
        return panel
    }

    private func resize(to newSize: CGSize) {
        guard let panel, newSize.width > 1, newSize.height > 1 else { return }
        shrinkTask?.cancel()
        shrinkTask = nil
        let rounded = CGSize(width: ceil(newSize.width), height: ceil(newSize.height))
        guard abs(panel.frame.width - rounded.width) >= 0.5
            || abs(panel.frame.height - rounded.height) >= 0.5
        else { return }
        guard rounded.width < panel.frame.width else {
            place(panel, size: rounded, corner: currentCorner)
            return
        }
        // The pill animates narrower inside the panel; shrinking the window first would clip it.
        let delay = Duration.milliseconds(Int(Motion.duration(Theme.Duration.hover) * 1000) + 40)
        shrinkTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, let panel = self.panel else { return }
            self.shrinkTask = nil
            self.place(panel, size: rounded, corner: self.currentCorner)
        }
    }

    private func place(_ panel: NSPanel, size: CGSize, corner: AudioBadgeCorner) {
        guard let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        let x: CGFloat
        let y: CGFloat
        switch corner {
        case .topRight:
            x = visible.maxX - size.width - Self.edgeInset
            y = visible.maxY - size.height - Self.edgeInset
        case .topLeft:
            x = visible.minX + Self.edgeInset
            y = visible.maxY - size.height - Self.edgeInset
        case .bottomRight:
            x = visible.maxX - size.width - Self.edgeInset
            y = visible.minY + Self.edgeInset
        case .bottomLeft:
            x = visible.minX + Self.edgeInset
            y = visible.minY + Self.edgeInset
        }
        panel.setFrame(NSRect(x: round(x), y: round(y), width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }
}

@MainActor
@Observable
private final class MicBadgeState {
    var micName: String?
    var metrics: InterfaceMetrics
    var corner: AudioBadgeCorner

    init(micName: String?, metrics: InterfaceMetrics, corner: AudioBadgeCorner) {
        self.micName = micName
        self.metrics = metrics
        self.corner = corner
    }
}

private struct MicMutedBadgeView: View {
    private static let specularRim = LinearGradient(
        colors: [
            Theme.Colors.ramp(dark: 0.30, light: 0.32),
            Theme.Colors.ramp(dark: 0.08, light: 0.10)
        ],
        startPoint: .top,
        endPoint: .bottom)

    let state: MicBadgeState
    let onUnmute: () -> Void
    let onSizeChange: (CGSize) -> Void

    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shouldAnimate: Bool {
        Motion.isEnabled && !reduceMotion
    }

    private var helpText: String {
        if let micName = state.micName {
            return String(localized: "Click to unmute \(micName)")
        }
        return String(localized: "Click to unmute microphone")
    }

    private var cornerAlignment: Alignment {
        switch state.corner {
        case .topRight, .bottomRight: .trailing
        case .topLeft, .bottomLeft: .leading
        }
    }

    var body: some View {
        Button(action: onUnmute) {
            pillContent
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { newSize in
                    onSizeChange(newSize)
                }
        }
        .buttonStyle(MicBadgePressStyle())
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cornerAlignment)
        .onHover { isHovered in
            if shouldAnimate {
                withAnimation(.easeOut(duration: Theme.Duration.hover)) {
                    hovered = isHovered
                }
            } else {
                hovered = isHovered
            }
        }
        .help(helpText)
        .accessibilityLabel(String(localized: "Microphone Muted, click to unmute"))
    }

    private var pillContent: some View {
        HStack(spacing: state.metrics.spacing.sm) {
            BreathingPulseDot(shouldAnimate: shouldAnimate)

            SymbolImage(name: "mic.slash.fill", size: 13, monochrome: true)
                .foregroundStyle(Color.red)

            Text("Mic Muted")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)

            if hovered {
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(width: Theme.Size.hairline, height: 11)

                Text("Unmute")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background { ambientGlow }
        .background {
            Theme.Colors.panelScrim
                .overlay(hovered ? Theme.Colors.controlHover : Color.clear)
        }
        .background(GlassEffectView())
        .clipShape(Capsule())
        .overlay { rim }
    }

    private var ambientGlow: some View {
        GeometryReader { proxy in
            Capsule().fill(
                RadialGradient(
                    colors: [
                        Color.red.opacity(hovered ? 0.26 : 0.18),
                        Color.red.opacity(hovered ? 0.08 : 0.04),
                        .clear
                    ],
                    center: UnitPoint(x: 24 / max(proxy.size.width, 1), y: 0.5),
                    startRadius: 0,
                    endRadius: 96)
            )
        }
    }

    private var rim: some View {
        ZStack {
            Capsule().strokeBorder(Self.specularRim, lineWidth: Theme.Size.hairline)
            Capsule().strokeBorder(
                LinearGradient(
                    colors: [
                        Color.red.opacity(hovered ? 0.58 : 0.40),
                        Color.red.opacity(hovered ? 0.24 : 0.12),
                        .clear
                    ],
                    startPoint: .leading,
                    endPoint: .trailing),
                lineWidth: Theme.Size.hairline)
        }
    }
}

private struct BreathingPulseDot: View {
    private static let period: TimeInterval = 2.4

    let shouldAnimate: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { context in
            let wave: Double = shouldAnimate
                ? 0.5 + 0.5 * sin(context.date.timeIntervalSinceReferenceDate * (.pi * 2 / Self.period))
                : 0.35
            ZStack {
                Circle()
                    .fill(Color.red.opacity(shouldAnimate ? 0.14 + 0.32 * wave : 0.22))
                    .frame(width: 10, height: 10)
                    .scaleEffect(shouldAnimate ? 0.9 + 0.45 * wave : 1.0)
                Circle()
                    .fill(Color.red.opacity(shouldAnimate ? 0.82 + 0.18 * wave : 1.0))
                    .frame(width: 6, height: 6)
            }
            .frame(width: 12, height: 12)
        }
    }
}

private struct MicBadgePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(Capsule().fill(Color.black.opacity(configuration.isPressed ? 0.1 : 0)))
            .pressScale(configuration.isPressed)
    }
}
