import Foundation

/// Keyboard gesture evaluated inside the event tap before swallowing input.
enum KeyboardCleanUnlockShortcut: String, CaseIterable, Codable, Sendable, Identifiable {
    case commandOptionControlEscape
    case commandOptionControlU
    case rapidEscape

    var id: Self { self }

    var title: String {
        switch self {
        case .commandOptionControlEscape: String(localized: "⌃⌥⌘Esc")
        case .commandOptionControlU: String(localized: "⌃⌥⌘U")
        case .rapidEscape: String(localized: "Press Esc 5 Times")
        }
    }

    var hint: String {
        switch self {
        case .commandOptionControlEscape: String(localized: "Press ⌃⌥⌘Esc to unlock")
        case .commandOptionControlU: String(localized: "Press ⌃⌥⌘U to unlock")
        case .rapidEscape: String(localized: "Press Esc 5 times rapidly to unlock")
        }
    }
}

/// Which displays show the floating cleaning lock card while input is locked.
enum KeyboardCleanOverlayPlacement: String, CaseIterable, Codable, Sendable, Identifiable {
    case primaryDisplay
    case allDisplays

    var id: Self { self }

    var title: String {
        switch self {
        case .primaryDisplay: String(localized: "Primary Display")
        case .allDisplays: String(localized: "All Displays")
        }
    }
}
