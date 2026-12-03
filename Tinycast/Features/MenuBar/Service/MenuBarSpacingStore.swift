import CoreFoundation
import Foundation

/// Reads and writes macOS menu bar spacing in the current-host global domain via CFPreferences.
enum MenuBarSpacingStore {
    private static let spacingKey = "NSStatusItemSpacing"
    private static let paddingKey = "NSStatusItemSelectionPadding"

    static func load() -> MenuBarSpacing {
        MenuBarSpacing(
            spacing: readInt(forKey: spacingKey),
            selectionPadding: readInt(forKey: paddingKey))
    }

    static func save(_ value: MenuBarSpacing) {
        writeInt(value.spacing.map(MenuBarSpacing.clamped), forKey: spacingKey)
        writeInt(value.selectionPadding.map(MenuBarSpacing.clamped), forKey: paddingKey)
        CFPreferencesSynchronize(
            kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }

    static func reset() {
        writeInt(nil, forKey: spacingKey)
        writeInt(nil, forKey: paddingKey)
        CFPreferencesSynchronize(
            kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }

    private static func readInt(forKey key: String) -> Int? {
        guard
            let value = CFPreferencesCopyValue(
                key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser,
                kCFPreferencesCurrentHost)
        else { return nil }
        if let number = value as? NSNumber {
            return MenuBarSpacing.clamped(number.intValue)
        }
        return nil
    }

    private static func writeInt(_ value: Int?, forKey key: String) {
        let cfValue: CFPropertyList? = value.map { NSNumber(value: $0) }
        CFPreferencesSetValue(
            key as CFString, cfValue, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost)
    }
}
