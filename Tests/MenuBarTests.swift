import CoreGraphics
import Foundation

@main
@MainActor
struct MenuBarTests {
    static var passes = 0
    static var failures = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() {
        testVisibilityMachine()
        testDividerSafety()
        testRehidePolicy()
        testTriggerHeuristics()
        testItemParsingAndSorting()
        testMenuOpenDetection()
        testPanelPlacement()
        testSpacing()

        print("MenuBarTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    private static func testVisibilityMachine() {
        var machine = MenuBarVisibilityMachine(
            isEnabled: false, displayMode: .inPlace, hasScreenRecording: true,
            alwaysHiddenEnabled: true)
        let disabledToggle = machine.toggleHidden()
        expect(disabledToggle.state == .collapsed, "disabled machine never reveals")

        machine.configure(
            isEnabled: true, displayMode: .inPlace, hasScreenRecording: false,
            alwaysHiddenEnabled: true)
        let t1 = machine.toggleHidden()
        expect(t1.state == .expandedHidden && !t1.fellBackFromPanel, "toggle expands hidden in place")
        let t2 = machine.toggleHidden()
        expect(t2.state == .collapsed, "second toggle collapses back")

        let opt = machine.toggleHidden(optionPressed: true)
        expect(opt.state == .expandedAll, "option-click reveals always-hidden too")
        let optClose = machine.toggleHidden(optionPressed: true)
        expect(optClose.state == .collapsed, "option-click again collapses")

        let showAll = machine.showAlwaysHidden()
        expect(showAll.state == .expandedAll, "showAlwaysHidden expands both dividers")
        let toggleAllOff = machine.showAlwaysHidden()
        expect(toggleAllOff.state == .collapsed, "showAlwaysHidden again collapses")

        // Panel mode without Screen Recording falls back gracefully to in-place expansion.
        machine.configure(
            isEnabled: true, displayMode: .panel, hasScreenRecording: false,
            alwaysHiddenEnabled: true)
        expect(machine.effectiveDisplayMode == .inPlace, "panel without grant resolves to in-place")
        let fallback = machine.toggleHidden()
        expect(
            fallback.state == .expandedHidden && fallback.fellBackFromPanel,
            "toggle in panel mode without Screen Recording falls back and reports it")

        // Panel mode with Screen Recording opens the floating panel.
        machine.collapse()
        machine.configure(
            isEnabled: true, displayMode: .panel, hasScreenRecording: true,
            alwaysHiddenEnabled: true)
        let panelHidden = machine.toggleHidden()
        expect(
            panelHidden.state == .panelHidden && !panelHidden.fellBackFromPanel,
            "panel mode opens panelHidden when Screen Recording is granted")
        let panelAll = machine.toggleHidden(optionPressed: true)
        expect(panelAll.state == .panelAll, "option-click escalates to panelAll")

        // Trigger reveal while already revealed is idempotent.
        let again = machine.triggerReveal()
        expect(again.state == .panelAll, "triggerReveal keeps an existing reveal open")

        // Disabling always-hidden downgrades panelAll to panelHidden.
        machine.configure(
            isEnabled: true, displayMode: .panel, hasScreenRecording: true,
            alwaysHiddenEnabled: false)
        expect(machine.state == .panelHidden, "disabling always-hidden downgrades panelAll")

        // Losing Screen Recording switches panel to in-place cleanly.
        machine.configure(
            isEnabled: true, displayMode: .panel, hasScreenRecording: false,
            alwaysHiddenEnabled: false)
        expect(machine.state == .expandedHidden, "losing Screen Recording switches to in-place")

        // Disabling the feature collapses everything.
        machine.disable()
        expect(!machine.isEnabled && machine.state == .collapsed, "disable collapses state")
    }

    private static func testDividerSafety() {
        let validFrames = MenuBarDividerFrames(
            toggle: CGRect(x: 1300, y: 0, width: 24, height: 24),
            hiddenDivider: CGRect(x: 1100, y: 0, width: 20, height: 24),
            alwaysHiddenDivider: CGRect(x: 900, y: 0, width: 20, height: 24))
        expect(
            MenuBarVisibilityMachine.dividerOrderStatus(for: validFrames) == .valid,
            "canonical left-to-right divider order is valid")

        var machine = MenuBarVisibilityMachine(
            isEnabled: true, displayMode: .inPlace, hasScreenRecording: false,
            alwaysHiddenEnabled: true)
        let collapsedLengths = machine.dividerLengths(for: validFrames)
        expect(
            collapsedLengths.hidden == MenuBarDividerLengths.collapsed
                && collapsedLengths.alwaysHidden == MenuBarDividerLengths.collapsed,
            "collapsed machine sets both valid dividers to 10_000")

        machine.toggleHidden()
        let expandedHidden = machine.dividerLengths(for: validFrames)
        expect(
            expandedHidden.hidden == MenuBarDividerLengths.expanded
                && expandedHidden.alwaysHidden == MenuBarDividerLengths.collapsed,
            "expandedHidden restores hidden divider while keeping always-hidden collapsed")

        // If the user ⌘-drags Hidden divider to the right of Toggle, never collapse it!
        machine.collapse()
        let hiddenRightOfToggle = MenuBarDividerFrames(
            toggle: CGRect(x: 1100, y: 0, width: 24, height: 24),
            hiddenDivider: CGRect(x: 1300, y: 0, width: 20, height: 24),
            alwaysHiddenDivider: CGRect(x: 900, y: 0, width: 20, height: 24))
        expect(
            MenuBarVisibilityMachine.dividerOrderStatus(for: hiddenRightOfToggle)
                == .hiddenDividerRightOfToggle,
            "detects hidden divider dragged right of toggle")
        let safeLengths = machine.dividerLengths(for: hiddenRightOfToggle)
        expect(
            safeLengths.hidden == MenuBarDividerLengths.expanded,
            "refuses to collapse hidden divider when it would push the toggle off-screen")

        // If Always Hidden divider is dragged right of Toggle, refuse to collapse it too.
        let alwaysRightOfToggle = MenuBarDividerFrames(
            toggle: CGRect(x: 1100, y: 0, width: 24, height: 24),
            hiddenDivider: CGRect(x: 900, y: 0, width: 20, height: 24),
            alwaysHiddenDivider: CGRect(x: 1300, y: 0, width: 20, height: 24))
        expect(
            MenuBarVisibilityMachine.dividerOrderStatus(for: alwaysRightOfToggle)
                == .alwaysHiddenDividerRightOfToggle,
            "detects always-hidden divider dragged right of toggle")
        let safeAlways = machine.dividerLengths(for: alwaysRightOfToggle)
        expect(
            safeAlways.alwaysHidden == MenuBarDividerLengths.expanded,
            "refuses to collapse always-hidden divider when right of toggle")

        // Disabling restores both dividers to normal length.
        machine.disable()
        let disabledLengths = machine.dividerLengths(for: validFrames)
        expect(
            disabledLengths.hidden == MenuBarDividerLengths.expanded
                && disabledLengths.alwaysHidden == MenuBarDividerLengths.expanded,
            "disabled machine restores all divider lengths")
    }

    private static func testRehidePolicy() {
        let base = Date(timeIntervalSinceReferenceDate: 1_000)

        let collapsed = MenuBarRehideContext(
            isRevealed: false, autoRehideEnabled: true, rehideDelay: 5,
            isMouseInMenuBar: false, isMouseInPanel: false, isMenuOpen: false,
            isForwardingClick: false, isCommandDragging: false,
            lastActivity: base, now: base.addingTimeInterval(10))
        expect(MenuBarRehidePolicy.evaluate(collapsed) == .none, "collapsed returns none")

        let hoverBar = MenuBarRehideContext(
            isRevealed: true, autoRehideEnabled: true, rehideDelay: 5,
            isMouseInMenuBar: true, isMouseInPanel: false, isMenuOpen: false,
            isForwardingClick: false, isCommandDragging: false,
            lastActivity: base, now: base.addingTimeInterval(20))
        expect(MenuBarRehidePolicy.evaluate(hoverBar) == .hold, "holds while mouse is in menu bar")
        expect(
            !MenuBarRehidePolicy.shouldRehideOnOutsideClick(hoverBar),
            "does not rehide when clicking inside menu bar")

        let menuOpen = MenuBarRehideContext(
            isRevealed: true, autoRehideEnabled: true, rehideDelay: 5,
            isMouseInMenuBar: false, isMouseInPanel: false, isMenuOpen: true,
            isForwardingClick: false, isCommandDragging: false,
            lastActivity: base, now: base.addingTimeInterval(20))
        expect(MenuBarRehidePolicy.evaluate(menuOpen) == .hold, "holds while a menu is open")

        let waiting = MenuBarRehideContext(
            isRevealed: true, autoRehideEnabled: true, rehideDelay: 5,
            isMouseInMenuBar: false, isMouseInPanel: false, isMenuOpen: false,
            isForwardingClick: false, isCommandDragging: false,
            lastActivity: base, now: base.addingTimeInterval(2))
        expect(
            MenuBarRehidePolicy.evaluate(waiting) == .rehideAfter(3),
            "schedules remaining delay when clear")

        let expired = MenuBarRehideContext(
            isRevealed: true, autoRehideEnabled: true, rehideDelay: 5,
            isMouseInMenuBar: false, isMouseInPanel: false, isMenuOpen: false,
            isForwardingClick: false, isCommandDragging: false,
            lastActivity: base, now: base.addingTimeInterval(6))
        expect(MenuBarRehidePolicy.evaluate(expired) == .rehideNow, "rehides once delay elapses")
        expect(
            MenuBarRehidePolicy.shouldRehideOnOutsideClick(expired),
            "rehides on outside click when clear")

        let autoOff = MenuBarRehideContext(
            isRevealed: true, autoRehideEnabled: false, rehideDelay: 5,
            isMouseInMenuBar: false, isMouseInPanel: false, isMenuOpen: false,
            isForwardingClick: false, isCommandDragging: false,
            lastActivity: base, now: base.addingTimeInterval(60))
        expect(MenuBarRehidePolicy.evaluate(autoOff) == .none, "never auto-rehides when toggle off")
    }

    private static func testTriggerHeuristics() {
        let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        expect(
            MenuBarRehidePolicy.isPointInMenuBar(
                CGPoint(x: 800, y: 1100), screenFrame: screen, menuBarHeight: 33),
            "top strip point is inside menu bar")
        expect(
            !MenuBarRehidePolicy.isPointInMenuBar(
                CGPoint(x: 800, y: 500), screenFrame: screen, menuBarHeight: 33),
            "mid-screen point is outside menu bar")

        let barRect = CGRect(x: 0, y: 1084, width: 1728, height: 33)
        let itemFrames = [
            CGRect(x: 1400, y: 1084, width: 30, height: 33),
            CGRect(x: 1450, y: 1084, width: 30, height: 33)
        ]
        expect(
            MenuBarRehidePolicy.isPointInEmptyMenuBarSpace(
                CGPoint(x: 900, y: 1100), menuBarRect: barRect, itemFrames: itemFrames,
                appMenuRightEdge: 420),
            "detects click in empty menu bar space")
        expect(
            !MenuBarRehidePolicy.isPointInEmptyMenuBarSpace(
                CGPoint(x: 200, y: 1100), menuBarRect: barRect, itemFrames: itemFrames,
                appMenuRightEdge: 420),
            "ignores clicks over app menus")
        expect(
            !MenuBarRehidePolicy.isPointInEmptyMenuBarSpace(
                CGPoint(x: 1410, y: 1100), menuBarRect: barRect, itemFrames: itemFrames,
                appMenuRightEdge: 420),
            "ignores clicks directly on a status item")

        let t0 = Date(timeIntervalSinceReferenceDate: 500)
        expect(
            !MenuBarRehidePolicy.shouldTriggerHover(
                enteredAt: t0, now: t0.addingTimeInterval(0.1)),
            "hover does not trigger before dwell")
        expect(
            MenuBarRehidePolicy.shouldTriggerHover(
                enteredAt: t0, now: t0.addingTimeInterval(0.3)),
            "hover triggers after dwell")

        expect(
            !MenuBarRehidePolicy.shouldTriggerScroll(
                deltaX: 0.5, deltaY: 0.5, lastTriggeredAt: nil, now: t0),
            "ignores tiny scroll jitter")
        expect(
            MenuBarRehidePolicy.shouldTriggerScroll(
                deltaX: 6, deltaY: 0, lastTriggeredAt: nil, now: t0),
            "triggers on deliberate scroll")
        expect(
            !MenuBarRehidePolicy.shouldTriggerScroll(
                deltaX: 6, deltaY: 0, lastTriggeredAt: t0, now: t0.addingTimeInterval(0.2)),
            "throttles repeated scroll during cooldown")
    }

    private static func testItemParsingAndSorting() {
        let dividers = MenuBarDividerFrames(
            toggle: CGRect(x: 1400, y: 0, width: 24, height: 33),
            hiddenDivider: CGRect(x: 1350, y: 0, width: 20, height: 33),
            alwaysHiddenDivider: CGRect(x: 1100, y: 0, width: 20, height: 33))

        let windows: [MenuBarRawWindow] = [
            // Own divider window: excluded by ID.
            MenuBarRawWindow(
                windowID: 10, ownerPID: 100, ownerName: "Valcast", title: "", layer: 25,
                alpha: 1, isOnScreen: true, frame: CGRect(x: 1400, y: 0, width: 24, height: 33)),
            // Collapsed 10_000-wide divider: excluded by width ceiling.
            MenuBarRawWindow(
                windowID: 11, ownerPID: 100, ownerName: "Valcast", title: "", layer: 25,
                alpha: 1, isOnScreen: true, frame: CGRect(x: -8650, y: 0, width: 10_000, height: 33)),
            // Hidden status window (left of hiddenDivider, right of alwaysHiddenDivider).
            MenuBarRawWindow(
                windowID: 20, ownerPID: 200, ownerName: "1Password", title: "", layer: 25,
                alpha: 1, isOnScreen: true, frame: CGRect(x: 1200, y: 4, width: 32, height: 24)),
            // Always-hidden status window (left of alwaysHiddenDivider).
            MenuBarRawWindow(
                windowID: 21, ownerPID: 201, ownerName: "Tailscale", title: "", layer: 25,
                alpha: 1, isOnScreen: true, frame: CGRect(x: 1020, y: 4, width: 28, height: 24)),
            // Non-status layer window: ignored.
            MenuBarRawWindow(
                windowID: 99, ownerPID: 300, ownerName: "Finder", title: "Desktop", layer: 0,
                alpha: 1, isOnScreen: true, frame: CGRect(x: 0, y: 0, width: 100, height: 24))
        ]

        let axCandidates: [MenuBarAXCandidate] = [
            // Duplicate of 1Password window: deduplicated.
            MenuBarAXCandidate(
                ownerPID: 200, ownerName: "1Password", title: "", identifier: "",
                frame: CGRect(x: 1201, y: 4, width: 32, height: 24)),
            // MenuBarAgent Wi-Fi item (visible, right of hiddenDivider).
            MenuBarAXCandidate(
                ownerPID: 664, ownerName: "MenuBarAgent", title: "Wi-Fi, connected, 3 bars",
                identifier: "com.apple.menuextra.wifi",
                frame: CGRect(x: 1486, y: 0, width: 26, height: 33)),
            // Off-screen hidden item (pushed off by collapsed divider).
            MenuBarAXCandidate(
                ownerPID: 305, ownerName: "CleanShot X", title: "", identifier: "",
                frame: CGRect(x: -1, y: 1105, width: 36, height: 24))
        ]

        let parsed = MenuBarItemParser.parse(
            windows: windows,
            axCandidates: axCandidates,
            ownPID: 100,
            dividerWindowIDs: [10],
            dividerFrames: dividers,
            menuBarHeight: 33,
            screenWidth: 1728,
            statusWindowLayer: 25)

        expect(parsed.count == 4, "parses and deduplicates status windows + AX candidates")
        expect(parsed[0].ownerName == "CleanShot X" && parsed[0].isOffScreen, "off-screen item preserved")
        expect(
            parsed.first(where: { $0.ownerName == "Tailscale" })?.section == .alwaysHidden,
            "classifies always-hidden item")
        expect(
            parsed.first(where: { $0.ownerName == "1Password" })?.section == .hidden,
            "classifies hidden item")
        let wifi = parsed.first(where: { $0.identifier == "com.apple.menuextra.wifi" })
        expect(
            wifi?.displayName == "Wi-Fi" && wifi?.section == .visible,
            "cleans MenuBarAgent Wi-Fi label and classifies visible")

        let rankedEmpty = MenuBarItemParser.rank(parsed, query: "")
        expect(
            rankedEmpty.first?.section == .hidden,
            "empty query prioritizes hidden items first")

        let rankedQuery = MenuBarItemParser.rank(parsed, query: "tail")
        expect(rankedQuery.first?.ownerName == "Tailscale", "fuzzy search finds Tailscale")
    }

    private static func testMenuOpenDetection() {
        let normal = [
            MenuBarRawWindow(
                windowID: 1, ownerPID: 10, ownerName: "Safari", title: "Window", layer: 0,
                alpha: 1, isOnScreen: true, frame: CGRect(x: 0, y: 40, width: 1000, height: 800))
        ]
        expect(
            !MenuBarItemParser.isAnyMenuOpen(
                onScreenWindows: normal, menuBarHeight: 33, statusWindowLayer: 25,
                popUpMenuLayer: 101, ignoredWindowIDs: []),
            "normal windows do not count as open menu")

        let popup = [
            MenuBarRawWindow(
                windowID: 2, ownerPID: 664, ownerName: "Control Center", title: "Control Center",
                layer: 101, alpha: 1, isOnScreen: true,
                frame: CGRect(x: 1200, y: 33, width: 320, height: 400))
        ]
        expect(
            MenuBarItemParser.isAnyMenuOpen(
                onScreenWindows: popup, menuBarHeight: 33, statusWindowLayer: 25,
                popUpMenuLayer: 101, ignoredWindowIDs: []),
            "detects open popup menu window")
        expect(
            !MenuBarItemParser.isAnyMenuOpen(
                onScreenWindows: popup, menuBarHeight: 33, statusWindowLayer: 25,
                popUpMenuLayer: 101, ignoredWindowIDs: [2]),
            "ignores own floating panel window ID")
    }

    private static func testPanelPlacement() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 867)
        let toggle = CGRect(x: 1380, y: 867, width: 24, height: 33)
        let placed = MenuBarPanelPlacement.frame(
            contentSize: CGSize(width: 240, height: 40),
            toggleFrame: toggle,
            screenVisibleFrame: visible)
        expect(
            placed.maxX <= visible.maxX - MenuBarPanelPlacement.horizontalMargin,
            "clamps panel right edge inside screen margin")
        expect(
            placed.maxY == visible.maxY - MenuBarPanelPlacement.topGap,
            "places panel directly beneath menu bar")

        // Notch avoidance: shifts right of the camera housing when the panel fits on the right side.
        let notchedVisible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
        let nearNotchToggle = CGRect(x: 1040, y: 1080, width: 24, height: 33)
        let notchPlaced = MenuBarPanelPlacement.frame(
            contentSize: CGSize(width: 280, height: 40),
            toggleFrame: nearNotchToggle,
            screenVisibleFrame: notchedVisible,
            avoidingNotchRightEdge: 960)
        expect(
            notchPlaced.minX >= 960 + MenuBarPanelPlacement.horizontalMargin,
            "keeps floating panel clear of the camera notch right edge")

        // macOS 27 MenuBarAgent caps single-item width below half-screen width.
        let collapsed1728 = MenuBarDividerLengths.collapsedLength(forScreenWidth: 1728)
        expect(collapsed1728 > 320 && collapsed1728 < 864, "collapsed divider stays below half-screen cap")

        // Collapsed divider classification uses maxX so macOS 27 overflowed items classify as hidden.
        let collapsedDividers = MenuBarDividerFrames(
            toggle: CGRect(x: 1130, y: 0, width: 38, height: 33),
            hiddenDivider: CGRect(x: 356, y: 0, width: 774, height: 33),
            alwaysHiddenDivider: nil)
        expect(
            MenuBarItemParser.classifySection(
                frame: CGRect(x: 1084, y: 4, width: 24, height: 24),
                isOffScreen: false,
                dividerFrames: collapsedDividers) == .hidden,
            "overflowed macOS 27 item left of collapsed divider maxX classifies as hidden")
        expect(
            MenuBarItemParser.classifySection(
                frame: CGRect(x: 1175, y: 4, width: 24, height: 24),
                isOffScreen: false,
                dividerFrames: collapsedDividers) == .visible,
            "item right of toggle classifies as visible")

        // macOS 27 collapsed divider reports minX at its slot with width extending past toggle.
        let macOS27Collapsed = MenuBarDividerFrames(
            toggle: CGRect(x: 1210, y: 4, width: 24, height: 24),
            hiddenDivider: CGRect(x: 1174, y: 4, width: 762, height: 24),
            alwaysHiddenDivider: nil)
        expect(
            MenuBarItemParser.classifySection(
                frame: CGRect(x: 1101, y: 4, width: 24, height: 25),
                isOffScreen: false,
                dividerFrames: macOS27Collapsed) == .hidden,
            "macOS 27 hidden item left of toggle classifies as hidden without expanding")
        expect(
            MenuBarItemParser.classifySection(
                frame: CGRect(x: 1286, y: 4, width: 24, height: 24),
                isOffScreen: false,
                dividerFrames: macOS27Collapsed) == .visible,
            "macOS 27 visible item right of toggle stays visible even when divider maxX overflows")
    }

    private static func testSpacing() {
        var spacing = MenuBarSpacing()
        expect(!spacing.isCustomized, "nil values mean system default")
        expect(spacing.effectiveSpacing == MenuBarSpacing.defaultSpacing, "falls back to default")
        spacing.spacing = MenuBarSpacing.clamped(99)
        expect(spacing.spacing == MenuBarSpacing.range.upperBound, "clamps upper bound")
        spacing.selectionPadding = MenuBarSpacing.clamped(-5)
        expect(spacing.selectionPadding == MenuBarSpacing.range.lowerBound, "clamps lower bound")
        expect(spacing.isCustomized, "reports customized when any value set")
    }
}
