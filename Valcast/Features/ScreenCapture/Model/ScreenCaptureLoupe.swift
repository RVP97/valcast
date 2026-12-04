import CoreGraphics

/// The selector's magnifier: which snapshot pixels it shows, and where it sits beside the pointer.
enum ScreenCaptureLoupe {
    /// Odd, so one pixel sits exactly in the middle under the pointer.
    static let pixelsAcross = 15

    struct Sample: Equatable, Sendable {
        /// The snapshot's pixels to draw, top-left origin, clipped to the image.
        let source: CGRect
        /// Where those pixels land, as fractions of the loupe, top-left origin.
        let destination: CGRect
        /// The pixel under the pointer, in the snapshot's own pixel grid.
        let pixelX: Int
        let pixelY: Int
    }

    /// `point` is in the screen's top-left points; `scale` is snapshot pixels per point.
    static func sample(
        at point: CGPoint, scale: CGFloat, imageWidth: Int, imageHeight: Int,
        across: Int = pixelsAcross
    ) -> Sample? {
        guard scale > 0, imageWidth > 0, imageHeight > 0, across > 0 else { return nil }
        let x = min(max(Int((point.x * scale).rounded(.down)), 0), imageWidth - 1)
        let y = min(max(Int((point.y * scale).rounded(.down)), 0), imageHeight - 1)
        let half = across / 2
        let full = CGRect(x: x - half, y: y - half, width: across, height: across)
        let visible = full.intersection(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
        guard !visible.isNull, !visible.isEmpty else { return nil }
        let side = CGFloat(across)
        let destination = CGRect(
            x: (visible.minX - full.minX) / side, y: (visible.minY - full.minY) / side,
            width: visible.width / side, height: visible.height / side)
        return Sample(source: visible, destination: destination, pixelX: x, pixelY: y)
    }

    /// Below and right of the pointer, flipped to whichever side keeps it whole on the screen.
    static func origin(beside point: CGPoint, size: CGSize, gap: CGFloat, in bounds: CGSize) -> CGPoint {
        var x = point.x + gap
        if x + size.width > bounds.width { x = point.x - gap - size.width }
        var y = point.y + gap
        if y + size.height > bounds.height { y = point.y - gap - size.height }
        return CGPoint(x: max(0, x), y: max(0, y))
    }
}
