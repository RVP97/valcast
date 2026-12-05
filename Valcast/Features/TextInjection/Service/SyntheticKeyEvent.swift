import AppKit

/// Down/up pairs stamped with Valcast's tag, so the snippet keyword tap skips its own keystrokes.
@MainActor
enum SyntheticKeyEvent {
    static func unicode(_ chunk: [UniChar]) -> [CGEvent]? {
        guard let pair = key(0) else { return nil }
        var characters = chunk
        for event in pair {
            event.keyboardSetUnicodeString(
                stringLength: characters.count, unicodeString: &characters)
        }
        return pair
    }

    /// Flags are explicit: the source inherits held modifiers, and a hotkey's are still down.
    static func key(_ code: CGKeyCode, flags: CGEventFlags = []) -> [CGEvent]? {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        else { return nil }
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: Paster.valcastEventTag)
        }
        return [down, up]
    }
}
