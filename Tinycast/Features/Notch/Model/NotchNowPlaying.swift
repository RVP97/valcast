import Foundation

enum NotchMediaPlayer: String, CaseIterable, Equatable, Hashable, Sendable {
    case music
    case spotify

    var bundleID: String {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }

    var appName: String {
        switch self {
        case .music: "Music"
        case .spotify: "Spotify"
        }
    }

    var displayName: String {
        switch self {
        case .music: String(localized: "Music")
        case .spotify: "Spotify"
        }
    }
}

struct NotchNowPlayingTrack: Equatable, Sendable {
    let player: NotchMediaPlayer
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let position: TimeInterval
    let isPlaying: Bool
    let artworkURL: String?
    let capturedAt: Date

    var trackKey: String {
        "\(player.rawValue)|\(title)|\(artist)|\(album)|\(artworkURL ?? "")"
    }

    func interpolatedPosition(at now: Date) -> TimeInterval {
        let base = max(0, position)
        let advanced = isPlaying ? base + max(0, now.timeIntervalSince(capturedAt)) : base
        return duration > 0 ? min(duration, advanced) : advanced
    }

    func progressFraction(at now: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, interpolatedPosition(at: now) / duration))
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        let paddedSecs = secs < 10 ? "0\(secs)" : "\(secs)"
        guard hours > 0 else { return "\(minutes):\(paddedSecs)" }
        let paddedMins = minutes < 10 ? "0\(minutes)" : "\(minutes)"
        return "\(hours):\(paddedMins):\(paddedSecs)"
    }
}

/// Pure AppleScript source builders and response parsers for Music and Spotify.
enum NotchNowPlayingScript {
    static let fieldSeparator = "\u{1E}"

    static func statusScript(for player: NotchMediaPlayer) -> String {
        switch player {
        case .music:
            return """
                tell application "Music"
                    if player state is stopped then return ""
                    set stateName to "paused"
                    if player state is playing then set stateName to "playing"
                    set trackName to ""
                    set trackArtist to ""
                    set trackAlbum to ""
                    set trackDuration to 0
                    set trackPos to 0
                    try
                        set trackName to name of current track
                        set trackArtist to artist of current track
                        set trackAlbum to album of current track
                        set trackDuration to duration of current track
                        set trackPos to player position
                    on error
                        return ""
                    end try
                    return stateName & character id 30 & trackName & character id 30 \
                        & trackArtist & character id 30 & trackAlbum & character id 30 \
                        & (trackDuration as string) & character id 30 & (trackPos as string) \
                        & character id 30 & ""
                end tell
                """
        case .spotify:
            return """
                tell application "Spotify"
                    if player state is stopped then return ""
                    set stateName to "paused"
                    if player state is playing then set stateName to "playing"
                    set trackName to ""
                    set trackArtist to ""
                    set trackAlbum to ""
                    set trackDuration to 0
                    set trackPos to 0
                    set artURL to ""
                    try
                        set trackName to name of current track
                        set trackArtist to artist of current track
                        set trackAlbum to album of current track
                        set trackDuration to duration of current track
                        set trackPos to player position
                        set artURL to artwork url of current track
                    on error
                        return ""
                    end try
                    return stateName & character id 30 & trackName & character id 30 \
                        & trackArtist & character id 30 & trackAlbum & character id 30 \
                        & (trackDuration as string) & character id 30 & (trackPos as string) \
                        & character id 30 & artURL
                end tell
                """
        }
    }

    static func musicArtworkScript() -> String {
        """
        tell application "Music"
            if player state is stopped then return missing value
            try
                return raw data of artwork 1 of current track
            on error
                return missing value
            end try
        end tell
        """
    }

    static func playPauseScript(for player: NotchMediaPlayer) -> String {
        "tell application \"\(player.appName)\" to playpause"
    }

    static func nextTrackScript(for player: NotchMediaPlayer) -> String {
        "tell application \"\(player.appName)\" to next track"
    }

    static func previousTrackScript(for player: NotchMediaPlayer) -> String {
        "tell application \"\(player.appName)\" to previous track"
    }

    static func seekScript(for player: NotchMediaPlayer, seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let formatted = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), clamped)
        return "tell application \"\(player.appName)\" to set player position to \(formatted)"
    }

    /// Parses the 7-field record emitted by `statusScript(for:)`, normalizing Spotify's ms duration.
    static func parseStatus(
        _ raw: String,
        player: NotchMediaPlayer,
        capturedAt: Date
    ) -> NotchNowPlayingTrack? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fields = trimmed.components(separatedBy: fieldSeparator)
        guard fields.count >= 6 else { return nil }
        let stateToken = fields[0].lowercased()
        guard stateToken == "playing" || stateToken == "paused" else { return nil }
        let title = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artist = fields[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let album = fields[3].trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDuration = parseNumber(fields[4])
        // Spotify reports track duration in milliseconds; Music reports seconds.
        let duration = player == .spotify ? rawDuration / 1000.0 : rawDuration
        let position = parseNumber(fields[5])
        let artField = fields.count > 6 ? fields[6].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let artworkURL = artField.isEmpty || artField == "missing value" ? nil : artField
        return NotchNowPlayingTrack(
            player: player,
            title: title,
            artist: artist,
            album: album,
            duration: max(0, duration),
            position: max(0, duration > 0 ? min(duration, position) : position),
            isPlaying: stateToken == "playing",
            artworkURL: artworkURL,
            capturedAt: capturedAt)
    }

    /// Picks the active player when both Music and Spotify are running: playing beats paused.
    static func preferredTrack(from tracks: [NotchNowPlayingTrack]) -> NotchNowPlayingTrack? {
        if let playing = tracks.first(where: \.isPlaying) { return playing }
        return tracks.first
    }

    /// Accepts both dot and locale-comma decimals emitted by AppleScript's `as string`.
    private static func parseNumber(_ text: String) -> Double {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized) ?? 0
    }
}
