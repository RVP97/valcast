import Foundation

/// How a held switch chord shows its windows: Valcast's own overlay, or the palette's list.
enum WindowSwitcherStyle: String, CaseIterable, Identifiable, Sendable {
    case overlay
    case palette

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overlay: String(localized: "Window previews")
        case .palette: String(localized: "Palette list")
        }
    }
}
