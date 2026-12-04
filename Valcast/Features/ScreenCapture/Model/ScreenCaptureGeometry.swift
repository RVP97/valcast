import CoreGraphics

/// A window the picker can highlight, its frame already in AppKit's global space.
struct ScreenCaptureWindow: Equatable, Sendable {
    let id: UInt32
    let frame: CGRect
}

/// What the selector settled on; a region is in display space, the space ScreenCaptureKit reads.
enum ScreenCaptureTarget: Equatable, Sendable {
    case region(CGRect)
    case window(ScreenCaptureWindow)
}

/// The selector's coordinate maths: AppKit is bottom-left and y-up, display space top-left, y-down.
enum ScreenCaptureGeometry {
    /// Smaller than this in either direction is a stray click, not a selection.
    static let minimumSide: CGFloat = 4

    /// How the held modifiers shape a drag, the same ones macOS's own screenshot tool reads.
    struct DragShape: Equatable, Sendable {
        /// Shift: both sides take the longer one, growing away from the anchor.
        var square = false
        /// Option: the anchor is the centre rather than a corner.
        var fromCenter = false
    }

    static func rect(from start: CGPoint, to end: CGPoint, shape: DragShape = DragShape()) -> CGRect {
        var dx = end.x - start.x
        var dy = end.y - start.y
        if shape.square {
            let side = max(abs(dx), abs(dy))
            dx = dx < 0 ? -side : side
            dy = dy < 0 ? -side : side
        }
        if shape.fromCenter {
            return CGRect(x: start.x - abs(dx), y: start.y - abs(dy), width: abs(dx) * 2, height: abs(dy) * 2)
        }
        return CGRect(
            x: min(start.x, start.x + dx), y: min(start.y, start.y + dy), width: abs(dx), height: abs(dy))
    }

    static func isCapturable(_ rect: CGRect) -> Bool {
        !rect.isNull && rect.width >= minimumSide && rect.height >= minimumSide
    }

    /// The same flip converts either way, since both spaces hang off the primary display's edge.
    static func flipped(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Outward to whole device pixels, so the capture never drops a half-covered pixel row.
    static func pixelAligned(_ rect: CGRect, scale: CGFloat) -> CGRect {
        guard scale > 0 else { return rect }
        let minX = (rect.minX * scale).rounded(.down) / scale
        let minY = (rect.minY * scale).rounded(.down) / scale
        let maxX = (rect.maxX * scale).rounded(.up) / scale
        let maxY = (rect.maxY * scale).rounded(.up) / scale
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func pixelSize(of rect: CGRect, scale: CGFloat) -> (width: Int, height: Int) {
        (Int((rect.width * scale).rounded()), Int((rect.height * scale).rounded()))
    }

    /// Kept on the desktop, so a drag past the last display's edge stops there.
    static func clamped(_ rect: CGRect, to desktop: CGRect) -> CGRect {
        let clipped = rect.intersection(desktop)
        return clipped.isNull ? .zero : clipped
    }

    /// A global AppKit rect in one screen's top-left, y-down space, where its overlay draws.
    static func local(_ rect: CGRect, in screenFrame: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - screenFrame.minX, y: screenFrame.maxY - rect.maxY,
            width: rect.width, height: rect.height)
    }

    static func local(_ point: CGPoint, in screenFrame: CGRect) -> CGPoint {
        CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
    }

    /// Front to back, so the first window holding the point is the one the pointer is over.
    static func window(at point: CGPoint, in windows: [ScreenCaptureWindow]) -> ScreenCaptureWindow? {
        windows.first { $0.frame.contains(point) }
    }

    /// The scale of whichever screen holds most of the rect; 1 when it is on none of them.
    static func scale(for rect: CGRect, screens: [(frame: CGRect, scale: CGFloat)]) -> CGFloat {
        var best: (area: CGFloat, scale: CGFloat) = (0, 1)
        for screen in screens {
            let overlap = rect.intersection(screen.frame)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > best.area { best = (area, screen.scale) }
        }
        return best.scale
    }
}
