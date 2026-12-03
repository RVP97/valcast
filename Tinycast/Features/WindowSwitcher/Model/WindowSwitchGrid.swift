import CoreGraphics
import Foundation

/// The overlay's tile grid: how many columns fit, and where each key moves the selection.
struct WindowSwitchGrid: Equatable, Sendable {
    enum Move: Equatable, Sendable {
        case next, previous, left, right, up, down
    }

    let count: Int
    let columns: Int

    var rows: Int { count == 0 ? 0 : (count + columns - 1) / columns }

    init(count: Int, columns: Int) {
        self.count = max(0, count)
        self.columns = max(1, columns)
    }

    init(
        count: Int, availableWidth: CGFloat, tileWidth: CGFloat, spacing: CGFloat, maxColumns: Int
    ) {
        let fitting = Int(((availableWidth + spacing) / (tileWidth + spacing)).rounded(.down))
        self.init(count: count, columns: min(max(1, count), maxColumns, max(1, fitting)))
    }

    /// Every move wraps, so a held chord never meets a dead end.
    func index(from index: Int, moving move: Move) -> Int {
        guard count > 0 else { return 0 }
        let current = min(max(0, index), count - 1)
        switch move {
        case .next, .right: return (current + 1) % count
        case .previous, .left: return (current - 1 + count) % count
        case .down: return vertical(from: current, step: 1)
        case .up: return vertical(from: current, step: -1)
        }
    }

    /// A short last row has no tile under some columns; the move then lands on its last tile.
    private func vertical(from index: Int, step: Int) -> Int {
        guard rows > 1 else { return index }
        let column = index % columns
        let row = (index / columns + step + rows) % rows
        return min(row * columns + column, count - 1)
    }

    /// The largest size with `size`'s proportions that fits inside `box`.
    static func aspectFit(_ size: CGSize, in box: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        let scale = min(box.width / size.width, box.height / size.height)
        return CGSize(
            width: (size.width * scale).rounded(.down), height: (size.height * scale).rounded(.down))
    }
}
