import SwiftUI

/// One display's share of the selector: CleanShot-style unobstructed region selection and readout.
struct ScreenCaptureOverlayView: View {
    let session: ScreenCaptureSelectionSession
    let screenFrame: CGRect
    var safeTop: CGFloat = 0
    var frozenBackdrop: CGImage?
    var onAction: (ScreenCaptureAllInOneAction) -> Void = { _ in }
    var onCancel: () -> Void = {}
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let frozenBackdrop {
                Image(decorative: frozenBackdrop, scale: 1)
                    .resizable()
                    .frame(width: screenFrame.width, height: screenFrame.height)
            }
            if session.mode == .window {
                windowDim
            } else if let highlight {
                ScreenCaptureCutout(hole: highlight)
                    .fill(Color.black.opacity(0.24), style: FillStyle(eoFill: true))
                    .transition(.identity)
            }
            if let highlight {
                if session.mode == .window {
                    let windowShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                    windowShape
                        .fill(Theme.Colors.screenCaptureWindow)
                        .overlay {
                            windowShape.strokeBorder(Theme.Colors.screenCaptureStroke, lineWidth: 2)
                        }
                        .shadow(color: Theme.Colors.screenCaptureStrokeShadow, radius: 6, y: 2)
                        .frame(width: highlight.width, height: highlight.height)
                        .offset(x: highlight.minX, y: highlight.minY)
                } else {
                    Rectangle()
                        .strokeBorder(Color.white.opacity(0.95), lineWidth: 1)
                        .shadow(color: Color.black.opacity(0.55), radius: 1.5, y: 0)
                        .frame(width: highlight.width, height: highlight.height)
                        .offset(x: highlight.minX, y: highlight.minY)
                }
            }
            if session.isSettled, let highlight {
                ScreenCaptureSelectionHandles(rect: highlight)
            }
            if let readout, let highlight, !session.isSettled {
                ScreenCaptureReadout(text: readout)
                    .offset(x: readoutX(for: highlight), y: readoutY(below: highlight))
            }
            if let bar = Self.barFrame(for: session, on: screenFrame) {
                ScreenCaptureAllInOneBar(
                    sizeText: session.pixelSize.map { "\($0.width) × \($0.height)" } ?? "",
                    highlighted: session.highlightedAction,
                    onAction: onAction, onCancel: onCancel)
                    .frame(width: bar.width, height: bar.height)
                    .offset(x: bar.minX, y: bar.minY)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: session.isSettled)
        // Keyed on the window alone, so a region drag tracks the pointer with no lag.
        .animation(windowGlide, value: session.hoveredWindow?.id)
        .frame(width: screenFrame.width, height: screenFrame.height, alignment: .topLeading)
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Screen capture selection"))
    }

    /// The action bar's frame in this screen's top-left space, on the display holding the selection.
    static func barFrame(for session: ScreenCaptureSelectionSession, on screenFrame: CGRect) -> CGRect? {
        guard session.isSettled, !session.isDragging, let selection = session.selection,
            screenFrame.contains(CGPoint(x: selection.midX, y: selection.midY))
        else { return nil }
        let local = ScreenCaptureGeometry.local(selection, in: screenFrame)
        return ScreenCaptureAllInOneLayout.barFrame(for: local, screenSize: screenFrame.size)
    }

    private var windowGlide: Animation? {
        reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 1)
    }

    @ViewBuilder
    private var windowDim: some View {
        if let highlight {
            ScreenCaptureCutout(hole: highlight)
                .fill(Theme.Colors.screenCaptureDim, style: FillStyle(eoFill: true))
                .transition(.identity)
        } else {
            Rectangle()
                .fill(Theme.Colors.screenCaptureDim)
                .transition(.identity)
        }
    }

    /// The selection or the hovered window, in this screen's own top-left space.
    private var highlight: CGRect? {
        let global = session.mode == .window ? session.hoveredWindow?.frame : session.selection
        guard let global, global.intersects(screenFrame) else { return nil }
        return ScreenCaptureGeometry.local(global, in: screenFrame)
    }

    private var readout: String? {
        guard session.mode == .region, let size = session.pixelSize,
            screenFrame.contains(CGPoint(x: session.selection?.minX ?? 0, y: session.selection?.minY ?? 0))
        else { return nil }
        return "\(size.width) × \(size.height)"
    }

    /// Under the selection's bottom-right corner, kept inside the screen edge.
    private func readoutX(for highlight: CGRect) -> CGFloat {
        let estimatedWidth: CGFloat = 92
        return min(max(highlight.maxX - estimatedWidth, 8), screenFrame.width - estimatedWidth - 8)
    }

    /// Under the selection, or tucked inside its bottom edge when the screen ends first.
    private func readoutY(below highlight: CGRect) -> CGFloat {
        min(highlight.maxY + metrics.spacing.md, screenFrame.height - Theme.Size.headerHeight)
    }
}

private struct ScreenCaptureReadout: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(Color.white.opacity(0.96))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color(white: 0.08, opacity: 0.84), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.42), radius: 6, y: 2)
            .fixedSize()
    }
}

/// The dim with the selection cut out; animatable, so the hole can glide from window to window.
private struct ScreenCaptureCutout: Shape {
    var hole: CGRect

    var animatableData: CGRect.AnimatableData {
        get { hole.animatableData }
        set { hole.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRect(hole)
        return path
    }
}

/// Corner and edge-midpoint knobs on a settled selection, saying it can still be reshaped.
private struct ScreenCaptureSelectionHandles: View {
    let rect: CGRect
    private let side: CGFloat = 9

    var body: some View {
        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
            Circle()
                .fill(Color.white)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 0.5))
                .shadow(color: Color.black.opacity(0.45), radius: 1.5, y: 0.5)
                .frame(width: side, height: side)
                .offset(x: point.x - side / 2, y: point.y - side / 2)
        }
    }

    private var points: [CGPoint] {
        let xs = [rect.minX, rect.midX, rect.maxX]
        let ys = [rect.minY, rect.midY, rect.maxY]
        return ys.flatMap { y in xs.map { CGPoint(x: $0, y: y) } }
            .filter { $0 != CGPoint(x: rect.midX, y: rect.midY) }
    }
}

/// All-in-One's floating glass bar: the selection's size, one button per action, and Close.
private struct ScreenCaptureAllInOneBar: View {
    let sizeText: String
    let highlighted: ScreenCaptureAllInOneAction
    let onAction: (ScreenCaptureAllInOneAction) -> Void
    let onCancel: () -> Void
    @State private var hovered: ScreenCaptureAllInOneAction?

    var body: some View {
        HStack(spacing: 2) {
            Text(verbatim: sizeText)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 76)
            divider
            ForEach(ScreenCaptureAllInOneAction.allCases, id: \.self) { action in
                actionButton(action)
            }
            divider
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .accessibilityLabel(Text("Cancel"))
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous)
                .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75))
        .environment(\.colorScheme, .dark)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.16))
            .frame(width: 1, height: 30)
            .padding(.horizontal, 4)
    }

    private func actionButton(_ action: ScreenCaptureAllInOneAction) -> some View {
        let isHighlighted = action == highlighted
        let isHovered = action == hovered
        return Button {
            onAction(action)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: action.symbolName)
                    .font(.system(size: 16, weight: .medium))
                    .frame(height: 20)
                Text(action.title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(Color.white.opacity(isHighlighted || isHovered ? 1 : 0.82))
            .frame(width: 62, height: 46)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                    .fill(buttonFill(highlighted: isHighlighted, hovered: isHovered)))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = action } else if hovered == action { hovered = nil }
        }
        .accessibilityLabel(Text(action.title))
    }

    private func buttonFill(highlighted: Bool, hovered: Bool) -> Color {
        if highlighted { return Theme.Colors.brand.opacity(hovered ? 0.95 : 0.8) }
        return Color.white.opacity(hovered ? 0.12 : 0)
    }
}

private extension ScreenCaptureAllInOneAction {
    var title: LocalizedStringKey {
        switch self {
        case .screenshot: "Screenshot"
        case .text: "Text"
        case .scrolling: "Scrolling"
        case .recordVideo: "Video"
        case .recordGIF: "GIF"
        }
    }

    var symbolName: String {
        switch self {
        case .screenshot: "camera.viewfinder"
        case .text: "text.viewfinder"
        case .scrolling: "arrow.up.and.down.text.horizontal"
        case .recordVideo: "record.circle"
        case .recordGIF: "sparkles.rectangle.stack"
        }
    }
}
