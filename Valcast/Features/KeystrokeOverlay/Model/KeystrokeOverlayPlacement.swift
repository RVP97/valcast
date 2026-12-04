import CoreGraphics
import Foundation

enum KeystrokeOverlayPlacement {
    static let edgeMargin: CGFloat = 32

    static func frame(
        for contentSize: CGSize,
        in visibleFrame: CGRect,
        anchor: KeystrokeOverlayAnchor,
        customOrigin: KeystrokeCustomOrigin?
    ) -> CGRect {
        let clampedWidth = min(contentSize.width, max(visibleFrame.width - edgeMargin * 2, 0))
        let clampedHeight = min(contentSize.height, max(visibleFrame.height - edgeMargin * 2, 0))
        let size = CGSize(width: clampedWidth, height: clampedHeight)

        if let customOrigin {
            let normalized = customOrigin.clamped
            let availableX = max(visibleFrame.width - size.width, 0)
            let availableY = max(visibleFrame.height - size.height, 0)
            let origin = CGPoint(
                x: round(visibleFrame.minX + normalized.x * availableX),
                y: round(visibleFrame.minY + normalized.y * availableY))
            return CGRect(origin: origin, size: size)
        }

        let x: CGFloat
        switch anchor {
        case .bottomLeft, .topLeft:
            x = visibleFrame.minX + edgeMargin
        case .bottomCenter, .topCenter:
            x = visibleFrame.midX - size.width / 2
        case .bottomRight, .topRight:
            x = visibleFrame.maxX - edgeMargin - size.width
        }

        let y: CGFloat =
            anchor.isTop
            ? visibleFrame.maxY - edgeMargin - size.height
            : visibleFrame.minY + edgeMargin

        let clampedX = min(max(x, visibleFrame.minX), max(visibleFrame.maxX - size.width, visibleFrame.minX))
        let clampedY = min(max(y, visibleFrame.minY), max(visibleFrame.maxY - size.height, visibleFrame.minY))
        return CGRect(origin: CGPoint(x: round(clampedX), y: round(clampedY)), size: size)
    }

    static func normalizedCustomOrigin(
        from panelFrame: CGRect,
        in visibleFrame: CGRect
    ) -> KeystrokeCustomOrigin {
        let availableX = max(visibleFrame.width - panelFrame.width, 1)
        let availableY = max(visibleFrame.height - panelFrame.height, 1)
        let x = Double((panelFrame.minX - visibleFrame.minX) / availableX)
        let y = Double((panelFrame.minY - visibleFrame.minY) / availableY)
        return KeystrokeCustomOrigin(x: x, y: y).clamped
    }
}
