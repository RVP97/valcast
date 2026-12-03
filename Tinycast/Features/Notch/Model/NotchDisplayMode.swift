import Foundation

enum NotchScreenMode: String, CaseIterable, Sendable {
    case builtIn
    case main
    case all

    var title: String {
        switch self {
        case .builtIn: String(localized: "Built-in Display")
        case .main: String(localized: "Main Display")
        case .all: String(localized: "All Displays")
        }
    }
}

enum NotchNonNotchStyle: String, CaseIterable, Sendable {
    case pill
    case fauxNotch
    case hidden

    var title: String {
        switch self {
        case .pill: String(localized: "Floating Pill")
        case .fauxNotch: String(localized: "Faux Notch")
        case .hidden: String(localized: "Hide")
        }
    }
}

enum NotchHoverDelay: String, CaseIterable, Sendable {
    case instant
    case short
    case medium
    case long

    var seconds: TimeInterval {
        switch self {
        case .instant: 0.05
        case .short: 0.2
        case .medium: 0.35
        case .long: 0.55
        }
    }

    var title: String {
        switch self {
        case .instant: String(localized: "Instant")
        case .short: String(localized: "Short")
        case .medium: String(localized: "Medium")
        case .long: String(localized: "Long")
        }
    }
}
