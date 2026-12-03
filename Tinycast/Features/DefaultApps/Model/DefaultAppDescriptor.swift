import Foundation

/// An application bundle capable of handling a file type or URL scheme.
struct DefaultAppDescriptor: Identifiable, Hashable, Sendable {
    let bundlePath: String
    let bundleID: String?
    let name: String
    let version: String?

    var id: String { bundlePath }

    var url: URL { URL(fileURLWithPath: bundlePath) }

    /// Appends version or parent folder when another candidate shares the same display name.
    func disambiguatedName(within all: [DefaultAppDescriptor]) -> String {
        let sameName = all.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        guard sameName.count > 1 else { return name }
        if let version, !version.isEmpty {
            let sameVersion = sameName.filter { $0.version == version }
            if sameVersion.count == 1 {
                return "\(name) (\(version))"
            }
        }
        let parent = URL(fileURLWithPath: bundlePath).deletingLastPathComponent().lastPathComponent
        if !parent.isEmpty, parent != "Applications" {
            return "\(name) (\(parent))"
        }
        return "\(name) (\(bundlePath))"
    }
}

/// Deduplicates candidate bundles by canonical path and places the current default first.
enum DefaultAppCandidateDeduplicator {
    static func normalizePath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    static func deduplicate(
        _ candidates: [DefaultAppDescriptor],
        current: DefaultAppDescriptor?
    ) -> [DefaultAppDescriptor] {
        var seen: [String: DefaultAppDescriptor] = [:]
        var orderedPaths: [String] = []

        func insert(_ app: DefaultAppDescriptor) {
            let key = normalizePath(app.bundlePath)
            if let existing = seen[key] {
                if existing.version == nil, app.version != nil {
                    seen[key] = DefaultAppDescriptor(
                        bundlePath: key,
                        bundleID: existing.bundleID ?? app.bundleID,
                        name: existing.name,
                        version: app.version)
                }
                return
            }
            let normalized = DefaultAppDescriptor(
                bundlePath: key,
                bundleID: app.bundleID,
                name: app.name,
                version: app.version)
            seen[key] = normalized
            orderedPaths.append(key)
        }

        if let current { insert(current) }
        for candidate in candidates { insert(candidate) }

        let currentKey = current.map { normalizePath($0.bundlePath) }
        let unique = orderedPaths.compactMap { seen[$0] }
        return unique.sorted { lhs, rhs in
            let lhsCurrent = lhs.bundlePath == currentKey
            let rhsCurrent = rhs.bundlePath == currentKey
            if lhsCurrent != rhsCurrent { return lhsCurrent }
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.bundlePath.localizedStandardCompare(rhs.bundlePath) == .orderedAscending
        }
    }
}
