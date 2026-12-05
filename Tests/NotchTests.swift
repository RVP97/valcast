import CoreGraphics
import Foundation

@main
@MainActor
struct NotchTests {
    static var failures = 0

    static func main() {
        testGeometryHardwareNotch()
        testGeometryNonNotchDisplays()
        testScreenSelection()
        testActivityPriorityAndQueueing()
        testNowPlayingParsingAndInterpolation()
        testBrowserAndAudioMediaParsing()
        testBatteryParsingAndTransitions()

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: - Geometry

    private static func testGeometryHardwareNotch() {
        let macBook = NotchScreenMetrics(
            displayID: 1,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            auxiliaryTopLeftWidth: 660,
            auxiliaryTopRightWidth: 660,
            menuBarHeight: 37,
            isBuiltIn: true,
            isMain: true)

        check("hardware notch uses attached silhouette",
            NotchGeometry.silhouette(for: macBook, nonNotchStyle: .hidden) == .attachedNotch)

        let size = NotchGeometry.hardwareNotchSize(for: macBook)
        // 1512 - 660 - 660 = 192, plus 4pt bevel cushion = 196.
        check("hardware notch width derived from auxiliary areas", size.width == 196)
        check("hardware notch height matches safeAreaTop", size.height == 32)

        let closed = NotchGeometry.closedFrame(on: macBook, nonNotchStyle: .pill)
        check("closed notch sits flush against top of display", closed.maxY == macBook.frame.maxY)
        check("closed notch is horizontally centred", abs(closed.midX - macBook.frame.midX) <= 1)

        let peeking = NotchGeometry.closedFrame(
            on: macBook, nonNotchStyle: .pill, leadingWing: 50, trailingWing: 60)
        check("peeking wings widen closed frame symmetrically", peeking.width == size.width + 120)
        check("peeking frame stays centred", abs(peeking.midX - macBook.frame.midX) <= 1)
        check("peeking frame stays flush at top", peeking.maxY == macBook.frame.maxY)

        let expanded = NotchGeometry.expandedFrame(on: macBook, nonNotchStyle: .pill)
        check("expanded frame clears physical notch height",
            expanded.height == NotchGeometry.expandedHeight + (32 - 12))
        check("expanded frame sits flush at top on notch display", expanded.maxY == macBook.frame.maxY)

        let host = NotchGeometry.expandedHostFrame(on: macBook, nonNotchStyle: .pill)
        check("host frame encloses expanded frame", host.contains(expanded))

        let dragZone = NotchGeometry.dragActivationRect(on: macBook, nonNotchStyle: .pill)
        check("drag zone encloses closed frame", dragZone.contains(closed))
        check("drag zone extends below closed notch", dragZone.minY < closed.minY)

        let keepOpen = NotchGeometry.hoverKeepOpenRect(on: macBook, nonNotchStyle: .pill)
        check("hover keep-open rect pads expanded frame", keepOpen.contains(expanded))
    }

    private static func testGeometryNonNotchDisplays() {
        let external = NotchScreenMetrics(
            displayID: 2,
            frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            safeAreaTop: 0,
            auxiliaryTopLeftWidth: 0,
            auxiliaryTopRightWidth: 0,
            menuBarHeight: 24,
            isBuiltIn: false,
            isMain: false)

        check("non-notch pill silhouette",
            NotchGeometry.silhouette(for: external, nonNotchStyle: .pill) == .floatingPill)
        check("non-notch faux notch silhouette",
            NotchGeometry.silhouette(for: external, nonNotchStyle: .fauxNotch) == .attachedNotch)
        check("non-notch hidden silhouette returns nil",
            NotchGeometry.silhouette(for: external, nonNotchStyle: .hidden) == nil)

        let pillClosed = NotchGeometry.closedFrame(on: external, nonNotchStyle: .pill)
        check("pill sits inset below top edge",
            pillClosed.maxY == external.frame.maxY - NotchGeometry.pillTopInset)
        check("pill uses pill dimensions",
            pillClosed.width == NotchGeometry.pillWidth && pillClosed.height == NotchGeometry.pillHeight)

        let fauxClosed = NotchGeometry.closedFrame(on: external, nonNotchStyle: .fauxNotch)
        check("faux notch sits flush at top edge", fauxClosed.maxY == external.frame.maxY)
        check("faux notch adapts height to menu bar", fauxClosed.height == 24)

        let closedSafe = NotchGeometry.safeZoneRect(
            on: external, nonNotchStyle: .pill, expanded: false, isDraggingFiles: false)
        let dragSafe = NotchGeometry.safeZoneRect(
            on: external, nonNotchStyle: .pill, expanded: false, isDraggingFiles: true)
        let expandedSafe = NotchGeometry.safeZoneRect(
            on: external, nonNotchStyle: .pill, expanded: true, isDraggingFiles: false)
        check("closed safe zone pads notch horizontally", closedSafe.width > pillClosed.width)
        check("file drag safe zone matches drag activation rect",
            dragSafe == NotchGeometry.dragActivationRect(on: external, nonNotchStyle: .pill))
        check("expanded safe zone encloses hover keep-open rect",
            expandedSafe.contains(NotchGeometry.hoverKeepOpenRect(on: external, nonNotchStyle: .pill)))

        let externalClampY = NotchGeometry.dragTopBarrierClampY(for: external)
        check("non-notch barrier clamps below menu bar", externalClampY == 42)
        let macBookForBarrier = NotchScreenMetrics(
            displayID: 1, frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            safeAreaTop: 32, auxiliaryTopLeftWidth: 760, auxiliaryTopRightWidth: 760,
            menuBarHeight: 37, isBuiltIn: true, isMain: true)
        check("notch display barrier clears 37pt menu bar",
            NotchGeometry.dragTopBarrierClampY(for: macBookForBarrier) == 43)

        let barrier = NotchGeometry.DragTopBarrier(
            minX: 400, maxX: 1100, screenTopY: 0, clampY: externalClampY)
        check("top barrier clamps pointer at y=0 over notch",
            NotchGeometry.clampedDragLocation(CGPoint(x: 750, y: 0), barriers: [barrier])
                == CGPoint(x: 750, y: externalClampY))
        check("top barrier clamps pointer inside menu bar strip",
            NotchGeometry.clampedDragLocation(CGPoint(x: 750, y: 20), barriers: [barrier])
                == CGPoint(x: 750, y: externalClampY))
        check("top barrier ignores pointer below clamp line",
            NotchGeometry.clampedDragLocation(CGPoint(x: 750, y: externalClampY + 2), barriers: [barrier])
                == nil)
        check("top barrier ignores pointer outside notch horizontal band",
            NotchGeometry.clampedDragLocation(CGPoint(x: 100, y: 0), barriers: [barrier]) == nil)
    }

    private static func testScreenSelection() {
        let builtIn = NotchScreenMetrics(
            displayID: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32, auxiliaryTopLeftWidth: 660, auxiliaryTopRightWidth: 660,
            menuBarHeight: 37, isBuiltIn: true, isMain: false)
        let external = NotchScreenMetrics(
            displayID: 2, frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            safeAreaTop: 0, auxiliaryTopLeftWidth: 0, auxiliaryTopRightWidth: 0,
            menuBarHeight: 24, isBuiltIn: false, isMain: true)
        let screens = [builtIn, external]

        let builtInOnly = NotchGeometry.selectScreens(
            from: screens, mode: .builtIn, nonNotchStyle: .pill)
        check("built-in mode picks built-in screen", builtInOnly.map(\.displayID) == [1])

        let mainHidden = NotchGeometry.selectScreens(
            from: screens, mode: .main, nonNotchStyle: .hidden)
        check("main mode respects hidden on non-notch screen", mainHidden.isEmpty)

        let mainPill = NotchGeometry.selectScreens(
            from: screens, mode: .main, nonNotchStyle: .pill)
        check("main mode includes non-notch when pill enabled", mainPill.map(\.displayID) == [2])

        let allPill = NotchGeometry.selectScreens(
            from: screens, mode: .all, nonNotchStyle: .pill)
        check("all mode selects every eligible screen", allPill.map(\.displayID) == [1, 2])

        let allHidden = NotchGeometry.selectScreens(
            from: screens, mode: .all, nonNotchStyle: .hidden)
        check("all mode filters out non-notch when hidden", allHidden.map(\.displayID) == [1])
    }

    // MARK: - Activity Priority & Queueing

    private static func testActivityPriorityAndQueueing() {
        var queue = NotchActivityQueue()
        let filter = NotchActivityFilter()
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)

        let playing = NotchLiveActivity.nowPlaying(title: "Track", artist: "Artist", isPlaying: true)
        let timer = NotchLiveActivity.timer(
            id: UUID(), label: "Tea", endDate: t0.addingTimeInterval(120), duration: 120)
        let awake = NotchLiveActivity.keepAwake(end: nil)
        let charging = NotchLiveActivity.charging(percentage: 82, isCharged: false)

        check("idle when no activities",
            queue.presentation(liveActivities: [], isDraggingFiles: false, filter: filter, now: t0) == .idle)

        check("timer outranks now playing and keep awake",
            queue.presentation(
                liveActivities: [charging, awake, playing, timer],
                isDraggingFiles: false, filter: filter, now: t0) == .live(timer))

        var noTimers = filter
        noTimers.showsTimers = false
        check("disabling timer toggle promotes now playing",
            queue.presentation(
                liveActivities: [charging, awake, playing, timer],
                isDraggingFiles: false, filter: noTimers, now: t0) == .live(playing))

        check("file drag overrides live activities",
            queue.presentation(
                liveActivities: [timer], isDraggingFiles: true, filter: filter, now: t0) == .dragHint)

        // Volume HUD takes precedence over live activities, and rapid updates coalesce.
        let vol1 = NotchTransientHUD.volume(level: 0.4, isMuted: false)
        let vol2 = NotchTransientHUD.volume(level: 0.6, isMuted: false)
        queue.enqueue(vol1, now: t0, filter: filter)
        check("volume HUD appears",
            queue.presentation(liveActivities: [playing], isDraggingFiles: false, filter: filter, now: t0)
                == .transient(vol1))

        let tHalf = t0.addingTimeInterval(0.5)
        queue.enqueue(vol2, now: tHalf, filter: filter)
        check("rapid volume update replaces active volume HUD", queue.currentHUD?.hud == vol2)
        check("coalesced volume does not queue duplicate", queue.pendingHUDs.isEmpty)

        // Higher-priority timerFinished preempts volume; lower-priority volume queues behind timerFinished.
        let done = NotchTransientHUD.timerFinished(title: "Tea")
        queue.enqueue(done, now: tHalf, filter: filter)
        check("timer finished preempts volume", queue.currentHUD?.hud == done)

        queue.enqueue(vol1, now: tHalf.addingTimeInterval(0.5), filter: filter)
        check("volume queues while timer finished is active", queue.currentHUD?.hud == done)
        check("volume sits in pending queue", queue.pendingHUDs == [vol1])

        let afterDone = tHalf.addingTimeInterval(done.defaultDuration + 0.1)
        queue.expire(at: afterDone)
        check("pending volume promotes when timer finished expires", queue.currentHUD?.hud == vol1)

        var muteHUDFilter = filter
        muteHUDFilter.showsVolumeHUD = false
        queue.clear()
        queue.enqueue(vol1, now: t0, filter: muteHUDFilter)
        check("disabled HUD toggle drops notification", queue.currentHUD == nil)
    }

    // MARK: - Now Playing

    private static func testNowPlayingParsingAndInterpolation() {
        let sep = NotchNowPlayingScript.fieldSeparator
        let t0 = Date(timeIntervalSinceReferenceDate: 5000)

        let musicRaw = ["playing", "Nights", "Frank Ocean", "Blonde", "307.12", "42.5", ""].joined(separator: sep)
        let music = NotchNowPlayingScript.parseStatus(musicRaw, player: .music, capturedAt: t0)
        check("music track parsed", music != nil)
        check("music duration stays in seconds", music?.duration == 307.12)
        check("music position parsed", music?.position == 42.5)
        check("music playing flag parsed", music?.isPlaying == true)
        check("music artworkURL nil when empty", music?.artworkURL == nil)

        // Spotify reports duration in milliseconds and may use comma decimals in some locales.
        let spotifyRaw = [
            "paused", "Reckoner", "Radiohead", "In Rainbows", "290213", "100,5",
            "https://i.scdn.co/image/abc"
        ].joined(separator: sep)
        let spotify = NotchNowPlayingScript.parseStatus(spotifyRaw, player: .spotify, capturedAt: t0)
        check("spotify track parsed", spotify != nil)
        check("spotify duration converted from ms to seconds",
            abs((spotify?.duration ?? 0) - 290.213) < 0.001)
        check("spotify locale comma position parsed", spotify?.position == 100.5)
        check("spotify artwork URL preserved", spotify?.artworkURL == "https://i.scdn.co/image/abc")

        if let music, let spotify {
            check("playing advances interpolated position",
                abs(music.interpolatedPosition(at: t0.addingTimeInterval(10)) - 52.5) < 0.001)
            check("paused holds interpolated position",
                spotify.interpolatedPosition(at: t0.addingTimeInterval(60)) == 100.5)
            check("preferred track chooses playing over paused",
                NotchNowPlayingScript.preferredTrack(from: [spotify, music]) == music)
        }

        check("empty response returns nil",
            NotchNowPlayingScript.parseStatus("", player: .music, capturedAt: t0) == nil)
        check("stopped state returns nil",
            NotchNowPlayingScript.parseStatus(["stopped", "A", "B", "C", "10", "0"].joined(separator: sep),
                player: .music, capturedAt: t0) == nil)
        check("formatTime under hour", NotchNowPlayingTrack.formatTime(125) == "2:05")
        check("formatTime over hour", NotchNowPlayingTrack.formatTime(3661) == "1:01:01")
        check("seek script uses POSIX decimal",
            NotchNowPlayingScript.seekScript(for: .spotify, seconds: 12.5)
                == "tell application \"Spotify\" to set player position to 12.50")
    }

    private static func testBrowserAndAudioMediaParsing() {
        check("normalizes Chrome helper bundle ID",
            NotchBrowserMedia.normalizeAudioBundleID("com.google.Chrome.helper.renderer")
                == "com.google.Chrome")
        check("normalizes WebKit GPU to Safari",
            NotchBrowserMedia.normalizeAudioBundleID("com.apple.WebKit.GPU")
                == "com.apple.Safari")
        check("ignores system audio daemon",
            NotchBrowserMedia.normalizeAudioBundleID("com.apple.audio.DriverHelper") == nil)
        check("ignores Valcast itself",
            NotchBrowserMedia.normalizeAudioBundleID("com.rovapin.valcast") == nil)
        check("ignores non-media IDE and chat apps",
            NotchBrowserMedia.normalizeAudioBundleID("com.t3code.nightly") == nil
                && NotchBrowserMedia.normalizeAudioBundleID("ru.keepcoder.Telegram") == nil)
        check("allows VLC media player",
            NotchBrowserMedia.normalizeAudioBundleID("org.videolan.vlc") == "org.videolan.vlc")

        let audibleAX = NotchBrowserMedia.parseAXTabTitle(
            "(8) The BEST Phone of 2026. - YouTube - Audio playing")
        check("detects Chrome AX audible tab and strips suffix",
            audibleAX.isAudible && audibleAX.cleanTitle == "The BEST Phone of 2026."
                && audibleAX.siteName == "YouTube")
        let pausedAX = NotchBrowserMedia.parseAXTabTitle("(8) The BEST Phone of 2026. - YouTube")
        check("detects paused Chrome AX tab", !pausedAX.isAudible)
        check("ignores YouTube Studio dashboard URLs",
            NotchBrowserMedia.siteInfo(for: "https://studio.youtube.com/video/abc/edit") == nil)
        check("ignores non-media webpages when no audible tab matches",
            NotchBrowserMedia.selectBestTab([
                NotchBrowserMedia.TabCandidate(
                    windowID: "1", windowIndex: 0, tabIndex: 1, isActive: true,
                    title: "ChatGPT", url: "https://chatgpt.com/c/123")
            ]) == nil)

        check("extracts YouTube watch video ID",
            NotchBrowserMedia.youtubeVideoID(
                from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s") == "dQw4w9WgXcQ")
        check("extracts YouTube Music video ID",
            NotchBrowserMedia.youtubeVideoID(
                from: "https://music.youtube.com/watch?v=dQw4w9WgXcQ") == "dQw4w9WgXcQ")
        check("extracts YouTube Shorts video ID",
            NotchBrowserMedia.youtubeVideoID(
                from: "https://www.youtube.com/shorts/dQw4w9WgXcQ") == "dQw4w9WgXcQ")
        check("extracts youtu.be video ID",
            NotchBrowserMedia.youtubeVideoID(from: "https://youtu.be/dQw4w9WgXcQ") == "dQw4w9WgXcQ")

        check("cleans YouTube notification badge and suffix",
            NotchBrowserMedia.cleanTabTitle("(3) Lofi Beats - YouTube", siteName: "YouTube")
                == "Lofi Beats")

        let docsTab = NotchBrowserMedia.TabCandidate(
            windowID: "1", windowIndex: 0, tabIndex: 1, isActive: true,
            title: "Docs", url: "https://developer.apple.com/documentation")
        let youtubeTab = NotchBrowserMedia.TabCandidate(
            windowID: "1", windowIndex: 0, tabIndex: 2, isActive: false,
            title: "Daft Punk - Instant Crush - YouTube",
            url: "https://www.youtube.com/watch?v=a5uQMwRMHcs")
        let chosen = NotchBrowserMedia.selectBestTab([docsTab, youtubeTab])
        check("prefers background YouTube watch tab over non-media active tab",
            chosen == youtubeTab)

        let t0 = Date(timeIntervalSince1970: 2_000)
        let oEmbedData = Data(
            #"{"title":"Instant Crush","author_name":"Daft Punk","thumbnail_url":"https://i.ytimg.com/vi/a5uQMwRMHcs/hqdefault.jpg"}"#.utf8)
        let oEmbed = NotchBrowserMedia.parseYouTubeOEmbed(oEmbedData)
        check("parses YouTube oEmbed author", oEmbed?.authorName == "Daft Punk")
        let track = NotchBrowserMedia.trackFromTab(
            youtubeTab, browserBundleID: "com.google.Chrome", browserName: "Google Chrome",
            isPlaying: true, oEmbed: oEmbed, capturedAt: t0)
        check("builds YouTube track with channel and thumbnail",
            track?.title == "Instant Crush" && track?.artist == "Daft Punk"
                && track?.source.displayName == "YouTube"
                && track?.artworkURL == "https://i.ytimg.com/vi/a5uQMwRMHcs/hqdefault.jpg")

        let sep = NotchNowPlayingScript.fieldSeparator
        let ref = NotchBrowserTabRef(
            browserBundleID: "com.google.Chrome", browserName: "Google Chrome",
            windowID: "1", tabIndex: 2, pageURL: youtubeTab.url, siteName: "YouTube")
        let jsRaw = ["playing", "Instant Crush", "Daft Punk", "RAM", "337.5", "45.0", ""]
            .joined(separator: sep)
        let jsTrack = NotchBrowserMedia.parseJSStatus(jsRaw, tab: ref, capturedAt: t0)
        check("parses browser JS media status with duration and fallback YT thumbnail",
            jsTrack?.isPlaying == true && jsTrack?.duration == 337.5 && jsTrack?.position == 45.0
                && jsTrack?.canSeek == true
                && jsTrack?.artworkURL == "https://i.ytimg.com/vi/a5uQMwRMHcs/hqdefault.jpg")
    }

    // MARK: - Battery

    private static func testBatteryParsingAndTransitions() {
        let desktop = NotchBatteryParser.parse(nil)
        check("desktop nil source reports AC without battery", !desktop.hasBattery && desktop.isPluggedIn)

        let discharging = NotchBatteryParser.parse(.init(
            currentCapacity: 68, maxCapacity: 100, isCharging: false, isCharged: false,
            powerSourceState: "Battery Power", timeToEmpty: 195, timeToFullCharge: -1))
        check("discharging battery percentage", discharging.percentage == 68)
        check("discharging is not plugged in", !discharging.isPluggedIn && !discharging.isCharging)
        check("discharging reads timeToEmpty", discharging.timeRemainingMinutes == 195)

        let charging = NotchBatteryParser.parse(.init(
            currentCapacity: 68, maxCapacity: 100, isCharging: true, isCharged: false,
            powerSourceState: "AC Power", timeToEmpty: -1, timeToFullCharge: 45))
        check("charging reads timeToFullCharge", charging.timeRemainingMinutes == 45)
        check("charging symbol includes bolt", charging.symbolName == "battery.100percent.bolt")

        check("initial snapshot is not a connection transition",
            !NotchBatteryParser.didPowerConnectionChange(from: nil, to: charging))
        check("unplugged to plugged is a connection transition",
            NotchBatteryParser.didPowerConnectionChange(from: discharging, to: charging))
        check("plugged to unplugged is a connection transition",
            NotchBatteryParser.didPowerConnectionChange(from: charging, to: discharging))
        check("percentage tick while charging is not a connection transition",
            !NotchBatteryParser.didPowerConnectionChange(from: charging, to: charging))
    }

    private static func check(_ name: String, _ condition: Bool) {
        if condition {
            print("  ok   \(name)")
        } else {
            print("  FAIL \(name)")
            failures += 1
        }
    }
}
