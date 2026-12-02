import AppKit

/// A browser's own app icon, which stands in for page favicons the row would otherwise need.
struct BrowserAppIcon: Hashable, Sendable {
    let url: URL
    let stamp: Int

    /// Resolved once per open, so a row never asks LaunchServices while it renders.
    @MainActor
    static func resolve(_ browsers: [BrowserApp]) -> [BrowserApp: BrowserAppIcon] {
        browsers.reduce(into: [:]) { icons, browser in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleID)
            else { return }
            icons[browser] = BrowserAppIcon(url: url, stamp: FileIconStamp.value(for: url))
        }
    }
}
