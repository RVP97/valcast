import Foundation

enum AudioMicMuteMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case toggle
    case pushToTalk
    case pushToMute

    var id: Self { self }

    var title: String {
        switch self {
        case .toggle: String(localized: "Toggle Mute")
        case .pushToTalk: String(localized: "Push to Talk")
        case .pushToMute: String(localized: "Push to Mute")
        }
    }

    var subtitle: String {
        switch self {
        case .toggle: String(localized: "Press shortcut to mute or unmute.")
        case .pushToTalk: String(localized: "Hold shortcut to unmute; releases back to muted.")
        case .pushToMute: String(localized: "Hold shortcut to mute; releases back to live.")
        }
    }
}

enum AudioMenuBarStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case unified
    case micIndicator
    case both

    var id: Self { self }

    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .unified: String(localized: "Audio Controls")
        case .micIndicator: String(localized: "Mic Status Only")
        case .both: String(localized: "Audio Controls & Mic Status")
        }
    }

    var showsUnifiedControls: Bool {
        self == .unified || self == .both
    }

    var showsMicIndicator: Bool {
        self == .micIndicator || self == .both
    }
}

enum AudioBadgeCorner: String, CaseIterable, Identifiable, Codable, Sendable {
    case topRight
    case topLeft
    case bottomRight
    case bottomLeft

    var id: Self { self }

    var title: String {
        switch self {
        case .topRight: String(localized: "Top Right")
        case .topLeft: String(localized: "Top Left")
        case .bottomRight: String(localized: "Bottom Right")
        case .bottomLeft: String(localized: "Bottom Left")
        }
    }
}
