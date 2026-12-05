import CoreGraphics
import Foundation

@main
@MainActor
struct WindowGesturesTests {
    static var failures = 0

    static func main() {
        testEightDirectionSwipeRecognition()
        testDeadzoneAndReturnCancellation()
        testAngularHysteresis()
        testFourDirectionMode()
        testStrongSwipeThreshold()
        testPinchStateMachineAndCancellation()
        testTargetZoneClassifier()
        testPerAppExclusionPolicy()
        testCompoundActionsAndPreviewFrames()
        testDockActionResolution()
        testMappingsAndSensitivityBounds()
        testDragSnapZones()
        testDragSnapRestore()
        testStrongVariantDetection()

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

    // MARK: - Swipe Recognition

    private static func testEightDirectionSwipeRecognition() {
        let cases: [(dx: CGFloat, dy: CGFloat, expected: WindowGestureDirection)] = [
            (-50, 0, .left),
            (50, 0, .right),
            (0, -50, .up),
            (0, 50, .down),
            (-40, -40, .upLeft),
            (40, -40, .upRight),
            (-40, 40, .downLeft),
            (40, 40, .downRight),
        ]

        for item in cases {
            var recognizer = WindowGestureSwipeRecognizer()
            recognizer.begin()
            let preview = recognizer.update(
                fingerDeltaX: item.dx,
                fingerDeltaY: item.dy,
                sensitivity: .normal,
                diagonalsEnabled: true
            )
            if case .preview(let direction, let isStrong, _) = preview {
                check("recognizes \(item.expected.rawValue) swipe", direction == item.expected && !isStrong)
            } else {
                check("recognizes \(item.expected.rawValue) swipe", false)
            }

            let commit = recognizer.end()
            check(
                "commits \(item.expected.rawValue) on end",
                commit == .commit(direction: item.expected, isStrong: false)
            )
        }
    }

    private static func testDeadzoneAndReturnCancellation() {
        var recognizer = WindowGestureSwipeRecognizer()
        recognizer.begin()

        let insideDeadzone = recognizer.update(
            fingerDeltaX: -12,
            fingerDeltaY: 4,
            sensitivity: .normal,
            diagonalsEnabled: true
        )
        check("stays idle inside deadzone", insideDeadzone == .idle)

        let entered = recognizer.update(
            fingerDeltaX: -30,
            fingerDeltaY: 0,
            sensitivity: .normal,
            diagonalsEnabled: true
        )
        if case .preview(let direction, _, _) = entered {
            check("engages once past deadzone", direction == .left)
        } else {
            check("engages once past deadzone", false)
        }

        let returned = recognizer.update(
            fingerDeltaX: 35,
            fingerDeltaY: 0,
            sensitivity: .normal,
            diagonalsEnabled: true
        )
        check("dragging back into deadzone clears preview", returned == .idle)

        let endResult = recognizer.end()
        check("releasing after returning to deadzone cancels cleanly", endResult == .cancelled)
    }

    private static func testAngularHysteresis() {
        var recognizer = WindowGestureSwipeRecognizer()
        recognizer.begin()

        // Lock onto Right (0 degrees).
        _ = recognizer.update(
            fingerDeltaX: 50,
            fingerDeltaY: 0,
            sensitivity: .normal,
            diagonalsEnabled: true
        )
        check("locks initially onto right", recognizer.lockedDirection == .right)

        // Drift to ~26 degrees (past 22.5 boundary, but within 22.5 + 8 = 30.5 hysteresis).
        _ = recognizer.update(
            fingerDeltaX: 0,
            fingerDeltaY: 24,
            sensitivity: .normal,
            diagonalsEnabled: true
        )
        check("hysteresis holds right across slight boundary drift", recognizer.lockedDirection == .right)

        // Drift clearly into Down-Right (~45 degrees).
        _ = recognizer.update(
            fingerDeltaX: 0,
            fingerDeltaY: 26,
            sensitivity: .normal,
            diagonalsEnabled: true
        )
        check("switches to downRight once past hysteresis band", recognizer.lockedDirection == .downRight)
    }

    private static func testFourDirectionMode() {
        var recognizer = WindowGestureSwipeRecognizer()
        recognizer.begin()

        let update = recognizer.update(
            fingerDeltaX: -45,
            fingerDeltaY: -35,
            sensitivity: .normal,
            diagonalsEnabled: false
        )
        if case .preview(let direction, _, _) = update {
            check("4-direction mode snaps diagonal input to dominant cardinal", direction == .left)
        } else {
            check("4-direction mode snaps diagonal input to dominant cardinal", false)
        }
    }

    private static func testStrongSwipeThreshold() {
        var recognizer = WindowGestureSwipeRecognizer()
        recognizer.begin()

        let normal = recognizer.update(
            fingerDeltaX: -60,
            fingerDeltaY: 0,
            sensitivity: .normal,
            diagonalsEnabled: true
        )
        if case .preview(let dir, let isStrong, _) = normal {
            check("moderate swipe is not strong", dir == .left && !isStrong)
        } else {
            check("moderate swipe is not strong", false)
        }

        let strong = recognizer.update(
            fingerDeltaX: -100,
            fingerDeltaY: 0,
            sensitivity: .normal,
            diagonalsEnabled: true
        )
        if case .preview(let dir, let isStrong, _) = strong {
            check("long swipe crosses strong threshold", dir == .left && isStrong)
        } else {
            check("long swipe crosses strong threshold", false)
        }

        let commit = recognizer.end()
        check("strong flag is preserved on commit", commit == .commit(direction: .left, isStrong: true))
    }

    // MARK: - Pinch

    private static func testPinchStateMachineAndCancellation() {
        var pinch = WindowGesturePinchRecognizer()
        pinch.begin()

        let tiny = pinch.update(magnificationDelta: -0.05, sensitivity: .normal, strongPinchEnabled: false)
        check("small pinch stays idle", tiny == .idle)

        let pinchIn = pinch.update(magnificationDelta: -0.20, sensitivity: .normal, strongPinchEnabled: false)
        if case .preview(let trigger, _) = pinchIn {
            check("pinch-in engages once past threshold", trigger == .pinchIn)
        } else {
            check("pinch-in engages once past threshold", false)
        }

        // With strong pinch disabled, pinching further still resolves to .pinchIn.
        let deepDisabled = pinch.update(magnificationDelta: -0.35, sensitivity: .normal, strongPinchEnabled: false)
        if case .preview(let trigger, _) = deepDisabled {
            check("strong pinch stays pinchIn when strongPinchEnabled is false", trigger == .pinchIn)
        } else {
            check("strong pinch stays pinchIn when strongPinchEnabled is false", false)
        }

        // Relax back toward zero to cancel.
        let relaxed = pinch.update(magnificationDelta: 0.56, sensitivity: .normal, strongPinchEnabled: false)
        check("relaxing pinch back to neutral cancels preview", relaxed == .idle)
        check("ending relaxed pinch returns cancelled", pinch.end() == .cancelled)

        // With strong pinch enabled, deep pinch escalates to .strongPinchIn.
        pinch.begin()
        let deepEnabled = pinch.update(magnificationDelta: -0.52, sensitivity: .normal, strongPinchEnabled: true)
        if case .preview(let trigger, _) = deepEnabled {
            check("deep pinch engages strongPinchIn when enabled", trigger == .strongPinchIn)
        } else {
            check("deep pinch engages strongPinchIn when enabled", false)
        }
        check("commits strongPinchIn on end", pinch.end() == .commit(trigger: .strongPinchIn))

        // Pinch out.
        pinch.begin()
        let out = pinch.update(magnificationDelta: 0.25, sensitivity: .normal, strongPinchEnabled: false)
        if case .preview(let trigger, _) = out {
            check("pinch-out engages past positive threshold", trigger == .pinchOut)
        } else {
            check("pinch-out engages past positive threshold", false)
        }
        check("commits pinchOut on end", pinch.end() == .commit(trigger: .pinchOut))
    }

    // MARK: - Target Zones & Exclusions

    private static func testTargetZoneClassifier() {
        let primary = WindowPlacementEngine.Screen(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleFrame: CGRect(x: 0, y: 33, width: 1728, height: 1084)
        )
        let safariWindow = WindowGestureCandidate(
            windowID: 101,
            pid: 500,
            bundleID: "com.apple.Safari",
            frame: CGRect(x: 100, y: 100, width: 1000, height: 700),
            layer: 0
        )
        let dockRect = CGRect(x: 400, y: 1050, width: 900, height: 67)
        let config = WindowGestureConfig.default

        let menuBar = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 500, y: 16),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: config
        )
        check("cursor in menu bar band classifies as menuBar", menuBar == .menuBar(screenID: 1))

        let notchSafeZone = CGRect(x: 720, y: 0, width: 288, height: 43)
        let inNotch = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 864, y: 16),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: config,
            excludedRects: [notchSafeZone]
        )
        check("cursor inside notch safe zone passes through", inNotch == .none)

        let besideNotch = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 500, y: 16),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: config,
            excludedRects: [notchSafeZone]
        )
        check("cursor beside notch still classifies as menuBar", besideNotch == .menuBar(screenID: 1))

        let expandedNotchZone = CGRect(x: 580, y: 0, width: 568, height: 230)
        let behindNotch = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 800, y: 120),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: config,
            excludedRects: [expandedNotchZone]
        )
        check("cursor over expanded notch ignores titlebar behind it", behindNotch == .none)

        let dock = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 600, y: 1080),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: config
        )
        check("cursor in dock rect classifies as dock", dock == .dock(cursor: CGPoint(x: 600, y: 1080)))

        // Full-screen transparent Dock overlay must NEVER swallow normal window scrolling!
        let fullScreenDockOverlay = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let bodyWithFullScreenDock = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 300, y: 400),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [fullScreenDockOverlay],
            modifierFlags: 0,
            config: config
        )
        check(
            "full-screen Dock overlay window never captures scrolling in window body",
            bodyWithFullScreenDock == .none
        )
        let screenWithVisibleDock = WindowPlacementEngine.Screen(
            id: 2,
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleFrame: CGRect(x: 0, y: 33, width: 1728, height: 1014)
        )
        let bottomDockFallback = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 600, y: 1080),
            screens: [screenWithVisibleDock],
            windows: [safariWindow],
            dockRects: [fullScreenDockOverlay],
            modifierFlags: 0,
            config: config
        )
        check(
            "visible bottom Dock strip still classifies as dock when overlay is filtered out",
            bottomDockFallback == .dock(cursor: CGPoint(x: 600, y: 1080))
        )

        let titlebar = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 300, y: 120),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: config
        )
        check("cursor in top 46pt classifies as titlebar", titlebar == .titlebar(window: safariWindow))

        let bodyNoMod = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 300, y: 400),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: config
        )
        check("cursor in window body without Supercharge passes through", bodyNoMod == .none)

        let bodySupercharge = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 300, y: 400),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: CGEventFlags.maskAlternate.rawValue,
            config: config
        )
        check(
            "cursor in window body with Option Supercharge captures window",
            bodySupercharge == .supercharge(window: safariWindow)
        )

        var excludedConfig = config
        excludedConfig.excludedBundleIDs = ["com.apple.safari"]
        let excluded = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 300, y: 120),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: excludedConfig
        )
        check("excluded app titlebar passes through", excluded == .none)

        let own = WindowGestureTargetClassifier.classify(
            cursor: CGPoint(x: 300, y: 120),
            screens: [primary],
            windows: [safariWindow],
            dockRects: [dockRect],
            modifierFlags: 0,
            config: config,
            ownBundleID: "com.apple.Safari"
        )
        check("own app bundle passes through", own == .none)
    }

    private static func testPerAppExclusionPolicy() {
        let cleaned = WindowGestureExclusionPolicy.sanitizedBundleIDs([
            "  com.apple.Safari ", "com.apple.safari", "", "   ", "com.valvesoftware.steam"
        ])
        check(
            "sanitization trims, removes blanks, and deduplicates case-insensitively",
            cleaned == ["com.apple.Safari", "com.valvesoftware.steam"]
        )
        check(
            "exclusion lookup is case-insensitive",
            WindowGestureExclusionPolicy.isExcluded(bundleID: "COM.APPLE.SAFARI", excludedBundleIDs: cleaned)
        )
        check(
            "non-excluded bundle returns false",
            !WindowGestureExclusionPolicy.isExcluded(bundleID: "com.apple.Finder", excludedBundleIDs: cleaned)
        )
    }

    // MARK: - Compound Actions & Preview Frames

    private static func testCompoundActionsAndPreviewFrames() {
        let screen = WindowPlacementEngine.Screen(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
            visibleFrame: CGRect(x: 0, y: 30, width: 1600, height: 970)
        )
        let normalContext = WindowGesturePreviewPlan.Context(
            windowFrame: CGRect(x: 200, y: 120, width: 800, height: 600),
            screens: [screen],
            gap: 0,
            isFullScreen: false,
            restoreFrame: nil,
            wrapsDisplays: true,
            keepsProportions: true,
            appName: "Safari"
        )

        // Swipe Left on ordinary window -> Left Half frame preview.
        let leftHalf = WindowGesturePreviewPlan.resolve(
            configuredAction: .leftHalfOrThird,
            isStrong: false,
            context: normalContext
        )
        check("leftHalfOrThird resolves to leftHalf on normal window", leftHalf?.action == .leftHalf)
        if case .frame(let rect, _, _) = leftHalf?.preview {
            check(
                "leftHalf preview matches WindowPlacementEngine rect",
                rect == CGRect(x: 0, y: 30, width: 800, height: 970)
            )
        } else {
            check("leftHalf produces frame preview", false)
        }

        // Swipe Left when already Left Half -> steps to Left Third!
        var alreadyLeft = normalContext
        alreadyLeft.windowFrame = CGRect(x: 0, y: 30, width: 800, height: 970)
        let leftThird = WindowGesturePreviewPlan.resolve(
            configuredAction: .leftHalfOrThird,
            isStrong: false,
            context: alreadyLeft
        )
        check("leftHalfOrThird escalates to firstThird when already Left Half", leftThird?.action == .firstThird)

        // Swipe Up on ordinary window -> Maximize; when already maximized -> Full Screen!
        let maxRes = WindowGesturePreviewPlan.resolve(
            configuredAction: .maximizeOrFullScreen,
            isStrong: false,
            context: normalContext
        )
        check("maximizeOrFullScreen resolves to maximize first", maxRes?.action == .maximize)

        var alreadyMax = normalContext
        alreadyMax.windowFrame = screen.visibleFrame
        let fullRes = WindowGesturePreviewPlan.resolve(
            configuredAction: .maximizeOrFullScreen,
            isStrong: false,
            context: alreadyMax
        )
        check(
            "maximizeOrFullScreen escalates to toggleFullScreen when already maximized",
            fullRes?.action == .toggleFullScreen
        )

        // Swipe Down -> Restore when restoreFrame exists, Minimize otherwise, Hide on strong flick!
        let minRes = WindowGesturePreviewPlan.resolve(
            configuredAction: .restoreOrMinimize,
            isStrong: false,
            context: normalContext
        )
        check("restoreOrMinimize minimizes when no restoreFrame is saved", minRes?.action == .minimize)

        var withRestore = alreadyLeft
        withRestore.restoreFrame = CGRect(x: 200, y: 120, width: 800, height: 600)
        let restoreRes = WindowGesturePreviewPlan.resolve(
            configuredAction: .restoreOrMinimize,
            isStrong: false,
            context: withRestore
        )
        check("restoreOrMinimize restores when saved restoreFrame differs", restoreRes?.action == .restore)
        if case .frame(let rect, _, _) = restoreRes?.preview {
            check("restore preview matches saved restoreFrame", rect == withRestore.restoreFrame)
        } else {
            check("restore produces frame preview", false)
        }

        let hideRes = WindowGesturePreviewPlan.resolve(
            configuredAction: .restoreOrMinimize,
            isStrong: true,
            context: withRestore
        )
        check("strong swipe down escalates restoreOrMinimize to hideApp", hideRes?.action == .hideApp)

        // Pinch In -> destructive Close Window badge.
        let closeRes = WindowGesturePreviewPlan.resolve(
            configuredAction: .closeWindow,
            isStrong: false,
            context: normalContext
        )
        if case .badge(_, _, let subtitle, _, let destructive) = closeRes?.preview {
            check("closeWindow renders destructive badge with app subtitle", destructive && subtitle == "Safari")
        } else {
            check("closeWindow renders destructive badge", false)
        }

        // Modifier + Swipe Left routes to modifiedSwipeLeft trigger.
        let modTrigger = WindowGesturePreviewPlan.trigger(
            for: .left,
            modifierFlags: CGEventFlags.maskCommand.rawValue,
            config: .default
        )
        check("Command + Swipe Left resolves to modifiedSwipeLeft", modTrigger == .modifiedSwipeLeft)
    }

    private static func testDockActionResolution() {
        check(
            "dock swipe up activates/unhides",
            WindowGestureDockAction.resolve(for: .swipeUp, isStrong: false, strongPinchQuitsApp: false)
                == .unhideOrActivate
        )
        check(
            "dock swipe down minimizes windows",
            WindowGestureDockAction.resolve(for: .swipeDown, isStrong: false, strongPinchQuitsApp: false)
                == .minimizeAll
        )
        check(
            "dock strong swipe down hides app",
            WindowGestureDockAction.resolve(for: .swipeDown, isStrong: true, strongPinchQuitsApp: false)
                == .hideApp
        )
        check(
            "dock strong pinch-in quits only when strongPinchQuitsApp is enabled",
            WindowGestureDockAction.resolve(for: .strongPinchIn, isStrong: true, strongPinchQuitsApp: true)
                == .quitApp
                && WindowGestureDockAction.resolve(
                    for: .strongPinchIn, isStrong: true, strongPinchQuitsApp: false) == .hideApp
        )
    }

    private static func testMappingsAndSensitivityBounds() {
        var mappings = WindowGestureMappings.default
        check("default strongPinchIn is off for safety", !mappings.strongPinchQuitsApp)
        check("default pinchIn closes window", mappings.action(for: .pinchIn) == .closeWindow)
        check("default doubleTap centers window", mappings.action(for: .doubleTap) == .center)

        mappings.setAction(.quitApp, for: .strongPinchIn)
        check("setting strongPinchIn to quitApp updates flag", mappings.strongPinchQuitsApp && !mappings.isDefault)

        mappings.setAction(.none, for: .strongPinchIn)
        check("resetting trigger back to default clears override", mappings.isDefault)

        check(
            "sensitivity thresholds increase monotonically from compact to relaxed",
            WindowGestureSensitivity.compact.deadzoneDistance < WindowGestureSensitivity.normal.deadzoneDistance
                && WindowGestureSensitivity.normal.deadzoneDistance < WindowGestureSensitivity.relaxed.deadzoneDistance
                && WindowGestureSensitivity.compact.strongSwipeDistance < WindowGestureSensitivity.normal.strongSwipeDistance
                && WindowGestureSensitivity.normal.strongSwipeDistance < WindowGestureSensitivity.relaxed.strongSwipeDistance
        )
    }

    // MARK: - Drag Snapping

    private static func testDragSnapZones() {
        let main = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let right = CGRect(x: 1728, y: 0, width: 1920, height: 1080)
        let screens = [main, right]
        func zone(_ x: CGFloat, _ y: CGFloat, current: WindowSnapZone? = nil) -> WindowSnapZone? {
            WindowSnapZone.zone(at: CGPoint(x: x, y: y), screens: screens, current: current)
        }

        check("Snap: left edge mid-height is the left half", zone(0, 500) == .leftHalf)
        check("Snap: top edge mid-width maximizes", zone(800, 0) == .maximize)
        check("Snap: top-left corner along the left edge", zone(0, 20) == .topLeft)
        check("Snap: top-left corner along the top edge", zone(30, 0) == .topLeft)
        check("Snap: bottom-left corner", zone(2, 1100) == .bottomLeft)
        check("Snap: far right edge of the right display", zone(3647, 500) == .rightHalf)
        check("Snap: top-right corner of the right display", zone(3640, 3) == .topRight)
        check("Snap: bottom-right corner along the bottom edge", zone(3600, 1079) == .bottomRight)
        check("Snap: bottom edge mid-width is left to the Dock", zone(900, 1116) == nil)
        check("Snap: the shared edge is crossed, not snapped", zone(1727, 500) == nil)
        check("Snap: the shared edge from the other side", zone(1728, 500) == nil)
        check("Snap: away from every edge", zone(800, 500) == nil)
        check("Snap: off every display", zone(-50, 500) == nil)
        check("Snap: 20pt in does not enter", zone(20, 500) == nil)
        check("Snap: 20pt in keeps a zone already entered", zone(20, 500, current: .leftHalf) == .leftHalf)
        check("Snap: 40pt in releases it", zone(40, 500, current: .leftHalf) == nil)
        check("Snap: zones map to the quarter commands", WindowSnapZone.topRight.command == .topRightQuarter)
        check("Snap: the top edge maps to Maximize", WindowSnapZone.maximize.command == .maximize)

        let lowered = CGRect(x: 1728, y: 200, width: 1920, height: 1080)
        let staggered = WindowSnapZone.zone(at: CGPoint(x: 1727, y: 100), screens: [main, lowered])
        check("Snap: an edge is open where no display sits beside it", staggered == .rightHalf)

        let notchTopZone = CGRect(x: 700, y: 0, width: 328, height: 48)
        let blockedAtNotch = WindowSnapZone.zone(
            at: CGPoint(x: 864, y: 2), screens: [main], topExclusionRects: [notchTopZone])
        check("Snap: top center inside notch safe zone does not maximize", blockedAtNotch == nil)
        let openBesideNotch = WindowSnapZone.zone(
            at: CGPoint(x: 400, y: 2), screens: [main], topExclusionRects: [notchTopZone])
        check("Snap: top edge outside notch safe zone still maximizes", openBesideNotch == .maximize)
    }

    private static func testDragSnapRestore() {
        let key = WindowSnapMemory.Key(pid: 42, windowID: 7)
        let original = CGRect(x: 300, y: 200, width: 800, height: 600)
        let snapped = CGRect(x: 0, y: 25, width: 864, height: 1092)
        var memory = WindowSnapMemory()
        memory.remember(key, original: original, snapped: snapped)
        check(
            "Restore: a window still where the snap put it gives back its old size",
            memory.original(for: key, frame: snapped.offsetBy(dx: 1, dy: 0)) == original.size)
        check(
            "Restore: another window of the same app has nothing remembered",
            memory.original(for: .init(pid: 42, windowID: 8), frame: snapped) == nil)
        check(
            "Restore: a snapped window resized since is forgotten",
            memory.original(for: key, frame: snapped.insetBy(dx: 20, dy: 0)) == nil
                && memory.count == 0)

        memory.remember(key, original: original, snapped: snapped)
        memory.forget(pid: 42)
        check("Restore: an app's exit forgets its windows", memory.count == 0)

        memory.remember(key, original: original, snapped: snapped)
        memory.retain(windowIDs: [1, 2])
        check("Restore: a closed window is forgotten", memory.count == 0)

        for id in 0..<UInt32(WindowSnapMemory.capacity + 5) {
            memory.remember(.init(pid: 1, windowID: id), original: original, snapped: snapped)
        }
        check("Restore: the table is capped", memory.count == WindowSnapMemory.capacity)
        check(
            "Restore: a full table drops the oldest snap first",
            memory.original(for: .init(pid: 1, windowID: 0), frame: snapped) == nil
                && memory.original(for: .init(pid: 1, windowID: 36), frame: snapped) != nil)

        let grabbed = CGRect(x: 40, y: 25, width: 864, height: 1092)
        let cursor = CGPoint(x: 40 + 864 * 0.75, y: 35)
        let restored = WindowSnapMemory.restoredFrame(
            original: original.size, current: grabbed, cursor: cursor)
        check("Restore: the old size comes back", restored.size == original.size)
        check(
            "Restore: the cursor keeps its place across the title bar",
            restored.minX == cursor.x - 600 && restored.minY == 25)
        let pastEdge = WindowSnapMemory.restoredFrame(
            original: original.size, current: grabbed, cursor: CGPoint(x: 10, y: 30))
        check("Restore: a grip left of the window clamps to its left edge", pastEdge.minX == 10)
    }

    private static func testStrongVariantDetection() {
        let primary = WindowPlacementEngine.Screen(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleFrame: CGRect(x: 0, y: 33, width: 1728, height: 1084)
        )
        let context = WindowGesturePreviewPlan.Context(
            windowFrame: CGRect(x: 200, y: 150, width: 900, height: 650),
            screens: [primary],
            gap: 0,
            isFullScreen: false,
            restoreFrame: nil,
            wrapsDisplays: true,
            keepsProportions: false,
            appName: "Safari"
        )
        check(
            "compound swipe left reports strong variant",
            WindowGesturePreviewPlan.hasStrongVariant(
                for: .left, modifierFlags: 0, context: context, config: .default)
        )
        check(
            "diagonal quarter swipe has no strong variant",
            !WindowGesturePreviewPlan.hasStrongVariant(
                for: .upLeft, modifierFlags: 0, context: context, config: .default)
        )
    }
}
