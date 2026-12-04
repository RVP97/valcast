import SwiftUI

/// 60-sample smooth history graph drawn in SwiftUI `Canvas` with optional secondary overlay series.
struct SystemStatsGraphCanvas: View {
    private static let wellFill = Theme.Colors.adaptive(
        dark: .srgbInk(0, alpha: 0.28),
        light: .srgbInk(0, alpha: 0.045))
    private static let wellTopShade = Theme.Colors.adaptive(
        dark: .srgbInk(0, alpha: 0.18),
        light: .srgbInk(0, alpha: 0.035))
    private static let wellBorder = LinearGradient(
        colors: [
            Theme.Colors.ramp(dark: 0.08, light: 0.10),
            Theme.Colors.ramp(dark: 0.17, light: 0.15)
        ],
        startPoint: .top,
        endPoint: .bottom)
    private static let gridStrokeColor = Theme.Colors.ramp(dark: 0.12, light: 0.12)

    let primary: [Double]
    let secondary: [Double]
    let maxValue: Double
    let primaryColor: Color
    let secondaryColor: Color
    let capacity: Int

    init(
        primary: [Double],
        secondary: [Double] = [],
        maxValue: Double = 100,
        primaryColor: Color,
        secondaryColor: Color = .orange,
        capacity: Int = SystemStatsConfiguration.historyCapacity
    ) {
        self.primary = primary
        self.secondary = secondary
        self.maxValue = max(maxValue, 0.001)
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
        self.capacity = max(capacity, 2)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
        Canvas { context, size in
            guard size.width > 8, size.height > 8 else { return }
            drawGrid(in: context, size: size)
            drawSeries(primary, color: primaryColor, isPrimary: true, in: context, size: size)
            if !secondary.isEmpty {
                drawSeries(secondary, color: secondaryColor, isPrimary: false, in: context, size: size)
            }
        }
        .background(
            shape.fill(Self.wellFill)
                .overlay(
                    LinearGradient(
                        colors: [Self.wellTopShade, .clear],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.35))
                )
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Self.wellBorder, lineWidth: Theme.Size.hairline))
    }

    private func drawGrid(in context: GraphicsContext, size: CGSize) {
        let dashStyle = StrokeStyle(lineWidth: 0.5, dash: [2.5, 3])
        for fraction in [0.25, 0.5, 0.75] {
            let y = floor(size.height * fraction) + 0.5
            var path = Path()
            path.move(to: CGPoint(x: 4, y: y))
            path.addLine(to: CGPoint(x: size.width - 4, y: y))
            context.stroke(path, with: .color(Self.gridStrokeColor), style: dashStyle)
        }
    }

    private func drawSeries(
        _ values: [Double],
        color: Color,
        isPrimary: Bool,
        in context: GraphicsContext,
        size: CGSize
    ) {
        guard !values.isEmpty else { return }
        let insetTop: CGFloat = 6
        let insetBottom: CGFloat = 3
        let insetRight: CGFloat = 5
        let plotWidth = max(1, size.width - insetRight)
        let plotHeight = max(1, size.height - insetTop - insetBottom)
        let stepX = plotWidth / CGFloat(capacity - 1)
        let startX = plotWidth - CGFloat(values.count - 1) * stepX
        let bottomY = size.height - insetBottom

        let points: [CGPoint] = values.enumerated().map { index, value in
            let normalized = min(max(value / maxValue, 0), 1)
            let x = values.count == 1 ? plotWidth : startX + CGFloat(index) * stepX
            let y = bottomY - CGFloat(normalized) * plotHeight
            return CGPoint(x: x, y: y)
        }
        guard let first = points.first, let last = points.last else { return }

        let strokePath = smoothedPath(points: points)

        var fillPath = strokePath
        fillPath.addLine(to: CGPoint(x: last.x, y: size.height))
        fillPath.addLine(to: CGPoint(x: first.x, y: size.height))
        fillPath.closeSubpath()
        let topAlpha = isPrimary ? 0.40 : 0.26
        let midAlpha = isPrimary ? 0.16 : 0.09
        context.fill(
            fillPath,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: color.opacity(topAlpha), location: 0),
                    .init(color: color.opacity(midAlpha), location: 0.55),
                    .init(color: color.opacity(0.015), location: 1)
                ]),
                startPoint: CGPoint(x: 0, y: insetTop),
                endPoint: CGPoint(x: 0, y: size.height)))

        if isPrimary {
            context.stroke(
                strokePath,
                with: .color(color.opacity(0.24)),
                style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
        }

        context.stroke(
            strokePath,
            with: .color(color.opacity(isPrimary ? 0.98 : 0.90)),
            style: StrokeStyle(lineWidth: isPrimary ? 1.6 : 1.35, lineCap: .round, lineJoin: .round))

        drawLiveTip(at: last, color: color, isPrimary: isPrimary, in: context)
    }

    /// Monotone-clamped Catmull-Rom spline so smooth curves never overshoot 0% or 100%.
    private func smoothedPath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }

        for index in 0..<(points.count - 1) {
            let p0 = index > 0 ? points[index - 1] : points[index]
            let p1 = points[index]
            let p2 = points[index + 1]
            let p3 = index + 2 < points.count ? points[index + 2] : p2

            let minY = min(p1.y, p2.y)
            let maxY = max(p1.y, p2.y)
            let c1x = min(max(p1.x + (p2.x - p0.x) / 6, p1.x), p2.x)
            let c1y = min(max(p1.y + (p2.y - p0.y) / 6, minY), maxY)
            let c2x = min(max(p2.x - (p3.x - p1.x) / 6, p1.x), p2.x)
            let c2y = min(max(p2.y - (p3.y - p1.y) / 6, minY), maxY)
            path.addCurve(
                to: p2,
                control1: CGPoint(x: c1x, y: c1y),
                control2: CGPoint(x: c2x, y: c2y))
        }
        return path
    }

    private func drawLiveTip(at point: CGPoint, color: Color, isPrimary: Bool, in context: GraphicsContext) {
        let haloRadius: CGFloat = isPrimary ? 6.5 : 4.5
        let haloRect = CGRect(
            x: point.x - haloRadius,
            y: point.y - haloRadius,
            width: haloRadius * 2,
            height: haloRadius * 2)
        context.fill(
            Path(ellipseIn: haloRect),
            with: .radialGradient(
                Gradient(colors: [color.opacity(isPrimary ? 0.45 : 0.30), .clear]),
                center: point,
                startRadius: 0,
                endRadius: haloRadius))

        let coreRadius: CGFloat = isPrimary ? 2.6 : 2.0
        let coreRect = CGRect(
            x: point.x - coreRadius,
            y: point.y - coreRadius,
            width: coreRadius * 2,
            height: coreRadius * 2)
        context.fill(Path(ellipseIn: coreRect), with: .color(color))

        if isPrimary {
            let specRadius: CGFloat = 1.0
            let specRect = CGRect(
                x: point.x - specRadius,
                y: point.y - specRadius,
                width: specRadius * 2,
                height: specRadius * 2)
            context.fill(Path(ellipseIn: specRect), with: .color(Color.white.opacity(0.90)))
        }
    }
}
