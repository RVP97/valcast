import Foundation

@main
@MainActor
struct NotchMediaTests {
    static var failures = 0

    static func main() {
        testVolumeLevels()
        testVolumeFile()
        testOwnerResolution()
        testAppGroupingAndPlans()
        testGainKernel()
        testLRCParsing()
        testLineLookup()
        testLRCLIBRequest()
        testLRCLIBDecoding()
        testLyricsCache()

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: - Volume

    private static func testVolumeLevels() {
        check("neutral is 100% unmuted", NotchAppVolumeLevel.neutral.isNeutral)
        check("near 100% snaps to neutral", NotchAppVolumeLevel(gain: 1.03, isMuted: false).isNeutral)
        check("outside the snap band keeps its gain", NotchAppVolumeLevel(gain: 1.05, isMuted: false).gain == 1.05)
        check("gain clamps to 200%", NotchAppVolumeLevel(gain: 3.4, isMuted: false).gain == 2)
        check("gain clamps to 0%", NotchAppVolumeLevel(gain: -1, isMuted: false).gain == 0)
        check("non-finite gain falls back to neutral", NotchAppVolumeLevel(gain: .nan, isMuted: false).gain == 1)
        check("gain rounds to whole percents", NotchAppVolumeLevel(gain: 0.4567, isMuted: false).percent == 46)
        check("neutral routes through untouched", NotchAppVolumeLevel.neutral.route == .passthrough)
        check("muted routes to mute", NotchAppVolumeLevel(gain: 1.5, isMuted: true).route == .mute)
        check("0% routes to mute without a reader", NotchAppVolumeLevel(gain: 0, isMuted: false).route == .mute)
        check("boost routes to gain", NotchAppVolumeLevel(gain: 1.5, isMuted: false).route == .gain(1.5))
        let muted = NotchAppVolumeLevel(gain: 0.5, isMuted: false).togglingMute()
        check("toggling mute keeps the gain", muted.isMuted && muted.gain == 0.5)
        check("muted at 100% is not neutral", !NotchAppVolumeLevel.neutral.togglingMute().isNeutral)
    }

    private static func testVolumeFile() {
        let levels: [String: NotchAppVolumeLevel] = [
            "com.spotify.client": NotchAppVolumeLevel(gain: 0.4, isMuted: false),
            "com.apple.Music": .neutral,
            "com.google.Chrome": NotchAppVolumeLevel(gain: 1, isMuted: true),
            "": NotchAppVolumeLevel(gain: 0.2, isMuted: false),
            "bad id": NotchAppVolumeLevel(gain: 0.2, isMuted: false)
        ]
        guard let data = NotchAppVolumeFile.encode(levels) else {
            check("levels encode", false)
            return
        }
        let decoded = NotchAppVolumeFile.decode(data)
        check("round trip keeps adjusted apps", decoded["com.spotify.client"]?.gain == 0.4)
        check("round trip keeps a mute", decoded["com.google.Chrome"]?.isMuted == true)
        check("neutral levels are never stored", decoded["com.apple.Music"] == nil)
        check("invalid bundle IDs are dropped", decoded.count == 2)

        let handEdited = Data(#"{"a.b":{"gain":9},"c.d":{"muted":true},"e.f":{"gain":1}}"#.utf8)
        let repaired = NotchAppVolumeFile.decode(handEdited)
        check("a hand-edited gain is clamped", repaired["a.b"]?.gain == 2)
        check("a missing gain defaults to 100%", repaired["c.d"] == NotchAppVolumeLevel(gain: 1, isMuted: true))
        check("an explicit neutral entry is dropped", repaired["e.f"] == nil)
        check("garbage decodes to nothing", NotchAppVolumeFile.decode(Data("nope".utf8)).isEmpty)

        var many: [String: NotchAppVolumeLevel] = [:]
        for index in 0..<(NotchAppVolumeFile.cap + 40) {
            many["app.\(index)"] = NotchAppVolumeLevel(gain: 0.5, isMuted: false)
        }
        check("the file is capped", NotchAppVolumeFile.normalized(many).count == NotchAppVolumeFile.cap)
    }

    private static func testOwnerResolution() {
        let running: Set = ["com.google.Chrome", "com.apple.Safari", "com.spotify.client", "com.google"]
        check(
            "a process that is an app owns itself",
            NotchAppVolumePolicy.owner(ofProcessBundleID: "com.spotify.client", runningApps: running)
                == "com.spotify.client")
        check(
            "a helper maps to the longest prefix app",
            NotchAppVolumePolicy.owner(
                ofProcessBundleID: "com.google.Chrome.helper.Renderer", runningApps: running)
                == "com.google.Chrome")
        check(
            "a bare prefix without a dot does not match",
            NotchAppVolumePolicy.owner(ofProcessBundleID: "com.google.Chromecast", runningApps: running)
                == "com.google")
        check(
            "WebKit media maps to Safari while Safari runs",
            NotchAppVolumePolicy.owner(ofProcessBundleID: "com.apple.WebKit.GPU", runningApps: running)
                == "com.apple.Safari")
        check(
            "WebKit media has no owner without Safari",
            NotchAppVolumePolicy.owner(ofProcessBundleID: "com.apple.WebKit.GPU", runningApps: []) == nil)
        check(
            "a daemon nobody owns is skipped",
            NotchAppVolumePolicy.owner(ofProcessBundleID: "com.apple.audio.coreaudiod", runningApps: running)
                == nil)
    }

    private static func testAppGroupingAndPlans() {
        let processes = [
            NotchAudioProcess(objectID: 40, pid: 1, bundleID: "com.google.Chrome.helper", isRunningOutput: true),
            NotchAudioProcess(objectID: 41, pid: 2, bundleID: "com.google.Chrome", isRunningOutput: true),
            NotchAudioProcess(objectID: 50, pid: 3, bundleID: "com.spotify.client", isRunningOutput: false),
            NotchAudioProcess(objectID: 60, pid: 4, bundleID: "com.rovapin.valcast.dev", isRunningOutput: true),
            NotchAudioProcess(objectID: 70, pid: 5, bundleID: "com.apple.Music", isRunningOutput: true),
            NotchAudioProcess(objectID: 80, pid: 6, bundleID: "", isRunningOutput: true)
        ]
        let running = [
            "com.google.Chrome": "Google Chrome", "com.spotify.client": "Spotify",
            "com.rovapin.valcast.dev": "Valcast Dev", "com.apple.Music": "Music"
        ]
        let apps = NotchAppVolumePolicy.apps(
            processes: processes, runningApps: running, ownBundleID: "com.rovapin.valcast.dev")
        check("only playing apps are listed, Valcast excluded", apps.map(\.bundleID) == ["com.google.Chrome", "com.apple.Music"])
        check("an app collects all of its playing processes", apps.first?.processObjectIDs == [40, 41])
        check("apps carry their display names", apps.first?.name == "Google Chrome")

        let levels: [String: NotchAppVolumeLevel] = [
            "com.google.Chrome": NotchAppVolumeLevel(gain: 0.5, isMuted: false),
            "com.apple.Music": NotchAppVolumeLevel(gain: 1, isMuted: true),
            "com.spotify.client": NotchAppVolumeLevel(gain: 1.5, isMuted: false)
        ]
        let plans = NotchAppVolumePolicy.plans(
            apps: apps, levels: levels, outputDeviceUID: "BuiltInSpeakerDevice", suspended: [])
        check("a plan per adjusted playing app", plans.map(\.bundleID) == ["com.google.Chrome", "com.apple.Music"])
        check("a gain plan carries its gain", plans.first?.gain == 0.5 && plans.first?.isMuted == false)
        check("a mute plan is marked muted", plans.last?.isMuted == true)
        check(
            "neutral apps get no plan",
            NotchAppVolumePolicy.plans(apps: apps, levels: [:], outputDeviceUID: "x", suspended: []).isEmpty)
        check(
            "no output device means no plan",
            NotchAppVolumePolicy.plans(apps: apps, levels: levels, outputDeviceUID: nil, suspended: []).isEmpty)
        check(
            "a suspended app waits",
            NotchAppVolumePolicy.plans(
                apps: apps, levels: levels, outputDeviceUID: "x", suspended: ["com.google.Chrome"]
            ).map(\.bundleID) == ["com.apple.Music"])

        let base = plans[0]
        let louder = NotchAudioTapPlan(
            bundleID: base.bundleID, processObjectIDs: base.processObjectIDs, isMuted: false,
            gain: 1.8, outputDeviceUID: base.outputDeviceUID)
        let moved = NotchAudioTapPlan(
            bundleID: base.bundleID, processObjectIDs: base.processObjectIDs, isMuted: false,
            gain: base.gain, outputDeviceUID: "AirPods")
        let newHelper = NotchAudioTapPlan(
            bundleID: base.bundleID, processObjectIDs: [40, 41, 42], isMuted: false,
            gain: base.gain, outputDeviceUID: base.outputDeviceUID)
        check("a gain change is applied live", !louder.needsRebuild(from: base))
        check("an output device change rebuilds", moved.needsRebuild(from: base))
        check("a new playing process rebuilds", newHelper.needsRebuild(from: base))

        let monitors = NotchAppVolumePolicy.needsMonitoring
        check("off never monitors", !monitors(false, true, true))
        check("all at 100% and page closed is idle", !monitors(true, false, false))
        check("the page monitors", monitors(true, true, false))
        check("saved levels monitor", monitors(true, false, true))
    }

    private static func testGainKernel() {
        let interleaved: [Float] = [0.5, -0.5, 0.25, -0.25, 0.8, -0.8, 1, -1]
        var output = [Float](repeating: 9, count: 8)
        let peak = interleaved.withUnsafeBufferPointer { source in
            output.withUnsafeMutableBufferPointer { destination in
                NotchAudioGainKernel.render(
                    source: source.baseAddress! + 1, sourceStride: 2,
                    destination: destination.baseAddress! + 1, destinationStride: 2,
                    frames: 4, startGain: 0.5, endGain: 0.5)
            }
        }
        check("steady gain scales the right channel", output[1] == -0.25 && output[3] == -0.125)
        check("the other channel is untouched", output[0] == 9 && output[2] == 9)
        check("peak is the input's magnitude", peak == 1)

        var boosted = [Float](repeating: 0, count: 2)
        let loud: [Float] = [0.8, -0.9]
        _ = loud.withUnsafeBufferPointer { source in
            boosted.withUnsafeMutableBufferPointer { destination in
                NotchAudioGainKernel.render(
                    source: source.baseAddress!, sourceStride: 1,
                    destination: destination.baseAddress!, destinationStride: 1,
                    frames: 2, startGain: 2, endGain: 2)
            }
        }
        check("a boost clips to full scale", boosted == [1, -1])

        let ones = [Float](repeating: 1, count: 4)
        var ramped = [Float](repeating: 0, count: 4)
        _ = ones.withUnsafeBufferPointer { source in
            ramped.withUnsafeMutableBufferPointer { destination in
                NotchAudioGainKernel.render(
                    source: source.baseAddress!, sourceStride: 1,
                    destination: destination.baseAddress!, destinationStride: 1,
                    frames: 4, startGain: 0, endGain: 1)
            }
        }
        check("a gain change ramps across the buffer", ramped == [0.25, 0.5, 0.75, 1])

        let silent = [Float](repeating: 0, count: 4)
        var sink = [Float](repeating: 0, count: 4)
        let silentPeak = silent.withUnsafeBufferPointer { source in
            sink.withUnsafeMutableBufferPointer { destination in
                NotchAudioGainKernel.render(
                    source: source.baseAddress!, sourceStride: 1,
                    destination: destination.baseAddress!, destinationStride: 1,
                    frames: 4, startGain: 1, endGain: 1)
            }
        }
        check("silence reports no peak", silentPeak == 0)

        check("stereo maps channel to channel", NotchAudioGainKernel.sourceChannel(forOutput: 1, sourceChannels: 2) == 1)
        check("mono fills both sides", NotchAudioGainKernel.sourceChannel(forOutput: 1, sourceChannels: 1) == 0)
        check("extra outputs stay silent", NotchAudioGainKernel.sourceChannel(forOutput: 2, sourceChannels: 2) == nil)
        check(
            "gain survives the atomic bit pattern",
            NotchAudioGainKernel.gain(fromBits: NotchAudioGainKernel.bits(1.37)) == Float(1.37))
    }

    // MARK: - Lyrics

    private static func testLRCParsing() {
        let lrc = """
            [ti:Song]
            [ar:Artist]
            [00:17.12] I feel your breath
            [00:20.41]A soft caress
            [01:02.5][00:05.00]Chorus line
            [00:29:60]Colon fraction
            [100:00]Long track
            [00:49.72]
            plain line without a stamp
            [00:30.123]<00:30.12>Word <00:30.80>stamped
            """
        let lines = NotchLRCParser.parse(lrc)
        check("metadata and unstamped lines are skipped", lines.count == 8)
        check("lines are sorted by time", lines.map(\.time) == lines.map(\.time).sorted())
        check("a line with two stamps appears at both", lines.filter { $0.text == "Chorus line" }.map(\.time) == [5, 62.5])
        check("text is trimmed", lines.contains { $0.text == "I feel your breath" && abs($0.time - 17.12) < 0.0001 })
        check("a colon-separated fraction parses", lines.contains { $0.text == "Colon fraction" && abs($0.time - 29.6) < 0.0001 })
        check("minutes may pass two digits", lines.last?.time == 6000)
        check("an empty stamped line is kept as a break", lines.contains { $0.text.isEmpty && abs($0.time - 49.72) < 0.0001 })
        let wordStamped = lines.first { $0.text == "Word stamped" }
        check("millisecond stamps and word stamps", wordStamped.map { abs($0.time - 30.123) < 0.0001 } == true)

        let shifted = NotchLRCParser.parse("[offset:+500]\n[00:10.00]Early\n[00:00.20]Clamped")
        check("a positive offset shows lyrics sooner", shifted.last?.time == 9.5)
        check("an offset never goes below zero", shifted.first?.time == 0)
        let later = NotchLRCParser.parse("[offset:-250]\n[00:10.00]Late")
        check("a negative offset shows lyrics later", later.first?.time == 10.25)

        check("CRLF line endings parse", NotchLRCParser.parse("[00:01.00]a\r\n[00:02.00]b").map(\.text) == ["a", "b"])
        check("bad seconds are not a stamp", NotchLRCParser.timestamp("00:75.00") == nil)
        check("letters are not a stamp", NotchLRCParser.timestamp("ar:Name") == nil)
        check("whole seconds parse", NotchLRCParser.timestamp("02:03") == 123)
        check("an unmatched angle bracket survives", NotchLRCParser.parse("[00:01.00]a < b").first?.text == "a < b")
    }

    private static func testLineLookup() {
        let lines = [
            NotchLyricLine(time: 5, text: "a"), NotchLyricLine(time: 10, text: "b"),
            NotchLyricLine(time: 15, text: "c")
        ]
        check("before the first line nothing is current", NotchLyrics.currentLineIndex(in: lines, at: 4.9) == nil)
        check("a line is current from its start", NotchLyrics.currentLineIndex(in: lines, at: 10) == 1)
        check("between lines the last started is current", NotchLyrics.currentLineIndex(in: lines, at: 14.99) == 1)
        check("after the last line it stays current", NotchLyrics.currentLineIndex(in: lines, at: 300) == 2)
        check("no lines means no current line", NotchLyrics.currentLineIndex(in: [], at: 3) == nil)

        let now = Date(timeIntervalSinceReferenceDate: 1000)
        let dates = NotchLyrics.upcomingLineDates(in: lines, position: 10, at: now)
        check("only lines still ahead are scheduled", dates == [now.addingTimeInterval(5)])
    }

    private static func testLRCLIBRequest() {
        guard let query = NotchLyricsQuery(title: " Song & Co ", artist: "Artist", album: "", duration: 233.4),
            let url = NotchLRCLIB.request(for: query)?.url,
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        else {
            check("query builds a request", false)
            return
        }
        let names = items.map(\.name)
        let expectedNames: Set<String> = ["artist_name", "track_name", "duration"]
        check("only title, artist and duration are sent without an album", Set(names) == expectedNames)
        check("the title is trimmed and encoded", items.first { $0.name == "track_name" }?.value == "Song & Co")
        check("the duration is whole seconds", items.first { $0.name == "duration" }?.value == "233")
        check("the endpoint is LRCLIB's get", url.absoluteString.hasPrefix("https://lrclib.net/api/get?"))
        let withAlbum = NotchLyricsQuery(title: "a", artist: "b", album: "c", duration: 10)
            .flatMap(NotchLRCLIB.request(for:))?.url?.absoluteString ?? ""
        check("an album is sent when known", withAlbum.contains("album_name=c"))
        check("no duration means no query", NotchLyricsQuery(title: "a", artist: "b", album: "", duration: 0) == nil)
        check("no artist means no query", NotchLyricsQuery(title: "a", artist: " ", album: "", duration: 9) == nil)
        let first = NotchLyricsQuery(title: "Song", artist: "Artist", album: "X", duration: 200.2)
        let second = NotchLyricsQuery(title: "song", artist: "ARTIST", album: "x", duration: 199.9)
        check("the cache key ignores case and sub-second duration", first?.cacheKey == second?.cacheKey)
    }

    private static func testLRCLIBDecoding() {
        let synced = Data(#"""
            {"id":1,"trackName":"t","artistName":"a","albumName":"b","duration":233.0,"instrumental":false,
             "plainLyrics":"one\ntwo","syncedLyrics":"[00:01.00] one\n[00:02.50] two","lyricsfile":null}
            """#.utf8)
        check(
            "synced lyrics win",
            NotchLRCLIB.lyrics(from: synced, statusCode: 200)
                == .synced([NotchLyricLine(time: 1, text: "one"), NotchLyricLine(time: 2.5, text: "two")]))

        let plainOnly = Data(#"{"instrumental":false,"plainLyrics":"\none\n\ntwo\n","syncedLyrics":null}"#.utf8)
        let plainLyrics = NotchLRCLIB.lyrics(from: plainOnly, statusCode: 200)
        check("plain-only falls back to plain, edges trimmed", plainLyrics == .plain(["one", "", "two"]))

        let instrumental = Data(#"{"instrumental":true,"plainLyrics":null,"syncedLyrics":null}"#.utf8)
        check("instrumental is reported", NotchLRCLIB.lyrics(from: instrumental, statusCode: 200) == .instrumental)

        let emptySynced = Data(#"{"instrumental":false,"plainLyrics":"","syncedLyrics":"[00:01.00]"}"#.utf8)
        check("blank lyrics are unavailable", NotchLRCLIB.lyrics(from: emptySynced, statusCode: 200) == .unavailable)

        let notFound = Data(#"{"message":"Failed to find specified track","name":"TrackNotFound","statusCode":404}"#.utf8)
        check("404 is a definite miss", NotchLRCLIB.lyrics(from: notFound, statusCode: 404) == .unavailable)
        check("a server error is retried later", NotchLRCLIB.lyrics(from: Data(), statusCode: 503) == nil)
        check("a malformed 200 is retried later", NotchLRCLIB.lyrics(from: Data("<html>".utf8), statusCode: 200) == nil)
    }

    private static func testLyricsCache() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var cache = NotchLyricsCache()
        cache.store(.instrumental, for: "a", now: start)
        cache.store(.unavailable, for: "miss", now: start)
        check("a hit is returned", cache.lyrics(for: "a", now: start) == .instrumental)
        check("a recent miss is remembered", cache.lyrics(for: "miss", now: start.addingTimeInterval(60)) == .unavailable)
        check(
            "an old miss is asked again",
            cache.lyrics(for: "miss", now: start.addingTimeInterval(NotchLyricsCache.missLifetime + 1)) == nil)
        check(
            "a found track never expires",
            cache.lyrics(for: "a", now: start.addingTimeInterval(NotchLyricsCache.missLifetime * 10)) == .instrumental)

        let huge = NotchLyrics.plain([String(repeating: "x", count: NotchLyricsCache.maximumCharacters + 1)])
        let keptHuge = cache.store(huge, for: "big", now: start)
        check("oversized lyrics are not kept", !keptHuge && cache.lyrics(for: "big", now: start) == nil)

        var bounded = NotchLyricsCache()
        for index in 0..<(NotchLyricsCache.capacity + 5) {
            bounded.store(.instrumental, for: "k\(index)", now: start.addingTimeInterval(Double(index)))
        }
        check("the cache is bounded", bounded.entries.count == NotchLyricsCache.capacity)
        check("the oldest entries go first", bounded.entries["k0"] == nil && bounded.entries["k5"] != nil)

        guard let data = bounded.encoded() else {
            check("the cache encodes", false)
            return
        }
        check("the cache round-trips", NotchLyricsCache.decode(data) == bounded)
        check("a corrupt cache starts empty", NotchLyricsCache.decode(Data("{".utf8)).entries.isEmpty)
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
