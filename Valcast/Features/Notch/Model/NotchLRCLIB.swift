import Foundation

/// The LRCLIB `/api/get` request and how each of its answers maps onto `NotchLyrics`.
enum NotchLRCLIB {
    static let endpoint = "https://lrclib.net/api/get"

    static func request(for query: NotchLyricsQuery) -> URLRequest? {
        guard var components = URLComponents(string: endpoint) else { return nil }
        var items = [
            URLQueryItem(name: "artist_name", value: query.artist),
            URLQueryItem(name: "track_name", value: query.title)
        ]
        // LRCLIB treats the album as optional, and an empty one would only narrow the match.
        if !query.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: query.album)) }
        items.append(URLQueryItem(name: "duration", value: String(Int(query.duration.rounded()))))
        components.queryItems = items
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// A definite answer, or nil for a failure worth retrying later (and so never cached).
    static func lyrics(from data: Data, statusCode: Int) -> NotchLyrics? {
        switch statusCode {
        case 200:
            guard let record = try? JSONDecoder().decode(Record.self, from: data) else { return nil }
            return lyrics(from: record)
        case 404:
            return .unavailable
        default:
            return nil
        }
    }

    static func lyrics(from record: Record) -> NotchLyrics {
        if record.instrumental == true { return .instrumental }
        if let synced = record.syncedLyrics {
            let lines = NotchLRCParser.parse(synced)
            if lines.contains(where: { !$0.text.isEmpty }) { return .synced(lines) }
        }
        if let plain = record.plainLyrics {
            let lines = plain.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if lines.contains(where: { !$0.isEmpty }) { return .plain(trimmedBlankEdges(lines)) }
        }
        return .unavailable
    }

    struct Record: Decodable, Sendable {
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private static func trimmedBlankEdges(_ lines: [String]) -> [String] {
        let start = lines.firstIndex { !$0.isEmpty } ?? 0
        let end = lines.lastIndex { !$0.isEmpty } ?? lines.count - 1
        return Array(lines[start...end])
    }
}
