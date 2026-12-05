import AppKit
import ImageIO
import OSLog

/// Dominant vibrant accent sampled from the active album artwork for ambient glow and visualizer tint.
struct NotchArtworkTint: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
}

/// Reads and controls Music and Spotify via AppleScript; zero timers when closed and idle.
@MainActor
@Observable
final class NotchNowPlayingService {
    private(set) var track: NotchNowPlayingTrack?
    private(set) var artwork: NSImage?
    private(set) var artworkTint: NotchArtworkTint?
    private(set) var needsAutomation: NotchMediaPlayer?
    private(set) var runningPlayers: [NotchMediaPlayer] = []

    @ObservationIgnored var onTrackChange: ((NotchNowPlayingTrack?) -> Void)?

    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isExpanded = false
    @ObservationIgnored private var observers: [NotificationToken] = []
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var artworkKey: String?
    @ObservationIgnored private var refreshGeneration = 0

    /// Private ephemeral session so Spotify artwork never writes a disk cache.
    @ObservationIgnored private var artworkSession: URLSession?

    private nonisolated static let logger = Logger(
        subsystem: "com.rovapin.valcast", category: "NotchNowPlaying")
    private nonisolated static let automationDeniedError = -1743

    isolated deinit {
        stop()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        installObservers()
        refreshRunningPlayers()
        scheduleRefresh(allowPrompt: false)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        isExpanded = false
        observers = []
        pollTask?.cancel()
        pollTask = nil
        refreshTask?.cancel()
        refreshTask = nil
        artworkTask?.cancel()
        artworkTask = nil
        artworkSession?.invalidateAndCancel()
        artworkSession = nil
        artworkKey = nil
        artwork = nil
        artworkTint = nil
        needsAutomation = nil
        runningPlayers = []
        if track != nil {
            track = nil
            onTrackChange?(nil)
        }
    }

    func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        guard isRunning else { return }
        if expanded {
            refreshRunningPlayers()
            scheduleRefresh(allowPrompt: false)
        }
        reconcilePolling()
    }

    func requestAutomation(for player: NotchMediaPlayer) {
        guard isRunning else { return }
        scheduleRefresh(allowPrompt: true, targetPlayer: player)
    }

    func togglePlayPause() {
        guard let player = track?.player ?? runningPlayers.first else { return }
        runControl(NotchNowPlayingScript.playPauseScript(for: player))
    }

    func nextTrack() {
        guard let player = track?.player ?? runningPlayers.first else { return }
        runControl(NotchNowPlayingScript.nextTrackScript(for: player))
    }

    func previousTrack() {
        guard let player = track?.player ?? runningPlayers.first else { return }
        runControl(NotchNowPlayingScript.previousTrackScript(for: player))
    }

    func seek(to seconds: TimeInterval) {
        guard let current = track else { return }
        let clamped = current.duration > 0 ? min(current.duration, max(0, seconds)) : max(0, seconds)
        // Optimistically update position so scrubbing feels instantaneous.
        track = NotchNowPlayingTrack(
            player: current.player, title: current.title, artist: current.artist,
            album: current.album, duration: current.duration, position: clamped,
            isPlaying: current.isPlaying, artworkURL: current.artworkURL, capturedAt: .now)
        runControl(NotchNowPlayingScript.seekScript(for: current.player, seconds: clamped))
    }

    func launchPlayer(_ player: NotchMediaPlayer) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID)
        else { return }
        NSWorkspace.shared.openApplication(
            at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    private func installObservers() {
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        let mediaNames: [Notification.Name] = [
            Notification.Name("com.apple.Music.playerInfo"),
            Notification.Name("com.spotify.client.PlaybackStateChanged")
        ]
        var tokens: [NotificationToken] = mediaNames.map { name in
            let token = distributed.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshRunningPlayers()
                    self?.scheduleRefresh(allowPrompt: false)
                }
            }
            return NotificationToken(token, center: distributed)
        }
        let appNames: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]
        for name in appNames {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let bundleID =
                    (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                    .bundleIdentifier
                guard let bundleID, NotchMediaPlayer.allCases.contains(where: { $0.bundleID == bundleID })
                else { return }
                Task { @MainActor in
                    self?.refreshRunningPlayers()
                    self?.scheduleRefresh(allowPrompt: false)
                }
            }
            tokens.append(NotificationToken(token, center: workspace))
        }
        observers = tokens
    }

    private func refreshRunningPlayers() {
        runningPlayers = NotchMediaPlayer.allCases.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty
        }
    }

    private func scheduleRefresh(allowPrompt: Bool, targetPlayer: NotchMediaPlayer? = nil) {
        guard isRunning else { return }
        let players = targetPlayer.map { [$0] } ?? runningPlayers
        guard !players.isEmpty else {
            needsAutomation = nil
            applyTrack(nil)
            return
        }
        refreshTask?.cancel()
        refreshGeneration += 1
        let generation = refreshGeneration
        refreshTask = Task { [weak self] in
            let result = await Self.queryPlayers(players, allowPrompt: allowPrompt)
            guard !Task.isCancelled, let self, self.isRunning, self.refreshGeneration == generation
            else { return }
            self.needsAutomation = result.unauthorizedPlayer
            self.applyTrack(result.track)
        }
    }

    private func runControl(_ script: String) {
        guard isRunning else { return }
        Task { [weak self] in
            _ = await Self.executeString(script)
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.scheduleRefresh(allowPrompt: false)
        }
    }

    private func applyTrack(_ next: NotchNowPlayingTrack?) {
        let changed = next != track
        track = next
        if changed {
            onTrackChange?(next)
        }
        updateArtwork(for: next)
        reconcilePolling()
    }

    private func updateArtwork(for next: NotchNowPlayingTrack?) {
        guard let next else {
            artworkTask?.cancel()
            artworkTask = nil
            artworkKey = nil
            artwork = nil
            artworkTint = nil
            return
        }
        let key = next.trackKey
        guard key != artworkKey else { return }
        artworkTask?.cancel()
        artworkKey = key
        artwork = nil
        artworkTint = nil
        let session = activeArtworkSession()
        artworkTask = Task { [weak self] in
            let loaded = await Self.fetchArtwork(for: next, session: session)
            guard !Task.isCancelled, let self, self.isRunning, self.artworkKey == key else { return }
            self.artwork = loaded.data.flatMap(NSImage.init(data:))
            self.artworkTint = loaded.tint
        }
    }

    private func activeArtworkSession() -> URLSession {
        if let artworkSession { return artworkSession }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 8
        let created = URLSession(configuration: config)
        artworkSession = created
        return created
    }

    /// Runs a lightweight progress resync only while playing or expanded; zero timers when idle.
    private func reconcilePolling() {
        let shouldPoll = isRunning && !runningPlayers.isEmpty && (isExpanded || track?.isPlaying == true)
        guard shouldPoll else {
            pollTask?.cancel()
            pollTask = nil
            return
        }
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, self.isRunning else { break }
                self.scheduleRefresh(allowPrompt: false)
            }
        }
    }

    private struct QueryResult: Sendable {
        let track: NotchNowPlayingTrack?
        let unauthorizedPlayer: NotchMediaPlayer?
    }

    @concurrent
    private static func queryPlayers(
        _ players: [NotchMediaPlayer],
        allowPrompt: Bool
    ) async -> QueryResult {
        var found: [NotchNowPlayingTrack] = []
        var unauthorized: NotchMediaPlayer?
        for player in players {
            guard !Task.isCancelled else { break }
            if !allowPrompt, !isAuthorized(player) {
                if unauthorized == nil { unauthorized = player }
                continue
            }
            switch executeStringSync(NotchNowPlayingScript.statusScript(for: player)) {
            case .success(let output):
                if let parsed = NotchNowPlayingScript.parseStatus(
                    output, player: player, capturedAt: .now)
                {
                    found.append(parsed)
                }
            case .failure(.denied):
                if unauthorized == nil { unauthorized = player }
            case .failure(.failed):
                continue
            }
        }
        return QueryResult(
            track: NotchNowPlayingScript.preferredTrack(from: found),
            unauthorizedPlayer: found.isEmpty ? unauthorized : nil)
    }

    private struct ArtworkPayload: Sendable {
        let data: Data?
        let tint: NotchArtworkTint?
    }

    @concurrent
    private static func fetchArtwork(
        for track: NotchNowPlayingTrack,
        session: URLSession
    ) async -> ArtworkPayload {
        let data = await fetchArtworkData(for: track, session: session)
        let tint = data.flatMap(extractAccentTint(from:))
        return ArtworkPayload(data: data, tint: tint)
    }

    @concurrent
    private static func fetchArtworkData(
        for track: NotchNowPlayingTrack,
        session: URLSession
    ) async -> Data? {
        switch track.player {
        case .music:
            return executeRawDataSync(NotchNowPlayingScript.musicArtworkScript())
        case .spotify:
            guard let urlString = track.artworkURL, let url = URL(string: urlString),
                url.scheme == "https" || url.scheme == "http"
            else { return nil }
            guard let (data, response) = try? await session.data(from: url),
                let http = response as? HTTPURLResponse,
                (200..<300).contains(http.statusCode),
                data.count <= 4 * 1024 * 1024
            else { return nil }
            return data
        }
    }

    /// Downsamples artwork to 16×16 off-main and returns a saturation-weighted luminous accent.
    private nonisolated static func extractAccentTint(from data: Data) -> NotchArtworkTint? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var weightedR = 0.0
        var weightedG = 0.0
        var weightedB = 0.0
        var totalWeight = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255.0
            guard alpha > 0.2 else { continue }
            let r = Double(pixels[index]) / 255.0
            let g = Double(pixels[index + 1]) / 255.0
            let b = Double(pixels[index + 2]) / 255.0
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let sat = maxC > 0 ? (maxC - minC) / maxC : 0
            // Favor saturated mid-bright hues so dark bezels still catch an ambient glow.
            let weight = (0.15 + sat * sat * 2.4) * (0.25 + maxC * 0.75) * alpha
            weightedR += r * weight
            weightedG += g * weight
            weightedB += b * weight
            totalWeight += weight
        }
        guard totalWeight > 0 else { return nil }
        var r = weightedR / totalWeight
        var g = weightedG / totalWeight
        var b = weightedB / totalWeight
        let peak = max(r, max(g, b))
        if peak > 0.02, peak < 0.78 {
            let boost = 0.78 / peak
            r = min(1, r * boost)
            g = min(1, g * boost)
            b = min(1, b * boost)
        }
        return NotchArtworkTint(red: r, green: g, blue: b)
    }

    @concurrent
    private static func executeString(_ source: String) async -> Result<String, ScriptError> {
        executeStringSync(source)
    }

    private enum ScriptError: Error {
        case denied
        case failed
    }

    private nonisolated static func isAuthorized(_ player: NotchMediaPlayer) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: player.bundleID)
        guard let address = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false)
            == noErr
    }

    private nonisolated static func executeStringSync(
        _ source: String
    ) -> Result<String, ScriptError> {
        guard let script = NSAppleScript(source: source) else { return .failure(.failed) }
        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)
        guard let errorInfo else {
            return .success(descriptor.stringValue ?? "")
        }
        let code = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
        if code == automationDeniedError { return .failure(.denied) }
        let message = errorInfo[NSAppleScript.errorMessage] as? String ?? ""
        logger.debug("Now Playing script error (\(code)): \(message, privacy: .public)")
        return .failure(.failed)
    }

    private nonisolated static func executeRawDataSync(_ source: String) -> Data? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)
        guard errorInfo == nil else { return nil }
        let data = descriptor.data
        return data.isEmpty ? nil : data
    }
}
