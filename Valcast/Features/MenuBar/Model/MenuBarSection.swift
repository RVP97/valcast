import Foundation

enum MenuBarSection: String, CaseIterable, Codable, Sendable {
    case visible
    case hidden
    case alwaysHidden

    var title: String {
        switch self {
        case .visible: String(localized: "Visible")
        case .hidden: String(localized: "Hidden")
        case .alwaysHidden: String(localized: "Always Hidden")
        }
    }

    var sortRank: Int {
        switch self {
        case .hidden: 0
        case .alwaysHidden: 1
        case .visible: 2
        }
    }
}

enum MenuBarDisplayMode: String, CaseIterable, Codable, Sendable {
    case inPlace
    case panel

    var title: String {
        switch self {
        case .inPlace: String(localized: "Expand in Menu Bar")
        case .panel: String(localized: "Menu Bar Panel")
        }
    }
}

enum MenuBarRehideDelay: Int, CaseIterable, Codable, Sendable {
    case twoSeconds = 2
    case fiveSeconds = 5
    case tenSeconds = 10
    case fifteenSeconds = 15
    case thirtySeconds = 30

    var seconds: TimeInterval { TimeInterval(rawValue) }

    var title: String {
        switch self {
        case .twoSeconds: String(localized: "2 seconds")
        case .fiveSeconds: String(localized: "5 seconds")
        case .tenSeconds: String(localized: "10 seconds")
        case .fifteenSeconds: String(localized: "15 seconds")
        case .thirtySeconds: String(localized: "30 seconds")
        }
    }
}

enum MenuBarToggleIcon: String, CaseIterable, Codable, Sendable {
    case chevron
    case ellipsis
    case line
    case dot

    var title: String {
        switch self {
        case .chevron: String(localized: "Chevron")
        case .ellipsis: String(localized: "Dots")
        case .line: String(localized: "Divider Line")
        case .dot: String(localized: "Circle")
        }
    }

    func symbolName(isExpanded: Bool) -> String {
        switch self {
        case .chevron: isExpanded ? "chevron.right" : "chevron.left"
        case .ellipsis: isExpanded ? "ellipsis.circle.fill" : "ellipsis.circle"
        case .line: isExpanded ? "line.diagonal" : "line.3.horizontal.decrease"
        case .dot: isExpanded ? "circle.inset.filled" : "circle.fill"
        }
    }
}
