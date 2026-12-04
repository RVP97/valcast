import CoreGraphics

/// Hover picks a tile only when the pointer itself moved, never when the grid moved under it.
struct WindowSwitchPointerGate: Sendable {
    private var last: CGPoint

    init(cursor: CGPoint) {
        last = cursor
    }

    mutating func allowsHover(at cursor: CGPoint) -> Bool {
        guard cursor != last else { return false }
        last = cursor
        return true
    }
}
