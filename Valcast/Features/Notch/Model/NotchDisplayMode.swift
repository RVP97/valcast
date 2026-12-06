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

/// What the expanded island is made of; the closed notch stays black either way.
enum NotchIslandMaterial: String, CaseIterable, Sendable {
    case solid
    case glass

    var title: String {
        switch self {
        case .solid: String(localized: "Solid")
        case .glass: String(localized: "Liquid Glass")
        }
    }
}

enum NotchHomeLayout: String, CaseIterable, Sendable {
    /// Large tiles for whatever has something to say, each opening its page.
    case summary
    /// The media, calendar, tray and utility cards.
    case dashboard

    var title: String {
        switch self {
        case .summary: String(localized: "Summary")
        case .dashboard: String(localized: "Dashboard")
        }
    }
}
