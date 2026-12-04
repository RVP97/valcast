import AppKit
import CoreFoundation

/// Crisp native macOS audio cues for screenshots, OCR scans, and screen recording.
@MainActor
enum ScreenCaptureSounds {
    enum Cue {
        case screenshot
        case ocr
        case recordStart
        case recordStop
    }

    private static var cache: [Cue: NSSound] = [:]
    private static let systemSounds =
        "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/"

    static func play(_ cue: Cue) {
        guard systemUIEffectsEnabled else { return }
        guard let sound = resolveSound(for: cue) else { return }
        if sound.isPlaying { sound.stop() }
        sound.play()
    }

    /// Respects System Settings › Sound › Play user interface sound effects.
    private static var systemUIEffectsEnabled: Bool {
        guard
            let value = CFPreferencesCopyAppValue(
                "com.apple.sound.uiaudio.enabled" as CFString,
                kCFPreferencesAnyApplication
            )
        else { return true }
        if let number = value as? NSNumber { return number.boolValue }
        return true
    }

    private static func resolveSound(for cue: Cue) -> NSSound? {
        if let existing = cache[cue] { return existing }
        let candidates: [(path: String, volume: Float)]
        switch cue {
        case .screenshot:
            candidates = [
                ("\(systemSounds)Screen Capture.aif", 0.72),
                ("\(systemSounds)Shutter.aif", 0.72),
                ("/System/Library/Sounds/Tink.aiff", 0.60)
            ]
        case .ocr:
            candidates = [
                ("/System/Library/Sounds/Glass.aiff", 0.50),
                ("\(systemSounds)acknowledgment_sent.caf", 0.55),
                ("/System/Library/Sounds/Pop.aiff", 0.55)
            ]
        case .recordStart:
            candidates = [
                ("\(systemSounds)begin_record.caf", 0.62),
                ("/System/Library/Sounds/Tink.aiff", 0.55)
            ]
        case .recordStop:
            candidates = [
                ("\(systemSounds)end_record.caf", 0.62),
                ("/System/Library/Sounds/Pop.aiff", 0.55)
            ]
        }
        for candidate in candidates {
            if let sound = NSSound(contentsOfFile: candidate.path, byReference: true) {
                sound.volume = candidate.volume
                cache[cue] = sound
                return sound
            }
        }
        return nil
    }
}
