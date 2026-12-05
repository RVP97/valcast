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

struct NotchBrowserTabRef: Equatable, Hashable, Sendable {
    let browserBundleID: String
    let browserName: String
    let windowID: String
    let tabIndex: Int
    let pageURL: String
    let siteName: String?
}

enum NotchMediaSource: Equatable, Hashable, Sendable {
    case music
    case spotify
    case browserTab(NotchBrowserTabRef)
    case app(bundleID: String, name: String)

    var bundleID: String {
        switch self {
        case .music: NotchMediaPlayer.music.bundleID
        case .spotify: NotchMediaPlayer.spotify.bundleID
        case .browserTab(let tab): tab.browserBundleID
        case .app(let bundleID, _): bundleID
        }
    }

    var displayName: String {
        switch self {
        case .music: NotchMediaPlayer.music.displayName
        case .spotify: NotchMediaPlayer.spotify.displayName
        case .browserTab(let tab): tab.siteName ?? tab.browserName
        case .app(_, let name): name
        }
    }

    var musicPlayer: NotchMediaPlayer? {
        switch self {
        case .music: .music
        case .spotify: .spotify
        case .browserTab, .app: nil
        }
    }

    var sourceKey: String {
        switch self {
        case .music: "music"
        case .spotify: "spotify"
        case .browserTab(let tab): "browser:\(tab.browserBundleID):\(tab.pageURL)"
        case .app(let bundleID, _): "app:\(bundleID)"
        }
    }
}

struct NotchNowPlayingTrack: Equatable, Sendable {
    let source: NotchMediaSource
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let position: TimeInterval
    let isPlaying: Bool
    let artworkURL: String?
    let capturedAt: Date
    let canSeek: Bool

    var player: NotchMediaPlayer? { source.musicPlayer }

    init(
        source: NotchMediaSource,
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        position: TimeInterval,
        isPlaying: Bool,
        artworkURL: String?,
        capturedAt: Date,
        canSeek: Bool? = nil
    ) {
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.position = position
        self.isPlaying = isPlaying
        self.artworkURL = artworkURL
        self.capturedAt = capturedAt
        self.canSeek = canSeek ?? (duration > 0)
    }

    init(
        player: NotchMediaPlayer,
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        position: TimeInterval,
        isPlaying: Bool,
        artworkURL: String?,
        capturedAt: Date
    ) {
        self.init(
            source: player == .music ? .music : .spotify,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            position: position,
            isPlaying: isPlaying,
            artworkURL: artworkURL,
            capturedAt: capturedAt,
            canSeek: duration > 0)
    }

    var trackKey: String {
        "\(source.sourceKey)|\(title)|\(artist)|\(album)|\(artworkURL ?? "")"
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
    static func parseNumber(_ text: String) -> Double {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized) ?? 0
    }
}

/// Pure parsing and ranking for browser tabs, YouTube metadata, and CoreAudio output processes.
enum NotchBrowserMedia {
    struct TabCandidate: Equatable, Sendable {
        let windowID: String
        let windowIndex: Int
        let tabIndex: Int
        let isActive: Bool
        let title: String
        let url: String
    }

    struct SiteInfo: Equatable, Sendable {
        let name: String
        let priority: Int
    }

    struct YouTubeOEmbed: Equatable, Sendable {
        let title: String?
        let authorName: String?
        let thumbnailURL: String?
    }

    enum ControlAction: Sendable {
        case playPause
        case next
        case previous
        case seek(TimeInterval)
    }

    private static let ignoredAudioBundlePrefixes: [String] = [
        "com.apple.audio.",
        "com.apple.coreaudio.",
        "com.apple.speech.",
        "com.apple.Siri",
        "com.apple.accessibility.",
        "com.apple.SoundAnalysis",
        "com.apple.WebKit.Networking",
        "com.rovapin.valcast"
    ]

    private static let helperBundleMappings: [(prefix: String, parent: String)] = [
        ("com.google.Chrome.helper", "com.google.Chrome"),
        ("com.google.Chrome.canary.helper", "com.google.Chrome.canary"),
        ("com.brave.Browser.helper", "com.brave.Browser"),
        ("company.thebrowser.Browser.helper", "company.thebrowser.Browser"),
        ("company.thebrowser.dia.helper", "company.thebrowser.dia"),
        ("com.microsoft.edgemac.helper", "com.microsoft.edgemac"),
        ("com.vivaldi.Vivaldi.helper", "com.vivaldi.Vivaldi"),
        ("com.apple.WebKit.GPU", "com.apple.Safari"),
        ("com.apple.WebKit.WebContent", "com.apple.Safari"),
        ("org.mozilla.firefox.plugin", "org.mozilla.firefox"),
        ("app.zen-browser.zen.plugin", "app.zen-browser.zen")
    ]

    private static let allowedBrowserBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "company.thebrowser.Browser",
        "company.thebrowser.dia",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
        "com.kagi.kagimacOS",
        "org.mozilla.firefox",
        "app.zen-browser.zen",
        "com.operasoftware.Opera"
    ]

    private static let allowedMediaAppBundleIDs: Set<String> = [
        "com.apple.Music",
        "com.spotify.client",
        "com.apple.podcasts",
        "com.apple.TV",
        "com.apple.QuickTimePlayerX",
        "org.videolan.vlc",
        "com.colliderli.iina",
        "com.firecore.infuse",
        "com.tidal.desktop",
        "com.deezer.deezer-desktop",
        "com.qobuz.QobuzDesktop",
        "tv.plex.plexamp",
        "au.com.shiftyjelly.PocketCasts",
        "fm.overcast.overcast",
        "com.audible.mac",
        "com.github.th-ch.youtube-music",
        "app.ytmdesktop.ytmdesktop",
        "com.swinsian.Swinsian",
        "co.brushedtype.doppler-macos",
        "com.eltima.elmedia6",
        "com.movist.MovistPro",
        "io.mpv"
    ]

    private static let audioPlayingSuffixes: [String] = [
        " - Audio playing",
        " - Reproduciendo audio",
        " - Lecture audio",
        " - Audiowiedergabe",
        " - 音声再生中",
        " - 오디오 재생 중",
        " - Reproduzindo áudio",
        " - Воспроизведение аудио",
        " - 正在播放音频"
    ]

    /// Restricts Notch Now Playing to real browsers and media apps so IDEs and chimes never hijack it.
    static func isAllowedMediaApp(bundleID: String) -> Bool {
        allowedBrowserBundleIDs.contains(bundleID) || allowedMediaAppBundleIDs.contains(bundleID)
    }

    static func isBrowserBundleID(_ bundleID: String) -> Bool {
        allowedBrowserBundleIDs.contains(bundleID)
    }

    /// Parses Chrome/Chromium AXTabButton titles to detect active playback without CoreAudio lag.
    static func parseAXTabTitle(_ raw: String) -> (cleanTitle: String, isAudible: Bool, siteName: String?) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var isAudible = false
        for suffix in audioPlayingSuffixes where text.hasSuffix(suffix) {
            isAudible = true
            text = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        if let inactiveRange = text.range(of: " - Inactive tab") {
            text = String(text[..<inactiveRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let siteName = inferSiteName(fromTitle: text)
        let cleaned = cleanTabTitle(text, siteName: siteName)
        return (cleaned, isAudible, siteName)
    }

    static func inferSiteName(fromTitle title: String) -> String? {
        if title.hasSuffix(" - YouTube Music") { return "YouTube Music" }
        if title.hasSuffix(" - YouTube") || title.hasSuffix(" | YouTube") { return "YouTube" }
        if title.hasSuffix(" • Spotify") || title.hasSuffix(" | Spotify") { return "Spotify" }
        if title.hasSuffix(" - Twitch") { return "Twitch" }
        if title.hasSuffix(" | SoundCloud") || title.hasSuffix(" - SoundCloud") { return "SoundCloud" }
        if title.hasSuffix(" - Netflix") { return "Netflix" }
        if title.hasSuffix(" - Vimeo") { return "Vimeo" }
        return nil
    }

    /// Maps browser helper processes back to their parent app and filters non-media apps.
    static func normalizeAudioBundleID(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for prefix in ignoredAudioBundlePrefixes where trimmed.hasPrefix(prefix) {
            return nil
        }
        var normalized = trimmed
        var mapped = false
        for mapping in helperBundleMappings where trimmed.hasPrefix(mapping.prefix) {
            normalized = mapping.parent
            mapped = true
            break
        }
        if !mapped {
            for suffix in [".helper.renderer", ".helper.gpu", ".helper.plugin", ".helper"]
            where trimmed.hasSuffix(suffix) {
                normalized = String(trimmed.dropLast(suffix.count))
                break
            }
        }
        return isAllowedMediaApp(bundleID: normalized) ? normalized : nil
    }

    /// Extracts the YouTube video ID from watch, shorts, live, Music, and youtu.be URLs.
    static func youtubeVideoID(from urlString: String) -> String? {
        guard let components = URLComponents(string: urlString),
            let host = components.host?.lowercased()
        else { return nil }
        let pathParts = components.path.split(separator: "/").map(String.init)
        if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            return validYouTubeID(pathParts.first)
        }
        guard host == "youtube.com" || host.hasSuffix(".youtube.com") else { return nil }
        if let v = components.queryItems?.first(where: { $0.name == "v" })?.value {
            return validYouTubeID(v)
        }
        if pathParts.count >= 2, ["shorts", "live", "embed"].contains(pathParts[0]) {
            return validYouTubeID(pathParts[1])
        }
        return nil
    }

    static func youtubeThumbnailURL(videoID: String) -> String {
        "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg"
    }

    static func youtubeOEmbedURL(videoID: String) -> URL? {
        var comps = URLComponents(string: "https://www.youtube.com/oembed")
        comps?.queryItems = [
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(videoID)"),
            URLQueryItem(name: "format", value: "json")
        ]
        return comps?.url
    }

    static func parseYouTubeOEmbed(_ data: Data) -> YouTubeOEmbed? {
        struct Payload: Decodable {
            let title: String?
            let author_name: String?
            let thumbnail_url: String?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        return YouTubeOEmbed(
            title: decoded.title?.trimmingCharacters(in: .whitespacesAndNewlines),
            authorName: decoded.author_name?.trimmingCharacters(in: .whitespacesAndNewlines),
            thumbnailURL: decoded.thumbnail_url?.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Identifies known web audio/video platforms and ranks dedicated media pages highest.
    static func siteInfo(for urlString: String) -> SiteInfo? {
        guard let host = URLComponents(string: urlString)?.host?.lowercased() else { return nil }
        let path = URLComponents(string: urlString)?.path.lowercased() ?? ""

        if host == "music.youtube.com" { return SiteInfo(name: "YouTube Music", priority: 100) }
        if host == "studio.youtube.com" { return nil }
        if host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com") {
            let isPlayback =
                path.hasPrefix("/watch") || path.hasPrefix("/shorts") || path.hasPrefix("/live")
                || host == "youtu.be"
            return isPlayback ? SiteInfo(name: "YouTube", priority: 98) : nil
        }
        if host == "open.spotify.com" { return SiteInfo(name: "Spotify", priority: 96) }
        if host == "soundcloud.com" || host.hasSuffix(".soundcloud.com") {
            return SiteInfo(name: "SoundCloud", priority: 94)
        }
        if host == "music.apple.com" { return SiteInfo(name: "Apple Music", priority: 94) }
        if host == "podcasts.apple.com" { return SiteInfo(name: "Podcasts", priority: 92) }
        if host == "twitch.tv" || host.hasSuffix(".twitch.tv") {
            return SiteInfo(name: "Twitch", priority: 90)
        }
        if host == "netflix.com" || host.hasSuffix(".netflix.com") {
            return SiteInfo(name: "Netflix", priority: 90)
        }
        if host == "vimeo.com" || host.hasSuffix(".vimeo.com") {
            return SiteInfo(name: "Vimeo", priority: 86)
        }
        if host == "bandcamp.com" || host.hasSuffix(".bandcamp.com") {
            return SiteInfo(name: "Bandcamp", priority: 86)
        }
        if host == "tidal.com" || host.hasSuffix(".tidal.com") {
            return SiteInfo(name: "TIDAL", priority: 88)
        }
        if host == "deezer.com" || host.hasSuffix(".deezer.com") {
            return SiteInfo(name: "Deezer", priority: 88)
        }
        if host == "audible.com" || host.hasSuffix(".audible.com") {
            return SiteInfo(name: "Audible", priority: 86)
        }
        if host == "disneyplus.com" || host.hasSuffix(".disneyplus.com") {
            return SiteInfo(name: "Disney+", priority: 86)
        }
        if host == "primevideo.com" || host.hasSuffix(".primevideo.com") {
            return SiteInfo(name: "Prime Video", priority: 86)
        }
        if host == "max.com" || host.hasSuffix(".max.com") {
            return SiteInfo(name: "Max", priority: 86)
        }
        if host == "crunchyroll.com" || host.hasSuffix(".crunchyroll.com") {
            return SiteInfo(name: "Crunchyroll", priority: 86)
        }
        if host == "app.plex.tv" { return SiteInfo(name: "Plex", priority: 86) }
        if host == "kick.com" || host.hasSuffix(".kick.com") {
            return SiteInfo(name: "Kick", priority: 84)
        }
        if host == "play.pocketcasts.com" { return SiteInfo(name: "Pocket Casts", priority: 88) }
        if host == "overcast.fm" { return SiteInfo(name: "Overcast", priority: 88) }
        if host == "bilibili.com" || host.hasSuffix(".bilibili.com") {
            return SiteInfo(name: "Bilibili", priority: 84)
        }
        if host == "tiktok.com" || host.hasSuffix(".tiktok.com") {
            return SiteInfo(name: "TikTok", priority: 72)
        }
        if host == "x.com" || host == "twitter.com" { return SiteInfo(name: "X", priority: 60) }
        if host == "instagram.com" || host.hasSuffix(".instagram.com") {
            return SiteInfo(name: "Instagram", priority: 60)
        }
        if host == "coursera.org" || host.hasSuffix(".coursera.org") {
            return SiteInfo(name: "Coursera", priority: 78)
        }
        if host == "udemy.com" || host.hasSuffix(".udemy.com") {
            return SiteInfo(name: "Udemy", priority: 78)
        }
        return nil
    }

    /// Selects the most likely playing media tab; ignores ordinary non-media webpages.
    static func selectBestTab(_ candidates: [TabCandidate], matchingAudibleTitle: String? = nil) -> TabCandidate? {
        if let audibleTitle = matchingAudibleTitle, !audibleTitle.isEmpty {
            if let exact = candidates.first(where: { candidate in
                let site = siteInfo(for: candidate.url)?.name
                return cleanTabTitle(candidate.title, siteName: site)
                    .localizedCaseInsensitiveCompare(audibleTitle) == .orderedSame
            }) {
                return exact
            }
            if let partial = candidates.first(where: { candidate in
                candidate.title.localizedCaseInsensitiveContains(audibleTitle)
            }) {
                return partial
            }
        }
        let mediaOnly = candidates.filter { siteInfo(for: $0.url) != nil }
        return mediaOnly.max { lhs, rhs in
            tabScore(lhs) < tabScore(rhs)
        }
    }

    /// Strips notification counters and trailing site labels so the Notch title stays scannable.
    static func cleanTabTitle(_ rawTitle: String, siteName: String?) -> String {
        var title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading unread/notification counters such as "(3) " or "[1] ".
        if let first = title.first, first == "(" || first == "[" {
            let closing: Character = first == "(" ? ")" : "]"
            if let end = title.firstIndex(of: closing) {
                let inside = title[title.index(after: title.startIndex)..<end]
                if !inside.isEmpty, inside.allSatisfy(\.isNumber) {
                    title = String(title[title.index(after: end)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        let suffixes: [String] = [
            " - YouTube Music",
            " - YouTube",
            " | YouTube",
            " - Twitch",
            " - Netflix",
            " | SoundCloud",
            " - SoundCloud",
            " - Vimeo",
            " • Spotify",
            " | Spotify",
            " - Google Chrome",
            " — Mozilla Firefox"
        ]
        for suffix in suffixes where title.hasSuffix(suffix) {
            title = String(title.dropLast(suffix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        if let siteName, !siteName.isEmpty {
            for sep in [" - ", " — ", " | ", " • "] {
                let tail = sep + siteName
                if title.hasSuffix(tail) {
                    title = String(title.dropLast(tail.count))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    break
                }
            }
        }
        return title
    }

    static func cleanWindowTitle(_ rawTitle: String, appName: String) -> String {
        var cleaned = cleanTabTitle(rawTitle, siteName: appName)
        if cleaned.caseInsensitiveCompare(appName) == .orderedSame {
            cleaned = ""
        }
        return cleaned
    }

    /// Builds a Notch track from tab metadata (and optional YouTube oEmbed details) without JS access.
    static func trackFromTab(
        _ tab: TabCandidate,
        browserBundleID: String,
        browserName: String,
        isPlaying: Bool,
        oEmbed: YouTubeOEmbed? = nil,
        capturedAt: Date
    ) -> NotchNowPlayingTrack? {
        let info = siteInfo(for: tab.url)
        let cleaned = cleanTabTitle(tab.title, siteName: info?.name)
        let title =
            (oEmbed?.title?.isEmpty == false ? oEmbed?.title : nil)
            ?? (cleaned.isEmpty ? (info?.name ?? browserName) : cleaned)
        guard !title.isEmpty else { return nil }

        let videoID = youtubeVideoID(from: tab.url)
        let artworkURL =
            (oEmbed?.thumbnailURL?.isEmpty == false ? oEmbed?.thumbnailURL : nil)
            ?? videoID.map(youtubeThumbnailURL(videoID:))
        let artist =
            (oEmbed?.authorName?.isEmpty == false ? oEmbed?.authorName : nil)
            ?? info?.name
            ?? hostDisplayName(from: tab.url)
            ?? browserName

        let ref = NotchBrowserTabRef(
            browserBundleID: browserBundleID,
            browserName: browserName,
            windowID: tab.windowID,
            tabIndex: tab.tabIndex,
            pageURL: tab.url,
            siteName: info?.name)
        return NotchNowPlayingTrack(
            source: .browserTab(ref),
            title: title,
            artist: artist,
            album: "",
            duration: 0,
            position: 0,
            isPlaying: isPlaying,
            artworkURL: artworkURL,
            capturedAt: capturedAt,
            canSeek: false)
    }

    /// JavaScript expression reading HTML5 media elements and MediaSession metadata from a browser tab.
    static let jsInspectExpression = """
        (function(){
          var media = Array.from(document.querySelectorAll('video, audio'));
          var active = media.find(function(m){ return !m.paused && !m.ended && m.readyState > 1; })
            || media.find(function(m){ return m.duration > 0 && isFinite(m.duration); });
          var ms = navigator.mediaSession && navigator.mediaSession.metadata;
          if (!active && !ms) return '';
          var state = active ? (active.paused ? 'paused' : 'playing')
            : (navigator.mediaSession && navigator.mediaSession.playbackState === 'playing' ? 'playing' : 'paused');
          var title = (ms && ms.title) ? ms.title : (document.title || '');
          var artist = (ms && ms.artist) ? ms.artist : '';
          var album = (ms && ms.album) ? ms.album : '';
          var dur = (active && isFinite(active.duration)) ? active.duration : 0;
          var pos = (active && isFinite(active.currentTime)) ? active.currentTime : 0;
          var art = '';
          if (ms && ms.artwork && ms.artwork.length) {
            art = ms.artwork[ms.artwork.length - 1].src || ms.artwork[0].src || '';
          }
          var sep = String.fromCharCode(30);
          return [state, title, artist, album, dur, pos, art].join(sep);
        })()
        """

    static func jsControlExpression(for action: ControlAction) -> String {
        switch action {
        case .playPause:
            return """
                (function(){
                  var m = Array.from(document.querySelectorAll('video, audio'))
                    .find(function(e){ return !e.paused || e.duration > 0; });
                  if (!m) return '';
                  if (m.paused) { m.play(); } else { m.pause(); }
                  return 'ok';
                })()
                """
        case .next:
            return """
                (function(){
                  var sel = '.ytp-next-button, ytmusic-player-bar .next-button,'
                    + ' [data-testid="control-button-skip-forward"], .skipControl__next';
                  var btn = document.querySelector(sel);
                  if (btn) { btn.click(); return 'ok'; }
                  return '';
                })()
                """
        case .previous:
            return """
                (function(){
                  var sel = '.ytp-prev-button, ytmusic-player-bar .previous-button,'
                    + ' [data-testid="control-button-skip-back"], .skipControl__previous';
                  var btn = document.querySelector(sel);
                  if (btn) { btn.click(); return 'ok'; }
                  var m = document.querySelector('video, audio');
                  if (m) { m.currentTime = 0; return 'ok'; }
                  return '';
                })()
                """
        case .seek(let seconds):
            let clamped = max(0, seconds)
            let formatted = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), clamped)
            return """
                (function(){
                  var m = Array.from(document.querySelectorAll('video, audio'))
                    .find(function(e){ return isFinite(e.duration) && e.duration > 0; });
                  if (!m) return '';
                  m.currentTime = \(formatted);
                  return 'ok';
                })()
                """
        }
    }

    /// Parses the 7-field record returned by `jsInspectExpression` into a full-fidelity Notch track.
    static func parseJSStatus(
        _ raw: String,
        tab: NotchBrowserTabRef,
        capturedAt: Date
    ) -> NotchNowPlayingTrack? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fields = trimmed.components(separatedBy: NotchNowPlayingScript.fieldSeparator)
        guard fields.count >= 6 else { return nil }
        let stateToken = fields[0].lowercased()
        guard stateToken == "playing" || stateToken == "paused" else { return nil }
        let rawTitle = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let title = cleanTabTitle(rawTitle, siteName: tab.siteName)
        guard !title.isEmpty else { return nil }
        let artistField = fields[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = artistField.isEmpty ? (tab.siteName ?? tab.browserName) : artistField
        let album = fields[3].trimmingCharacters(in: .whitespacesAndNewlines)
        let duration = max(0, NotchNowPlayingScript.parseNumber(fields[4]))
        let position = max(0, NotchNowPlayingScript.parseNumber(fields[5]))
        let artField = fields.count > 6 ? fields[6].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let videoID = youtubeVideoID(from: tab.pageURL)
        let artworkURL =
            (!artField.isEmpty && artField != "missing value" ? artField : nil)
            ?? videoID.map(youtubeThumbnailURL(videoID:))
        return NotchNowPlayingTrack(
            source: .browserTab(tab),
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            position: duration > 0 ? min(duration, position) : position,
            isPlaying: stateToken == "playing",
            artworkURL: artworkURL,
            capturedAt: capturedAt,
            canSeek: duration > 0)
    }

    private static func tabScore(_ candidate: TabCandidate) -> Int {
        let site = siteInfo(for: candidate.url)
        var score = site?.priority ?? 0
        if candidate.isActive { score += 18 }
        if candidate.windowIndex == 0 { score += 10 }
        return score
    }

    private static func validYouTubeID(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 11,
            trimmed.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return nil }
        return trimmed
    }

    private static func hostDisplayName(from urlString: String) -> String? {
        guard var host = URLComponents(string: urlString)?.host?.lowercased(), !host.isEmpty
        else { return nil }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        return host
    }
}
