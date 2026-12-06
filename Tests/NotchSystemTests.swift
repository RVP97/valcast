import Foundation

@main
@MainActor
struct NotchSystemTests {
    static var failures = 0

    static func main() {
        testDDCPackets()
        testDDCReplies()
        testDDCWriteQueue()
        testDisplayMatching()
        testFileNames()
        testFileSettling()
        testScreenshotLocation()
        testMicrophoneUsers()
        testCallTracker()
        testActivityQueue()
        testAgentMood()
        testHomeTiles()

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: - DDC

    private static func testDDCPackets() {
        let set = NotchDDCPacket.setFeature(0x10, value: 0x0132)
        check("set VCP frames length, opcode, code and value", Array(set.prefix(5)) == [0x84, 0x03, 0x10, 0x01, 0x32])
        check("set VCP checksum folds in both addresses", set[5] == 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ 0x01 ^ 0x32)
        check("brightness 50 matches the known packet", NotchDDCPacket.setFeature(0x10, value: 50).last == 0x9A)
        let get = NotchDDCPacket.getFeature(0x12)
        check("get VCP frames length, opcode and code", Array(get.prefix(3)) == [0x82, 0x01, 0x12])
        check("get VCP checksum seeds with the display address", get[3] == 0x6E ^ 0x82 ^ 0x01 ^ 0x12)
        check("feature codes follow MCCS", NotchDDCFeature.brightness.rawValue == 0x10
            && NotchDDCFeature.contrast.rawValue == 0x12 && NotchDDCFeature.inputSource.rawValue == 0x60)
        check("input sources read only the low byte", NotchDDCInputSource.reported(0x0F11) == 0x11)
        check("a fraction maps onto the display's range", NotchDDCReading.value(for: 0.5, maximum: 100) == 50)
        check("fractions clamp", NotchDDCReading.value(for: 1.7, maximum: 80) == 80
            && NotchDDCReading.value(for: -1, maximum: 80) == 0 && NotchDDCReading.value(for: .nan, maximum: 80) == 0)
        check("a zero maximum reads as empty", NotchDDCReading(current: 4, maximum: 0).fraction == 0)
    }

    private static func reply(code: UInt8, result: UInt8 = 0, max: UInt16, current: UInt16) -> [UInt8] {
        var bytes: [UInt8] = [
            0x6E, 0x88, 0x02, result, code, 0x00,
            UInt8(max >> 8), UInt8(max & 0xFF), UInt8(current >> 8), UInt8(current & 0xFF)
        ]
        bytes.append(NotchDDCPacket.checksum(seed: 0x50, bytes))
        return bytes
    }

    private static func testDDCReplies() {
        let good = reply(code: 0x10, max: 100, current: 63)
        check("a valid reply decodes", NotchDDCPacket.decodeReply(good, expecting: 0x10)
            == NotchDDCReading(current: 63, maximum: 100))
        check("a reading knows its fraction", NotchDDCReading(current: 63, maximum: 100).fraction == 0.63)
        var corrupt = good
        corrupt[8] ^= 0x01
        check("a bad checksum is rejected", NotchDDCPacket.decodeReply(corrupt, expecting: 0x10) == nil)
        check("a reply for another code is rejected", NotchDDCPacket.decodeReply(good, expecting: 0x12) == nil)
        check("an unsupported-code result is rejected",
            NotchDDCPacket.decodeReply(reply(code: 0x60, result: 1, max: 0, current: 0), expecting: 0x60) == nil)
        check("a short reply is rejected", NotchDDCPacket.decodeReply(Array(good.prefix(9)), expecting: 0x10) == nil)
        check("an empty bus reply is rejected",
            NotchDDCPacket.decodeReply([UInt8](repeating: 0, count: 11), expecting: 0x10) == nil)
        check("retries back off", NotchDDCPacket.retryDelays == NotchDDCPacket.retryDelays.sorted()
            && NotchDDCPacket.retryDelays.count >= 2)
    }

    private static func testDDCWriteQueue() {
        var queue = NotchDDCWriteQueue()
        queue.enqueue(.brightness, value: 10)
        queue.enqueue(.contrast, value: 40)
        queue.enqueue(.brightness, value: 30)
        queue.enqueue(.brightness, value: 55)
        check("a drag coalesces to one write per feature", queue.pending.count == 2)
        check("the newest value wins", queue.popFirst() == NotchDDCWrite(feature: .brightness, value: 55))
        check("features keep their order", queue.popFirst() == NotchDDCWrite(feature: .contrast, value: 40))
        check("the queue drains", queue.popFirst() == nil)
    }

    private static func display(
        _ id: UInt32, vendor: UInt32 = 0x10AC, model: UInt32 = 0x4123, serial: UInt32 = 0,
        name: String? = "DELL U2723QE"
    ) -> NotchDisplayIdentity {
        NotchDisplayIdentity(
            displayID: id, vendor: vendor, model: model, serial: serial, name: name,
            widthMillimeters: 597, heightMillimeters: 336)
    }

    private static func testDisplayMatching() {
        let edid = NotchDisplayMatcher.EDIDUUID("10AC2341-0000-0000-1E1D-0104B53C2278")
        check("EDID UUID carries the vendor", edid.vendor == 0x10AC)
        check("EDID UUID stores the product little-endian", edid.product == 0x4123)
        check("EDID UUID carries the image size", edid.sizeCentimeters?.width == 0x3C
            && edid.sizeCentimeters?.height == 0x22)

        let dell = display(1, serial: 777)
        let lg = display(2, vendor: 0x1E6D, model: 0x7750, serial: 9, name: "LG HDR 4K")
        let lgService = NotchAVServiceIdentity(index: 0, vendor: 0x1E6D, product: 0x7750, serial: 9)
        let dellService = NotchAVServiceIdentity(
            index: 1, serial: 777, name: "Dell U2723QE", edidUUID: "10AC2341-0000-0000-1E1D-0104B53C2278")
        let matches = NotchDisplayMatcher.match(displays: [dell, lg], services: [lgService, dellService])
        check("each display finds its own service, whatever the order", matches == [1: 1, 2: 0])

        check("a different serial contradicts", NotchDisplayMatcher.score(display(1, serial: 5),
            NotchAVServiceIdentity(index: 0, vendor: 0x10AC, product: 0x4123, serial: 6)) == nil)
        check("a different product contradicts", NotchDisplayMatcher.score(dell,
            NotchAVServiceIdentity(index: 0, vendor: 0x10AC, product: 0x4124)) == nil)
        check("a service with no identity never matches", NotchDisplayMatcher.score(dell,
            NotchAVServiceIdentity(index: 0)) == nil)
        check("a serial outranks a name", NotchDisplayMatcher.score(dell,
            NotchAVServiceIdentity(index: 0, vendor: 0x10AC, product: 0x4123, serial: 777))!
            > NotchDisplayMatcher.score(dell,
                NotchAVServiceIdentity(index: 0, vendor: 0x10AC, product: 0x4123, name: "DELL U2723QE"))!)

        let twins = NotchDisplayMatcher.match(
            displays: [display(1), display(2)],
            services: [
                NotchAVServiceIdentity(index: 0, vendor: 0x10AC, product: 0x4123),
                NotchAVServiceIdentity(index: 1, vendor: 0x10AC, product: 0x4123)
            ])
        check("identical displays without serials are left alone", twins.isEmpty)

        let serialTwins = NotchDisplayMatcher.match(
            displays: [display(1, serial: 11), display(2, serial: 22)],
            services: [
                NotchAVServiceIdentity(index: 0, vendor: 0x10AC, product: 0x4123, serial: 22),
                NotchAVServiceIdentity(index: 1, vendor: 0x10AC, product: 0x4123, serial: 11)
            ])
        check("identical models split by serial", serialTwins == [1: 1, 2: 0])

        let extra = NotchDisplayMatcher.match(
            displays: [dell], services: [lgService, dellService])
        check("an unmatched service is ignored", extra == [1: 1])
    }

    // MARK: - Files

    private static func testFileNames() {
        for name in ["movie.mp4.crdownload", "a.zip.download", "a.zip.part", ".hidden", "~$doc.docx",
            "Unconfirmed 123.crdownload", "setup.dmg.opdownload", "x.TMP"]
        {
            check("\(name) is temporary", NotchFileNamePolicy.isTemporary(name))
        }
        for name in ["movie.mp4", "report.pdf", "archive.tar.gz", "Screenshot 2026-12-01 at 14.03.22.png"] {
            check("\(name) is final", !NotchFileNamePolicy.isTemporary(name))
        }
        check("a placeholder beside .part is in progress",
            NotchFileNamePolicy.isInProgress("a.zip", among: ["a.zip", "a.zip.part"]))
        check("a lone file is not in progress", !NotchFileNamePolicy.isInProgress("a.zip", among: ["a.zip"]))
    }

    private static func entry(_ name: String, _ size: Int64?, _ modified: Double = 0) -> NotchFolderEntry {
        NotchFolderEntry(name: name, size: size, modified: Date(timeIntervalSince1970: modified))
    }

    private static func testFileSettling() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var settler = NotchFileSettler(baseline: [entry("old.pdf", 10)], settleInterval: 1)
        check("the baseline never reports", settler.observe([entry("old.pdf", 10)], now: t0).isEmpty)

        check("a download in flight waits",
            settler.observe([entry("old.pdf", 10), entry("a.zip.crdownload", 50)], now: t0).isEmpty)
        let renamed = [entry("old.pdf", 10), entry("a.zip", 100, 5)]
        check("a fresh final name waits to settle", settler.observe(renamed, now: t0 + 0.2).isEmpty)
        check("it asks to look again", settler.nextCheck() == t0 + 1.2)
        check("too soon is still pending", settler.observe(renamed, now: t0 + 0.8).isEmpty)
        check("a settled file reports once", settler.observe(renamed, now: t0 + 1.3).map(\.name) == ["a.zip"])
        check("then never again", settler.observe(renamed, now: t0 + 5).isEmpty && !settler.hasPending)

        check("a growing file waits", settler.observe(renamed + [entry("b.iso", 1, 1)], now: t0 + 6).isEmpty)
        check("growth restarts the clock", settler.observe(renamed + [entry("b.iso", 9, 2)], now: t0 + 7).isEmpty)
        check("it settles once it stops", settler.observe(renamed + [entry("b.iso", 9, 2)], now: t0 + 8)
            .map(\.name) == ["b.iso"])

        let firefox = renamed + [entry("c.dmg", 0), entry("c.dmg.part", 400)]
        check("Firefox's placeholder waits", settler.observe(firefox, now: t0 + 9).isEmpty)
        check("it keeps waiting while .part exists", settler.observe(firefox, now: t0 + 12).isEmpty)
        let landed = renamed + [entry("c.dmg", 800, 3)]
        _ = settler.observe(landed, now: t0 + 13)
        check("the landed file then settles", settler.observe(landed, now: t0 + 14).map(\.name) == ["c.dmg"])

        _ = settler.observe([entry("old.pdf", 10)], now: t0 + 15)
        _ = settler.observe([entry("old.pdf", 10), entry("a.zip", 100, 9)], now: t0 + 16)
        check("a name deleted and downloaded again reports again",
            settler.observe([entry("old.pdf", 10), entry("a.zip", 100, 9)], now: t0 + 17).map(\.name) == ["a.zip"])
        check("a vanished candidate is dropped", {
            var s = NotchFileSettler(baseline: [], settleInterval: 1)
            _ = s.observe([entry("x.bin", 1)], now: t0)
            _ = s.observe([], now: t0 + 1)
            return !s.hasPending
        }())
    }

    private static func testScreenshotLocation() {
        let home = URL(filePath: "/Users/me", directoryHint: .isDirectory)
        let all: (URL) -> Bool = { _ in true }
        let none: (URL) -> Bool = { _ in false }
        check("no default saves to the Desktop",
            NotchScreenshotLocation.resolve(rawLocation: nil, home: home, isDirectory: all).path == "/Users/me/Desktop")
        check("a tilde path expands",
            NotchScreenshotLocation.resolve(rawLocation: "~/Pictures/Shots", home: home, isDirectory: all).path
                == "/Users/me/Pictures/Shots")
        check("an absolute path is kept",
            NotchScreenshotLocation.resolve(rawLocation: "/Volumes/X/Shots/", home: home, isDirectory: all).path
                == "/Volumes/X/Shots")
        check("a file URL is read",
            NotchScreenshotLocation.resolve(rawLocation: "file:///tmp/shots/", home: home, isDirectory: all).path
                == "/tmp/shots")
        check("a missing folder falls back to the Desktop",
            NotchScreenshotLocation.resolve(rawLocation: "/gone", home: home, isDirectory: none).path
                == "/Users/me/Desktop")
        check("a relative path falls back to the Desktop",
            NotchScreenshotLocation.resolve(rawLocation: "Shots", home: home, isDirectory: all).path
                == "/Users/me/Desktop")
    }

    // MARK: - Microphone

    private static func testMicrophoneUsers() {
        let own = "com.rovapin.valcast"
        func users(_ processes: [NotchAudioInputProcess], running: Bool = true) -> [String] {
            NotchMicrophonePolicy.users(
                processes: processes, deviceRunningSomewhere: running, ownPID: 42, ownBundleID: own)
        }
        check("nothing recording is nobody", users([], running: false).isEmpty)
        check("Valcast's own dictation is left out",
            users([NotchAudioInputProcess(pid: 42, bundleID: own, isRunningInput: true)]).isEmpty)
        check("Valcast's helpers are left out",
            users([NotchAudioInputProcess(pid: 43, bundleID: own + ".helper", isRunningInput: true)]).isEmpty)
        check("another app is named",
            users([
                NotchAudioInputProcess(pid: 42, bundleID: own, isRunningInput: true),
                NotchAudioInputProcess(pid: 7, bundleID: "us.zoom.xos", isRunningInput: true),
                NotchAudioInputProcess(pid: 8, bundleID: "com.apple.Music", isRunningInput: false)
            ]) == ["us.zoom.xos"])
        check("an app's processes count once",
            users([
                NotchAudioInputProcess(pid: 7, bundleID: "us.zoom.xos", isRunningInput: true),
                NotchAudioInputProcess(pid: 9, bundleID: "us.zoom.xos", isRunningInput: true)
            ]) == ["us.zoom.xos"])
        check("a running input with no process is unattributed",
            users([], running: true) == [NotchMicrophonePolicy.unattributed])
        check("the always-on Siri listener is left out",
            users([NotchAudioInputProcess(pid: 3, bundleID: "com.apple.CoreSpeech", isRunningInput: true)])
                .isEmpty)
        check("a similar bundle ID is not Valcast's",
            users([NotchAudioInputProcess(pid: 5, bundleID: own + "x", isRunningInput: true)]) == [own + "x"])
        check("helpers resolve to their app",
            NotchMicrophonePolicy.appCandidates(for: "com.google.Chrome.helper")
                == ["com.google.Chrome.helper", "com.google.Chrome", "com.google"])
    }

    private static func testCallTracker() {
        let t0 = Date(timeIntervalSince1970: 0)
        var tracker = NotchCallTracker(gracePeriod: 3)
        check("idle tracker has no session", tracker.current(now: t0) == nil)
        tracker.update(users: ["us.zoom.xos"], now: t0)
        check("a call starts", tracker.current(now: t0) == NotchCallSession(appKey: "us.zoom.xos", startedAt: t0))
        tracker.update(users: ["us.zoom.xos", "com.apple.FaceTime"], now: t0 + 60)
        check("the longest recording app leads", tracker.current(now: t0 + 60)?.appKey == "us.zoom.xos")
        tracker.update(users: ["com.apple.FaceTime"], now: t0 + 90)
        check("the next app takes over with its own start",
            tracker.current(now: t0 + 90) == NotchCallSession(appKey: "com.apple.FaceTime", startedAt: t0 + 60))
        tracker.update(users: [], now: t0 + 100)
        check("a brief gap lingers", tracker.current(now: t0 + 101)?.appKey == "com.apple.FaceTime")
        check("the gap has a deadline", tracker.nextExpiry() == t0 + 103)
        tracker.update(users: ["com.apple.FaceTime"], now: t0 + 102)
        check("a gap inside grace keeps the start", tracker.current(now: t0 + 102)?.startedAt == t0 + 60)
        tracker.update(users: [], now: t0 + 110)
        tracker.prune(now: t0 + 114)
        check("past grace the session ends", tracker.current(now: t0 + 114) == nil && tracker.isEmpty)
        tracker.update(users: ["com.apple.FaceTime"], now: t0 + 120)
        check("a new call restarts the clock", tracker.current(now: t0 + 120)?.startedAt == t0 + 120)
        let session = NotchCallSession(appKey: "a", startedAt: t0)
        check("elapsed never goes negative", session.elapsed(at: t0 - 5) == 0)
        check("clock reads m:ss", NotchCallSession.clock(65) == "1:05")
        check("clock reads h:mm:ss", NotchCallSession.clock(3_725) == "1:02:05")
    }

    private static func testActivityQueue() {
        let t0 = Date(timeIntervalSince1970: 0)
        var queue = NotchActivityQueue()
        let filter = NotchActivityFilter(showsDownloadsHUD: true, showsScreenshotsHUD: false)
        let download = NotchFileArrival(url: URL(filePath: "/tmp/a.zip"), kind: .download)
        let screenshot = NotchFileArrival(url: URL(filePath: "/tmp/s.png"), kind: .screenshot)
        queue.enqueue(.fileArrived(screenshot), now: t0, filter: filter)
        check("a muted kind never shows", queue.currentHUD == nil)
        queue.enqueue(.fileArrived(download), now: t0, filter: filter)
        check("an arrival shows", queue.currentHUD?.hud == .fileArrived(download))
        queue.dismissCurrent(now: t0 + 1)
        check("a click dismisses it", queue.currentHUD == nil)
        let session = NotchCallSession(appKey: "us.zoom.xos", startedAt: t0)
        let live = queue.presentation(
            liveActivities: [.nowPlaying(title: "a", artist: "b", isPlaying: true), .microphone(session)],
            isDraggingFiles: false, filter: filter, now: t0)
        check("a live microphone outranks media", live == .live(.microphone(session)))
        let hidden = queue.presentation(
            liveActivities: [.microphone(session)], isDraggingFiles: false,
            filter: NotchActivityFilter(showsMicrophone: false), now: t0)
        check("the microphone respects its switch", hidden == .idle)
    }

    // MARK: - Agent face

    private static func testAgentMood() {
        let mood = NotchAgentMood.resolve
        check("no sessions, no face", mood(0, 0, 0, 0, 0) == nil)
        check("a quiet session rests", mood(1, 0, 0, 0, 0) == .idle)
        check("work shows", mood(2, 0, 1, 0, 0) == .working)
        check("news shows once work stops", mood(2, 0, 0, 0, 1) == .done)
        check("work outranks news", mood(2, 0, 1, 0, 1) == .working)
        check("a failure outranks work", mood(2, 0, 1, 1, 0) == .error)
        check("needing you outranks everything", mood(3, 1, 1, 1, 1) == .needsYou)
        check("only working and needing you loop",
            NotchAgentMood.allCases.filter(\.loops) == [.working, .needsYou])
        check("a resting face yields to every live activity",
            NotchAgentMood.idle.priority < NotchLiveActivity.charging(percentage: 50, isCharged: false).priority)
        check("needing you keeps the agents wing's old rank",
            NotchLiveActivity.agents(needsYou: 1, working: 0, mood: .needsYou).priority
                == NotchLiveActivity.agents(needsYou: 1, working: 0, mood: nil).priority)
        check("a smile curves up and a frown down",
            NotchAgentExpression.of(.done).mouthCurve > 0 && NotchAgentExpression.of(.error).mouthCurve < 0)
    }

    // MARK: - Home

    private static func testHomeTiles() {
        let order = ["home", "nowPlaying", "microphone", "calendar", "timers", "keepAwake", "battery",
            "dropTray", "agents"]
        let all: [NotchHomeTile] = [
            .charging, .keepAwake, .arrival, .nowPlaying, .timer, .calendar, .microphone,
            .agents(needsYou: 1, working: 0)
        ]
        let arranged = NotchHomeTiles.arrange(all, moduleOrder: order)
        check("Home keeps the four most urgent", arranged.count == 4
            && Set(arranged) == [.agents(needsYou: 1, working: 0), .microphone, .timer, .calendar])
        check("and lays them out in page order",
            arranged == [.microphone, .calendar, .timer, .agents(needsYou: 1, working: 0)])
        check("a page that is off has no tile",
            NotchHomeTiles.arrange([.agents(needsYou: 2, working: 0), .nowPlaying], moduleOrder: ["nowPlaying"])
                == [.nowPlaying])
        check("one tile per page", NotchHomeTiles.arrange([.nowPlaying, .nowPlaying], moduleOrder: order).count == 1)
        check("nothing to say is empty", NotchHomeTiles.arrange([], moduleOrder: order).isEmpty)
        check("working agents rank below a call",
            NotchHomeTiles.arrange([.agents(needsYou: 0, working: 2), .microphone], moduleOrder: order, limit: 1)
                == [.microphone])

        let now = Date(timeIntervalSince1970: 50_000)
        check("a fresh arrival is news", NotchHomeTiles.isRecentArrival(addedAt: now - 60, now: now))
        check("an old arrival is not",
            !NotchHomeTiles.isRecentArrival(addedAt: now - NotchHomeTiles.arrivalWindow, now: now))
        check("an event within the hour shows",
            NotchHomeTiles.isEventWorthShowing(start: now + 1800, end: now + 3600, isAllDay: false, now: now))
        check("an event in progress shows",
            NotchHomeTiles.isEventWorthShowing(start: now - 600, end: now + 600, isAllDay: false, now: now))
        check("a later event waits",
            !NotchHomeTiles.isEventWorthShowing(start: now + 7200, end: now + 9000, isAllDay: false, now: now))
        check("an all-day event never claims a tile",
            !NotchHomeTiles.isEventWorthShowing(start: now - 600, end: now + 600, isAllDay: true, now: now))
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
