import Foundation

enum SyncExclusion: CaseIterable, Sendable {
    case copiedFiles, searchRanking, credentials, macSpecific

    var title: String {
        switch self {
        case .copiedFiles: String(localized: "Copied Files")
        case .searchRanking: String(localized: "Search Ranking")
        case .credentials: String(localized: "Passwords & API Keys")
        case .macSpecific: String(localized: "Mac-Specific Hardware")
        }
    }

    var symbol: String {
        switch self {
        case .copiedFiles: "doc.on.doc.fill"
        case .searchRanking: "magnifyingglass"
        case .credentials: "key.fill"
        case .macSpecific: "desktopcomputer"
        }
    }

    var tint: IconTint {
        switch self {
        case .copiedFiles: .indigo
        case .searchRanking, .credentials, .macSpecific: .gray
        }
    }

    var detail: String {
        switch self {
        case .copiedFiles:
            String(localized: "History keeps where a copied file is on this Mac, not the file.")
        case .searchRanking:
            String(localized: "Valcast learns what you pick on each Mac, so ranking stays there.")
        case .credentials:
            String(localized: "API keys, server credentials and extension passwords are never synced.")
        case .macSpecific:
            String(
                localized: """
                    System permissions, microphone selection, palette position and device UIDs \
                    stay on each Mac.
                    """)
        }
    }
}
