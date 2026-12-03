import Foundation

/// Fixed-capacity O(1) ring buffer so history graphs never grow unbounded in memory.
struct SystemStatsRingBuffer<Element: Sendable>: Equatable, Sendable where Element: Equatable {
    let capacity: Int
    private var storage: [Element]
    private var writeIndex = 0
    private var isFull = false

    init(capacity: Int = SystemStatsConfiguration.historyCapacity) {
        self.capacity = max(1, capacity)
        self.storage = []
        self.storage.reserveCapacity(self.capacity)
    }

    var count: Int {
        isFull ? capacity : storage.count
    }

    var isEmpty: Bool {
        storage.isEmpty
    }

    var latest: Element? {
        guard !storage.isEmpty else { return nil }
        let index = (writeIndex + capacity - 1) % capacity
        return storage[index]
    }

    /// Chronological order, oldest sample first.
    var values: [Element] {
        guard isFull else { return storage }
        var ordered: [Element] = []
        ordered.reserveCapacity(capacity)
        ordered.append(contentsOf: storage[writeIndex..<capacity])
        ordered.append(contentsOf: storage[0..<writeIndex])
        return ordered
    }

    mutating func append(_ element: Element) {
        if storage.count < capacity {
            storage.append(element)
            writeIndex = storage.count % capacity
            if storage.count == capacity { isFull = true }
        } else {
            storage[writeIndex] = element
            writeIndex = (writeIndex + 1) % capacity
            isFull = true
        }
    }

    mutating func removeAll() {
        storage.removeAll(keepingCapacity: false)
        writeIndex = 0
        isFull = false
    }
}

extension SystemStatsRingBuffer where Element == Double {
    func peakValue(minimumFloor: Double = 1) -> Double {
        var peak = minimumFloor
        for value in storage where value > peak {
            peak = value
        }
        return peak
    }
}
