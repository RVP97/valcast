import Foundation

/// Ranks a Browser screen's rows: match quality first, then how recently and often a page was used.
enum BrowserQuery {
    static let resultLimit = 200

    /// A page used often and lately may pass the next match tier up, never a title prefix or exact.
    static let habitCeiling = 380

    /// An empty query keeps the incoming order: tabs as the browser shows them, history by recency.
    static func rank(_ items: [BrowserItem], for query: String, now: Date) -> [BrowserItem] {
        let folded = FuzzyMatch.Query(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !folded.isEmpty else { return Array(items.prefix(resultLimit)) }
        return items.enumerated()
            .compactMap { position, item -> (BrowserItem, Int, Int)? in
                guard let quality = SearchRelevance.quality(folded, fields: item.searchFields())
                else { return nil }
                return (item, quality + habit(item, now: now), position)
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
            .prefix(resultLimit)
            .map(\.0)
    }

    /// Visits count logarithmically and recency halves every two weeks; both share the ceiling.
    static func habit(_ item: BrowserItem, now: Date) -> Int {
        guard case .history(let visits, let lastVisit) = item.kind else { return 0 }
        let half = Double(habitCeiling) / 2
        let frequency = min(half, log2(Double(max(visits, 0)) + 1) * half / 10)
        let days = max(0, now.timeIntervalSince(lastVisit) / 86_400)
        let recency = half * pow(0.5, days / 14)
        return Int((frequency + recency).rounded())
    }

    /// History from several profiles and browsers, merged newest first.
    static func mergedHistory(_ lists: [[BrowserItem]]) -> [BrowserItem] {
        lists.joined().sorted { lastVisit($0) > lastVisit($1) }
    }

    /// One row per address within a browser profile; the first one listed wins.
    static func deduplicated(_ items: [BrowserItem]) -> [BrowserItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    private static func lastVisit(_ item: BrowserItem) -> Date {
        if case .history(_, let date) = item.kind { return date }
        return .distantPast
    }
}
