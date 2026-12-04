import SwiftUI

@MainActor
@Observable
final class WindowGesturePreviewModel {
    var visual: WindowGesturePreviewVisual?
    var telemetry = WindowGesturePreviewController.Telemetry()
    var glide = WindowGesturePreviewView.glide
    var isPresented = false
    var isCommitted = false
}

struct WindowGesturePreviewView: View {
    /// Tight, critically damped Swish-like spring so frame morphs feel immediate and crisp.
    static let glide = Animation.spring(duration: 0.21, bounce: 0.04)
    /// A drag snap tracks cursor edges directly, landing one beat tighter.
    static let snap = Animation.spring(duration: 0.19, bounce: 0)

    let model: WindowGesturePreviewModel
    /// Display top-left in AX coordinates (+Y down, matching SwiftUI).
    let origin: CGPoint
    let size: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var screenBounds: CGRect { CGRect(origin: origin, size: size) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let visual = model.visual {
                switch visual {
                case .frame(let rect, let title, let symbol):
                    if rect.intersects(screenBounds) {
                        GhostFrameOverlay(
                            title: title,
                            symbol: symbol,
                            telemetry: model.telemetry,
                            isCommitted: model.isCommitted,
                            allowMotion: allowMotion
                        )
                        .opacity(model.isPresented || !allowMotion ? 1 : 0)
                        .frame(width: max(64, rect.width), height: max(64, rect.height))
                        .offset(x: rect.minX - origin.x, y: rect.minY - origin.y)
                        .animation(frameAnimation, value: rect)
                        .animation(frameAnimation, value: model.isPresented)
                    }
                case .badge(let anchorRect, let title, let subtitle, let symbol, let destructive):
                    if anchorRect.intersects(screenBounds) {
                        let clamped = clampedCenter(for: anchorRect)
                        ActionBadgeOverlay(
                            title: title,
                            subtitle: subtitle,
                            symbol: symbol,
                            tone: PreviewActionTone.resolve(symbol: symbol, destructive: destructive),
                            telemetry: model.telemetry,
                            isCommitted: model.isCommitted,
                            allowMotion: allowMotion
                        )
                        .scaleEffect(model.isPresented || !allowMotion ? 1 : 0.90)
                        .opacity(model.isPresented || !allowMotion ? 1 : 0)
                        .position(x: clamped.x - origin.x, y: clamped.y - origin.y)
                        .animation(frameAnimation, value: title)
                        .animation(frameAnimation, value: anchorRect)
                        .animation(frameAnimation, value: model.isPresented)
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private var allowMotion: Bool {
        Motion.isEnabled && !reduceMotion
    }

    private var frameAnimation: Animation? {
        allowMotion ? model.glide : nil
    }

    private func clampedCenter(for anchor: CGRect) -> CGPoint {
        let marginX: CGFloat = 152
        let marginY: CGFloat = 72
        let centerX = min(
            max(anchor.midX, screenBounds.minX + marginX),
            screenBounds.maxX - marginX
        )
        let centerY = min(
            max(anchor.midY, screenBounds.minY + marginY),
            screenBounds.maxY - marginY
        )
        return CGPoint(x: centerX, y: centerY)
    }
}

private enum PreviewActionTone: Equatable {
    case snap
    case amber
    case destructive

    static func resolve(symbol: String, destructive: Bool) -> PreviewActionTone {
        if destructive { return .destructive }
        if symbol == "minus.square.fill" || symbol == "eye.slash.fill" {
            return .amber
        }
        return .snap
    }

    func accent(isDark: Bool) -> Color {
        switch self {
        case .snap:
            return Color.accentColor
        case .amber:
            return isDark
                ? Color(red: 1.00, green: 0.76, blue: 0.28)
                : Color(red: 0.86, green: 0.50, blue: 0.05)
        case .destructive:
            return isDark
                ? Color(red: 1.00, green: 0.36, blue: 0.34)
                : Color(red: 0.86, green: 0.16, blue: 0.18)
        }
    }

    func frameTint(isDark: Bool) -> Color {
        switch self {
        case .snap:
            return isDark ? Color.white.opacity(0.06) : Color.accentColor.opacity(0.07)
        case .amber:
            return accent(isDark: isDark).opacity(isDark ? 0.10 : 0.08)
        case .destructive:
            return accent(isDark: isDark).opacity(isDark ? 0.12 : 0.09)
        }
    }

    func rimColor(isDark: Bool) -> Color {
        switch self {
        case .snap:
            return isDark ? Color.white.opacity(0.28) : Color.black.opacity(0.14)
        case .amber, .destructive:
            return accent(isDark: isDark).opacity(isDark ? 0.52 : 0.44)
        }
    }
}

private struct GhostFrameOverlay: View {
    let title: String
    let symbol: String
    let telemetry: WindowGesturePreviewController.Telemetry
    let isCommitted: Bool
    let allowMotion: Bool

    @Environment(\.colorScheme) private var colorScheme

    private let tone: PreviewActionTone = .snap

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.roomCard, style: .continuous)
    }

    private var directionalNudge: CGSize {
        guard allowMotion, let direction = telemetry.direction else { return .zero }
        let radians = direction.centerAngleDegrees * .pi / 180
        let magnitude = CGFloat(2.0 + telemetry.progress * 4.5)
        return CGSize(width: cos(radians) * magnitude, height: sin(radians) * magnitude)
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let accent = tone.accent(isDark: isDark)

        ZStack {
            shape
                .fill(tone.frameTint(isDark: isDark))
                .background {
                    Color.clear.glassEffect(.regular, in: shape)
                }
                .overlay {
                    shape
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: .white.opacity(isDark ? 0.32 : 0.72), location: 0),
                                    .init(color: .white.opacity(isDark ? 0.08 : 0.18), location: 0.5),
                                    .init(color: .white.opacity(isDark ? 0.14 : 0.24), location: 1)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                }
                .overlay {
                    shape.strokeBorder(
                        isCommitted ? accent.opacity(0.65) : tone.rimColor(isDark: isDark),
                        lineWidth: isCommitted ? 1.5 : 1
                    )
                }
                .clipShape(shape)
                .shadow(
                    color: Theme.Colors.roomCardShadow.opacity(isDark ? 0.55 : 0.35),
                    radius: Theme.Size.roomCardShadowRadius,
                    y: Theme.Size.roomCardShadowOffset
                )

            HStack(spacing: Theme.Spacing.md) {
                GestureGlyphRing(
                    symbol: symbol,
                    accent: accent,
                    progress: telemetry.progress,
                    isStrong: telemetry.isStrong,
                    showsRing: telemetry.showsProgressRing,
                    size: 32,
                    glyphSize: 15,
                    allowMotion: allowMotion
                )

                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
            }
            .padding(.leading, Theme.Spacing.sm + 2)
            .padding(.trailing, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.sm)
            .background {
                Capsule()
                    .fill(isDark ? Color.black.opacity(0.38) : Color.white.opacity(0.76))
                    .background {
                        Color.clear.glassEffect(.regular, in: Capsule())
                    }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.08),
                        lineWidth: 1
                    )
            }
            .clipShape(Capsule())
            .shadow(color: .black.opacity(isDark ? 0.32 : 0.14), radius: 14, y: 5)
            .scaleEffect(isCommitted ? 1.03 : (telemetry.isStrong ? 1.02 : 1.0))
            .offset(directionalNudge)
            .animation(allowMotion ? .interactiveSpring(response: 0.18, dampingFraction: 0.86) : nil, value: telemetry)
        }
    }
}

private struct ActionBadgeOverlay: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let tone: PreviewActionTone
    let telemetry: WindowGesturePreviewController.Telemetry
    let isCommitted: Bool
    let allowMotion: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var directionalNudge: CGSize {
        guard allowMotion, let direction = telemetry.direction else { return .zero }
        let radians = direction.centerAngleDegrees * .pi / 180
        let magnitude = CGFloat(2.0 + telemetry.progress * 5.0)
        return CGSize(width: cos(radians) * magnitude, height: sin(radians) * magnitude)
    }

    private var liveScale: CGFloat {
        guard allowMotion else { return 1 }
        if isCommitted { return 0.96 }
        switch telemetry.pinchDirection {
        case .inward:
            return CGFloat(1.0 - min(0.06, telemetry.progress * 0.06))
        case .outward:
            return CGFloat(1.0 + min(0.05, telemetry.progress * 0.05))
        case .none:
            return telemetry.isStrong ? 1.03 : 1.0
        }
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let accent = tone.accent(isDark: isDark)

        HStack(spacing: Theme.Spacing.lg) {
            GestureGlyphRing(
                symbol: symbol,
                accent: accent,
                progress: telemetry.progress,
                isStrong: telemetry.isStrong,
                showsRing: telemetry.showsProgressRing,
                size: 40,
                glyphSize: 18,
                allowMotion: allowMotion
            )

            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tone == .destructive ? accent : Theme.Colors.textPrimary)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.leading, Theme.Spacing.md + 2)
        .padding(.trailing, Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.md + 2)
        .background {
            Capsule()
                .fill(isDark ? Color.black.opacity(0.42) : Color.white.opacity(0.80))
                .overlay {
                    if tone != .snap {
                        Capsule().fill(accent.opacity(isDark ? 0.10 : 0.06))
                    }
                }
                .background {
                    Color.clear.glassEffect(.regular, in: Capsule())
                }
        }
        .overlay {
            Capsule()
                .strokeBorder(tone.rimColor(isDark: isDark), lineWidth: 1)
        }
        .clipShape(Capsule())
        .shadow(color: .black.opacity(isDark ? 0.42 : 0.18), radius: 18, y: 8)
        .scaleEffect(liveScale)
        .offset(directionalNudge)
        .animation(allowMotion ? .interactiveSpring(response: 0.18, dampingFraction: 0.84) : nil, value: telemetry)
    }
}

/// Circular glyph well with a live progress ring that fills as fingers push toward strong gestures.
private struct GestureGlyphRing: View {
    let symbol: String
    let accent: Color
    let progress: Double
    let isStrong: Bool
    let showsRing: Bool
    let size: CGFloat
    let glyphSize: CGFloat
    let allowMotion: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let clamped = min(1, max(0, progress))
        ZStack {
            Circle()
                .fill(accent.opacity(isStrong ? (isDark ? 0.28 : 0.20) : (isDark ? 0.18 : 0.12)))
                .frame(width: size, height: size)

            if showsRing {
                Circle()
                    .stroke(accent.opacity(isDark ? 0.20 : 0.14), lineWidth: 2)
                    .frame(width: size - 2, height: size - 2)
                Circle()
                    .trim(from: 0, to: isStrong ? 1 : clamped)
                    .stroke(
                        accent.opacity(isStrong ? 0.95 : 0.72),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: size - 2, height: size - 2)
            } else {
                Circle()
                    .strokeBorder(accent.opacity(isDark ? 0.30 : 0.22), lineWidth: 1)
                    .frame(width: size, height: size)
            }

            Image(systemName: symbol)
                .font(.system(size: glyphSize, weight: .semibold))
                .foregroundStyle(isDark ? Color.white : accent)
                .contentTransition(allowMotion ? .symbolEffect(.replace.downUp.byLayer) : .identity)
        }
    }
}
