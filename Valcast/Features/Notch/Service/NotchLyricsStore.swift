import Foundation

/// Fetches synced lyrics from LRCLIB for the track on screen and keeps a bounded cache on disk.
@MainActor
@Observable
final class NotchLyricsStore {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded(NotchLyrics)
        case failed
    }

    private(set) var phase: Phase = .idle
    private(set) var queryKey: String?

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var cache: NotchLyricsCache?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(fileURL: URL = AppPaths.caches().appendingPathComponent("notch-lyrics.json")) {
        self.fileURL = fileURL
    }

    /// Driven by the lyrics view's `.task`, so leaving the page cancels a fetch in flight.
    func load(_ query: NotchLyricsQuery) async {
        let key = query.cacheKey
        if queryKey == key, case .loaded = phase { return }
        queryKey = key
        phase = .loading

        let cache = await loadedCache()
        guard queryKey == key, !Task.isCancelled else { return }
        if let cached = cache.lyrics(for: key, now: .now) {
            phase = .loaded(cached)
            return
        }

        let fetched = await Self.fetch(query)
        guard queryKey == key, !Task.isCancelled else { return }
        guard let fetched else {
            phase = .failed
            return
        }
        phase = .loaded(fetched)
        var updated = self.cache ?? cache
        if updated.store(fetched, for: key, now: .now) {
            self.cache = updated
            scheduleSave(updated)
        }
    }

    func retry(_ query: NotchLyricsQuery) async {
        queryKey = nil
        await load(query)
    }

    private func loadedCache() async -> NotchLyricsCache {
        if let cache { return cache }
        let loaded = await Self.readCache(at: fileURL)
        if let cache { return cache }
        cache = loaded
        return loaded
    }

    /// Each save waits for the one before, so an older snapshot never lands after a newer one.
    private func scheduleSave(_ snapshot: NotchLyricsCache) {
        let previous = saveTask
        let url = fileURL
        saveTask = Task {
            await previous?.value
            await Self.write(snapshot, to: url)
        }
    }

    @concurrent
    private nonisolated static func readCache(at url: URL) async -> NotchLyricsCache {
        guard let data = try? Data(contentsOf: url) else { return NotchLyricsCache() }
        return NotchLyricsCache.decode(data)
    }

    @concurrent
    private nonisolated static func write(_ cache: NotchLyricsCache, to url: URL) async {
        guard let data = cache.encoded() else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Cacheless, never `URLSession.shared`, so the lyrics file on disk stays the only copy.
    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    @concurrent
    private nonisolated static func fetch(_ query: NotchLyricsQuery) async -> NotchLyrics? {
        guard let request = NotchLRCLIB.request(for: query),
            let (data, response) = try? await session.data(for: request),
            let http = response as? HTTPURLResponse
        else { return nil }
        return NotchLRCLIB.lyrics(from: data, statusCode: http.statusCode)
    }
}
