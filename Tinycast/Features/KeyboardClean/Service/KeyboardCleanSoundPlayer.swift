import AppKit

/// Subtle system sounds confirming keyboard lock and unlock transitions.
@MainActor
enum KeyboardCleanSoundPlayer {
    enum Cue {
        case locked
        case unlocked

        var soundName: NSSound.Name {
            switch self {
            case .locked: NSSound.Name("Tink")
            case .unlocked: NSSound.Name("Pop")
            }
        }
    }

    static func play(_ cue: Cue) {
        guard let sound = NSSound(named: cue.soundName)?.copy() as? NSSound else { return }
        sound.play()
    }
}
