import Foundation

struct NotchLyricLine: Codable, Equatable, Hashable, Sendable {
    let time: TimeInterval
    let text: String
}

/// What LRCLIB knows about one track, in the shape the Now Playing page draws.
enum NotchLyrics: Codable, Equatable, Sendable {
    case synced([NotchLyricLine])
    case plain([String])
    case instrumental
    case unavailable

    /// The last line already reached at `position`, or nil before the first one starts.
    static func currentLineIndex(in lines: [NotchLyricLine], at position: TimeInterval) -> Int? {
        var low = 0
        var high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low == 0 ? nil : low - 1
    }

    /// When each line still ahead starts, so a view wakes once per line rather than on a timer.
    static func upcomingLineDates(
        in lines: [NotchLyricLine], position: TimeInterval, at now: Date
    ) -> [Date] {
        lines.filter { $0.time > position }.map { now.addingTimeInterval($0.time - position) }
    }
}

/// The only facts sent to LRCLIB: title, artist, album and duration, never the player or artwork.
struct NotchLyricsQuery: Equatable, Hashable, Sendable {
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval

    init?(title: String, artist: String, album: String, duration: TimeInterval) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !artist.isEmpty, duration.isFinite, duration > 0 else { return nil }
        self.title = title
        self.artist = artist
        self.album = album.trimmingCharacters(in: .whitespacesAndNewlines)
        self.duration = duration
    }

    init?(track: NotchNowPlayingTrack) {
        self.init(
            title: track.title, artist: track.artist, album: track.album, duration: track.duration)
    }

    /// LRCLIB matches within a couple of seconds, so the rounded duration is part of identity.
    var cacheKey: String {
        [title, artist, album, String(Int(duration.rounded()))]
            .map { $0.lowercased() }
            .joined(separator: "\u{1F}")
    }
}
