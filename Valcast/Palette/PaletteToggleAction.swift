import Foundation

/// What a palette shortcut does: only a palette that still holds the keyboard is closed by it.
enum PaletteToggleAction: Equatable {
    case hide
    case refocus
    case show

    static func resolve(
        isVisible: Bool, holdsKeyboard: Bool, showsRequestedMode: Bool, carriesQuery: Bool
    ) -> Self {
        guard isVisible, showsRequestedMode, !carriesQuery else { return .show }
        // Ordered in without focus, it may sit sunk under other windows: closing it shows nothing.
        return holdsKeyboard ? .hide : .refocus
    }
}
