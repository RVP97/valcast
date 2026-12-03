import Foundation

/// What a key does while the overlay is up; `nil` passes the key through untouched.
enum WindowSwitchOverlayKey: Equatable, Sendable {
    case move(WindowSwitchGrid.Move)
    case activate
    case cancel
    case closeWindow
    case quitApplication

    /// Named keys by physical position (`kVK_*`), which no layout moves.
    private enum KeyCode {
        static let tab: Int64 = 48
        static let returnKey: Int64 = 36
        static let keypadEnter: Int64 = 76
        static let escape: Int64 = 53
        static let left: Int64 = 123
        static let right: Int64 = 124
        static let down: Int64 = 125
        static let up: Int64 = 126
    }

    static func command(keyCode: Int64, shift: Bool, keys: WindowSwitchKeyMap) -> Self? {
        if let move = keys.chordMove(keyCode: keyCode, shift: shift) { return .move(move) }
        if keys.quit.contains(keyCode) { return .quitApplication }
        if keys.close.contains(keyCode) { return .closeWindow }
        switch keyCode {
        case KeyCode.tab: return .move(shift ? .previous : .next)
        case KeyCode.left: return .move(.left)
        case KeyCode.right: return .move(.right)
        case KeyCode.up: return .move(.up)
        case KeyCode.down: return .move(.down)
        case KeyCode.returnKey, KeyCode.keypadEnter: return .activate
        case KeyCode.escape: return .cancel
        default: return nil
        }
    }

    /// The window behind the front one, as ⌘Tab opens; backwards opens on the last.
    static func initialSelection(count: Int, backwards: Bool) -> Int {
        guard count > 1 else { return 0 }
        return backwards ? count - 1 : 1
    }
}
