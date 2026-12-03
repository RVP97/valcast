import SwiftUI

@MainActor
@Observable
final class WindowGesturePreviewModel {
    var visual: WindowGesturePreviewVisual?
    var glide = WindowGesturePreviewView.glide
}

struct WindowGesturePreviewView: View {
    /// No bounce: the ghost resizes, and an overshoot would promise a frame the window won't take.
    static let glide = Animation.spring(duration: 0.26, bounce: 0)
    /// A drag snap answers the cursor rather than a swipe, so it lands a beat sooner.
    static let snap = Animation.spring(duration: 0.24, bounce: 0)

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
                        GhostFrameOverlay(title: title, symbol: symbol, allowMotion: allowMotion)
                            .previewEntrance(allowMotion: allowMotion)
                            .frame(width: max(64, rect.width), height: max(64, rect.height))
                            .offset(x: rect.minX - origin.x, y: rect.minY - origin.y)
                            .animation(frameAnimation, value: rect)
                    }
                case .badge(let anchorRect, let title, let subtitle, let symbol, let destructive):
                    if anchorRect.intersects(screenBounds) {
                        let clamped = clampedCenter(for: anchorRect)
                        ActionBadgeOverlay(
                            title: title,
                            subtitle: subtitle,
                            symbol: symbol,
                            tone: PreviewActionTone.resolve(symbol: symbol, destructive: destructive),
                            allowMotion: allowMotion
                        )
                        .previewEntrance(allowMotion: allowMotion)
                        .position(x: clamped.x - origin.x, y: clamped.y - origin.y)
                        .animation(frameAnimation, value: title)
                        .animation(frameAnimation, value: anchorRect)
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

    func primaryAccent(isDark: Bool) -> Color {
        switch self {
        case .snap:
            return isDark
                ? Color(red: 0.30, green: 0.78, blue: 1.00)
                : Color(red: 0.04, green: 0.48, blue: 0.94)
        case .amber:
            return isDark
                ? Color(red: 1.00, green: 0.72, blue: 0.22)
                : Color(red: 0.86, green: 0.48, blue: 0.04)
        case .destructive:
            return isDark
                ? Color(red: 1.00, green: 0.36, blue: 0.34)
                : Color(red: 0.86, green: 0.16, blue: 0.18)
        }
    }

    func secondaryAccent(isDark: Bool) -> Color {
        switch self {
        case .snap:
            return isDark
                ? Color(red: 0.30, green: 0.90, blue: 0.78)
                : Color(red: 0.06, green: 0.68, blue: 0.62)
        case .amber:
            return isDark
                ? Color(red: 1.00, green: 0.56, blue: 0.18)
                : Color(red: 0.94, green: 0.62, blue: 0.10)
        case .destructive:
            return isDark
                ? Color(red: 1.00, green: 0.24, blue: 0.44)
                : Color(red: 0.74, green: 0.10, blue: 0.24)
        }
    }

    func rimGradient(isDark: Bool) -> LinearGradient {
        LinearGradient(
            colors: [secondaryAccent(isDark: isDark), primaryAccent(isDark: isDark)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func frameWash(isDark: Bool) -> LinearGradient {
        LinearGradient(
            colors: [
                secondaryAccent(isDark: isDark).opacity(isDark ? 0.14 : 0.11),
                primaryAccent(isDark: isDark).opacity(isDark ? 0.11 : 0.09)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func glowShadow(isDark: Bool) -> Color {
        primaryAccent(isDark: isDark).opacity(isDark ? 0.42 : 0.28)
    }
}

private struct GhostFrameOverlay: View {
    let title: String
    let symbol: String
    let allowMotion: Bool

    @Environment(\.colorScheme) private var colorScheme

    private let tone: PreviewActionTone = .snap

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.roomCard, style: .continuous)
    }

    private var innerShineShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.roomCard - 1.5, style: .continuous)
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let accent = tone.primaryAccent(isDark: isDark)

        ZStack {
            shape
                .fill(tone.frameWash(isDark: isDark))
                .background {
                    Color.clear.glassEffect(.regular, in: shape)
                }
                .overlay {
                    innerShineShape
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: .white.opacity(isDark ? 0.34 : 0.72), location: 0),
                                    .init(color: .white.opacity(isDark ? 0.05 : 0.14), location: 0.45),
                                    .init(color: accent.opacity(isDark ? 0.18 : 0.12), location: 1)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                        .padding(1.5)
                }
                .overlay {
                    CornerBracketsOverlay(
                        color: tone.secondaryAccent(isDark: isDark).opacity(isDark ? 0.80 : 0.72)
                    )
                    .padding(11)
                }
                .overlay {
                    shape.strokeBorder(tone.rimGradient(isDark: isDark), lineWidth: 1.5)
                }
                .clipShape(shape)
                .shadow(color: tone.glowShadow(isDark: isDark), radius: 14, y: 0)
                .shadow(
                    color: Theme.Colors.roomCardShadow,
                    radius: Theme.Size.roomCardShadowRadius,
                    y: Theme.Size.roomCardShadowOffset
                )

            HStack(spacing: Theme.Spacing.md) {
                ZStack {
                    Circle()
                        .fill(accent.opacity(isDark ? 0.22 : 0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tone.rimGradient(isDark: isDark))
                        .contentTransition(allowMotion ? .symbolEffect(.replace) : .identity)
                }

                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
            }
            .padding(.leading, Theme.Spacing.md)
            .padding(.trailing, Theme.Spacing.xl + 4)
            .padding(.vertical, Theme.Spacing.sm + 2)
            .background {
                Capsule()
                    .fill(isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.68))
                    .background {
                        Color.clear.glassEffect(.regular, in: Capsule())
                    }
            }
            .overlay {
                Capsule()
                    .strokeBorder(tone.rimGradient(isDark: isDark).opacity(0.85), lineWidth: 1.25)
            }
            .clipShape(Capsule())
            .shadow(color: tone.glowShadow(isDark: isDark).opacity(0.85), radius: 12, y: 3)
        }
    }
}

private struct CornerBracketsOverlay: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard size.width >= 48, size.height >= 48 else { return }
            let arm: CGFloat = min(16, min(size.width, size.height) * 0.16)
            let cornerR: CGFloat = 5
            var path = Path()

            // Top-left
            path.move(to: CGPoint(x: 0, y: arm))
            path.addLine(to: CGPoint(x: 0, y: cornerR))
            path.addQuadCurve(to: CGPoint(x: cornerR, y: 0), control: .zero)
            path.addLine(to: CGPoint(x: arm, y: 0))

            // Top-right
            path.move(to: CGPoint(x: size.width - arm, y: 0))
            path.addLine(to: CGPoint(x: size.width - cornerR, y: 0))
            path.addQuadCurve(
                to: CGPoint(x: size.width, y: cornerR),
                control: CGPoint(x: size.width, y: 0))
            path.addLine(to: CGPoint(x: size.width, y: arm))

            // Bottom-right
            path.move(to: CGPoint(x: size.width, y: size.height - arm))
            path.addLine(to: CGPoint(x: size.width, y: size.height - cornerR))
            path.addQuadCurve(
                to: CGPoint(x: size.width - cornerR, y: size.height),
                control: CGPoint(x: size.width, y: size.height))
            path.addLine(to: CGPoint(x: size.width - arm, y: size.height))

            // Bottom-left
            path.move(to: CGPoint(x: arm, y: size.height))
            path.addLine(to: CGPoint(x: cornerR, y: size.height))
            path.addQuadCurve(
                to: CGPoint(x: 0, y: size.height - cornerR),
                control: CGPoint(x: 0, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: size.height - arm))

            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            )
        }
        .allowsHitTesting(false)
    }
}

private struct ActionBadgeOverlay: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let tone: PreviewActionTone
    let allowMotion: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let accent = tone.primaryAccent(isDark: isDark)
        let rim = tone.rimGradient(isDark: isDark)

        HStack(spacing: Theme.Spacing.xl) {
            ZStack {
                Circle()
                    .fill(accent.opacity(isDark ? 0.24 : 0.16))
                    .frame(width: 42, height: 42)
                    .overlay(Circle().strokeBorder(accent.opacity(0.45), lineWidth: 1))
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(rim)
                    .contentTransition(allowMotion ? .symbolEffect(.replace) : .identity)
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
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
        .padding(.leading, Theme.Spacing.lg)
        .padding(.trailing, Theme.Spacing.xxl + 2)
        .padding(.vertical, Theme.Spacing.lg)
        .background {
            Capsule()
                .fill(isDark ? Color.black.opacity(0.36) : Color.white.opacity(0.72))
                .overlay {
                    Capsule().fill(accent.opacity(isDark ? 0.12 : 0.08))
                }
                .background {
                    Color.clear.glassEffect(.regular, in: Capsule())
                }
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(isDark ? 0.28 : 0.65), location: 0),
                            .init(color: .clear, location: 0.55)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                .padding(1.5)
        }
        .overlay {
            Capsule()
                .strokeBorder(rim, lineWidth: 1.5)
        }
        .clipShape(Capsule())
        .shadow(color: tone.glowShadow(isDark: isDark), radius: 18, y: 0)
        .shadow(
            color: Theme.Colors.roomCardShadow,
            radius: Theme.Size.roomCardShadowRadius,
            y: Theme.Size.roomCardShadowOffset
        )
    }
}

extension View {
    fileprivate func previewEntrance(allowMotion: Bool) -> some View {
        modifier(PreviewEntrance(allowMotion: allowMotion))
    }
}

/// Grows from just under full size as the panel fades in, so the ghost lands rather than pops.
private struct PreviewEntrance: ViewModifier {
    let allowMotion: Bool
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(appeared || !allowMotion ? 1 : 0.94)
            .onAppear {
                withAnimation(.spring(duration: 0.24, bounce: 0)) { appeared = true }
            }
    }
}
