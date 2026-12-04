import Foundation

/// Why a browser's rows are missing, shown as a row the user can act on to fix it.
struct BrowserNotice: Identifiable, Hashable, Sendable {
    enum Reason: Hashable, Sendable {
        /// Privacy & Security › Automation has Valcast switched off for this browser.
        case automationDenied
        /// macOS keeps this browser's library behind Full Disk Access.
        case fullDiskAccessRequired
    }

    let browser: BrowserApp
    let reason: Reason

    var id: String {
        switch reason {
        case .automationDenied: "notice|automation|\(browser.rawValue)"
        case .fullDiskAccessRequired: "notice|fullDiskAccess|\(browser.rawValue)"
        }
    }

    var title: String {
        switch reason {
        case .automationDenied:
            String(localized: "Allow Valcast to control \(browser.name)")
        case .fullDiskAccessRequired:
            String(localized: "Allow Full Disk Access to search \(browser.name)")
        }
    }

    var detail: String {
        switch reason {
        case .automationDenied:
            String(
                localized: """
                    Its tabs are listed through Automation, which is off for Valcast. \
                    Press Return to open Privacy & Security › Automation.
                    """)
        case .fullDiskAccessRequired:
            String(
                localized: """
                    macOS keeps \(browser.name)’s bookmarks and history behind Full Disk Access. \
                    Press Return to open Privacy & Security › Full Disk Access.
                    """)
        }
    }

    /// AppleScript's "not authorized to send Apple events" error.
    static let automationDeniedError = -1743

    /// Ordered by browser, so the rows never reshuffle between opens.
    static func sorted(_ notices: [BrowserNotice]) -> [BrowserNotice] {
        let order = Dictionary(uniqueKeysWithValues: BrowserApp.allCases.enumerated().map { ($1, $0) })
        return notices.sorted { (order[$0.browser] ?? 0) < (order[$1.browser] ?? 0) }
    }
}
