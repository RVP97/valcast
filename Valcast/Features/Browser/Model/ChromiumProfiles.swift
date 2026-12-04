import Foundation

/// Which folders of a Chromium user-data directory are profiles, and what the browser calls them.
enum ChromiumProfiles {
    struct Profile: Equatable, Sendable {
        let directory: String
        /// The browser's own label; nil when Local State doesn't name it.
        let name: String?
    }

    /// `Default` first, then `Profile N` in number order; Guest and System profiles hold nothing.
    static func profiles(directories: [String], localState: Data?) -> [Profile] {
        let names = displayNames(localState)
        return directories.filter(isProfileDirectory)
            .sorted { order($0) < order($1) }
            .map { Profile(directory: $0, name: names[$0]) }
    }

    /// A label only when there is more than one profile to tell apart.
    static func label(for profile: Profile, among profiles: [Profile]) -> String? {
        profiles.count > 1 ? (profile.name ?? profile.directory) : nil
    }

    static func isProfileDirectory(_ name: String) -> Bool {
        name == "Default" || (name.hasPrefix("Profile ") && Int(name.dropFirst(8)) != nil)
    }

    static func displayNames(_ localState: Data?) -> [String: String] {
        guard let localState,
            let root = try? JSONSerialization.jsonObject(with: localState) as? [String: Any],
            let profile = root["profile"] as? [String: Any],
            let cache = profile["info_cache"] as? [String: Any]
        else { return [:] }
        return cache.reduce(into: [:]) { names, entry in
            guard let info = entry.value as? [String: Any], let name = info["name"] as? String,
                !name.isEmpty
            else { return }
            names[entry.key] = name
        }
    }

    private static func order(_ directory: String) -> Int {
        directory == "Default" ? 0 : (Int(directory.dropFirst(8)) ?? .max)
    }
}
