import Foundation

@main
@MainActor
struct KeyboardCleanTests {
    static var failures = 0

    static func main() {
        testSafetyPolicy()
        testChordUnlockDetector()
        testRapidEscapeDetector()
        testPointerHitPolicy()
        testStateMachineLifecycle()
        testFormatting()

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

    // MARK: - Safety Policy

    private static func testSafetyPolicy() {
        check(
            "zero duration remains manual when clamped",
            KeyboardCleanSafetyPolicy.clampedConfiguredDuration(0) == 0
        )
        check(
            "negative duration clamps to zero",
            KeyboardCleanSafetyPolicy.clampedConfiguredDuration(-10) == 0
        )
        check(
            "very short positive duration clamps up to minimum timeout",
            KeyboardCleanSafetyPolicy.clampedConfiguredDuration(3)
                == KeyboardCleanSafetyPolicy.minimumTimeoutSeconds
        )
        check(
            "overly long configured duration clamps to maximum configured timeout",
            KeyboardCleanSafetyPolicy.clampedConfiguredDuration(9_999)
                == KeyboardCleanSafetyPolicy.maximumConfiguredSeconds
        )
        check(
            "manual unlock allowed when pointer is unlocked",
            KeyboardCleanSafetyPolicy.effectiveDuration(configuredSeconds: 0, lockPointer: false)
                == nil
        )
        check(
            "pointer lock enforces mandatory finite timeout even when timer is off",
            KeyboardCleanSafetyPolicy.effectiveDuration(configuredSeconds: 0, lockPointer: true)
                == KeyboardCleanSafetyPolicy.mandatoryPointerLockSeconds
        )
        check(
            "pointer lock preserves configured finite duration",
            KeyboardCleanSafetyPolicy.effectiveDuration(configuredSeconds: 120, lockPointer: true)
                == 120
        )

        let now = Date(timeIntervalSince1970: 1_000)
        let current = now.addingTimeInterval(40)
        let extended = KeyboardCleanSafetyPolicy.extendedDeadline(current: current, now: now)
        check(
            "extend adds 30 seconds to active deadline",
            abs(extended.timeIntervalSince(now) - 70) < 0.001
        )

        let nearCap = now.addingTimeInterval(
            TimeInterval(KeyboardCleanSafetyPolicy.maximumSessionSeconds - 10))
        let capped = KeyboardCleanSafetyPolicy.extendedDeadline(current: nearCap, now: now)
        check(
            "extend clamps to maximum session cap",
            abs(
                capped.timeIntervalSince(now)
                    - TimeInterval(KeyboardCleanSafetyPolicy.maximumSessionSeconds)) < 0.001
        )

        let expired = now.addingTimeInterval(-20)
        let recovered = KeyboardCleanSafetyPolicy.extendedDeadline(current: expired, now: now)
        check(
            "extend from already-passed deadline advances from now",
            abs(
                recovered.timeIntervalSince(now)
                    - TimeInterval(KeyboardCleanSafetyPolicy.extendStepSeconds)) < 0.001
        )
    }

    // MARK: - Unlock Detector (Chords)

    private static func testChordUnlockDetector() {
        var escapeDetector = KeyboardCleanUnlockDetector(shortcut: .commandOptionControlEscape)
        check(
            "⌃⌥⌘Esc triggers unlock",
            escapeDetector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.escape,
                modifiers: [.command, .option, .control],
                isAutoRepeat: false,
                timestamp: 10
            ) == .unlock
        )
        check(
            "auto-repeated ⌃⌥⌘Esc is ignored",
            escapeDetector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.escape,
                modifiers: [.command, .option, .control],
                isAutoRepeat: true,
                timestamp: 10.1
            ) == .none
        )
        check(
            "⌥⌘Esc without Control does not unlock",
            escapeDetector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.escape,
                modifiers: [.command, .option],
                isAutoRepeat: false,
                timestamp: 11
            ) == .none
        )
        check(
            "extra Shift modifier does not match ⌃⌥⌘Esc",
            escapeDetector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.escape,
                modifiers: [.command, .option, .control, .shift],
                isAutoRepeat: false,
                timestamp: 12
            ) == .none
        )

        var uDetector = KeyboardCleanUnlockDetector(shortcut: .commandOptionControlU)
        check(
            "⌃⌥⌘U triggers unlock",
            uDetector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.ansiU,
                modifiers: [.command, .option, .control],
                isAutoRepeat: false,
                timestamp: 20
            ) == .unlock
        )
        check(
            "⌃⌥⌘Esc does not trigger when shortcut is ⌃⌥⌘U",
            uDetector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.escape,
                modifiers: [.command, .option, .control],
                isAutoRepeat: false,
                timestamp: 21
            ) == .none
        )
    }

    // MARK: - Unlock Detector (Rapid Escape)

    private static func testRapidEscapeDetector() {
        var detector = KeyboardCleanUnlockDetector(shortcut: .rapidEscape)

        for index in 1...4 {
            let outcome = detector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.escape,
                modifiers: [],
                isAutoRepeat: false,
                timestamp: 100 + Double(index) * 0.25
            )
            check(
                "rapid escape press \(index) reports progress",
                outcome == .progress(count: index, required: 5)
            )
        }
        check(
            "auto-repeat during rapid escape is ignored",
            detector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.escape,
                modifiers: [],
                isAutoRepeat: true,
                timestamp: 101.05
            ) == .none
        )
        check(
            "5th rapid escape unlocks",
            detector.processKeyDown(
                keyCode: KeyboardCleanKeyCode.escape,
                modifiers: [],
                isAutoRepeat: false,
                timestamp: 101.2
            ) == .unlock
        )
        check("rapid escape resets count after unlock", detector.rapidEscapeCount == 0)

        // Interleaved non-Escape key resets progress (wiping across the keyboard).
        _ = detector.processKeyDown(
            keyCode: KeyboardCleanKeyCode.escape, modifiers: [], isAutoRepeat: false, timestamp: 200)
        _ = detector.processKeyDown(
            keyCode: KeyboardCleanKeyCode.escape, modifiers: [], isAutoRepeat: false, timestamp: 200.2)
        _ = detector.processKeyDown(
            keyCode: 0, modifiers: [], isAutoRepeat: false, timestamp: 200.4)
        check("other key resets rapid escape counter", detector.rapidEscapeCount == 0)

        // Window expiry drops stale presses.
        _ = detector.processKeyDown(
            keyCode: KeyboardCleanKeyCode.escape, modifiers: [], isAutoRepeat: false, timestamp: 300)
        _ = detector.processKeyDown(
            keyCode: KeyboardCleanKeyCode.escape, modifiers: [], isAutoRepeat: false, timestamp: 300.2)
        let afterGap = detector.processKeyDown(
            keyCode: KeyboardCleanKeyCode.escape, modifiers: [], isAutoRepeat: false, timestamp: 305)
        check(
            "expired escape presses drop outside window",
            afterGap == .progress(count: 1, required: 5)
        )

        // Non-monotonic clock step clears stale history.
        let backward = detector.processKeyDown(
            keyCode: KeyboardCleanKeyCode.escape, modifiers: [], isAutoRepeat: false, timestamp: 100)
        check(
            "backward timestamp clears prior rapid escape history",
            backward == .progress(count: 1, required: 5)
        )
    }

    // MARK: - Pointer Hit Policy

    private static func testPointerHitPolicy() {
        let quartz = KeyboardCleanRect.fromAppKit(
            x: 100, y: 200, width: 160, height: 40, primaryScreenHeight: 1080)
        check(
            "AppKit to Quartz rect flips y around primary screen height",
            quartz == KeyboardCleanRect(x: 100, y: 840, width: 160, height: 40)
        )

        var filter = KeyboardCleanPointerFilter(allowedRects: [quartz])

        check(
            "left down inside Unlock rect is allowed",
            filter.evaluate(kind: .leftDown, location: KeyboardCleanPoint(x: 150, y: 860))
                == .allow
        )
        check(
            "drag from allowed press stays allowed even if cursor drifts slightly",
            filter.evaluate(kind: .leftDragged, location: KeyboardCleanPoint(x: 270, y: 860))
                == .allow
        )
        check(
            "left up completes allowed press",
            filter.evaluate(kind: .leftUp, location: KeyboardCleanPoint(x: 270, y: 860)) == .allow
        )
        check(
            "subsequent drag without allowed press is blocked",
            filter.evaluate(kind: .leftDragged, location: KeyboardCleanPoint(x: 150, y: 860))
                == .block
        )
        check(
            "left down outside Unlock rect is blocked",
            filter.evaluate(kind: .leftDown, location: KeyboardCleanPoint(x: 10, y: 10)) == .block
        )
        check(
            "left up after blocked down is blocked",
            filter.evaluate(kind: .leftUp, location: KeyboardCleanPoint(x: 150, y: 860)) == .block
        )
        check(
            "scroll wheel inside Unlock rect is still blocked",
            filter.evaluate(kind: .scroll, location: KeyboardCleanPoint(x: 150, y: 860)) == .block
        )
        check(
            "right/other mouse click inside Unlock rect is still blocked",
            filter.evaluate(kind: .secondaryDown, location: KeyboardCleanPoint(x: 150, y: 860))
                == .block
        )
    }

    // MARK: - State Machine

    private static func testStateMachineLifecycle() {
        var machine = KeyboardCleanStateMachine()
        let start = Date(timeIntervalSince1970: 5_000)

        check("starts idle", !machine.snapshot.isLocked && machine.snapshot.totalBlockedCount == 0)

        machine.recordBlocked(keys: 5)
        check("ignores blocked counts while idle", machine.snapshot.totalBlockedCount == 0)

        machine.engage(
            lockPointer: true,
            configuredDuration: 0,
            shortcut: .commandOptionControlEscape,
            now: start
        )
        check("engages locked state", machine.snapshot.isLocked && machine.snapshot.lockPointer)
        check(
            "pointer lock enforces mandatory 60s deadline",
            machine.snapshot.remainingSeconds(at: start) == 60
        )
        check(
            "progress fraction is 0.5 halfway through countdown",
            abs((machine.snapshot.progressFraction(at: start.addingTimeInterval(30)) ?? -1) - 0.5)
                < 0.001
        )

        machine.recordBlocked(keys: 12, media: 2, pointer: 3)
        check(
            "accumulates blocked counts across categories",
            machine.snapshot.blockedKeyCount == 12
                && machine.snapshot.blockedMediaCount == 2
                && machine.snapshot.blockedPointerCount == 3
                && machine.snapshot.totalBlockedCount == 17
        )

        let mid = start.addingTimeInterval(20)
        check("extend returns true while below cap", machine.extend(by: 30, now: mid))
        check(
            "remaining time increases by 30s after extend",
            abs((machine.snapshot.remainingSeconds(at: mid) ?? 0) - 70) < 0.001
        )
        check(
            "progress fraction stays bounded at <= 1.0 after extend",
            (machine.snapshot.progressFraction(at: mid) ?? 2) <= 1.0
        )

        check("not expired before deadline", !machine.isExpired(at: start.addingTimeInterval(89)))
        check("expired at deadline", machine.isExpired(at: start.addingTimeInterval(90)))

        let summary = machine.unlock(reason: .timeout, now: start.addingTimeInterval(90))
        check(
            "unlock returns summary with blocked count and elapsed time",
            summary?.reason == .timeout
                && summary?.blockedTotal == 17
                && abs((summary?.elapsed ?? 0) - 90) < 0.001
        )
        check("returns to idle after unlock", !machine.snapshot.isLocked)
        check(
            "second unlock is idempotent",
            machine.unlock(reason: .button, now: start.addingTimeInterval(91)) == nil
        )
    }

    // MARK: - Formatting

    private static func testFormatting() {
        check("countdown 0s formats 0:00", KeyboardCleanFormatting.countdown(remainingSeconds: 0) == "0:00")
        check(
            "countdown rounds fractional second upward",
            KeyboardCleanFormatting.countdown(remainingSeconds: 0.2) == "0:01"
        )
        check(
            "countdown 60s formats 1:00",
            KeyboardCleanFormatting.countdown(remainingSeconds: 60) == "1:00"
        )
        check(
            "countdown 125s formats 2:05",
            KeyboardCleanFormatting.countdown(remainingSeconds: 125) == "2:05"
        )
        check(
            "unlocked message handles zero and positive counts",
            !KeyboardCleanFormatting.unlockedMessage(blockedTotal: 0).isEmpty
                && KeyboardCleanFormatting.unlockedMessage(blockedTotal: 9).contains("9")
        )
    }
}
