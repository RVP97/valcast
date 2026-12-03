import SwiftUI

struct KeystrokeOverlayRenderState: Equatable {
    var lines: [KeystrokeOverlayLine] = []
    var theme: KeystrokeOverlayTheme = .liquidGlass
    var size: KeystrokeOverlaySize = .medium
    var opacity: Double = 0.94
    var anchor: KeystrokeOverlayAnchor = .bottomLeft
    var isPositionUnlocked = false
}

struct KeystrokeOverlayView: View {
    static let exitDuration: TimeInterval = 0.24

    let state: KeystrokeOverlayRenderState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The panel can outlast its content while a line fades, so content hugs the anchored corner.
    private var contentAlignment: Alignment {
        Alignment(horizontal: horizontalAlignment, vertical: state.anchor.isTop ? .top : .bottom)
    }

    private var lineTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let anchor = UnitPoint(
            x: horizontalAlignment == .leading ? 0 : horizontalAlignment == .trailing ? 1 : 0.5,
            y: state.anchor.isTop ? 0 : 1)
        return .asymmetric(
            insertion: .scale(scale: 0.9, anchor: anchor).combined(with: .opacity),
            removal: .opacity)
    }

    private var horizontalAlignment: HorizontalAlignment {
        switch state.anchor {
        case .bottomLeft, .topLeft: return .leading
        case .bottomCenter, .topCenter: return .center
        case .bottomRight, .topRight: return .trailing
        }
    }

    private var scale: CGFloat {
        CGFloat(state.size.scaleFactor)
    }

    var body: some View {
        VStack(alignment: horizontalAlignment, spacing: round(8 * scale)) {
            if state.isPositionUnlocked {
                dragHintBadge
            }

            ForEach(state.lines) { line in
                KeystrokeLineView(line: line, theme: state.theme, scale: scale)
                    .transition(lineTransition)
            }
        }
        .padding(state.isPositionUnlocked ? 12 : 8)
        .background {
            if state.isPositionUnlocked {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        Color.accentColor.opacity(0.8),
                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
        }
        .opacity(KeystrokeOverlayConfig.clampOpacity(state.opacity))
        .animation(.smooth(duration: Self.exitDuration), value: state.lines)
        .fixedSize()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: contentAlignment)
    }

    private var dragHintBadge: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 11, weight: .semibold))
            Text("Drag to reposition")
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Color.accentColor.opacity(0.92), in: Capsule())
    }
}

struct KeystrokeOverlayThemePreview: View {
    let theme: KeystrokeOverlayTheme
    let size: KeystrokeOverlaySize
    let opacity: Double

    private static let sampleLine = KeystrokeOverlayLine(
        id: UUID(),
        content: .shortcut([
            KeycapToken(kind: .modifier, label: "⇧", sfSymbol: "shift"),
            KeycapToken(kind: .modifier, label: "⌘", sfSymbol: "command"),
            KeycapToken(kind: .character, label: "K")
        ]),
        repeatCount: 2,
        createdAt: 0,
        updatedAt: 0,
        expiresAt: 10,
        fadeDuration: 0.28)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Theme.Colors.adaptive(
                                dark: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.24, alpha: 1),
                                light: NSColor(calibratedRed: 0.84, green: 0.88, blue: 0.96, alpha: 1)),
                            Theme.Colors.adaptive(
                                dark: NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.15, alpha: 1),
                                light: NSColor(calibratedRed: 0.92, green: 0.94, blue: 0.98, alpha: 1))
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
                }

            KeystrokeLineView(
                line: Self.sampleLine,
                theme: theme,
                scale: CGFloat(size.scaleFactor) * 0.85)
                .opacity(KeystrokeOverlayConfig.clampOpacity(opacity))
                .padding(.vertical, Theme.Spacing.lg)
        }
        .frame(maxWidth: .infinity, minHeight: 74)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Keystroke overlay preview"))
    }
}

private struct KeystrokeLineView: View {
    let line: KeystrokeOverlayLine
    let theme: KeystrokeOverlayTheme
    let scale: CGFloat

    var body: some View {
        Group {
            switch theme {
            case .liquidGlass:
                liquidGlassRow
            case .keycaps:
                sculptedKeycapsRow
            case .minimalPill:
                minimalPillRow
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.accessibleText)
    }

    // MARK: - Liquid Glass Theme

    private var liquidGlassRow: some View {
        HStack(spacing: round(6 * scale)) {
            switch line.content {
            case .shortcut(let tokens), .mouse(let tokens):
                ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                    glassCap(token)
                }
            case .typedText(let text):
                Text(verbatim: text)
                    .font(.system(size: round(18 * scale), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .padding(.horizontal, round(8 * scale))
            }

            if line.repeatCount > 1 {
                repeatBadge
            }
        }
        .padding(.horizontal, round(10 * scale))
        .padding(.vertical, round(8 * scale))
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: round(15 * scale), style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: round(15 * scale), style: .continuous)
                .strokeBorder(Theme.Colors.border, lineWidth: Theme.Size.hairline)
        }
        .shadow(color: Color.black.opacity(0.24), radius: 14, y: 6)
    }

    private func glassCap(_ token: KeycapToken) -> some View {
        tokenLabel(token, fontSize: round(16 * scale), preferSymbol: false)
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, round((token.isWide ? 10 : 7) * scale))
            .frame(minWidth: round((token.isWide ? 40 : 30) * scale), minHeight: round(30 * scale))
            .background(
                RoundedRectangle(cornerRadius: round(8 * scale), style: .continuous)
                    .fill(Theme.Colors.controlSurface))
            .overlay {
                RoundedRectangle(cornerRadius: round(8 * scale), style: .continuous)
                    .strokeBorder(Theme.Colors.border, lineWidth: Theme.Size.hairline)
            }
    }

    // MARK: - Sculpted Keycaps Theme

    private var sculptedKeycapsRow: some View {
        HStack(spacing: round(6 * scale)) {
            switch line.content {
            case .shortcut(let tokens), .mouse(let tokens):
                ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                    sculptedKeycap(token)
                }
            case .typedText(let text):
                Text(verbatim: text)
                    .font(.system(size: round(18 * scale), weight: .semibold, design: .rounded))
                    .foregroundStyle(Self.keycapInk)
                    .padding(.horizontal, round(14 * scale))
                    .frame(minHeight: round(38 * scale))
                    .background(sculptedKeycapSurface(cornerRadius: round(10 * scale)))
            }

            if line.repeatCount > 1 {
                repeatBadge
            }
        }
        .shadow(color: Color.black.opacity(0.28), radius: 12, y: 6)
    }

    private func sculptedKeycap(_ token: KeycapToken) -> some View {
        let radius = round(9 * scale)
        return tokenLabel(token, fontSize: round(16 * scale), preferSymbol: true)
            .foregroundStyle(Self.keycapInk)
            .padding(.horizontal, round((token.isWide ? 12 : 8) * scale))
            .frame(minWidth: round((token.isWide ? 46 : 36) * scale), minHeight: round(36 * scale))
            .background(sculptedKeycapSurface(cornerRadius: radius))
    }

    private func sculptedKeycapSurface(cornerRadius: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Self.keycapLedge)
                .offset(y: round(2.5 * scale))

            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Self.keycapTop, Self.keycapBottom],
                        startPoint: .top,
                        endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Self.keycapRim, lineWidth: 1)
                }
        }
    }

    // MARK: - Minimal Pill Theme

    private var minimalPillRow: some View {
        HStack(spacing: round(6 * scale)) {
            switch line.content {
            case .shortcut(let tokens), .mouse(let tokens):
                HStack(spacing: round(4 * scale)) {
                    ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                        tokenLabel(token, fontSize: round(16 * scale), preferSymbol: false)
                    }
                }
                .foregroundStyle(Theme.Colors.textPrimary)
            case .typedText(let text):
                Text(verbatim: text)
                    .font(.system(size: round(16 * scale), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.Colors.textPrimary)
            }

            if line.repeatCount > 1 {
                repeatBadge
            }
        }
        .padding(.horizontal, round(14 * scale))
        .padding(.vertical, round(8 * scale))
        .background(Self.minimalSurface, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Theme.Colors.border, lineWidth: Theme.Size.hairline)
        }
        .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
    }

    // MARK: - Shared Parts

    @ViewBuilder
    private func tokenLabel(_ token: KeycapToken, fontSize: CGFloat, preferSymbol: Bool) -> some View {
        if token.kind == .mouse {
            HStack(spacing: round(5 * scale)) {
                if let sfSymbol = token.sfSymbol {
                    Image(systemName: sfSymbol)
                        .font(.system(size: round(fontSize * 0.85), weight: .semibold))
                }
                Text(verbatim: token.label)
                    .font(.system(size: round(fontSize * 0.88), weight: .semibold, design: .rounded))
            }
        } else if preferSymbol, let sfSymbol = token.sfSymbol {
            Image(systemName: sfSymbol)
                .font(.system(size: round(fontSize * 0.92), weight: .semibold))
        } else {
            Text(verbatim: token.label)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
        }
    }

    private var repeatBadge: some View {
        Text(verbatim: "×\(line.repeatCount)")
            .font(.system(size: round(12 * scale), weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.white)
            .padding(.horizontal, round(7 * scale))
            .padding(.vertical, round(3 * scale))
            .background(Color.accentColor, in: Capsule())
            .contentTransition(.numericText())
    }

    private static let keycapTop = Theme.Colors.adaptive(
        dark: NSColor(calibratedWhite: 0.24, alpha: 0.96),
        light: NSColor(calibratedWhite: 0.99, alpha: 0.98))
    private static let keycapBottom = Theme.Colors.adaptive(
        dark: NSColor(calibratedWhite: 0.16, alpha: 0.96),
        light: NSColor(calibratedWhite: 0.91, alpha: 0.98))
    private static let keycapLedge = Theme.Colors.adaptive(
        dark: NSColor(calibratedWhite: 0.06, alpha: 0.96),
        light: NSColor(calibratedWhite: 0.72, alpha: 0.96))
    private static let keycapRim = Theme.Colors.adaptive(
        dark: NSColor(calibratedWhite: 1.0, alpha: 0.18),
        light: NSColor(calibratedWhite: 1.0, alpha: 0.85))
    private static let keycapInk = Theme.Colors.adaptive(
        dark: NSColor(calibratedWhite: 0.98, alpha: 1.0),
        light: NSColor(calibratedWhite: 0.10, alpha: 1.0))
    private static let minimalSurface = Theme.Colors.adaptive(
        dark: NSColor(calibratedWhite: 0.08, alpha: 0.82),
        light: NSColor(calibratedWhite: 0.98, alpha: 0.88))
}
