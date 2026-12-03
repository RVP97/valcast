import Foundation

enum KeystrokeExclusionPolicy {
    static let defaultExcludedBundleIDs: [String] = [
        "com.apple.Passwords",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.keychainaccess"
    ]

    static func isExcluded(bundleID: String?, excludedBundleIDs: [String]) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        let normalized = bundleID.lowercased()
        return excludedBundleIDs.contains { $0.lowercased() == normalized }
    }

    static func shouldSuppress(
        secureInputEnabled: Bool,
        frontmostBundleID: String?,
        excludedBundleIDs: [String]
    ) -> Bool {
        secureInputEnabled || isExcluded(bundleID: frontmostBundleID, excludedBundleIDs: excludedBundleIDs)
    }
}
