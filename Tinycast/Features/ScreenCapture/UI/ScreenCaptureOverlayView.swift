import SwiftUI

/// One display's share of the selector: the dim, the cut-out, its size and the key hint.
struct ScreenCaptureOverlayView: View {
    let session: ScreenCaptureSelectionSession
    let screenFrame: CGRect
    @Environment(\.metrics) private var metrics

    var body: some View {
        ZStack(alignment: .topLeading) {
            dim
            if let highlight {
                Rectangle()
                    .fill(session.mode == .window ? Theme.Colors.screenCaptureWindow : .clear)
                    .overlay {
                        Rectangle().strokeBorder(
                            Theme.Colors.screenCaptureStroke, lineWidth: Theme.Size.hairline)
                    }
                    .frame(width: highlight.width, height: highlight.height)
                    .offset(x: highlight.minX, y: highlight.minY)
            }
            if let readout, let highlight {
                ScreenCaptureReadout(text: readout)
                    .offset(x: highlight.minX, y: readoutY(below: highlight))
            }
            if showsHint {
                ScreenCaptureHint(allowsWindows: session.allowsWindows, mode: session.mode)
                    .padding(.top, metrics.spacing.xxl)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(width: screenFrame.width, height: screenFrame.height, alignment: .topLeading)
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Screen capture selection"))
    }

    private var dim: some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: screenFrame.size))
            if let highlight { path.addRect(highlight) }
        }
        .fill(Theme.Colors.screenCaptureDim, style: FillStyle(eoFill: true))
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

    /// Under the selection, or tucked inside its bottom edge when the screen ends first.
    private func readoutY(below highlight: CGRect) -> CGFloat {
        min(highlight.maxY + metrics.spacing.md, screenFrame.height - Theme.Size.headerHeight)
    }

    private var showsHint: Bool {
        !session.isDragging && session.selection == nil && screenFrame.contains(session.pointer)
    }
}

private struct ScreenCaptureReadout: View {
    let text: String
    @Environment(\.metrics) private var metrics

    var body: some View {
        Text(verbatim: text)
            .font(metrics.typography.bar.monospacedDigit())
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, metrics.spacing.md)
            .padding(.vertical, metrics.spacing.xs)
            .background(Theme.Colors.panelScrim)
            .background(GlassEffectView())
            .clipShape(Capsule())
            .fixedSize()
    }
}

private struct ScreenCaptureHint: View {
    let allowsWindows: Bool
    let mode: ScreenCaptureSelectionSession.Mode
    @Environment(\.metrics) private var metrics

    var body: some View {
        Text(message)
            .font(metrics.typography.bar)
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, metrics.spacing.xl)
            .padding(.vertical, metrics.spacing.md)
            .background(Theme.Colors.panelScrim)
            .background(GlassEffectView())
            .clipShape(Capsule())
            .fixedSize()
    }

    private var message: LocalizedStringKey {
        switch (allowsWindows, mode) {
        case (false, _): "Drag to select an area · Esc to cancel"
        case (true, .region): "Drag to select an area · Space for a window · Esc to cancel"
        case (true, .window): "Click a window · Space for an area · Esc to cancel"
        }
    }
}
