import Foundation

/// The bounded on-disk lyrics cache, keyed by `NotchLyricsQuery.cacheKey`.
struct NotchLyricsCache: Codable, Equatable, Sendable {
    static let capacity = 200
    /// A miss is re-asked after this long, since LRCLIB is crowd-sourced and fills in over time.
    static let missLifetime: TimeInterval = 3 * 24 * 3600
    /// Keeps one pathological record from bloating the file.
    static let maximumCharacters = 40_000

    struct Entry: Codable, Equatable, Sendable {
        let lyrics: NotchLyrics
        let storedAt: Date
    }

    private(set) var entries: [String: Entry] = [:]

    func lyrics(for key: String, now: Date) -> NotchLyrics? {
        guard let entry = entries[key] else { return nil }
        if entry.lyrics == .unavailable, now.timeIntervalSince(entry.storedAt) > Self.missLifetime {
            return nil
        }
        return entry.lyrics
    }

    /// Returns false when the lyrics are too large to keep, leaving the cache unchanged.
    @discardableResult
    mutating func store(_ lyrics: NotchLyrics, for key: String, now: Date) -> Bool {
        guard Self.characterCount(lyrics) <= Self.maximumCharacters else { return false }
        entries[key] = Entry(lyrics: lyrics, storedAt: now)
        guard entries.count > Self.capacity else { return true }
        let oldest = entries.sorted { $0.value.storedAt < $1.value.storedAt }
            .prefix(entries.count - Self.capacity)
        for (key, _) in oldest { entries[key] = nil }
        return true
    }

    static func decode(_ data: Data) -> NotchLyricsCache {
        guard var cache = try? JSONDecoder().decode(NotchLyricsCache.self, from: data) else {
            return NotchLyricsCache()
        }
        // A hand-edited or older file may exceed the cap; trim it the same way a store would.
        if cache.entries.count > capacity {
            let kept = cache.entries.sorted { $0.value.storedAt > $1.value.storedAt }.prefix(capacity)
            cache.entries = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        return cache
    }

    func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    private static func characterCount(_ lyrics: NotchLyrics) -> Int {
        switch lyrics {
        case .synced(let lines): lines.reduce(0) { $0 + $1.text.count }
        case .plain(let lines): lines.reduce(0) { $0 + $1.count }
        case .instrumental, .unavailable: 0
        }
    }
}
