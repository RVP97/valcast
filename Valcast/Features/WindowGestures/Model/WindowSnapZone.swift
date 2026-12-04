import CoreGraphics
import Foundation

/// Where a window dragged by its title bar asks to go when the cursor meets a screen edge.
enum WindowSnapZone: Equatable, Sendable, CaseIterable {
    case leftHalf
    case rightHalf
    case maximize
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    /// Reaching an edge takes a deliberate push; leaving one takes a deliberate pull.
    static let entryDistance: CGFloat = 6
    static let releaseDistance: CGFloat = 24
    /// How far along an edge from a corner the corner still claims the drag.
    static let cornerLength: CGFloat = 56

    var command: WindowCommand.ID {
        switch self {
        case .leftHalf: .leftHalf
        case .rightHalf: .rightHalf
        case .maximize: .maximize
        case .topLeft: .topLeftQuarter
        case .topRight: .topRightQuarter
        case .bottomLeft: .bottomLeftQuarter
        case .bottomRight: .bottomRightQuarter
        }
    }

    /// AX space, +Y down. An edge shared with another display is crossed, never snapped to.
    static func zone(
        at cursor: CGPoint,
        screens: [CGRect],
        current: WindowSnapZone? = nil,
        topExclusionRects: [CGRect] = []
    ) -> WindowSnapZone? {
        guard let screen = screens.first(where: { contains($0, cursor) }) else { return nil }
        let reach = current == nil ? entryDistance : releaseDistance
        let others = screens.filter { $0 != screen }
        func isOpen(_ beyond: CGPoint) -> Bool { !others.contains { contains($0, beyond) } }

        let left = cursor.x - screen.minX
        let right = screen.maxX - 1 - cursor.x
        let top = cursor.y - screen.minY
        let bottom = screen.maxY - 1 - cursor.y
        let atLeft = left <= reach && isOpen(CGPoint(x: screen.minX - 1, y: cursor.y))
        let atRight = right <= reach && isOpen(CGPoint(x: screen.maxX, y: cursor.y))
        let atTop = top <= reach && isOpen(CGPoint(x: cursor.x, y: screen.minY - 1))
        let atBottom = bottom <= reach && isOpen(CGPoint(x: cursor.x, y: screen.maxY))

        if (atLeft && top <= cornerLength) || (atTop && left <= cornerLength) { return .topLeft }
        if (atRight && top <= cornerLength) || (atTop && right <= cornerLength) { return .topRight }
        if (atLeft && bottom <= cornerLength) || (atBottom && left <= cornerLength) {
            return .bottomLeft
        }
        if (atRight && bottom <= cornerLength) || (atBottom && right <= cornerLength) {
            return .bottomRight
        }
        if atLeft { return .leftHalf }
        if atRight { return .rightHalf }
        if atTop && !topExclusionRects.contains(where: { $0.contains(cursor) }) { return .maximize }
        return nil
    }

    /// Half-open on the far edges, as the cursor never reaches `maxX` or `maxY` itself.
    private static func contains(_ frame: CGRect, _ point: CGPoint) -> Bool {
        point.x >= frame.minX && point.x < frame.maxX && point.y >= frame.minY && point.y < frame.maxY
    }
}
