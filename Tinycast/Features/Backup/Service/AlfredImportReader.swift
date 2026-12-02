import AppKit
import Foundation

/// The disk-facing half of the Alfred import: real files in, Tinycast's domain types out.
enum AlfredImportReader {
    struct Result: Sendable {
        var snippets: [Snippet]
        var quicklinks: [Quicklink]
        var hotkeys: SettingsBackup.HotkeyBackup?
        /// Hotkeys whose app is no longer installed, reported rather than dropped silently.
        var missingApps: Int
    }

    static let fileSource = AlfredImport.FileSource(
        contents: { try? Data(contentsOf: $0, options: .mappedIfSafe) },
        children: {
            (try? FileManager.default.contentsOfDirectory(
                at: $0, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        })

    static func locate() -> URL? {
        AlfredImport.preferencesBundle(
            home: FileManager.default.homeDirectoryForCurrentUser, source: fileSource)
    }

    static func isPreferences(_ url: URL) -> Bool {
        AlfredImport.isPreferencesBundle(url, source: fileSource)
    }

    static func read(bundle: URL, options: AlfredImportOptions) -> Result {
        let parsed = AlfredImport.parse(bundle: bundle, source: fileSource, now: Date())
            .selecting(options)
        var apps: [String: HotKeyBinding] = [:]
        var missing = 0
        for hotkey in parsed.hotkeys {
            guard let bundleID = Bundle(url: URL(fileURLWithPath: hotkey.appPath))?.bundleIdentifier
            else {
                missing += 1
                continue
            }
            apps[bundleID] = .combo(
                KeyShortcut(
                    carbonKeyCode: hotkey.keyCode,
                    carbonModifiers: KeyShortcut.carbonModifiers(
                        from: NSEvent.ModifierFlags(rawValue: hotkey.modifierFlags))))
        }
        var hotkeys: SettingsBackup.HotkeyBackup?
        if !apps.isEmpty {
            hotkeys = SettingsBackup.HotkeyBackup()
            hotkeys?.apps = apps
        }
        return Result(
            snippets: parsed.snippets, quicklinks: parsed.quicklinks, hotkeys: hotkeys,
            missingApps: missing)
    }
}
