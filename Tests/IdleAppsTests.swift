import Foundation

@main
@MainActor
struct IdleAppsTests {
    static var failures = 0

    static func main() {
        testRuleSanitizationAndCoding()
        testTrackerLifecycleEvents()
        testSleepGapExclusion()
        testPauseGapExclusion()
        testSchedulerNextDeadlineZeroWakeupCases()
        testSchedulerDueActionsAndGuards()
        testImmediateHideCandidates()
        testLiveStateAndFormatting()
        testPresetCatalogFiltering()

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    private static func check(_ description: String, _ condition: @autoclosure () -> Bool) {
        if condition() {
            print("PASS  \(description)")
        } else {
            print("FAIL  \(description)")
            failures += 1
        }
    }

    // MARK: - Rules

    private static func testRuleSanitizationAndCoding() {
        let raw = [
            IdleAppRule(bundleID: "  com.apple.mail  ", action: .hide, idleMinutes: 0, isEnabled: true),
            IdleAppRule(bundleID: "COM.APPLE.MAIL", action: .quit, idleMinutes: 30, isEnabled: false),
            IdleAppRule(bundleID: "", action: .quit, idleMinutes: 15, isEnabled: true),
            IdleAppRule(bundleID: "com.rovapin.valcast.self", action: .quit, idleMinutes: 5, isEnabled: true),
            IdleAppRule(bundleID: "com.hnc.Discord", action: .quit, idleMinutes: 9999, isEnabled: true)
        ]

        let clean = IdleAppsBounds.sanitizedRules(raw, excludingBundleID: "com.rovapin.valcast.self")
        check("sanitized rules deduplicate, strip empty and self", clean.count == 2)
        check("first duplicate wins and trims whitespace", clean.first?.bundleID == "com.apple.mail")
        check("minutes clamp to lower bound", clean.first?.idleMinutes == 1)
        check("minutes clamp to upper bound", clean.last?.idleMinutes == 1440)

        let encoded = try? JSONEncoder().encode(clean)
        let decoded = encoded.flatMap { try? JSONDecoder().decode([IdleAppRule].self, from: $0) }
        check("rules round-trip through JSON Codable", decoded == clean)
    }

    // MARK: - Tracker lifecycle

    private static func testTrackerLifecycleEvents() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var tracker = IdleAppTracker()

        tracker.seed(
            runningApps: [
                .init(bundleID: "com.apple.Safari", isHidden: false, isFrontmost: true),
                .init(bundleID: "com.apple.mail", isHidden: false, isFrontmost: false),
                .init(bundleID: "com.hnc.Discord", isHidden: true, isFrontmost: false)
            ],
            at: t0)

        check("frontmost app has no idle timestamp", tracker.snapshot(for: "com.apple.Safari").idleSince == nil)
        check("background app starts idle at seed time", tracker.snapshot(for: "com.apple.mail").idleSince == t0)
        check("hidden app preserves hidden flag", tracker.snapshot(for: "com.hnc.Discord").isHidden)

        let t1 = t0.addingTimeInterval(120)
        tracker.handleActivate(bundleID: "com.apple.mail", at: t1)
        check("activating Mail marks it frontmost and clears idle", tracker.snapshot(for: "com.apple.mail").isFrontmost)
        check("activating Mail marks previous Safari idle at t1", tracker.snapshot(for: "com.apple.Safari").idleSince == t1)

        let t2 = t1.addingTimeInterval(60)
        tracker.handleLaunch(bundleID: "com.tinyspeck.slackmacgap", isHidden: false, isFrontmost: false, at: t2)
        check(
            "background launch seeds idleSince at launch time",
            tracker.snapshot(for: "com.tinyspeck.slackmacgap").idleSince == t2)

        let t3 = t2.addingTimeInterval(300)
        tracker.handleUnhide(bundleID: "com.hnc.Discord", at: t3)
        let discord = tracker.snapshot(for: "com.hnc.Discord")
        check("unhiding clears hidden flag", !discord.isHidden)
        check("unhiding resets idleSince so app gets a fresh window", discord.idleSince == t3)

        tracker.handleTerminate(bundleID: "com.hnc.Discord")
        check("terminating removes app from running snapshots", !tracker.snapshot(for: "com.hnc.Discord").isRunning)
    }

    // MARK: - Sleep & Pause exclusion

    private static func testSleepGapExclusion() {
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        var tracker = IdleAppTracker()
        tracker.seed(
            runningApps: [
                .init(bundleID: "com.apple.Safari", isHidden: false, isFrontmost: true),
                .init(bundleID: "com.hnc.Discord", isHidden: false, isFrontmost: false)
            ],
            at: t0)

        let rule = IdleAppRule(bundleID: "com.hnc.Discord", action: .quit, idleMinutes: 15, isEnabled: true)

        // Idle for 10 minutes before sleep.
        let sleepAt = t0.addingTimeInterval(10 * 60)
        tracker.handleWillSleep(at: sleepAt)
        check("no timer runs while Mac is asleep",
            IdleAppScheduler.nextDeadline(
                rules: [rule], tracker: tracker, now: sleepAt, isPaused: false, selfBundleID: nil) == nil)

        // Mac sleeps for 3 hours.
        let wakeAt = sleepAt.addingTimeInterval(3 * 3600)
        tracker.handleDidWake(at: wakeAt)

        // Right after waking, Discord must still have 5 minutes left — NOT immediately quit!
        let dueOnWake = IdleAppScheduler.dueActions(
            rules: [rule], tracker: tracker, now: wakeAt, isPaused: false, selfBundleID: nil)
        check("waking after 3h sleep does not immediately quit 15m idle app", dueOnWake.isEmpty)

        let next = IdleAppScheduler.nextDeadline(
            rules: [rule], tracker: tracker, now: wakeAt, isPaused: false, selfBundleID: nil)
        let expectedDeadline = wakeAt.addingTimeInterval(5 * 60)
        check("post-wake deadline preserves exact remaining 5 minutes", next == expectedDeadline)
    }

    private static func testPauseGapExclusion() {
        let t0 = Date(timeIntervalSince1970: 3_000_000)
        var tracker = IdleAppTracker()
        tracker.seed(
            runningApps: [.init(bundleID: "com.apple.mail", isHidden: false, isFrontmost: false)],
            at: t0)

        let rule = IdleAppRule(bundleID: "com.apple.mail", action: .hide, idleMinutes: 10, isEnabled: true)
        let pauseAt = t0.addingTimeInterval(4 * 60)
        tracker.handlePause(at: pauseAt)
        check("paused tracker schedules no timer",
            IdleAppScheduler.nextDeadline(
                rules: [rule], tracker: tracker, now: pauseAt, isPaused: true, selfBundleID: nil) == nil)

        let resumeAt = pauseAt.addingTimeInterval(60 * 60)
        tracker.handleResume(at: resumeAt)
        let next = IdleAppScheduler.nextDeadline(
            rules: [rule], tracker: tracker, now: resumeAt, isPaused: false, selfBundleID: nil)
        check("resuming after 1h pause preserves remaining 6 minutes", next == resumeAt.addingTimeInterval(6 * 60))
    }

    // MARK: - Scheduler

    private static func testSchedulerNextDeadlineZeroWakeupCases() {
        let t0 = Date(timeIntervalSince1970: 4_000_000)
        var tracker = IdleAppTracker()
        tracker.seed(
            runningApps: [
                .init(bundleID: "com.apple.mail", isHidden: true, isFrontmost: false),
                .init(bundleID: "com.apple.Safari", isHidden: false, isFrontmost: true),
                .init(bundleID: "com.hnc.Discord", isHidden: true, isFrontmost: false)
            ],
            at: t0)

        check("empty rules returns nil deadline",
            IdleAppScheduler.nextDeadline(rules: [], tracker: tracker, now: t0, isPaused: false, selfBundleID: nil) == nil)

        let disabledRule = IdleAppRule(bundleID: "com.hnc.Discord", action: .quit, idleMinutes: 5, isEnabled: false)
        check("all disabled rules returns nil deadline",
            IdleAppScheduler.nextDeadline(
                rules: [disabledRule], tracker: tracker, now: t0, isPaused: false, selfBundleID: nil) == nil)

        let frontmostRule = IdleAppRule(bundleID: "com.apple.Safari", action: .quit, idleMinutes: 5, isEnabled: true)
        let alreadyHiddenHideRule = IdleAppRule(bundleID: "com.apple.mail", action: .hide, idleMinutes: 5, isEnabled: true)
        check("frontmost and already-hidden hide rules return nil deadline",
            IdleAppScheduler.nextDeadline(
                rules: [frontmostRule, alreadyHiddenHideRule],
                tracker: tracker,
                now: t0,
                isPaused: false,
                selfBundleID: nil) == nil)

        // A hidden app with a QUIT rule still needs to fire!
        let hiddenQuitRule = IdleAppRule(bundleID: "com.hnc.Discord", action: .quit, idleMinutes: 20, isEnabled: true)
        let quitDeadline = IdleAppScheduler.nextDeadline(
            rules: [alreadyHiddenHideRule, hiddenQuitRule],
            tracker: tracker,
            now: t0,
            isPaused: false,
            selfBundleID: nil)
        check("hidden app with quit rule still schedules its deadline",
            quitDeadline == t0.addingTimeInterval(20 * 60))

        // Earliest among multiple running apps wins.
        tracker.handleLaunch(
            bundleID: "com.tinyspeck.slackmacgap", isHidden: false, isFrontmost: false,
            at: t0.addingTimeInterval(60))
        let slackRule = IdleAppRule(bundleID: "com.tinyspeck.slackmacgap", action: .hide, idleMinutes: 10, isEnabled: true)
        let minDeadline = IdleAppScheduler.nextDeadline(
            rules: [hiddenQuitRule, slackRule],
            tracker: tracker,
            now: t0.addingTimeInterval(60),
            isPaused: false,
            selfBundleID: nil)
        check("scheduler picks exact minimum deadline across running apps",
            minDeadline == t0.addingTimeInterval(11 * 60))
    }

    private static func testSchedulerDueActionsAndGuards() {
        let t0 = Date(timeIntervalSince1970: 5_000_000)
        var tracker = IdleAppTracker()
        tracker.seed(
            runningApps: [
                .init(bundleID: "com.rovapin.valcast.app", isHidden: false, isFrontmost: false),
                .init(bundleID: "com.apple.Safari", isHidden: false, isFrontmost: true),
                .init(bundleID: "com.apple.mail", isHidden: false, isFrontmost: false),
                .init(bundleID: "com.hnc.Discord", isHidden: false, isFrontmost: false)
            ],
            at: t0)

        let rules = [
            IdleAppRule(bundleID: "com.rovapin.valcast.app", action: .quit, idleMinutes: 1, isEnabled: true),
            IdleAppRule(bundleID: "com.apple.Safari", action: .hide, idleMinutes: 1, isEnabled: true),
            IdleAppRule(bundleID: "com.apple.mail", action: .hide, idleMinutes: 5, isEnabled: true),
            IdleAppRule(bundleID: "com.hnc.Discord", action: .quit, idleMinutes: 10, isEnabled: true)
        ]

        let t6 = t0.addingTimeInterval(6 * 60)
        let dueAt6 = IdleAppScheduler.dueActions(
            rules: rules, tracker: tracker, now: t6, isPaused: false, selfBundleID: "com.rovapin.valcast.app")
        check("never acts on self or frontmost app", dueAt6.map(\.normalizedBundleID) == ["com.apple.mail"])

        // Acting hide marks Mail hidden so it does not fire again.
        tracker.markActedHide(bundleID: "com.apple.mail")
        let dueAfterHide = IdleAppScheduler.dueActions(
            rules: rules, tracker: tracker, now: t6, isPaused: false, selfBundleID: "com.rovapin.valcast.app")
        check("hide rule does not re-fire once app is hidden", dueAfterHide.isEmpty)

        // Protection defers Discord past t10.
        let t10 = t0.addingTimeInterval(10 * 60)
        tracker.markProtected(bundleID: "com.hnc.Discord", reason: .playingAudio, until: t10.addingTimeInterval(60))
        let dueWhileProtected = IdleAppScheduler.dueActions(
            rules: rules, tracker: tracker, now: t10, isPaused: false, selfBundleID: "com.rovapin.valcast.app")
        check("protected audio app is skipped until deferral expires", dueWhileProtected.isEmpty)

        let t11 = t10.addingTimeInterval(60)
        let dueAfterDeferral = IdleAppScheduler.dueActions(
            rules: rules, tracker: tracker, now: t11, isPaused: false, selfBundleID: "com.rovapin.valcast.app")
        check(
            "protected app becomes due once deferral expires",
            dueAfterDeferral.map(\.normalizedBundleID) == ["com.hnc.discord"])

        // Termination refused resets idle window so it waits another full timeout.
        tracker.markTerminationRefused(bundleID: "com.hnc.Discord", at: t11)
        let dueAfterRefusal = IdleAppScheduler.dueActions(
            rules: rules, tracker: tracker, now: t11.addingTimeInterval(60), isPaused: false, selfBundleID: "com.rovapin.valcast.app")
        check("refused termination resets idle clock instead of looping", dueAfterRefusal.isEmpty)
    }

    private static func testImmediateHideCandidates() {
        let t0 = Date(timeIntervalSince1970: 6_000_000)
        var tracker = IdleAppTracker()
        tracker.seed(
            runningApps: [
                .init(bundleID: "com.apple.Safari", isHidden: false, isFrontmost: true),
                .init(bundleID: "com.apple.mail", isHidden: false, isFrontmost: false),
                .init(bundleID: "com.hnc.Discord", isHidden: true, isFrontmost: false),
                .init(bundleID: "com.tinyspeck.slackmacgap", isHidden: false, isFrontmost: false)
            ],
            at: t0)

        let rules = [
            IdleAppRule(bundleID: "com.apple.Safari", action: .hide, idleMinutes: 10, isEnabled: true),
            IdleAppRule(bundleID: "com.apple.mail", action: .hide, idleMinutes: 15, isEnabled: true),
            IdleAppRule(bundleID: "com.hnc.Discord", action: .quit, idleMinutes: 15, isEnabled: true),
            IdleAppRule(bundleID: "com.tinyspeck.slackmacgap", action: .quit, idleMinutes: 30, isEnabled: true)
        ]

        let candidates = IdleAppScheduler.immediateHideCandidates(
            rules: rules, tracker: tracker, selfBundleID: nil)
        check(
            "immediate hide skips frontmost and already-hidden apps",
            candidates.map(\.id) == ["com.apple.mail", "com.tinyspeck.slackmacgap"])
    }

    // MARK: - Live state & presets

    private static func testLiveStateAndFormatting() {
        let t0 = Date(timeIntervalSince1970: 7_000_000)
        let enUS = Locale(identifier: "en_US")
        let rule = IdleAppRule(bundleID: "com.apple.mail", action: .hide, idleMinutes: 15, isEnabled: true)

        let countingSnapshot = IdleAppRuntimeSnapshot(
            bundleID: "com.apple.mail",
            isRunning: true,
            isFrontmost: false,
            isHidden: false,
            idleSince: t0,
            deferredUntil: nil,
            protectionReason: nil)
        let t12 = t0.addingTimeInterval(12 * 60)
        let state = IdleAppScheduler.liveState(for: rule, snapshot: countingSnapshot, now: t12, isPaused: false)
        check(
            "live state computes exact elapsed and remaining time",
            state == .countingDown(idleElapsed: 12 * 60, remaining: 3 * 60, action: .hide))
        check(
            "status label renders elapsed and remaining countdown",
            IdleAppScheduler.statusLabel(for: state, locale: enUS) == "Idle 12m — hides in 3m")

        let protectedSnapshot = IdleAppRuntimeSnapshot(
            bundleID: "com.apple.mail",
            isRunning: true,
            isFrontmost: false,
            isHidden: false,
            idleSince: t0,
            deferredUntil: t12.addingTimeInterval(60),
            protectionReason: .fullscreenWindow)
        let protectedState = IdleAppScheduler.liveState(
            for: rule, snapshot: protectedSnapshot, now: t12, isPaused: false)
        check(
            "live state reflects active safety protection",
            protectedState == .protected(.fullscreenWindow, idleElapsed: 12 * 60))

        let disabledRule = IdleAppRule(bundleID: "com.apple.mail", action: .hide, idleMinutes: 15, isEnabled: false)
        check(
            "disabled rule reports disabled state",
            IdleAppScheduler.liveState(for: disabledRule, snapshot: countingSnapshot, now: t12, isPaused: false) == .disabled)
    }

    private static func testPresetCatalogFiltering() {
        let configured = [
            IdleAppRule(bundleID: "COM.APPLE.MAIL", action: .hide, idleMinutes: 15, isEnabled: true)
        ]
        let installed: Set<String> = ["com.apple.mail", "com.hnc.Discord", "com.apple.MobileSMS"]
        let suggested = IdleAppPresetCatalog.suggestedPresets(
            excluding: configured, installedBundleIDs: installed)
        check(
            "presets exclude configured apps and filter to installed apps",
            Set(suggested.map(\.id)) == ["com.hnc.discord", "com.apple.mobilesms"])
    }
}
