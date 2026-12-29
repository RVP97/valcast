import Foundation

@main
@MainActor
struct TranslateTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() {
        testDefaultTarget()
        testSwap()
        print("TranslateTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func testDefaultTarget() {
        expect(
            TranslateLanguagePair.defaultTargetIdentifier(preferredLanguages: ["en-US"], stored: "")
                == "es",
            "English system defaults to Spanish")
        expect(
            TranslateLanguagePair.defaultTargetIdentifier(preferredLanguages: ["es-MX"], stored: "")
                == "en",
            "non-English system defaults to English")
        expect(
            TranslateLanguagePair.defaultTargetIdentifier(
                preferredLanguages: ["en-US"], stored: "ja") == "ja",
            "stored target wins")
    }

    static func testSwap() {
        var autoUnresolved = TranslateLanguagePair(source: .auto, targetIdentifier: "es")
        expect(!autoUnresolved.canSwap && !autoUnresolved.swap(), "cannot swap unresolved auto")

        var autoDetected = TranslateLanguagePair(
            source: .auto, targetIdentifier: "es", detectedSourceIdentifier: "en")
        expect(autoDetected.canSwap, "detected auto can swap")
        expect(autoDetected.swap(), "swap succeeds")
        expect(
            autoDetected.source == .language("es") && autoDetected.targetIdentifier == "en",
            "auto swap puts old target in source and detected in target")

        var same = TranslateLanguagePair(source: .language("en-US"), targetIdentifier: "en-GB")
        expect(!same.canSwap, "same base language cannot swap")
    }
}
