import AppKit

/// macOS's own drag tiling, read so a drag is never snapped twice. See window-gestures.md.
@MainActor
enum SystemWindowTiling {
    private static let domain = "com.apple.WindowManager" as CFString

    /// Desktop & Dock › "Drag windows to screen edges to tile", on unless the user turned it off.
    static var tilesAtScreenEdges: Bool { flag("EnableTilingByEdgeDrag") }

    /// Desktop & Dock › "Hold ⌥ key while dragging windows to tile".
    static var tilesWhileOptionHeld: Bool { flag("EnableTilingOptionAccelerator") }

    static func openDesktopAndDockSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")
        else { return }
        NSWorkspace.shared.open(url)
    }

    private static func flag(_ key: String) -> Bool {
        CFPreferencesCopyAppValue(key as CFString, domain) as? Bool ?? true
    }
}
