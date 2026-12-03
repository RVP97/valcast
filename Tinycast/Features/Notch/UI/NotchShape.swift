import SwiftUI

/// Black hardware-matched notch with concave top ears, or a floating pill on non-notch displays.
struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat
    var isFloatingPill: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        if isFloatingPill {
            let radius = min(bottomCornerRadius, min(rect.width, rect.height) / 2)
            return Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        }
        var path = Self.attachedContour(
            in: rect, topCornerRadius: topCornerRadius, bottomCornerRadius: bottomCornerRadius)
        path.closeSubpath()
        return path
    }

    /// Cubic-Bézier concave ears and continuous bottom curves matching Apple Silicon bezels.
    fileprivate static func attachedContour(
        in rect: CGRect, topCornerRadius: CGFloat, bottomCornerRadius: CGFloat
    ) -> Path {
        let topR = min(topCornerRadius, rect.width / 4, rect.height / 2)
        let bottomR = min(bottomCornerRadius, (rect.width - topR * 2) / 2, rect.height - topR)
        let kTop: CGFloat = 0.58
        let kBottom: CGFloat = 0.58
        var path = Path()

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.minX + topR, y: rect.minY + topR),
            control1: CGPoint(x: rect.minX + topR * kTop, y: rect.minY),
            control2: CGPoint(x: rect.minX + topR, y: rect.minY + topR * (1 - kTop)))
        path.addLine(to: CGPoint(x: rect.minX + topR, y: rect.maxY - bottomR))
        path.addCurve(
            to: CGPoint(x: rect.minX + topR + bottomR, y: rect.maxY),
            control1: CGPoint(x: rect.minX + topR, y: rect.maxY - bottomR * (1 - kBottom)),
            control2: CGPoint(x: rect.minX + topR + bottomR * (1 - kBottom), y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - topR - bottomR, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.maxX - topR, y: rect.maxY - bottomR),
            control1: CGPoint(x: rect.maxX - topR - bottomR * (1 - kBottom), y: rect.maxY),
            control2: CGPoint(x: rect.maxX - topR, y: rect.maxY - bottomR * (1 - kBottom)))
        path.addLine(to: CGPoint(x: rect.maxX - topR, y: rect.minY + topR))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: rect.maxX - topR, y: rect.minY + topR * (1 - kTop)),
            control2: CGPoint(x: rect.maxX - topR * kTop, y: rect.minY))
        return path
    }
}

/// Strokes only the visible perimeter so an attached notch never draws a seam along the top bezel.
struct NotchBorderShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat
    var isFloatingPill: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        if isFloatingPill {
            let radius = min(bottomCornerRadius, min(rect.width, rect.height) / 2)
            return Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        }
        return NotchShape.attachedContour(
            in: rect, topCornerRadius: topCornerRadius, bottomCornerRadius: bottomCornerRadius)
    }
}
