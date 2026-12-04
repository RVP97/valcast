import CoreGraphics
import Foundation

/// The size each window had before a drag snapped it, given back when it is dragged out again.
struct WindowSnapMemory: Sendable {
    /// A window number names one window for its whole life; the pid ties it to that app's exit.
    struct Key: Hashable, Sendable {
        let pid: Int32
        let windowID: UInt32
    }

    struct Entry: Equatable, Sendable {
        let snapped: CGRect
        let original: CGSize
    }

    static let capacity = 32
    /// An app may round a snapped frame by a point or two; past this the user resized it.
    static let tolerance: CGFloat = 2

    private var entries: [Key: Entry] = [:]
    /// Oldest first, so a full table drops the window snapped longest ago.
    private var order: [Key] = []

    var count: Int { entries.count }

    mutating func remember(_ key: Key, original: CGRect, snapped: CGRect) {
        forget(key)
        entries[key] = Entry(snapped: snapped, original: original.size)
        order.append(key)
        while order.count > Self.capacity { forget(order[0]) }
    }

    /// The pre-snap size, but only while the window still sits exactly where the snap put it.
    mutating func original(for key: Key, frame: CGRect) -> CGSize? {
        guard let entry = entries[key] else { return nil }
        guard Self.matches(frame, entry.snapped) else {
            forget(key)
            return nil
        }
        return entry.original
    }

    mutating func forget(_ key: Key) {
        guard entries.removeValue(forKey: key) != nil else { return }
        order.removeAll { $0 == key }
    }

    mutating func forget(pid: Int32) {
        order.filter { $0.pid == pid }.forEach { forget($0) }
    }

    /// Drops every window that no longer exists, given the window numbers that still do.
    mutating func retain(windowIDs alive: Set<UInt32>) {
        order.filter { !alive.contains($0.windowID) }.forEach { forget($0) }
    }

    /// AX space. The cursor keeps its fraction across the title bar and its depth into it.
    static func restoredFrame(original: CGSize, current: CGRect, cursor: CGPoint) -> CGRect {
        let offset = cursor.x - current.minX
        let fraction = current.width > 0 ? min(max(offset / current.width, 0), 1) : 0.5
        let depth = min(max(cursor.y - current.minY, 0), max(original.height - 1, 0))
        let origin = CGPoint(
            x: (cursor.x - fraction * original.width).rounded(), y: (cursor.y - depth).rounded())
        return CGRect(origin: origin, size: original)
    }

    private static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}
