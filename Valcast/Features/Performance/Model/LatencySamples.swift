import Foundation

/// The most recent latencies, oldest first, with nearest-rank percentiles over what is kept.
struct LatencySamples: Equatable, Sendable {
    static let defaultCapacity = 20

    let capacity: Int
    private(set) var values: [Duration] = []

    init(capacity: Int = defaultCapacity) {
        precondition(capacity > 0)
        self.capacity = capacity
    }

    mutating func append(_ value: Duration) {
        if values.count == capacity { values.removeFirst() }
        values.append(value)
    }

    var latest: Duration? { values.last }

    /// Nearest-rank, so every answer is a latency that was actually measured.
    func percentile(_ fraction: Double) -> Duration? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let rank = Int((fraction * Double(sorted.count)).rounded(.up))
        return sorted[min(max(rank, 1), sorted.count) - 1]
    }

    var p50: Duration? { percentile(0.5) }
    var p95: Duration? { percentile(0.95) }
}
