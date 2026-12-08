import CoreGraphics

/// What All-in-One does with a settled selection, in the order its bar lists them.
enum ScreenCaptureAllInOneAction: Int, CaseIterable, Sendable {
    case screenshot
    case text
    case scrolling
    case recordVideo
    case recordGIF

    /// The digit key that runs it, matching its place on the bar.
    var digit: Character { Character(String(rawValue + 1)) }

    /// Scrolling stitches a fixed rectangle, so a picked window has to become a region first.
    var needsRegion: Bool { self == .scrolling }

    init?(digit: Character) {
        guard let value = digit.wholeNumberValue, let action = Self(rawValue: value - 1) else { return nil }
        self = action
    }
}

struct ScreenCaptureAllInOneChoice: Equatable, Sendable {
    let target: ScreenCaptureTarget
    let action: ScreenCaptureAllInOneAction
}

/// Where a press lands on a settled selection: its body, or the edges a handle drags.
struct ScreenCaptureSelectionGrip: Equatable, Sendable {
    var left = false
    var right = false
    var bottom = false
    var top = false

    static let move = Self()

    var isMove: Bool { self == .move }
}

/// The maths behind All-in-One's adjustable selection and its action bar; AppKit space is y-up.
enum ScreenCaptureAllInOneLayout {
    /// How far outside or inside an edge a press still grabs it.
    static let gripTolerance: CGFloat = 8
    static let barSize = CGSize(width: 480, height: 58)
    static let barGap: CGFloat = 12
    static let screenMargin: CGFloat = 12

    /// Nil when the press is outside the selection and its handles, which starts a new one.
    static func grip(at point: CGPoint, in rect: CGRect, tolerance: CGFloat = gripTolerance)
        -> ScreenCaptureSelectionGrip?
    {
        let outer = rect.insetBy(dx: -tolerance, dy: -tolerance)
        guard outer.contains(point) else { return nil }
        let slack = min(tolerance, rect.width / 3, rect.height / 3)
        return ScreenCaptureSelectionGrip(
            left: abs(point.x - rect.minX) <= max(slack, 1) && point.x < rect.midX,
            right: abs(point.x - rect.maxX) <= max(slack, 1) && point.x >= rect.midX,
            bottom: abs(point.y - rect.minY) <= max(slack, 1) && point.y < rect.midY,
            top: abs(point.y - rect.maxY) <= max(slack, 1) && point.y >= rect.midY)
    }

    /// The selection as it stood when the press began, with the gripped edges moved by `delta`.
    static func adjusted(
        _ rect: CGRect, grip: ScreenCaptureSelectionGrip, by delta: CGVector, within bounds: CGRect
    ) -> CGRect {
        if grip.isMove {
            let dx = min(max(delta.dx, bounds.minX - rect.minX), bounds.maxX - rect.maxX)
            let dy = min(max(delta.dy, bounds.minY - rect.minY), bounds.maxY - rect.maxY)
            return rect.offsetBy(dx: dx, dy: dy)
        }
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        if grip.left { minX += delta.dx }
        if grip.right { maxX += delta.dx }
        if grip.bottom { minY += delta.dy }
        if grip.top { maxY += delta.dy }
        let resized = CGRect(
            x: min(minX, maxX), y: min(minY, maxY), width: abs(maxX - minX), height: abs(maxY - minY))
        return ScreenCaptureGeometry.clamped(resized, to: bounds)
    }

    /// The bar's frame in a screen's top-left space: under the selection, else above, else inside.
    static func barFrame(for selection: CGRect, screenSize: CGSize, size: CGSize = barSize) -> CGRect {
        let limit = screenSize.height - screenMargin
        var y = selection.maxY + barGap
        if y + size.height > limit {
            let above = selection.minY - barGap - size.height
            y = above >= screenMargin ? above : selection.maxY - barGap - size.height
        }
        y = min(max(y, screenMargin), max(limit - size.height, screenMargin))
        let centred = selection.midX - size.width / 2
        let x = min(max(centred, screenMargin), max(screenSize.width - size.width - screenMargin, screenMargin))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}
