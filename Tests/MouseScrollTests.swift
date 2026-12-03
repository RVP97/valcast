import Foundation

@main
@MainActor
struct MouseScrollTests {
    static var failures = 0

    static func main() {
        testEventClassification()
        testPhysicsConservationAcrossRefreshRates()
        testPhysicsDirectionReversalAndClamp()
        testAccelerationCurve()
        testDirectionReversalAndDiscreteRouting()
        testModifierRouting()
        testPerAppExceptions()
        testSideButtonsAndMiddleClick()
        testPresetAndBounds()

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

    // MARK: - Classification

    private static func testEventClassification() {
        let discrete = MouseScrollInputEvent(deltaY: -1, isContinuous: false, scrollPhase: 0, momentumPhase: 0)
        check(
            "discrete mouse wheel classifies accurately",
            MouseScrollEventClassifier.classify(discrete) == .discreteMouseWheel
        )

        let trackpad = MouseScrollInputEvent(deltaY: -4, isContinuous: true, scrollPhase: 2, momentumPhase: 0)
        check(
            "continuous trackpad scroll is not treated as mouse wheel",
            MouseScrollEventClassifier.classify(trackpad) == .continuousDevice
        )

        let magicMouseMomentum = MouseScrollInputEvent(
            deltaY: -2, isContinuous: false, scrollPhase: 0, momentumPhase: 2
        )
        check(
            "Magic Mouse momentum phase is classified as continuous device",
            MouseScrollEventClassifier.classify(magicMouseMomentum) == .continuousDevice
        )

        let activePhase = MouseScrollInputEvent(
            deltaY: -2, isContinuous: false, scrollPhase: 1, momentumPhase: 0
        )
        check(
            "non-zero scrollPhase is classified as continuous device",
            MouseScrollEventClassifier.classify(activePhase) == .continuousDevice
        )

        let synthetic = MouseScrollInputEvent(
            deltaY: -3, isContinuous: false, scrollPhase: 0, momentumPhase: 0,
            userData: MouseScrollTag.synthetic
        )
        check(
            "tagged synthetic event is recognized regardless of continuous flag",
            MouseScrollEventClassifier.classify(synthetic) == .synthetic
        )
    }

    // MARK: - Physics

    private static func simulateScroll(
        impulseY: Double, duration: Double, hz: Double
    ) -> (total: Int, frames: Int, firstDelta: Int32) {
        var engine = MouseScrollPhysicsEngine()
        engine.enqueue(impulseX: 0, impulseY: impulseY, durationSeconds: duration, consumedModifiers: false)
        var total = 0
        var frames = 0
        var firstDelta: Int32 = 0
        let dt = 1.0 / hz
        while engine.isActive && frames < 1000 {
            let frame = engine.step(dt: dt)
            if frames == 0 { firstDelta = frame.deltaY }
            total += Int(frame.deltaY)
            frames += 1
            if !frame.isActive { break }
        }
        return (total, frames, firstDelta)
    }

    private static func testPhysicsConservationAcrossRefreshRates() {
        let run60 = simulateScroll(impulseY: -48, duration: 0.32, hz: 60)
        let run120 = simulateScroll(impulseY: -48, duration: 0.32, hz: 120)
        let run240 = simulateScroll(impulseY: -48, duration: 0.32, hz: 240)

        check("60 Hz conserves total pixel displacement", run60.total == -48)
        check("120 Hz conserves total pixel displacement", run120.total == -48)
        check("240 Hz conserves total pixel displacement", run240.total == -48)
        check("first frame responds immediately with non-zero movement", run120.firstDelta < 0)
        check("120 Hz settles cleanly in bounded frames", run120.frames > 15 && run120.frames < 80)

        var idleEngine = MouseScrollPhysicsEngine()
        let idleFrame = idleEngine.step(dt: 1.0 / 120.0)
        check("idle engine stays inactive and emits zero", !idleFrame.isActive && idleFrame.deltaX == 0 && idleFrame.deltaY == 0)
    }

    private static func testPhysicsDirectionReversalAndClamp() {
        var engine = MouseScrollPhysicsEngine()
        engine.enqueue(impulseX: 0, impulseY: 200, durationSeconds: 0.32, consumedModifiers: false)
        _ = engine.step(dt: 1.0 / 120.0)
        check("engine is moving positive before reversal", engine.remainingY > 100)

        engine.enqueue(impulseX: 0, impulseY: -48, durationSeconds: 0.32, consumedModifiers: false)
        check("reversing direction cancels opposing remaining displacement immediately", engine.remainingY == -48)

        engine.enqueue(impulseX: 0, impulseY: -50_000, durationSeconds: 0.32, consumedModifiers: false)
        check("queued pixels clamp to safety ceiling", engine.remainingY == -MouseScrollPhysicsEngine.maxQueuedPixels)

        engine.reset()
        check("reset clears active state", !engine.isActive && engine.remainingX == 0 && engine.remainingY == 0)
    }

    // MARK: - Acceleration

    private static func testAccelerationCurve() {
        var accel = MouseScrollAcceleration()
        let first = accel.sample(directionX: 0, directionY: -1, at: 1.0, maxMultiplier: 2.5)
        check("first tick has 1.0x multiplier", first == 1.0)

        let slow = accel.sample(directionX: 0, directionY: -1, at: 1.5, maxMultiplier: 2.5)
        check("slow tick stays at 1.0x", slow == 1.0)

        var prev = 1.0
        var monotonic = true
        for step in 1...6 {
            let m = accel.sample(directionX: 0, directionY: -1, at: 1.5 + Double(step) * 0.04, maxMultiplier: 2.5)
            if m < prev { monotonic = false }
            prev = m
        }
        check("rapid same-direction ticks ramp monotonically", monotonic && prev > 2.4 && prev <= 2.5)

        let reversed = accel.sample(directionX: 0, directionY: 1, at: 1.80, maxMultiplier: 2.5)
        check("direction reversal resets acceleration back to 1.0x", reversed == 1.0)
    }

    // MARK: - Direction & Discrete Routing

    private static func testDirectionReversalAndDiscreteRouting() {
        var accel = MouseScrollAcceleration()
        var config = MouseScrollConfig()
        config.smoothEnabled = true
        config.reverseVertical = true
        config.reverseHorizontal = false

        let rawDown = MouseScrollInputEvent(deltaY: -1, timestamp: 1.0)
        let decision = MouseScrollPolicy.route(
            event: rawDown, frontmostBundleID: "com.apple.Safari", config: config, acceleration: &accel
        )
        if case .enqueueSmooth(let x, let y, let consumed) = decision {
            check("smooth + reverseVertical flips sign and scales by stepSize", x == 0 && y == 48 && !consumed)
        } else {
            check("smooth + reverseVertical produces enqueueSmooth", false)
        }

        config.smoothEnabled = false
        config.reverseVertical = true
        let discreteReversed = MouseScrollPolicy.route(
            event: rawDown, frontmostBundleID: "com.apple.Safari", config: config, acceleration: &accel
        )
        check(
            "discrete + reverseVertical rewrites delta in place",
            discreteReversed == .rewriteDiscrete(deltaX: 0, deltaY: 1, clearModifiers: false)
        )

        config.reverseVertical = false
        let untouched = MouseScrollPolicy.route(
            event: rawDown, frontmostBundleID: "com.apple.Safari", config: config, acceleration: &accel
        )
        check("smooth off + reverse off passes raw event through", untouched == .passThrough)

        let trackpad = MouseScrollInputEvent(deltaY: -5, isContinuous: true, scrollPhase: 2, timestamp: 1.0)
        config.smoothEnabled = true
        config.reverseVertical = true
        let trackpadDecision = MouseScrollPolicy.route(
            event: trackpad, frontmostBundleID: "com.apple.Safari", config: config, acceleration: &accel
        )
        check("trackpad events always pass through untouched", trackpadDecision == .passThrough)
    }

    // MARK: - Modifiers

    private static func testModifierRouting() {
        var accel = MouseScrollAcceleration()
        var config = MouseScrollConfig()
        config.smoothEnabled = true
        config.reverseVertical = true
        config.reverseHorizontal = false
        config.horizontalModifier = .shift
        config.boostModifier = .option
        config.boostMultiplier = 3
        config.bypassModifier = .command

        // Command+Scroll bypasses everything so zoom works natively.
        let cmdScroll = MouseScrollInputEvent(
            deltaY: -1, modifierFlags: MouseScrollModifier.command.eventFlagMask, timestamp: 1.0
        )
        check(
            "bypass modifier passes event through untouched",
            MouseScrollPolicy.route(
                event: cmdScroll, frontmostBundleID: "com.figma.Desktop", config: config, acceleration: &accel
            ) == .passThrough
        )

        // Shift+Scroll converts vertical delta into horizontal scroll.
        let shiftScroll = MouseScrollInputEvent(
            deltaY: -1, modifierFlags: MouseScrollModifier.shift.eventFlagMask, timestamp: 2.0
        )
        let horizontal = MouseScrollPolicy.route(
            event: shiftScroll, frontmostBundleID: "com.apple.Safari", config: config, acceleration: &accel
        )
        check(
            "horizontal modifier routes vertical wheel to X axis",
            horizontal == .enqueueSmooth(impulseX: -48, impulseY: 0, consumedModifiers: true)
        )

        // Option+Scroll boosts scroll speed by configured multiplier.
        let optionScroll = MouseScrollInputEvent(
            deltaY: -1, modifierFlags: MouseScrollModifier.option.eventFlagMask, timestamp: 3.0
        )
        let boosted = MouseScrollPolicy.route(
            event: optionScroll, frontmostBundleID: "com.apple.Safari", config: config, acceleration: &accel
        )
        check(
            "boost modifier multiplies scroll impulse",
            boosted == .enqueueSmooth(impulseX: 0, impulseY: 144, consumedModifiers: true)
        )

        // Shift+Option combines horizontal conversion + speed boost.
        let comboFlags = MouseScrollModifier.shift.eventFlagMask | MouseScrollModifier.option.eventFlagMask
        let comboScroll = MouseScrollInputEvent(deltaY: -1, modifierFlags: comboFlags, timestamp: 4.0)
        let combo = MouseScrollPolicy.route(
            event: comboScroll, frontmostBundleID: "com.apple.Safari", config: config, acceleration: &accel
        )
        check(
            "horizontal and boost modifiers combine cleanly",
            combo == .enqueueSmooth(impulseX: -144, impulseY: 0, consumedModifiers: true)
        )
    }

    // MARK: - Per-App Exceptions

    private static func testPerAppExceptions() {
        var config = MouseScrollConfig()
        config.smoothEnabled = true
        config.reverseVertical = true
        config.sideButtons = .standard
        config.exceptionMode = .blocklist
        config.appRules = [
            MouseScrollAppRule(bundleID: "org.blenderfoundation.blender", scope: .all),
            MouseScrollAppRule(bundleID: "com.apple.Terminal", scope: .smoothOnly),
            MouseScrollAppRule(bundleID: "com.microsoft.rdc.macos", scope: .reverseOnly)
        ]

        let blender = MouseScrollPolicy.effect(for: "org.blenderfoundation.BLENDER", config: config)
        check("blocklist .all matches case-insensitively and bypasses everything", blender == .bypassed)

        let terminal = MouseScrollPolicy.effect(for: "com.apple.Terminal", config: config)
        check(
            "blocklist .smoothOnly disables smooth but preserves reverse and buttons",
            !terminal.smoothEnabled && terminal.reverseVertical && terminal.buttonsEnabled
        )

        let rdc = MouseScrollPolicy.effect(for: "com.microsoft.rdc.macos", config: config)
        check(
            "blocklist .reverseOnly disables reverse but preserves smooth",
            rdc.smoothEnabled && !rdc.reverseVertical && !rdc.reverseHorizontal
        )

        config.exceptionMode = .allowlist
        config.appRules = [MouseScrollAppRule(bundleID: "com.apple.Safari", scope: .all)]
        check(
            "allowlist enables listed app",
            MouseScrollPolicy.effect(for: "com.apple.Safari", config: config).smoothEnabled
        )
        check(
            "allowlist bypasses unlisted app",
            MouseScrollPolicy.effect(for: "com.apple.Finder", config: config) == .bypassed
        )

        let sanitized = MouseScrollBounds.sanitizedRules([
            MouseScrollAppRule(bundleID: "  ", scope: .all),
            MouseScrollAppRule(bundleID: "com.apple.Safari", scope: .smoothOnly),
            MouseScrollAppRule(bundleID: "COM.APPLE.SAFARI", scope: .all)
        ])
        check(
            "sanitizedRules drops empty IDs and case-insensitive duplicates",
            sanitized == [MouseScrollAppRule(bundleID: "com.apple.Safari", scope: .smoothOnly)]
        )
    }

    // MARK: - Buttons

    private static func testSideButtonsAndMiddleClick() {
        var config = MouseScrollConfig()
        config.sideButtons = .standard
        config.middleClickAction = .closeTab
        var active: Set<Int64> = []

        let backDown = MouseScrollPolicy.buttonDecision(
            buttonNumber: 3, isDown: true, frontmostBundleID: "com.apple.Safari", config: config,
            activeRemappedButtons: &active
        )
        let backUp = MouseScrollPolicy.buttonDecision(
            buttonNumber: 3, isDown: false, frontmostBundleID: "com.apple.Safari", config: config,
            activeRemappedButtons: &active
        )
        let strayUp = MouseScrollPolicy.buttonDecision(
            buttonNumber: 3, isDown: false, frontmostBundleID: "com.apple.Safari", config: config,
            activeRemappedButtons: &active
        )
        check(
            "button 3 triggers navigateBack and suppresses its matching up",
            backDown == .trigger(.navigateBack) && backUp == .suppress
        )
        check("untracked button up passes through", strayUp == .passThrough)

        let forwardDown = MouseScrollPolicy.buttonDecision(
            buttonNumber: 4, isDown: true, frontmostBundleID: "com.apple.Safari", config: config,
            activeRemappedButtons: &active
        )
        check("button 4 triggers navigateForward", forwardDown == .trigger(.navigateForward))
        _ = MouseScrollPolicy.buttonDecision(
            buttonNumber: 4, isDown: false, frontmostBundleID: "com.apple.Safari", config: config,
            activeRemappedButtons: &active
        )

        config.sideButtons = .swapped
        let swapped3 = MouseScrollPolicy.buttonDecision(
            buttonNumber: 3, isDown: true, frontmostBundleID: "com.apple.Safari", config: config,
            activeRemappedButtons: &active
        )
        check("swapped mode maps button 3 to navigateForward", swapped3 == .trigger(.navigateForward))
        active.removeAll()

        let middle = MouseScrollPolicy.buttonDecision(
            buttonNumber: 2, isDown: true, frontmostBundleID: "com.apple.Safari", config: config,
            activeRemappedButtons: &active
        )
        check("middle click triggers configured action", middle == .trigger(.closeTab))
        active.removeAll()

        config.appRules = [MouseScrollAppRule(bundleID: "com.valvesoftware.steam", scope: .all)]
        let excludedBtn = MouseScrollPolicy.buttonDecision(
            buttonNumber: 3, isDown: true, frontmostBundleID: "com.valvesoftware.steam", config: config,
            activeRemappedButtons: &active
        )
        check("excluded app bypasses button remapping", excludedBtn == .passThrough)
    }

    // MARK: - Presets & Bounds

    private static func testPresetAndBounds() {
        var config = MouseScrollConfig()
        config.preset = .crisp
        check(
            "crisp preset resolves its tuned parameters",
            config.effectiveStepSize == 36 && config.effectiveDurationSeconds == 0.20
        )

        config.preset = .fluid
        check(
            "fluid preset resolves its tuned parameters",
            config.effectiveStepSize == 64 && config.effectiveDurationSeconds == 0.46
        )

        config.preset = .custom
        config.stepSize = 500
        config.durationMs = 10
        config.accelerationPercent = 999
        config.boostMultiplier = 99
        check(
            "custom parameters clamp safely to bounds",
            config.effectiveStepSize == 120
                && config.effectiveDurationSeconds == 0.10
                && config.effectiveAccelerationMax == 4.0
                && config.effectiveBoostMultiplier == 5.0
        )
    }
}
