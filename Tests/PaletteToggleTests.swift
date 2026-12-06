import Foundation

/// A shortcut press must never close a palette the user cannot see or type into.
@main
@MainActor
struct PaletteToggleTests {
    static var failures = 0
    static var passes = 0

    static func expect(
        _ expected: PaletteToggleAction, _ message: String, isVisible: Bool = true,
        holdsKeyboard: Bool = true, showsRequestedMode: Bool = true, carriesQuery: Bool = false
    ) {
        let actual = PaletteToggleAction.resolve(
            isVisible: isVisible, holdsKeyboard: holdsKeyboard,
            showsRequestedMode: showsRequestedMode, carriesQuery: carriesQuery)
        if actual == expected {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message) — got \(actual), want \(expected)")
        }
    }

    static func main() {
        expect(.show, "a hidden palette opens", isVisible: false, holdsKeyboard: false)
        expect(.hide, "the second press closes what the first opened")
        expect(.show, "another screen re-points instead of closing", showsRequestedMode: false)
        expect(.show, "a carried query is new input, never the closing press", carriesQuery: true)
        expect(
            .refocus, "a palette left ordered in without the keyboard comes back instead of closing",
            holdsKeyboard: false)
        expect(
            .show, "an unfocused palette on another screen still re-points",
            holdsKeyboard: false, showsRequestedMode: false)

        print("\(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }
}
