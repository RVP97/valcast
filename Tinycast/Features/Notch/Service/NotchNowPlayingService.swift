import AppKit
import OSLog

/// Reads and controls Music and Spotify via AppleScript; zero timers when closed and idle.
@MainActor
@Observable
final class NotchNowPlayingService {
    private(set) var track: NotchNowPlayingTrack?
    private(set) var artwork: NSImage?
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
        subsystem: "com.tinycast", category: "NotchNowPlaying")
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
            let token = distributed.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in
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
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] note in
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
            return
        }
        let key = next.trackKey
        guard key != artworkKey else { return }
        artworkTask?.cancel()
        artworkKey = key
        artwork = nil
        let session = activeArtworkSession()
        artworkTask = Task { [weak self] in
            let data = await Self.fetchArtworkData(for: next, session: session)
            guard !Task.isCancelled, let self, self.isRunning, self.artworkKey == key else { return }
            self.artwork = data.flatMap(NSImage.init(data:))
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
