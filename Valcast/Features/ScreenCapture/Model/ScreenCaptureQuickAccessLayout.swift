import CoreGraphics

/// The screen corner Quick Access stacks its cards in; the newest card sits nearest to it.
enum ScreenCaptureQuickAccessCorner: String, CaseIterable, Identifiable, Sendable {
    case bottomLeft
    case bottomRight
    case topLeft
    case topRight

    var id: String { rawValue }
    var isLeft: Bool { self == .bottomLeft || self == .topLeft }
    var isBottom: Bool { self == .bottomLeft || self == .bottomRight }

    /// The horizontal direction that leads off the screen: -1 for a left corner, 1 for a right one.
    var outward: CGFloat { isLeft ? -1 : 1 }
}

/// Quick Access's stack maths, in AppKit's bottom-left global space.
enum ScreenCaptureQuickAccessLayout {
    /// The farthest a card stretches when pulled away from its edge.
    static let resistanceLimit: CGFloat = 24
    /// A pointer that travels less than this has clicked, not dragged.
    static let dragThreshold: CGFloat = 4

    /// The image's aspect at a fixed width, its height kept between a floor and a ceiling.
    static func cardSize(
        for image: CGSize, width: CGFloat, minimumHeight: CGFloat, maximumHeight: CGFloat
    ) -> CGSize {
        guard image.width > 0, image.height > 0 else {
            return CGSize(width: width, height: minimumHeight)
        }
        let height = (width * image.height / image.width).rounded()
        return CGSize(width: width, height: min(max(height, minimumHeight), maximumHeight))
    }

    static func stackHeight(_ heights: [CGFloat], spacing: CGFloat) -> CGFloat {
        guard !heights.isEmpty else { return 0 }
        return heights.reduce(0, +) + spacing * CGFloat(heights.count - 1)
    }

    /// How many cards, newest first, fit in `available`; the newest always stays.
    static func fittingCount(_ heights: [CGFloat], spacing: CGFloat, available: CGFloat) -> Int {
        var used: CGFloat = 0
        for (index, height) in heights.enumerated() {
            used += height + (index == 0 ? 0 : spacing)
            if used > available { return max(index, 1) }
        }
        return heights.count
    }

    /// Flush with the screen's side, so a card slides in from behind the edge.
    static func panelFrame(
        stackHeight: CGFloat, cardWidth: CGFloat, margin: CGFloat,
        corner: ScreenCaptureQuickAccessCorner, in visible: CGRect
    ) -> CGRect {
        let width = cardWidth + margin * 2
        let height = min(stackHeight + margin * 2, visible.height)
        let x = corner.isLeft ? visible.minX : visible.maxX - width
        let y = corner.isBottom ? visible.minY : visible.maxY - height
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// A first move toward the edge, mostly sideways, swipes; any other move drags the file out.
    static func isSwipe(_ translation: CGSize, corner: ScreenCaptureQuickAccessCorner) -> Bool {
        translation.width * corner.outward > 0 && abs(translation.width) >= abs(translation.height) * 0.75
    }

    /// Toward the edge the card tracks the pointer 1:1; away from it, it rubber-bands.
    static func swipeOffset(for translation: CGFloat, corner: ScreenCaptureQuickAccessCorner) -> CGFloat {
        let outward = translation * corner.outward
        guard outward < 0 else { return translation }
        let pulled = -outward
        let resisted = resistanceLimit * (1 - 1 / (pulled / resistanceLimit * 0.55 + 1))
        return -resisted * corner.outward
    }

    /// A flick toward the edge, or a drag partway out, dismisses; less springs back.
    static func dismisses(
        offset: CGFloat, velocity: CGFloat, cardWidth: CGFloat, corner: ScreenCaptureQuickAccessCorner
    ) -> Bool {
        let distance = offset * corner.outward
        let speed = velocity * corner.outward
        return distance > cardWidth * 0.28 || (speed > 260 && distance > dragThreshold)
    }
}
