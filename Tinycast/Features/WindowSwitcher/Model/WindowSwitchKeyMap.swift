import Foundation

/// Which key codes mean Q and W on the user's layout, and which keys the switcher's chords use.
struct WindowSwitchKeyMap: Equatable, Sendable {
    /// A chord's key, and whether ⇧ is part of the chord rather than a request to step back.
    struct Chord: Equatable, Sendable {
        let keyCode: Int64
        let shift: Bool
    }

    /// Where Q and W sit on a US layout, for a layout that types neither letter.
    static let usQuit: Int64 = 12
    static let usClose: Int64 = 13

    let quit: Set<Int64>
    let close: Set<Int64>
    let forward: Chord?
    let backward: Chord?

    /// `characters` maps each key code to what the current layout types on it without modifiers.
    init(characters: [Int: String], forward: Chord? = nil, backward: Chord? = nil) {
        func keys(typing letter: String, fallback: Int64) -> Set<Int64> {
            let found = characters.compactMap { $0.value.lowercased() == letter ? Int64($0.key) : nil }
            return found.isEmpty ? [fallback] : Set(found)
        }
        quit = keys(typing: "q", fallback: Self.usQuit)
        close = keys(typing: "w", fallback: Self.usClose)
        self.forward = forward
        self.backward = backward
    }

    /// The chord's own key keeps stepping while held, even when it is Q, W, Escape or an arrow.
    func chordMove(keyCode: Int64, shift: Bool) -> WindowSwitchGrid.Move? {
        if let backward, backward.keyCode == keyCode, backward.shift == shift { return .previous }
        if let forward, forward.keyCode == keyCode {
            return shift && !forward.shift ? .previous : .next
        }
        if let backward, backward.keyCode == keyCode { return .previous }
        return nil
    }
}
