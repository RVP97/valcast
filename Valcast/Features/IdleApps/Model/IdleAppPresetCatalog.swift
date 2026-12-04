import Foundation

/// Suggested one-click distractor rule shown in Settings; never auto-enabled.
struct IdleAppPreset: Identifiable, Equatable, Sendable {
    let bundleID: String
    let defaultName: String
    let action: IdleAppAction
    let idleMinutes: Int

    var id: String { IdleAppRule.normalizeBundleID(bundleID) }

    var rule: IdleAppRule {
        IdleAppRule(bundleID: bundleID, action: action, idleMinutes: idleMinutes, isEnabled: true)
    }
}

/// Curated presets for common communication, social, and utility apps.
enum IdleAppPresetCatalog {
    static let presets: [IdleAppPreset] = [
        IdleAppPreset(bundleID: "com.apple.mail", defaultName: "Mail", action: .hide, idleMinutes: 15),
        IdleAppPreset(
            bundleID: "com.apple.MobileSMS", defaultName: "Messages", action: .hide, idleMinutes: 15),
        IdleAppPreset(
            bundleID: "com.tinyspeck.slackmacgap", defaultName: "Slack", action: .quit, idleMinutes: 30),
        IdleAppPreset(bundleID: "com.hnc.Discord", defaultName: "Discord", action: .quit, idleMinutes: 30),
        IdleAppPreset(
            bundleID: "com.twitter.twitter-mac", defaultName: "X", action: .quit, idleMinutes: 15),
        IdleAppPreset(bundleID: "com.apple.news", defaultName: "News", action: .quit, idleMinutes: 15),
        IdleAppPreset(
            bundleID: "ru.keepcoder.Telegram", defaultName: "Telegram", action: .hide, idleMinutes: 20),
        IdleAppPreset(
            bundleID: "net.whatsapp.WhatsApp", defaultName: "WhatsApp", action: .hide, idleMinutes: 20),
        IdleAppPreset(bundleID: "com.apple.Music", defaultName: "Music", action: .hide, idleMinutes: 30),
        IdleAppPreset(bundleID: "com.apple.iCal", defaultName: "Calendar", action: .hide, idleMinutes: 15)
    ]

    /// Excludes already-configured apps; when `installedBundleIDs` is given, only installed apps appear.
    static func suggestedPresets(
        excluding rules: [IdleAppRule],
        installedBundleIDs: Set<String>? = nil
    ) -> [IdleAppPreset] {
        let configured = Set(rules.map(\.id))
        let installed = installedBundleIDs.map { Set($0.map(IdleAppRule.normalizeBundleID)) }
        return presets.filter { preset in
            guard !configured.contains(preset.id) else { return false }
            if let installed {
                return installed.contains(preset.id)
            }
            return true
        }
    }
}
