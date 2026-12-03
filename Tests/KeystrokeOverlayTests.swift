import CoreGraphics
import Foundation

@main
struct KeystrokeOverlayTests {
    static func main() {
        var failures = 0

        func check(_ description: String, _ condition: @autoclosure () -> Bool) {
            if condition() {
                print("PASS  \(description)")
            } else {
                print("FAIL  \(description)")
                failures += 1
            }
        }

        // MARK: - Modifier Order & Glyph Formatting

        let allMods: KeystrokeModifiers = [.command, .shift, .option, .control]
        check(
            "modifiers format in canonical Apple order (⌃⌥⇧⌘)",
            allMods.canonicalSymbols == ["⌃", "⌥", "⇧", "⌘"])

        let withGlobe: KeystrokeModifiers = [.command, .function, .control]
        check(
            "explicit globe/fn modifier leads canonical order",
            withGlobe.canonicalSymbols == ["🌐", "⌃", "⌘"])

        let cmdShiftP = KeystrokeGlyphFormatter.shortcutTokens(
            keyCode: 0x23, modifiers: [.command, .shift], characters: "P",
            charactersIgnoringModifiers: "p")
        check(
            "Cmd+Shift+P formats as ⇧ ⌘ P",
            cmdShiftP?.map(\.label) == ["⇧", "⌘", "P"])

        let optionK = KeystrokeGlyphFormatter.shortcutTokens(
            keyCode: 0x28, modifiers: [.option], characters: "˚",
            charactersIgnoringModifiers: "k")
        check(
            "Option+K uses base keycap letter rather than option-composed symbol",
            optionK?.map(\.label) == ["⌥", "K"])

        let ctrlC = KeystrokeGlyphFormatter.shortcutTokens(
            keyCode: 0x08, modifiers: [.control], characters: "\u{0003}",
            charactersIgnoringModifiers: "\u{0003}")
        check(
            "Control+C falls back to ANSI label when characters are control scalars",
            ctrlC?.map(\.label) == ["⌃", "C"])

        let arrowWithFn = KeystrokeGlyphFormatter.shortcutTokens(
            keyCode: 0x7B, modifiers: [.function, .command], characters: nil,
            charactersIgnoringModifiers: nil)
        check(
            "implicit Fn flag on arrow keys is stripped",
            arrowWithFn?.map(\.label) == ["⌘", "←"])

        let f5WithFn = KeystrokeGlyphFormatter.shortcutTokens(
            keyCode: 0x60, modifiers: [.function], characters: nil,
            charactersIgnoringModifiers: nil)
        check(
            "implicit Fn flag on function keys is stripped",
            f5WithFn?.map(\.label) == ["F5"])

        let cmdSpace = KeystrokeGlyphFormatter.shortcutTokens(
            keyCode: 0x31, modifiers: [.command], characters: " ",
            charactersIgnoringModifiers: " ")
        check(
            "Cmd+Space formats with wide Space keycap",
            cmdSpace?.map(\.label) == ["⌘", "Space"] && cmdSpace?.last?.isWide == true)

        check(
            "plain letter and Shift+letter are not shortcuts",
            !KeystrokeGlyphFormatter.isShortcut(keyCode: 0x00, modifiers: [])
                && !KeystrokeGlyphFormatter.isShortcut(keyCode: 0x00, modifiers: [.shift])
                && !KeystrokeGlyphFormatter.isShortcut(keyCode: 0x31, modifiers: []))

        check(
            "commanding chords and special keys count as shortcuts",
            KeystrokeGlyphFormatter.isShortcut(keyCode: 0x00, modifiers: [.command])
                && KeystrokeGlyphFormatter.isShortcut(keyCode: 0x00, modifiers: [.control])
                && KeystrokeGlyphFormatter.isShortcut(keyCode: 0x00, modifiers: [.option])
                && KeystrokeGlyphFormatter.isShortcut(keyCode: 0x35, modifiers: [])
                && KeystrokeGlyphFormatter.isShortcut(keyCode: 0x24, modifiers: [])
                && KeystrokeGlyphFormatter.isShortcut(keyCode: 0x30, modifiers: [.shift])
                && KeystrokeGlyphFormatter.isShortcut(keyCode: 0x7E, modifiers: []))

        // MARK: - Privacy Exclusion Policy

        check(
            "default exclusion list protects major password managers",
            KeystrokeExclusionPolicy.isExcluded(
                bundleID: "com.apple.Passwords",
                excludedBundleIDs: KeystrokeExclusionPolicy.defaultExcludedBundleIDs)
                && KeystrokeExclusionPolicy.isExcluded(
                    bundleID: "com.1password.1password",
                    excludedBundleIDs: KeystrokeExclusionPolicy.defaultExcludedBundleIDs)
                && KeystrokeExclusionPolicy.isExcluded(
                    bundleID: "com.agilebits.onepassword7",
                    excludedBundleIDs: KeystrokeExclusionPolicy.defaultExcludedBundleIDs)
                && KeystrokeExclusionPolicy.isExcluded(
                    bundleID: "com.bitwarden.desktop",
                    excludedBundleIDs: KeystrokeExclusionPolicy.defaultExcludedBundleIDs)
                && KeystrokeExclusionPolicy.isExcluded(
                    bundleID: "com.apple.keychainaccess",
                    excludedBundleIDs: KeystrokeExclusionPolicy.defaultExcludedBundleIDs))

        check(
            "exclusion matching is case-insensitive and ignores non-excluded or nil bundle IDs",
            KeystrokeExclusionPolicy.isExcluded(
                bundleID: "COM.APPLE.PASSWORDS",
                excludedBundleIDs: KeystrokeExclusionPolicy.defaultExcludedBundleIDs)
                && !KeystrokeExclusionPolicy.isExcluded(
                    bundleID: "com.apple.Xcode",
                    excludedBundleIDs: KeystrokeExclusionPolicy.defaultExcludedBundleIDs)
                && !KeystrokeExclusionPolicy.isExcluded(
                    bundleID: nil,
                    excludedBundleIDs: KeystrokeExclusionPolicy.defaultExcludedBundleIDs))

        check(
            "shouldSuppress always blocks when Secure Input is active",
            KeystrokeExclusionPolicy.shouldSuppress(
                secureInputEnabled: true, frontmostBundleID: "com.apple.Xcode",
                excludedBundleIDs: []))

        // MARK: - Timeline Engine: Shortcuts Only & Privacy

        var engine = KeystrokeTimelineEngine()
        var config = KeystrokeOverlayConfig(
            captureMode: .shortcutsOnly, lingerDuration: 2.0, maxLines: 3, showMouseClicks: true)

        let suppressedBySecureInput = engine.ingest(
            .keyDown(keyCode: 0x08, modifiers: [.command], characters: "c", charactersIgnoringModifiers: "c"),
            secureInputEnabled: true, frontmostBundleID: "com.apple.Xcode", at: 10.0, config: config)
        check("Secure Input suppresses even shortcuts", !suppressedBySecureInput && engine.lines.isEmpty)

        let suppressedByApp = engine.ingest(
            .keyDown(keyCode: 0x08, modifiers: [.command], characters: "c", charactersIgnoringModifiers: "c"),
            secureInputEnabled: false, frontmostBundleID: "com.1password.1password", at: 10.0,
            config: config)
        check("excluded app suppresses keystrokes", !suppressedByApp && engine.lines.isEmpty)

        let droppedPlainChar = engine.ingest(
            .keyDown(keyCode: 0x00, modifiers: [], characters: "a", charactersIgnoringModifiers: "a"),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Xcode", at: 10.0, config: config)
        check("Shortcuts Only mode drops plain typing", !droppedPlainChar && engine.lines.isEmpty)

        let acceptedCmdS = engine.ingest(
            .keyDown(keyCode: 0x01, modifiers: [.command], characters: "s", charactersIgnoringModifiers: "s"),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Xcode", at: 10.0, config: config)
        check("Shortcuts Only mode accepts Cmd+S", acceptedCmdS && engine.lines.count == 1)

        // MARK: - Repeat Aggregation

        _ = engine.ingest(
            .keyDown(keyCode: 0x01, modifiers: [.command], characters: "s", charactersIgnoringModifiers: "s"),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Xcode", at: 10.4, config: config)
        _ = engine.ingest(
            .keyDown(keyCode: 0x01, modifiers: [.command], characters: "s", charactersIgnoringModifiers: "s"),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Xcode", at: 10.8, config: config)
        check(
            "repeated identical shortcut increments repeatCount and extends expiration",
            engine.lines.count == 1 && engine.lines[0].repeatCount == 3
                && engine.lines[0].expiresAt == 12.8
                && engine.lines[0].accessibleText == "⌘ S ×3")

        _ = engine.ingest(
            .keyDown(keyCode: 0x01, modifiers: [.command], characters: "s", charactersIgnoringModifiers: "s"),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Xcode", at: 12.5, config: config)
        check(
            "same shortcut after repeatGap opens a new line",
            engine.lines.count == 2 && engine.lines[1].repeatCount == 1)

        // MARK: - All Keystrokes Coalescing & Splitting

        engine.clear()
        config.captureMode = .allKeystrokes
        let word: [(UInt16, String)] = [(0x04, "h"), (0x0E, "e"), (0x25, "l"), (0x25, "l"), (0x1F, "o")]
        var time = 20.0
        for (code, char) in word {
            _ = engine.ingest(
                .keyDown(keyCode: code, modifiers: [], characters: char, charactersIgnoringModifiers: char),
                secureInputEnabled: false, frontmostBundleID: "com.apple.TextEdit", at: time, config: config)
            time += 0.1
        }
        check(
            "consecutive typed characters coalesce into one typedText line",
            engine.lines.count == 1 && engine.lines[0].content == .typedText("hello"))

        _ = engine.ingest(
            .keyDown(keyCode: 0x24, modifiers: [], characters: "\r", charactersIgnoringModifiers: "\r"),
            secureInputEnabled: false, frontmostBundleID: "com.apple.TextEdit", at: 20.6, config: config)
        check(
            "Return splits typed prose into a discrete shortcut line",
            engine.lines.count == 2
                && engine.lines[0].content == .typedText("hello")
                && engine.lines[1].accessibleText == "⏎")

        _ = engine.ingest(
            .keyDown(keyCode: 0x0D, modifiers: [], characters: "w", charactersIgnoringModifiers: "w"),
            secureInputEnabled: false, frontmostBundleID: "com.apple.TextEdit", at: 20.7, config: config)
        _ = engine.ingest(
            .keyDown(keyCode: 0x0F, modifiers: [], characters: "r", charactersIgnoringModifiers: "r"),
            secureInputEnabled: false, frontmostBundleID: "com.apple.TextEdit", at: 21.6, config: config)
        check(
            "pause longer than coalesceGap starts a new typed line and respects maxLines cap",
            engine.lines.count == 3
                && engine.lines[1].content == .typedText("w")
                && engine.lines[2].content == .typedText("r"))

        // MARK: - Fade & Expiration

        let lastLine = engine.lines[2]
        check(
            "opacity is 1 before fade window, fractional during fade, and 0 at expiration",
            lastLine.opacity(at: 22.0) == 1.0
                && lastLine.opacity(at: lastLine.expiresAt - lastLine.fadeDuration / 2) > 0.4
                && lastLine.opacity(at: lastLine.expiresAt - lastLine.fadeDuration / 2) < 0.6
                && lastLine.opacity(at: lastLine.expiresAt) == 0.0)

        let pruned = engine.pruneExpired(at: 30.0)
        check("pruneExpired clears elapsed lines", pruned && engine.lines.isEmpty && engine.nextExpirationTime() == nil)

        // MARK: - Mouse Clicks

        engine.clear()
        let plainClick = engine.ingest(
            .mouseClick(button: .left, clickCount: 1, modifiers: []),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Finder", at: 40.0, config: config)
        check("plain left click does not clutter keycap stack", !plainClick && engine.lines.isEmpty)

        let cmdClick = engine.ingest(
            .mouseClick(button: .left, clickCount: 1, modifiers: [.command]),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Finder", at: 40.1, config: config)
        let rightClick = engine.ingest(
            .mouseClick(button: .right, clickCount: 1, modifiers: []),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Finder", at: 40.2, config: config)
        let doubleClick = engine.ingest(
            .mouseClick(button: .left, clickCount: 2, modifiers: []),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Finder", at: 40.3, config: config)
        check(
            "modifier click, right click, and double click appear as badges",
            cmdClick && rightClick && doubleClick && engine.lines.count == 3
                && engine.lines[0].accessibleText == "⌘ Click"
                && engine.lines[1].accessibleText == "Right Click"
                && engine.lines[2].accessibleText == "Double Click")

        config.showMouseClicks = false
        let ignoredClick = engine.ingest(
            .mouseClick(button: .right, clickCount: 1, modifiers: []),
            secureInputEnabled: false, frontmostBundleID: "com.apple.Finder", at: 40.4, config: config)
        check("mouse clicks are ignored when showMouseClicks is disabled", !ignoredClick)

        // MARK: - Placement Geometry

        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let box = CGSize(width: 240, height: 100)
        let bottomLeft = KeystrokeOverlayPlacement.frame(
            for: box, in: screen, anchor: .bottomLeft, customOrigin: nil)
        let topRight = KeystrokeOverlayPlacement.frame(
            for: box, in: screen, anchor: .topRight, customOrigin: nil)
        let bottomCenter = KeystrokeOverlayPlacement.frame(
            for: box, in: screen, anchor: .bottomCenter, customOrigin: nil)
        check(
            "anchors position overlay cleanly with edge margin",
            bottomLeft.origin == CGPoint(x: 32, y: 32)
                && topRight.origin == CGPoint(x: 1440 - 32 - 240, y: 900 - 32 - 100)
                && bottomCenter.origin == CGPoint(x: (1440 - 240) / 2, y: 32))

        let custom = KeystrokeCustomOrigin(x: 0.25, y: 0.75)
        let placedCustom = KeystrokeOverlayPlacement.frame(
            for: box, in: screen, anchor: .bottomLeft, customOrigin: custom)
        let roundTrip = KeystrokeOverlayPlacement.normalizedCustomOrigin(from: placedCustom, in: screen)
        check(
            "custom normalized origin round-trips accurately",
            abs(roundTrip.x - custom.x) < 0.01 && abs(roundTrip.y - custom.y) < 0.01)

        if failures > 0 {
            print("\n\(failures) failure(s)")
            exit(1)
        }
        print("\nAll KeystrokeOverlayTests passed.")
    }
}
