import Foundation

@main
@MainActor
struct KeepAwakeTests {
    static var passed = 0
    static var failed = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passed += 1
        } else {
            failed += 1
            print("FAIL: \(message)")
        }
    }

    static func main() {
        testSchedules()
        testTriggers()
        testPrecedenceAndSuppression()
        testBatteryAndPowerPolicy()
        testDownloadsTracker()
        testPmsetParser()
        testCountdown()
        testPresets()
        testPersistedSessionRestore()
        print("\(passed) passed, \(failed) failed")
        if failed > 0 { exit(1) }
    }

    static func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    /// 2026-04-06 is a Monday (weekday = 2).
    static func date(dayOffset: Int, hour: Int, minute: Int, second: Int = 0) -> Date {
        let cal = utcCalendar()
        let base = cal.date(
            from: DateComponents(
                year: 2026, month: 4, day: 6 + dayOffset, hour: hour, minute: minute, second: second
            ))!
        return base
    }

    static func testSchedules() {
        let cal = utcCalendar()
        // Workdays (Mon=2..Fri=6) 09:00–17:00
        let work = KeepAwakeSchedule(
            weekdays: KeepAwakeSchedule.workdays, startMinutes: 9 * 60, endMinutes: 17 * 60)
        expect(!work.isOvernight, "09:00-17:00 is same-day")
        expect(!work.matches(date: date(dayOffset: 0, hour: 8, minute: 59), calendar: cal), "before start")
        expect(work.matches(date: date(dayOffset: 0, hour: 9, minute: 0), calendar: cal), "at start")
        expect(work.matches(date: date(dayOffset: 2, hour: 13, minute: 30), calendar: cal), "midday Wed")
        expect(!work.matches(date: date(dayOffset: 0, hour: 17, minute: 0), calendar: cal), "end exclusive")
        expect(!work.matches(date: date(dayOffset: 5, hour: 12, minute: 0), calendar: cal), "Sat excluded")
        expect(!work.matches(date: date(dayOffset: 6, hour: 12, minute: 0), calendar: cal), "Sun excluded")

        // Overnight window: Friday (weekday=6, dayOffset=4) 22:00–02:00
        let overnight = KeepAwakeSchedule(weekdays: [6], startMinutes: 22 * 60, endMinutes: 2 * 60)
        expect(overnight.isOvernight, "22:00-02:00 is overnight")
        expect(!overnight.matches(date: date(dayOffset: 4, hour: 21, minute: 59), calendar: cal), "Fri 21:59 off")
        expect(overnight.matches(date: date(dayOffset: 4, hour: 22, minute: 0), calendar: cal), "Fri 22:00 on")
        expect(overnight.matches(date: date(dayOffset: 5, hour: 0, minute: 30), calendar: cal), "Sat 00:30 on")
        expect(overnight.matches(date: date(dayOffset: 5, hour: 1, minute: 59), calendar: cal), "Sat 01:59 on")
        expect(!overnight.matches(date: date(dayOffset: 5, hour: 2, minute: 0), calendar: cal), "Sat 02:00 off")
        expect(!overnight.matches(date: date(dayOffset: 4, hour: 1, minute: 0), calendar: cal), "Fri 01:00 off")

        // Next transition
        let nextStart = work.secondsUntilNextTransition(
            after: date(dayOffset: 0, hour: 8, minute: 55, second: 30), calendar: cal)
        expect(nextStart == 4 * 60 + 30, "4m30s until 09:00 start")
        let nextEnd = work.secondsUntilNextTransition(
            after: date(dayOffset: 0, hour: 16, minute: 50, second: 0), calendar: cal)
        expect(nextEnd == 10 * 60, "10m until 17:00 end")
        let overnightEnd = overnight.secondsUntilNextTransition(
            after: date(dayOffset: 4, hour: 23, minute: 30, second: 0), calendar: cal)
        expect(overnightEnd == 150 * 60, "2h30m until 02:00 overnight end")
        let empty = KeepAwakeSchedule(weekdays: [], startMinutes: 60, endMinutes: 120)
        expect(!empty.matches(date: date(dayOffset: 0, hour: 1, minute: 30), calendar: cal), "empty never matches")
        let emptyNext = empty.secondsUntilNextTransition(
            after: date(dayOffset: 0, hour: 1, minute: 0), calendar: cal)
        expect(emptyNext == nil, "empty has no transition")
    }

    static func testTriggers() {
        let cal = utcCalendar()
        let appAny = KeepAwakeTrigger(kind: .app(bundleID: "com.apple.Safari", onlyWhenFrontmost: false))
        let appFront = KeepAwakeTrigger(kind: .app(bundleID: "com.apple.Safari", onlyWhenFrontmost: true))
        let power = KeepAwakeTrigger(kind: .powerAdapter)
        let display = KeepAwakeTrigger(kind: .externalDisplay)
        let disabled = KeepAwakeTrigger(isEnabled: false, kind: .powerAdapter)

        let bgSnap = KeepAwakeSystemSnapshot(
            now: date(dayOffset: 0, hour: 10, minute: 0),
            runningBundleIDs: ["com.apple.Safari", "com.apple.Finder"],
            frontmostBundleID: "com.apple.Finder",
            powerSource: .battery(percent: 80),
            hasExternalDisplay: false)
        expect(appAny.matches(snapshot: bgSnap, calendar: cal), "running app matches in background")
        expect(!appFront.matches(snapshot: bgSnap, calendar: cal), "frontmost app skips background")
        expect(!power.matches(snapshot: bgSnap, calendar: cal), "power trigger skips battery")
        expect(!display.matches(snapshot: bgSnap, calendar: cal), "display trigger skips built-in")

        let activeSnap = KeepAwakeSystemSnapshot(
            now: date(dayOffset: 0, hour: 10, minute: 0),
            runningBundleIDs: ["com.apple.Safari"],
            frontmostBundleID: "com.apple.Safari",
            powerSource: .ac,
            hasExternalDisplay: true)
        expect(appFront.matches(snapshot: activeSnap, calendar: cal), "frontmost app matches")
        expect(power.matches(snapshot: activeSnap, calendar: cal), "power trigger matches AC")
        expect(display.matches(snapshot: activeSnap, calendar: cal), "display trigger matches external")
        expect(!disabled.matches(snapshot: activeSnap, calendar: cal), "disabled trigger never matches")
    }

    static func testPrecedenceAndSuppression() {
        let cal = utcCalendar()
        let tPower = KeepAwakeTrigger(kind: .powerAdapter)
        let tDisplay = KeepAwakeTrigger(kind: .externalDisplay)
        let triggers = [tPower, tDisplay]
        let policy = KeepAwakeBatteryPolicy()

        let acSnap = KeepAwakeSystemSnapshot(
            now: date(dayOffset: 0, hour: 10, minute: 0),
            powerSource: .ac, hasExternalDisplay: true)

        // Idle -> matching trigger starts
        let idleAction = KeepAwakePolicy.evaluate(
            currentSource: nil, triggers: triggers, suppressed: [], previousPower: nil,
            snapshot: acSnap, policy: policy, calendar: cal)
        expect(idleAction == .startTrigger(tPower), "first matching trigger starts")

        // Manual session ALWAYS wins over triggers
        let manualAction = KeepAwakePolicy.evaluate(
            currentSource: .manual(.indefinite), triggers: triggers, suppressed: [],
            previousPower: .ac, snapshot: acSnap, policy: policy, calendar: cal)
        expect(manualAction == .keepCurrent, "manual session wins over matching triggers")

        // Manual whileAppRunning stops when app quits
        let appQuitSnap = KeepAwakeSystemSnapshot(
            now: date(dayOffset: 0, hour: 10, minute: 5),
            runningBundleIDs: ["com.apple.Finder"], powerSource: .ac)
        let appQuitAction = KeepAwakePolicy.evaluate(
            currentSource: .manual(.whileAppRunning(bundleID: "com.apple.Xcode", name: "Xcode")),
            triggers: triggers, suppressed: [], previousPower: .ac, snapshot: appQuitSnap,
            policy: policy, calendar: cal)
        expect(appQuitAction == .stop(.appQuit(name: "Xcode")), "whileAppRunning ends on app quit")

        // Trigger switches to second matching trigger when first stops matching
        let displayOnlySnap = KeepAwakeSystemSnapshot(
            now: date(dayOffset: 0, hour: 10, minute: 10),
            powerSource: .battery(percent: 80), hasExternalDisplay: true)
        let switchAction = KeepAwakePolicy.evaluate(
            currentSource: .trigger(tPower.id), triggers: triggers, suppressed: [],
            previousPower: .battery(percent: 80), snapshot: displayOnlySnap, policy: policy,
            calendar: cal)
        expect(switchAction == .startTrigger(tDisplay), "switches to replacement matching trigger")

        // Trigger ends when nothing matches
        let nothingSnap = KeepAwakeSystemSnapshot(
            now: date(dayOffset: 0, hour: 10, minute: 15),
            powerSource: .battery(percent: 80), hasExternalDisplay: false)
        let stopAction = KeepAwakePolicy.evaluate(
            currentSource: .trigger(tDisplay.id), triggers: triggers, suppressed: [],
            previousPower: .battery(percent: 80), snapshot: nothingSnap, policy: policy, calendar: cal)
        expect(stopAction == .stop(nil), "trigger session ends when trigger stops matching")

        // Suppressed trigger stays suppressed while still matching, then clears once unmatched
        let suppressed: Set<UUID> = [tPower.id]
        let stillSuppressed = KeepAwakePolicy.prunedSuppressed(
            suppressed, triggers: [tPower], snapshot: acSnap, calendar: cal)
        expect(stillSuppressed == [tPower.id], "suppression persists while trigger still matches")
        let skipped = KeepAwakePolicy.evaluate(
            currentSource: nil, triggers: [tPower], suppressed: stillSuppressed, previousPower: .ac,
            snapshot: acSnap, policy: policy, calendar: cal)
        expect(skipped == .keepCurrent, "suppressed trigger does not immediately restart")
        let cleared = KeepAwakePolicy.prunedSuppressed(
            suppressed, triggers: [tPower], snapshot: nothingSnap, calendar: cal)
        expect(cleared.isEmpty, "suppression clears once trigger stops matching")
    }

    static func testBatteryAndPowerPolicy() {
        let cal = utcCalendar()
        let policy = KeepAwakeBatteryPolicy(
            endOnLowBattery: true, lowBatteryThreshold: 20,
            endOnPowerDisconnect: true,
            endClosedLidOnLowBattery: true, closedLidBatteryThreshold: 25)

        // Exact threshold stays on; below threshold ends
        let at20 = KeepAwakeSystemSnapshot(powerSource: .battery(percent: 20))
        let at20Reason = KeepAwakePolicy.powerEndReason(
            previousPower: .battery(percent: 21), currentPower: at20.powerSource, policy: policy)
        expect(at20Reason == nil, "at 20% threshold stays active")
        let at19 = KeepAwakeSystemSnapshot(powerSource: .battery(percent: 19))
        let at19Reason = KeepAwakePolicy.powerEndReason(
            previousPower: .battery(percent: 20), currentPower: at19.powerSource, policy: policy)
        expect(at19Reason == .lowBattery(percent: 19), "below 20% stops for low battery")

        // AC never triggers low battery
        let acReason = KeepAwakePolicy.powerEndReason(
            previousPower: .ac, currentPower: .ac, policy: policy)
        expect(acReason == nil, "AC ignores battery threshold")

        // Power disconnect only fires on AC -> battery transition
        let disconnectReason = KeepAwakePolicy.powerEndReason(
            previousPower: .ac, currentPower: .battery(percent: 90), policy: policy)
        expect(disconnectReason == .powerDisconnected, "AC to battery triggers disconnect cutoff")
        let stayBatReason = KeepAwakePolicy.powerEndReason(
            previousPower: .battery(percent: 90), currentPower: .battery(percent: 89), policy: policy)
        expect(stayBatReason == nil, "already on battery does not trigger disconnect cutoff")

        // Trigger won't auto-start when battery is already below threshold
        let appTrigger = KeepAwakeTrigger(kind: .app(bundleID: "com.test.App", onlyWhenFrontmost: false))
        let lowSnap = KeepAwakeSystemSnapshot(
            runningBundleIDs: ["com.test.App"], powerSource: .battery(percent: 15))
        let blocked = KeepAwakePolicy.evaluate(
            currentSource: nil, triggers: [appTrigger], suppressed: [], previousPower: nil,
            snapshot: lowSnap, policy: policy, calendar: cal)
        expect(blocked == .keepCurrent, "trigger blocked below low-battery threshold")

        // Closed-lid battery cutoff
        let endLid = KeepAwakePolicy.shouldEndClosedLid(powerSource: .battery(percent: 24), policy: policy)
        expect(endLid, "closed-lid ends below 25%")
        let keepLid = KeepAwakePolicy.shouldEndClosedLid(powerSource: .battery(percent: 25), policy: policy)
        expect(!keepLid, "closed-lid stays at 25%")
        let acLid = KeepAwakePolicy.shouldEndClosedLid(powerSource: .ac, policy: policy)
        expect(!acLid, "closed-lid stays on AC")
    }

    static func testDownloadsTracker() {
        expect(KeepAwakeDownloadTracker.isInProgressDownload(fileName: "installer.pkg.download"), "Safari .download")
        expect(KeepAwakeDownloadTracker.isInProgressDownload(fileName: "archive.zip.crdownload"), "Chrome .crdownload")
        expect(KeepAwakeDownloadTracker.isInProgressDownload(fileName: "video.mp4.part"), "Firefox .part")
        expect(KeepAwakeDownloadTracker.isInProgressDownload(fileName: "UPPER.CRDOWNLOAD"), "case-insensitive")
        expect(!KeepAwakeDownloadTracker.isInProgressDownload(fileName: ".hidden.part"), "ignores dotfiles")
        expect(!KeepAwakeDownloadTracker.isInProgressDownload(fileName: "finished.dmg"), "ignores completed file")

        var tracker = KeepAwakeDownloadTracker(gracePeriod: 10)
        let t0 = date(dayOffset: 0, hour: 12, minute: 0, second: 0)
        expect(!tracker.update(hasActiveDownloads: true, now: t0), "active download keeps running")
        expect(!tracker.update(hasActiveDownloads: false, now: t0.addingTimeInterval(5)), "first idle starts grace")
        expect(!tracker.update(hasActiveDownloads: false, now: t0.addingTimeInterval(14)), "9s idle still in grace")
        // Brief new download resets grace
        expect(!tracker.update(hasActiveDownloads: true, now: t0.addingTimeInterval(14.5)), "new download resets grace")
        expect(!tracker.update(hasActiveDownloads: false, now: t0.addingTimeInterval(20)), "idle again restarts grace")
        expect(!tracker.update(hasActiveDownloads: false, now: t0.addingTimeInterval(29)), "9s after restart still in grace")
        expect(tracker.update(hasActiveDownloads: false, now: t0.addingTimeInterval(30)), "10s idle ends session")
    }

    static func testPmsetParser() {
        let disabledSample = """
        System-wide power settings:
        Currently in use:
         lowpowermode         0
         SleepDisabled        1
         displaysleep         10
        """
        expect(PmsetParser.isSleepDisabled(in: disabledSample) == true, "parses SleepDisabled 1")

        let enabledSample = """
        System-wide power settings:
        \tSleepDisabled\t\t0
        """
        expect(PmsetParser.isSleepDisabled(in: enabledSample) == false, "parses SleepDisabled 0 with tabs")

        let prefixNoise = """
        SleepDisabledExtra 1
        displaysleep 10
        """
        expect(PmsetParser.isSleepDisabled(in: prefixNoise) == nil, "ignores similar prefix")
        expect(PmsetParser.isSleepDisabled(in: "") == nil, "empty output returns nil")
    }

    static func testCountdown() {
        let now = date(dayOffset: 0, hour: 10, minute: 0, second: 0)
        expect(KeepAwakeCountdown.label(until: now.addingTimeInterval(-1), now: now) == nil, "expired is nil")
        expect(KeepAwakeCountdown.label(until: now.addingTimeInterval(42), now: now) == "42s", "under a minute")
        expect(KeepAwakeCountdown.label(until: now.addingTimeInterval(15 * 60), now: now) == "15m", "15 minutes")
        expect(KeepAwakeCountdown.label(until: now.addingTimeInterval(3600), now: now) == "1h", "exact hour")
        let hm = KeepAwakeCountdown.label(until: now.addingTimeInterval(2 * 3600 + 15 * 60), now: now)
        expect(hm == "2h 15m", "hours and minutes")

        let delaySec = KeepAwakeCountdown.nextTickDelay(until: now.addingTimeInterval(30), now: now)
        expect(delaySec != nil && delaySec! <= 1.0, "1s cadence under a minute")
        let delayMin = KeepAwakeCountdown.nextTickDelay(until: now.addingTimeInterval(5 * 60 + 25), now: now)
        expect(delayMin != nil && abs(delayMin! - 25) < 0.01, "aligned to minute boundary")
    }

    static func testPresets() {
        let cleaned = KeepAwakePresets.sanitized([3600, 30, 900, 3600, -10, 999_999])
        expect(cleaned == [900, 3600], "filters invalid/duplicates and sorts")
        expect(KeepAwakePresets.sanitized([]) == KeepAwakePresets.defaults, "empty falls back to defaults")
        expect(KeepAwakePresets.clampedBatteryThreshold(2) == 5, "clamps low battery floor")
        expect(KeepAwakePresets.clampedBatteryThreshold(90) == 50, "clamps low battery ceiling")
    }

    static func testPersistedSessionRestore() {
        let now = date(dayOffset: 0, hour: 12, minute: 0)
        let indefinite = KeepAwakePersistedSession(reason: .indefinite)
        let encoded = try? JSONEncoder().encode(indefinite)
        let decoded = encoded.flatMap { try? JSONDecoder().decode(KeepAwakePersistedSession.self, from: $0) }
        expect(decoded == indefinite, "indefinite session round-trips through JSON")
        let restoredIndef = indefinite.restorable(now: now, runningBundleIDs: [])
        expect(restoredIndef?.reason == .indefinite && restoredIndef?.end == nil, "indefinite restores")

        let futureEnd = now.addingTimeInterval(1800)
        let timed = KeepAwakePersistedSession(reason: .until(futureEnd))
        let restoredTimed = timed.restorable(now: now, runningBundleIDs: [])
        expect(restoredTimed?.end == futureEnd, "future timed session restores")

        let expired = KeepAwakePersistedSession(reason: .until(now.addingTimeInterval(-60)))
        expect(expired.restorable(now: now, runningBundleIDs: []) == nil, "expired timed session drops")

        let appBound = KeepAwakePersistedSession(
            reason: .whileAppRunning(bundleID: "com.apple.Safari", name: "Safari"))
        expect(
            appBound.restorable(now: now, runningBundleIDs: ["com.apple.Safari"]) != nil,
            "running app session restores while app is open")
        expect(
            appBound.restorable(now: now, runningBundleIDs: []) == nil,
            "running app session drops once app closed")

        let downloads = KeepAwakePersistedSession(reason: .whileDownloading)
        expect(
            downloads.restorable(now: now, runningBundleIDs: [])?.reason == .whileDownloading,
            "download session restores")
    }
}
