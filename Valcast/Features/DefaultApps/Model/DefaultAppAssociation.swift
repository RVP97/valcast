import Foundation

/// Resolved default handler and registered candidates for one file type or URL scheme.
struct DefaultAppAssociation: Identifiable, Hashable, Sendable {
    let target: DefaultAppTarget
    let resolvedUTTypeID: String?
    let resolvedDescription: String?
    let currentApp: DefaultAppDescriptor?
    let candidates: [DefaultAppDescriptor]

    var id: String { target.id }

    /// The best human-readable UTType or scheme label for secondary UI details.
    var technicalIdentifier: String {
        if let resolvedUTTypeID, !resolvedUTTypeID.isEmpty { return resolvedUTTypeID }
        if let uti = target.utTypeIdentifier { return uti }
        if let scheme = target.urlScheme { return "\(scheme)://" }
        return target.displayName
    }

    func canBeHandled(by app: DefaultAppDescriptor) -> Bool {
        let key = DefaultAppCandidateDeduplicator.normalizePath(app.bundlePath)
        return candidates.contains { DefaultAppCandidateDeduplicator.normalizePath($0.bundlePath) == key }
    }

    func isHandled(by app: DefaultAppDescriptor) -> Bool {
        guard let currentApp else { return false }
        return DefaultAppCandidateDeduplicator.normalizePath(currentApp.bundlePath)
            == DefaultAppCandidateDeduplicator.normalizePath(app.bundlePath)
    }
}

/// Aggregated state for a Quick Role across all of its underlying targets.
struct DefaultAppRoleSummary: Identifiable, Hashable, Sendable {
    let role: DefaultAppRole
    let associations: [DefaultAppAssociation]
    let primaryApp: DefaultAppDescriptor?
    let isMixed: Bool
    let breakdown: [(app: DefaultAppDescriptor, count: Int)]
    let candidates: [DefaultAppDescriptor]

    var id: DefaultAppRoleID { role.id }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.role == rhs.role
            && lhs.associations == rhs.associations
            && lhs.primaryApp == rhs.primaryApp
            && lhs.isMixed == rhs.isMixed
            && lhs.candidates == rhs.candidates
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(role)
        hasher.combine(associations)
        hasher.combine(primaryApp)
        hasher.combine(isMixed)
        hasher.combine(candidates)
    }

    /// How many targets in this role currently point to a different app than `app`.
    func changeCount(to app: DefaultAppDescriptor) -> Int {
        let targetPath = DefaultAppCandidateDeduplicator.normalizePath(app.bundlePath)
        return associations.filter { assoc in
            guard let current = assoc.currentApp else { return true }
            return DefaultAppCandidateDeduplicator.normalizePath(current.bundlePath) != targetPath
        }.count
    }

    /// Targets in this role that would change when switching to `app`.
    func changingTargets(to app: DefaultAppDescriptor) -> [DefaultAppTarget] {
        let targetPath = DefaultAppCandidateDeduplicator.normalizePath(app.bundlePath)
        return associations.compactMap { assoc in
            if let current = assoc.currentApp,
                DefaultAppCandidateDeduplicator.normalizePath(current.bundlePath) == targetPath
            {
                return nil
            }
            return assoc.target
        }
    }

    static func build(
        role: DefaultAppRole,
        associationsByID: [String: DefaultAppAssociation]
    ) -> DefaultAppRoleSummary {
        let resolved: [DefaultAppAssociation] = role.targets.map { target in
            associationsByID[target.id]
                ?? DefaultAppAssociation(
                    target: target,
                    resolvedUTTypeID: target.utTypeIdentifier,
                    resolvedDescription: nil,
                    currentApp: nil,
                    candidates: [])
        }

        var currentCounts: [String: (app: DefaultAppDescriptor, count: Int)] = [:]
        var supportCounts: [String: (app: DefaultAppDescriptor, count: Int)] = [:]

        for assoc in resolved {
            if let current = assoc.currentApp {
                let key = DefaultAppCandidateDeduplicator.normalizePath(current.bundlePath)
                let prev = currentCounts[key]?.count ?? 0
                currentCounts[key] = (current, prev + 1)
            }
            var seenInTarget = Set<String>()
            for candidate in assoc.candidates {
                let key = DefaultAppCandidateDeduplicator.normalizePath(candidate.bundlePath)
                guard seenInTarget.insert(key).inserted else { continue }
                let prev = supportCounts[key]?.count ?? 0
                supportCounts[key] = (candidate, prev + 1)
            }
        }

        let breakdown = currentCounts.values.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.app.name.localizedCaseInsensitiveCompare(rhs.app.name) == .orderedAscending
        }

        let primaryApp = breakdown.first?.app
        let hasUnassigned = resolved.contains { $0.currentApp == nil }
        let isMixed = breakdown.count > 1 || (breakdown.count == 1 && hasUnassigned)

        let primaryPath = primaryApp.map { DefaultAppCandidateDeduplicator.normalizePath($0.bundlePath) }
        let rankedCandidates = supportCounts.values.sorted { lhs, rhs in
            let lhsPrimary = DefaultAppCandidateDeduplicator.normalizePath(lhs.app.bundlePath) == primaryPath
            let rhsPrimary = DefaultAppCandidateDeduplicator.normalizePath(rhs.app.bundlePath) == primaryPath
            if lhsPrimary != rhsPrimary { return lhsPrimary }
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.app.name.localizedCaseInsensitiveCompare(rhs.app.name) == .orderedAscending
        }.map(\.app)

        return DefaultAppRoleSummary(
            role: role,
            associations: resolved,
            primaryApp: primaryApp,
            isMixed: isMixed,
            breakdown: breakdown,
            candidates: rankedCandidates)
    }
}

/// Inspection snapshot produced when the user drops or picks any file on disk.
struct InspectedFileAssociation: Hashable, Sendable {
    let filePath: String
    let fileName: String
    let fileExtension: String?
    let utTypeIdentifier: String?
    let utTypeDescription: String?
    let supertypeIdentifiers: [String]
    let fileSpecificApp: DefaultAppDescriptor?
    let contentTypeDefaultApp: DefaultAppDescriptor?
    let candidates: [DefaultAppDescriptor]

    var fileURL: URL { URL(fileURLWithPath: filePath) }

    /// True when this single file has a per-file override differing from its content type default.
    var hasPerFileOverride: Bool {
        guard let fileApp = fileSpecificApp, let typeApp = contentTypeDefaultApp else { return false }
        return DefaultAppCandidateDeduplicator.normalizePath(fileApp.bundlePath)
            != DefaultAppCandidateDeduplicator.normalizePath(typeApp.bundlePath)
    }

    var contentTypeTarget: DefaultAppTarget? {
        guard let utTypeIdentifier, !utTypeIdentifier.isEmpty else { return nil }
        if let ext = fileExtension, !ext.isEmpty,
            let existing = DefaultAppsCatalog.targetsByID["ext:\(ext.lowercased())"]
        {
            return existing
        }
        return DefaultAppTarget(
            id: "uti:\(utTypeIdentifier)",
            displayName: fileExtension.map { ".\($0.lowercased())" } ?? utTypeIdentifier,
            subtitle: utTypeDescription ?? String(localized: "Inspected file type"),
            kind: .contentType(identifier: utTypeIdentifier, fileExtension: fileExtension?.lowercased()),
            category: .data,
            isCustom: true)
    }
}

/// App-centric view grouping everything an installed app currently handles vs can handle.
struct AppCentricSummary: Identifiable, Hashable, Sendable {
    let app: DefaultAppDescriptor
    let handledTargets: [DefaultAppAssociation]
    let supportedOtherTargets: [DefaultAppAssociation]

    var id: String { app.id }

    var totalSupportedCount: Int {
        handledTargets.count + supportedOtherTargets.count
    }

    static func buildAll(from associations: [DefaultAppAssociation]) -> [AppCentricSummary] {
        var appsByPath: [String: DefaultAppDescriptor] = [:]
        var handled: [String: [DefaultAppAssociation]] = [:]
        var other: [String: [DefaultAppAssociation]] = [:]

        for assoc in associations {
            let currentKey = assoc.currentApp.map {
                DefaultAppCandidateDeduplicator.normalizePath($0.bundlePath)
            }
            if let current = assoc.currentApp, let key = currentKey {
                appsByPath[key] = appsByPath[key] ?? current
                handled[key, default: []].append(assoc)
            }
            var seenInAssoc = Set<String>()
            for candidate in assoc.candidates {
                let key = DefaultAppCandidateDeduplicator.normalizePath(candidate.bundlePath)
                guard seenInAssoc.insert(key).inserted else { continue }
                appsByPath[key] = appsByPath[key] ?? candidate
                if key != currentKey {
                    other[key, default: []].append(assoc)
                }
            }
        }

        return appsByPath.values.map { app in
            let key = DefaultAppCandidateDeduplicator.normalizePath(app.bundlePath)
            return AppCentricSummary(
                app: app,
                handledTargets: handled[key] ?? [],
                supportedOtherTargets: other[key] ?? [])
        }.sorted { lhs, rhs in
            if lhs.handledTargets.count != rhs.handledTargets.count {
                return lhs.handledTargets.count > rhs.handledTargets.count
            }
            if lhs.totalSupportedCount != rhs.totalSupportedCount {
                return lhs.totalSupportedCount > rhs.totalSupportedCount
            }
            return lhs.app.name.localizedCaseInsensitiveCompare(rhs.app.name) == .orderedAscending
        }
    }
}
