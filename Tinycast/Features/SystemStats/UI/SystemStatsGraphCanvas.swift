import SwiftUI

/// 60-sample smooth history graph drawn in SwiftUI `Canvas` with optional secondary overlay series.
struct SystemStatsGraphCanvas: View {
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
        Canvas { context, size in
            guard size.width > 4, size.height > 4 else { return }
            drawGrid(in: context, size: size)
            drawSeries(primary, color: primaryColor, filled: true, in: context, size: size)
            if !secondary.isEmpty {
                drawSeries(secondary, color: secondaryColor, filled: true, in: context, size: size)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous))
    }

    private func drawGrid(in context: GraphicsContext, size: CGSize) {
        let gridColor = Theme.Colors.separator
        for fraction in [0.25, 0.5, 0.75] {
            let y = floor(size.height * fraction) + 0.5
            var path = Path()
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(path, with: .color(gridColor), lineWidth: 0.5)
        }
    }

    private func drawSeries(
        _ values: [Double],
        color: Color,
        filled: Bool,
        in context: GraphicsContext,
        size: CGSize
    ) {
        guard !values.isEmpty else { return }
        let insetTop: CGFloat = 4
        let insetBottom: CGFloat = 2
        let plotHeight = max(1, size.height - insetTop - insetBottom)
        let stepX = size.width / CGFloat(capacity - 1)
        let startX = size.width - CGFloat(values.count - 1) * stepX

        let points: [CGPoint] = values.enumerated().map { index, value in
            let normalized = min(max(value / maxValue, 0), 1)
            let x = values.count == 1 ? size.width : startX + CGFloat(index) * stepX
            let y = size.height - insetBottom - CGFloat(normalized) * plotHeight
            return CGPoint(x: x, y: y)
        }
        guard let first = points.first, let last = points.last else { return }

        var strokePath = Path()
        strokePath.move(to: first)
        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let midX = (previous.x + current.x) / 2
            strokePath.addCurve(
                to: current,
                control1: CGPoint(x: midX, y: previous.y),
                control2: CGPoint(x: midX, y: current.y))
        }

        if filled {
            var fillPath = strokePath
            fillPath.addLine(to: CGPoint(x: last.x, y: size.height))
            fillPath.addLine(to: CGPoint(x: first.x, y: size.height))
            fillPath.closeSubpath()
            context.fill(
                fillPath,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.32), color.opacity(0.03)]),
                    startPoint: CGPoint(x: 0, y: insetTop),
                    endPoint: CGPoint(x: 0, y: size.height)))
        }

        context.stroke(
            strokePath,
            with: .color(color.opacity(0.95)),
            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

        let dotRect = CGRect(x: last.x - 2.25, y: last.y - 2.25, width: 4.5, height: 4.5)
        context.fill(Path(ellipseIn: dotRect), with: .color(color))
    }
}
