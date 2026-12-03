import SwiftUI

@MainActor
@Observable
final class WindowGesturePreviewModel {
    var visual: WindowGesturePreviewVisual?
}

struct WindowGesturePreviewView: View {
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
                        GhostFrameOverlay(title: title, symbol: symbol)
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
                            destructive: destructive
                        )
                        .position(x: clamped.x - origin.x, y: clamped.y - origin.y)
                        .animation(frameAnimation, value: title)
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private var frameAnimation: Animation? {
        guard !reduceMotion else { return nil }
        return .spring(duration: 0.20, bounce: 0.12)
    }

    private func clampedCenter(for anchor: CGRect) -> CGPoint {
        let marginX: CGFloat = 140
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

private struct GhostFrameOverlay: View {
    let title: String
    let symbol: String

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.roomCard, style: .continuous)
    }

    var body: some View {
        ZStack {
            shape
                .fill(Color.accentColor.opacity(0.14))
                .background {
                    Color.clear.glassEffect(.regular, in: shape)
                }
                .overlay(
                    shape.strokeBorder(
                        Color.accentColor.opacity(0.55),
                        lineWidth: 2
                    )
                )
                .clipShape(shape)
                .shadow(
                    color: Theme.Colors.roomCardShadow,
                    radius: Theme.Size.roomCardShadowRadius,
                    y: Theme.Size.roomCardShadowOffset
                )

            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.md)
            .background {
                Capsule().fill(.clear).glassEffect(.regular, in: Capsule())
            }
            .overlay(
                Capsule().strokeBorder(Theme.Colors.roomCardStroke, lineWidth: 1)
            )
        }
    }
}

private struct ActionBadgeOverlay: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let destructive: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous)
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(destructive ? Color.red : Color.primary)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                        .fill(destructive ? Color.red.opacity(0.18) : Color.accentColor.opacity(0.15))
                )

            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(destructive ? Color.red : Color.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.xl)
        .background {
            shape
                .fill(destructive ? Color.red.opacity(0.12) : Theme.Colors.roomCardFill)
                .background {
                    Color.clear.glassEffect(.regular, in: shape)
                }
        }
        .overlay(
            shape.strokeBorder(
                destructive ? Color.red.opacity(0.55) : Theme.Colors.roomCardStroke,
                lineWidth: destructive ? 1.5 : 1
            )
        )
        .clipShape(shape)
        .shadow(
            color: Theme.Colors.roomCardShadow,
            radius: Theme.Size.roomCardShadowRadius,
            y: Theme.Size.roomCardShadowOffset
        )
    }
}
