import AppKit
@preconcurrency import ApplicationServices
import CoreGraphics
import ImageIO
import OSLog

/// Dominant vibrant accent sampled from the active album artwork for ambient glow and visualizer tint.
struct NotchArtworkTint: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
}

/// Reads and controls Music, Spotify, browsers (YouTube/web media), and active audio apps; zero timers when idle.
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
    @ObservationIgnored private let audioMonitor = NotchAudioProcessMonitor()
    @ObservationIgnored private var activeAudioProcesses: [NotchAudioProcessMonitor.ActiveProcess] = []
    @ObservationIgnored private var lastExternalTrack: NotchNowPlayingTrack?
    @ObservationIgnored private var lastExternalPausedAt: Date?
    @ObservationIgnored private var browserJSSupported: Set<String> = []
    @ObservationIgnored private var oEmbedCache: [String: NotchBrowserMedia.YouTubeOEmbed] = [:]
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var artworkKey: String?
    @ObservationIgnored private var refreshGeneration = 0

    /// Private ephemeral session so Spotify, YouTube oEmbed, and thumbnails never write a disk cache.
    @ObservationIgnored private var artworkSession: URLSession?

    private nonisolated static let logger = Logger(
        subsystem: "com.rovapin.valcast", category: "NotchNowPlaying")
    private nonisolated static let automationDeniedError = -1743
    private nonisolated static let pausedExternalLifetime: TimeInterval = 180
    private nonisolated static let nxKeyPlay: Int32 = 16
    private nonisolated static let nxKeyNext: Int32 = 17
    private nonisolated static let nxKeyPrevious: Int32 = 18

    isolated deinit {
        stop()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        installObservers()
        audioMonitor.onChange = { [weak self] processes in
            guard let self, self.isRunning else { return }
            self.activeAudioProcesses = processes
            self.scheduleRefresh(allowPrompt: false)
            self.reconcilePolling()
            if !processes.isEmpty {
                self.scheduleAudioSettleRefresh()
            } else {
                self.settleTask?.cancel()
                self.settleTask = nil
            }
        }
        audioMonitor.start()
        activeAudioProcesses = audioMonitor.activeOutputProcesses()
        refreshRunningPlayers()
        scheduleRefresh(allowPrompt: false)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        isExpanded = false
        observers = []
        audioMonitor.onChange = nil
        audioMonitor.stop()
        activeAudioProcesses = []
        lastExternalTrack = nil
        lastExternalPausedAt = nil
        browserJSSupported = []
        oEmbedCache = [:]
        pollTask?.cancel()
        pollTask = nil
        settleTask?.cancel()
        settleTask = nil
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
            activeAudioProcesses = audioMonitor.activeOutputProcesses()
            scheduleRefresh(allowPrompt: false)
        }
        reconcilePolling()
    }

    func requestAutomation(for player: NotchMediaPlayer) {
        guard isRunning else { return }
        scheduleRefresh(allowPrompt: true, targetPlayer: player)
    }

    func togglePlayPause() {
        if let current = track {
            switch current.source {
            case .music:
                runControl(NotchNowPlayingScript.playPauseScript(for: .music))
            case .spotify:
                runControl(NotchNowPlayingScript.playPauseScript(for: .spotify))
            case .browserTab(let tab):
                optimisticallyTogglePlayState(current)
                runBrowserControl(tab: tab, action: .playPause, mediaKey: Self.nxKeyPlay)
            case .app:
                optimisticallyTogglePlayState(current)
                postMediaKey(Self.nxKeyPlay)
            }
            return
        }
        if let player = runningPlayers.first {
            runControl(NotchNowPlayingScript.playPauseScript(for: player))
        }
    }

    func nextTrack() {
        if let current = track {
            switch current.source {
            case .music:
                runControl(NotchNowPlayingScript.nextTrackScript(for: .music))
            case .spotify:
                runControl(NotchNowPlayingScript.nextTrackScript(for: .spotify))
            case .browserTab(let tab):
                runBrowserControl(tab: tab, action: .next, mediaKey: Self.nxKeyNext)
            case .app:
                postMediaKey(Self.nxKeyNext)
            }
            return
        }
        if let player = runningPlayers.first {
            runControl(NotchNowPlayingScript.nextTrackScript(for: player))
        }
    }

    func previousTrack() {
        if let current = track {
            switch current.source {
            case .music:
                runControl(NotchNowPlayingScript.previousTrackScript(for: .music))
            case .spotify:
                runControl(NotchNowPlayingScript.previousTrackScript(for: .spotify))
            case .browserTab(let tab):
                runBrowserControl(tab: tab, action: .previous, mediaKey: Self.nxKeyPrevious)
            case .app:
                postMediaKey(Self.nxKeyPrevious)
            }
            return
        }
        if let player = runningPlayers.first {
            runControl(NotchNowPlayingScript.previousTrackScript(for: player))
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let current = track, current.canSeek else { return }
        let clamped = current.duration > 0 ? min(current.duration, max(0, seconds)) : max(0, seconds)
        // Optimistically update position so scrubbing feels instantaneous.
        track = NotchNowPlayingTrack(
            source: current.source, title: current.title, artist: current.artist,
            album: current.album, duration: current.duration, position: clamped,
            isPlaying: current.isPlaying, artworkURL: current.artworkURL, capturedAt: .now,
            canSeek: current.canSeek)
        switch current.source {
        case .music:
            runControl(NotchNowPlayingScript.seekScript(for: .music, seconds: clamped))
        case .spotify:
            runControl(NotchNowPlayingScript.seekScript(for: .spotify, seconds: clamped))
        case .browserTab(let tab):
            runBrowserControl(tab: tab, action: .seek(clamped), mediaKey: nil)
        case .app:
            break
        }
    }

    func openActiveSource() {
        guard let source = track?.source else { return }
        if case .browserTab(let tab) = source, tab.tabIndex > 0, !tab.windowID.isEmpty,
            let browser = BrowserApp.with(bundleID: tab.browserBundleID)
        {
            let location = BrowserItem.TabLocation(
                windowID: tab.windowID, tabIndex: tab.tabIndex, isActive: true)
            let script = BrowserTabScript.activation(browser, location: location)
            Task {
                _ = await BrowserTabAccess.perform(script)
            }
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleID)
        else { return }
        NSWorkspace.shared.openApplication(
            at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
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
                guard let bundleID else { return }
                let relevant =
                    NotchMediaPlayer.allCases.contains(where: { $0.bundleID == bundleID })
                    || BrowserApp.with(bundleID: bundleID) != nil
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let matchesExternal = self.lastExternalTrack?.source.bundleID == bundleID
                    guard relevant || matchesExternal else { return }
                    if name == NSWorkspace.didTerminateApplicationNotification, matchesExternal {
                        self.lastExternalTrack = nil
                        self.lastExternalPausedAt = nil
                    }
                    self.refreshRunningPlayers()
                    self.activeAudioProcesses = self.audioMonitor.activeOutputProcesses()
                    self.scheduleRefresh(allowPrompt: false)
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
        let activeProcesses = activeAudioProcesses
        let rememberedExternal = validRememberedExternalTrack()
        let cachedOEmbed = oEmbedCache
        let session = activeArtworkSession()

        guard !players.isEmpty || !activeProcesses.isEmpty || rememberedExternal != nil else {
            needsAutomation = nil
            applyTrack(nil)
            return
        }

        refreshTask?.cancel()
        refreshGeneration += 1
        let generation = refreshGeneration
        refreshTask = Task { [weak self] in
            let result = await Self.querySources(
                players: players,
                activeProcesses: activeProcesses,
                rememberedExternal: rememberedExternal,
                cachedOEmbed: cachedOEmbed,
                session: session,
                allowPrompt: allowPrompt)
            guard !Task.isCancelled, let self, self.isRunning, self.refreshGeneration == generation
            else { return }
            for (videoID, meta) in result.fetchedOEmbed {
                self.oEmbedCache[videoID] = meta
            }
            if let jsBrowser = result.jsVerifiedBrowser {
                self.browserJSSupported.insert(jsBrowser)
            }
            if let resolved = result.track, resolved.player == nil {
                self.lastExternalTrack = resolved
                self.lastExternalPausedAt = resolved.isPlaying ? nil : (self.lastExternalPausedAt ?? .now)
            } else if result.track == nil {
                self.lastExternalTrack = nil
                self.lastExternalPausedAt = nil
            }
            self.needsAutomation = result.unauthorizedPlayer
            self.applyTrack(result.track)
        }
    }

    private func validRememberedExternalTrack() -> NotchNowPlayingTrack? {
        guard let remembered = lastExternalTrack else { return nil }
        let bundleID = remembered.source.bundleID
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            lastExternalTrack = nil
            lastExternalPausedAt = nil
            return nil
        }
        if let pausedAt = lastExternalPausedAt,
            Date.now.timeIntervalSince(pausedAt) > Self.pausedExternalLifetime
        {
            lastExternalTrack = nil
            lastExternalPausedAt = nil
            return nil
        }
        return remembered
    }

    private func optimisticallyTogglePlayState(_ current: NotchNowPlayingTrack) {
        let nextPlaying = !current.isPlaying
        let updated = NotchNowPlayingTrack(
            source: current.source, title: current.title, artist: current.artist,
            album: current.album, duration: current.duration,
            position: current.interpolatedPosition(at: .now),
            isPlaying: nextPlaying, artworkURL: current.artworkURL, capturedAt: .now,
            canSeek: current.canSeek)
        lastExternalTrack = updated
        lastExternalPausedAt = nextPlaying ? nil : .now
        applyTrack(updated)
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

    private func runBrowserControl(
        tab: NotchBrowserTabRef,
        action: NotchBrowserMedia.ControlAction,
        mediaKey: Int32?
    ) {
        guard isRunning else { return }
        let tryJS =
            tab.tabIndex > 0 && !tab.windowID.isEmpty
            && (browserJSSupported.contains(tab.browserBundleID) || mediaKey == nil)
        Task { [weak self] in
            var handledByJS = false
            if tryJS, let browser = BrowserApp.with(bundleID: tab.browserBundleID) {
                let expr = NotchBrowserMedia.jsControlExpression(for: action)
                if let output = await Self.executeBrowserJS(
                    browser: browser, windowID: tab.windowID, tabIndex: tab.tabIndex, expression: expr),
                    output == "ok"
                {
                    handledByJS = true
                }
            }
            if !handledByJS, let mediaKey {
                await MainActor.run { [weak self] in
                    self?.postMediaKey(mediaKey)
                }
            }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.activeAudioProcesses = self.audioMonitor.activeOutputProcesses()
            self.scheduleRefresh(allowPrompt: false)
        }
    }

    private func postMediaKey(_ key: Int32) {
        // Mirrors macOS keyboard media keys (0xA down, 0xB up) so Chrome/Safari/VLC respond in background.
        for state in [0xA, 0xB] {
            let data1 = Int((key << 16) | (Int32(state) << 8))
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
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
            if let data = loaded.data, let image = NSImage(data: data) {
                self.artwork = image
                self.artworkTint = loaded.tint
            } else {
                let fallback = self.appIconFallback(for: next.source)
                self.artwork = fallback.image
                self.artworkTint = fallback.tint
            }
        }
    }

    private func appIconFallback(
        for source: NotchMediaSource
    ) -> (image: NSImage?, tint: NotchArtworkTint?) {
        guard source.musicPlayer == nil else { return (nil, nil) }
        let icon: NSImage? =
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleID) {
                NSWorkspace.shared.icon(forFile: url.path)
            } else {
                NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleID).first?.icon
            }
        guard let icon else { return (nil, nil) }
        let tiff = icon.tiffRepresentation
        let tint = tiff.flatMap(Self.extractAccentTint(from:))
        return (icon, tint)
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

    /// Chromium debounces its tab speaker indicator ~300ms after CoreAudio starts; re-check once settled.
    private func scheduleAudioSettleRefresh() {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.activeAudioProcesses = self.audioMonitor.activeOutputProcesses()
            self.scheduleRefresh(allowPrompt: false)
        }
    }

    /// Runs a lightweight progress/tab resync while playing, outputting audio, or expanded; zero timers when idle.
    private func reconcilePolling() {
        let hasSources = !runningPlayers.isEmpty || !activeAudioProcesses.isEmpty || lastExternalTrack != nil
        let shouldPoll =
            isRunning && hasSources
            && (isExpanded || track?.isPlaying == true || !activeAudioProcesses.isEmpty)
        guard shouldPoll else {
            pollTask?.cancel()
            pollTask = nil
            return
        }
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled, let self, self.isRunning else { break }
                self.activeAudioProcesses = self.audioMonitor.activeOutputProcesses()
                self.scheduleRefresh(allowPrompt: false)
            }
        }
    }

    private struct QueryResult: Sendable {
        let track: NotchNowPlayingTrack?
        let unauthorizedPlayer: NotchMediaPlayer?
        let fetchedOEmbed: [String: NotchBrowserMedia.YouTubeOEmbed]
        let jsVerifiedBrowser: String?
    }

    @concurrent
    private static func querySources(
        players: [NotchMediaPlayer],
        activeProcesses: [NotchAudioProcessMonitor.ActiveProcess],
        rememberedExternal: NotchNowPlayingTrack?,
        cachedOEmbed: [String: NotchBrowserMedia.YouTubeOEmbed],
        session: URLSession,
        allowPrompt: Bool
    ) async -> QueryResult {
        var foundMusicTracks: [NotchNowPlayingTrack] = []
        var unauthorized: NotchMediaPlayer?

        for player in players {
            guard !Task.isCancelled else { break }
            if !allowPrompt, !isAuthorized(bundleID: player.bundleID) {
                if unauthorized == nil { unauthorized = player }
                continue
            }
            switch executeStringSync(NotchNowPlayingScript.statusScript(for: player)) {
            case .success(let output):
                if let parsed = NotchNowPlayingScript.parseStatus(
                    output, player: player, capturedAt: .now)
                {
                    foundMusicTracks.append(parsed)
                }
            case .failure(.denied):
                if unauthorized == nil { unauthorized = player }
            case .failure(.failed):
                continue
            }
        }

        if let playingDedicated = foundMusicTracks.first(where: \.isPlaying) {
            return QueryResult(
                track: playingDedicated, unauthorizedPlayer: nil, fetchedOEmbed: [:],
                jsVerifiedBrowser: nil)
        }

        var fetchedOEmbed: [String: NotchBrowserMedia.YouTubeOEmbed] = [:]
        var jsVerifiedBrowser: String?

        let externalActive = activeProcesses.filter { proc in
            !NotchMediaPlayer.allCases.contains(where: { $0.bundleID == proc.bundleID })
        }

        for proc in externalActive {
            guard !Task.isCancelled else { break }
            if NotchBrowserMedia.isBrowserBundleID(proc.bundleID) {
                let resolved = await queryBrowserProcess(
                    proc, cachedOEmbed: cachedOEmbed, session: session)
                if let oEmbedPair = resolved.oEmbed {
                    fetchedOEmbed[oEmbedPair.0] = oEmbedPair.1
                }
                if resolved.usedJS { jsVerifiedBrowser = proc.bundleID }
                if let browserTrack = resolved.track {
                    return QueryResult(
                        track: browserTrack, unauthorizedPlayer: nil, fetchedOEmbed: fetchedOEmbed,
                        jsVerifiedBrowser: jsVerifiedBrowser)
                }
                // Never fall back to a browser's random frontmost window (e.g. Gmail/ChatGPT).
                continue
            }
            if let genericTrack = buildGenericAppTrack(proc, isPlaying: true) {
                return QueryResult(
                    track: genericTrack, unauthorizedPlayer: nil, fetchedOEmbed: fetchedOEmbed,
                    jsVerifiedBrowser: jsVerifiedBrowser)
            }
        }

        if let pausedDedicated = foundMusicTracks.first {
            return QueryResult(
                track: pausedDedicated, unauthorizedPlayer: nil, fetchedOEmbed: fetchedOEmbed,
                jsVerifiedBrowser: jsVerifiedBrowser)
        }

        if let remembered = rememberedExternal {
            if case .browserTab(let tab) = remembered.source,
                let browser = BrowserApp.with(bundleID: tab.browserBundleID)
            {
                let refreshed = await refreshRememberedBrowserTab(
                    browser: browser, tab: tab, previous: remembered, cachedOEmbed: cachedOEmbed,
                    session: session)
                if let oEmbedPair = refreshed.oEmbed {
                    fetchedOEmbed[oEmbedPair.0] = oEmbedPair.1
                }
                if refreshed.usedJS { jsVerifiedBrowser = browser.bundleID }
                return QueryResult(
                    track: refreshed.track, unauthorizedPlayer: nil, fetchedOEmbed: fetchedOEmbed,
                    jsVerifiedBrowser: jsVerifiedBrowser)
            }
            let pausedTrack = NotchNowPlayingTrack(
                source: remembered.source, title: remembered.title, artist: remembered.artist,
                album: remembered.album, duration: remembered.duration,
                position: remembered.position, isPlaying: false, artworkURL: remembered.artworkURL,
                capturedAt: .now, canSeek: remembered.canSeek)
            return QueryResult(
                track: pausedTrack, unauthorizedPlayer: nil, fetchedOEmbed: fetchedOEmbed,
                jsVerifiedBrowser: jsVerifiedBrowser)
        }

        return QueryResult(
            track: nil,
            unauthorizedPlayer: foundMusicTracks.isEmpty ? unauthorized : nil,
            fetchedOEmbed: fetchedOEmbed,
            jsVerifiedBrowser: jsVerifiedBrowser)
    }

    private struct BrowserQueryOutcome: Sendable {
        let track: NotchNowPlayingTrack?
        let oEmbed: (String, NotchBrowserMedia.YouTubeOEmbed)?
        let usedJS: Bool
    }

    private struct AXTabSnapshot: Sendable {
        let cleanTitle: String
        let isAudible: Bool
        let siteName: String?
    }

    @concurrent
    private static func queryBrowserProcess(
        _ proc: NotchAudioProcessMonitor.ActiveProcess,
        cachedOEmbed: [String: NotchBrowserMedia.YouTubeOEmbed],
        session: URLSession
    ) async -> BrowserQueryOutcome {
        let axTabs = readBrowserAXTabs(forPID: proc.pid)
        let audibleAXTab = axTabs.first(where: \.isAudible)

        // Chromium holds CoreAudio output open ~15s after pause; AX tab strip reflects pause instantly.
        if !axTabs.isEmpty, audibleAXTab == nil {
            return BrowserQueryOutcome(track: nil, oEmbed: nil, usedJS: false)
        }

        if let browser = BrowserApp.with(bundleID: proc.bundleID) {
            let listing = await BrowserTabAccess.listAuthorized([browser])
            let candidates = tabCandidates(from: listing.items)
            if let best = NotchBrowserMedia.selectBestTab(
                candidates, matchingAudibleTitle: audibleAXTab?.cleanTitle)
            {
                return await resolveBrowserCandidate(
                    best, browser: browser, isPlaying: true, cachedOEmbed: cachedOEmbed,
                    session: session)
            }
        }

        // Without browser Automation permission, still show the exact audible tab from AX (never the active non-media tab).
        guard let audibleAXTab, !audibleAXTab.cleanTitle.isEmpty else {
            return BrowserQueryOutcome(track: nil, oEmbed: nil, usedJS: false)
        }
        let ref = NotchBrowserTabRef(
            browserBundleID: proc.bundleID,
            browserName: proc.appName,
            windowID: "",
            tabIndex: 0,
            pageURL: "",
            siteName: audibleAXTab.siteName)
        let track = NotchNowPlayingTrack(
            source: .browserTab(ref),
            title: audibleAXTab.cleanTitle,
            artist: audibleAXTab.siteName ?? proc.appName,
            album: "",
            duration: 0,
            position: 0,
            isPlaying: true,
            artworkURL: nil,
            capturedAt: .now,
            canSeek: false)
        return BrowserQueryOutcome(track: track, oEmbed: nil, usedJS: false)
    }

    @concurrent
    private static func refreshRememberedBrowserTab(
        browser: BrowserApp,
        tab: NotchBrowserTabRef,
        previous: NotchNowPlayingTrack,
        cachedOEmbed: [String: NotchBrowserMedia.YouTubeOEmbed],
        session: URLSession
    ) async -> BrowserQueryOutcome {
        let listing = await BrowserTabAccess.listAuthorized([browser])
        let candidates = tabCandidates(from: listing.items)
        if candidates.isEmpty, !isAuthorized(bundleID: browser.bundleID) {
            if let pid = NSRunningApplication.runningApplications(
                withBundleIdentifier: browser.bundleID).first?.processIdentifier
            {
                let axTabs = readBrowserAXTabs(forPID: pid)
                if !axTabs.isEmpty {
                    guard let match = axTabs.first(where: {
                        $0.cleanTitle.localizedCaseInsensitiveCompare(previous.title) == .orderedSame
                    }) else {
                        return BrowserQueryOutcome(track: nil, oEmbed: nil, usedJS: false)
                    }
                    let updated = NotchNowPlayingTrack(
                        source: previous.source, title: previous.title, artist: previous.artist,
                        album: previous.album, duration: previous.duration, position: previous.position,
                        isPlaying: match.isAudible, artworkURL: previous.artworkURL, capturedAt: .now,
                        canSeek: previous.canSeek)
                    return BrowserQueryOutcome(track: updated, oEmbed: nil, usedJS: false)
                }
            }
            let paused = NotchNowPlayingTrack(
                source: previous.source, title: previous.title, artist: previous.artist,
                album: previous.album, duration: previous.duration, position: previous.position,
                isPlaying: false, artworkURL: previous.artworkURL, capturedAt: .now,
                canSeek: previous.canSeek)
            return BrowserQueryOutcome(track: paused, oEmbed: nil, usedJS: false)
        }
        let matching =
            (!tab.pageURL.isEmpty ? candidates.first(where: { $0.url == tab.pageURL }) : nil)
            ?? (tab.tabIndex > 0
                ? candidates.first(where: { $0.windowID == tab.windowID && $0.tabIndex == tab.tabIndex })
                : nil)
            ?? candidates.first(where: {
                let site = NotchBrowserMedia.siteInfo(for: $0.url)?.name
                return NotchBrowserMedia.cleanTabTitle($0.title, siteName: site)
                    .localizedCaseInsensitiveCompare(previous.title) == .orderedSame
            })
        guard let matching else {
            return BrowserQueryOutcome(track: nil, oEmbed: nil, usedJS: false)
        }
        return await resolveBrowserCandidate(
            matching, browser: browser, isPlaying: false, cachedOEmbed: cachedOEmbed,
            session: session)
    }

    /// Reads Chrome/Chromium AXTabButton titles to pinpoint which tab is currently playing audio.
    private nonisolated static func readBrowserAXTabs(forPID pid: pid_t) -> [AXTabSnapshot] {
        guard AXIsProcessTrusted(), pid > 0 else { return [] }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.15)
        var winsRef: AnyObject?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &winsRef)
            == .success,
            let windows = winsRef as? [AXUIElement]
        else { return [] }

        var tabs: [AXTabSnapshot] = []
        for window in windows.prefix(4) {
            collectAXTabs(from: window, depth: 0, into: &tabs)
            if tabs.count >= 120 { break }
        }
        return tabs
    }

    private nonisolated static func collectAXTabs(
        from element: AXUIElement, depth: Int, into tabs: inout [AXTabSnapshot]
    ) {
        guard depth <= 9, tabs.count < 120 else { return }
        var subroleRef: AnyObject?
        if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef)
            == .success,
            (subroleRef as? String) == "AXTabButton"
        {
            var titleRef: AnyObject?
            var descRef: AnyObject?
            _ = AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef)
            _ = AXUIElementCopyAttributeValue(element, kAXDescriptionAttribute as CFString, &descRef)
            let raw = (descRef as? String) ?? (titleRef as? String) ?? ""
            if !raw.isEmpty {
                let parsed = NotchBrowserMedia.parseAXTabTitle(raw)
                tabs.append(
                    AXTabSnapshot(
                        cleanTitle: parsed.cleanTitle,
                        isAudible: parsed.isAudible,
                        siteName: parsed.siteName))
            }
            return
        }
        var childrenRef: AnyObject?
        guard
            AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
                == .success,
            let children = childrenRef as? [AXUIElement]
        else { return }
        for child in children.prefix(80) {
            collectAXTabs(from: child, depth: depth + 1, into: &tabs)
            if tabs.count >= 120 { break }
        }
    }

    @concurrent
    private static func resolveBrowserCandidate(
        _ candidate: NotchBrowserMedia.TabCandidate,
        browser: BrowserApp,
        isPlaying: Bool,
        cachedOEmbed: [String: NotchBrowserMedia.YouTubeOEmbed],
        session: URLSession
    ) async -> BrowserQueryOutcome {
        let site = NotchBrowserMedia.siteInfo(for: candidate.url)
        let ref = NotchBrowserTabRef(
            browserBundleID: browser.bundleID,
            browserName: browser.name,
            windowID: candidate.windowID,
            tabIndex: candidate.tabIndex,
            pageURL: candidate.url,
            siteName: site?.name)

        if let jsRaw = await executeBrowserJS(
            browser: browser, windowID: candidate.windowID, tabIndex: candidate.tabIndex,
            expression: NotchBrowserMedia.jsInspectExpression),
            let parsed = NotchBrowserMedia.parseJSStatus(jsRaw, tab: ref, capturedAt: .now)
        {
            return BrowserQueryOutcome(track: parsed, oEmbed: nil, usedJS: true)
        }

        var oEmbed: NotchBrowserMedia.YouTubeOEmbed?
        var fetchedPair: (String, NotchBrowserMedia.YouTubeOEmbed)?
        if let videoID = NotchBrowserMedia.youtubeVideoID(from: candidate.url) {
            if let existing = cachedOEmbed[videoID] {
                oEmbed = existing
            } else if let fetched = await fetchYouTubeOEmbed(videoID: videoID, session: session) {
                oEmbed = fetched
                fetchedPair = (videoID, fetched)
            }
        }

        let track = NotchBrowserMedia.trackFromTab(
            candidate,
            browserBundleID: browser.bundleID,
            browserName: browser.name,
            isPlaying: isPlaying,
            oEmbed: oEmbed,
            capturedAt: .now)
        return BrowserQueryOutcome(track: track, oEmbed: fetchedPair, usedJS: false)
    }

    private nonisolated static func tabCandidates(
        from items: [BrowserItem]
    ) -> [NotchBrowserMedia.TabCandidate] {
        var windowOrder: [String: Int] = [:]
        var result: [NotchBrowserMedia.TabCandidate] = []
        for item in items {
            guard let location = item.tabLocation else { continue }
            let windowIndex: Int
            if let existing = windowOrder[location.windowID] {
                windowIndex = existing
            } else {
                windowIndex = windowOrder.count
                windowOrder[location.windowID] = windowIndex
            }
            result.append(
                NotchBrowserMedia.TabCandidate(
                    windowID: location.windowID,
                    windowIndex: windowIndex,
                    tabIndex: location.tabIndex,
                    isActive: location.isActive,
                    title: item.title,
                    url: item.url))
        }
        return result
    }

    private nonisolated static func buildGenericAppTrack(
        _ proc: NotchAudioProcessMonitor.ActiveProcess,
        isPlaying: Bool
    ) -> NotchNowPlayingTrack? {
        let windowTitle = frontWindowTitle(forPID: proc.pid)
        let cleaned = windowTitle.map {
            NotchBrowserMedia.cleanWindowTitle($0, appName: proc.appName)
        } ?? ""
        let title = cleaned.isEmpty ? proc.appName : cleaned
        let artist = cleaned.isEmpty ? String(localized: "Playing Audio") : proc.appName
        return NotchNowPlayingTrack(
            source: .app(bundleID: proc.bundleID, name: proc.appName),
            title: title,
            artist: artist,
            album: "",
            duration: 0,
            position: 0,
            isPlaying: isPlaying,
            artworkURL: nil,
            capturedAt: .now,
            canSeek: false)
    }

    private nonisolated static func frontWindowTitle(forPID pid: pid_t) -> String? {
        guard
            let list = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        for entry in list {
            guard (entry[kCGWindowOwnerPID as String] as? pid_t) == pid,
                (entry[kCGWindowLayer as String] as? Int ?? -1) == 0,
                let name = entry[kCGWindowName as String] as? String
            else { continue }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    @concurrent
    private static func fetchYouTubeOEmbed(
        videoID: String,
        session: URLSession
    ) async -> NotchBrowserMedia.YouTubeOEmbed? {
        guard let url = NotchBrowserMedia.youtubeOEmbedURL(videoID: videoID) else { return nil }
        guard let (data, response) = try? await session.data(from: url),
            let http = response as? HTTPURLResponse,
            (200..<300).contains(http.statusCode),
            data.count <= 256 * 1024
        else { return nil }
        return NotchBrowserMedia.parseYouTubeOEmbed(data)
    }

    @concurrent
    private static func executeBrowserJS(
        browser: BrowserApp,
        windowID: String,
        tabIndex: Int,
        expression: String
    ) async -> String? {
        let escapedJS = expression
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        let windowRef = BrowserTabScript.windowReference(windowID)
        let command: String =
            switch browser.scriptDialect {
            case .webKit:
                "do JavaScript \"\(escapedJS)\" in tab \(tabIndex) of \(windowRef)"
            case .chromium, .arc:
                "execute tab \(tabIndex) of \(windowRef) javascript \"\(escapedJS)\""
            }
        let script = """
            if application id "\(browser.bundleID)" is running then
                tell application id "\(browser.bundleID)"
                    return \(command)
                end tell
            end if
            """
        guard case .success(let output) = executeStringSync(script) else { return nil }
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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
        switch track.source {
        case .music:
            return executeRawDataSync(NotchNowPlayingScript.musicArtworkScript())
        case .spotify, .browserTab:
            guard let urlString = track.artworkURL, let url = URL(string: urlString),
                url.scheme == "https" || url.scheme == "http"
            else { return nil }
            guard let (data, response) = try? await session.data(from: url),
                let http = response as? HTTPURLResponse,
                (200..<300).contains(http.statusCode),
                data.count <= 4 * 1024 * 1024
            else { return nil }
            return data
        case .app:
            return nil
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

    private nonisolated static func isAuthorized(bundleID: String) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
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
