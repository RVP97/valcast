import Foundation

/// Ranked row items and pure search engine shared by Settings and the Palette screen.
enum DefaultAppsSearch {
    enum PaletteRow: Identifiable, Hashable, Sendable {
        case role(DefaultAppRoleSummary)
        case association(DefaultAppAssociation)
        case customLookup(DefaultAppTarget)
        case candidateApp(app: DefaultAppDescriptor, isCurrent: Bool, disambiguatedName: String)
        case chooseOtherApp
        case openInSettings

        var id: String {
            switch self {
            case .role(let summary): "role:\(summary.role.id.rawValue)"
            case .association(let assoc): "assoc:\(assoc.id)"
            case .customLookup(let target): "custom:\(target.id)"
            case .candidateApp(let app, _, _): "app:\(app.id)"
            case .chooseOtherApp: "action:chooseOther"
            case .openInSettings: "action:openSettings"
            }
        }
    }

    /// Filters and ranks file-type associations for the Settings browser.
    static func filterFileTypes(
        _ associations: [DefaultAppAssociation],
        category: DefaultAppCategory?,
        query: String
    ) -> [DefaultAppAssociation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let scoped = associations.filter { assoc in
            guard assoc.target.category != .urlSchemes else { return false }
            if let category { return assoc.target.category == category }
            return true
        }
        guard !trimmed.isEmpty else { return scoped }
        return scoped
            .compactMap { assoc -> (DefaultAppAssociation, Int)? in
                let score = scoreAssociation(assoc, query: trimmed)
                return score > 0 ? (assoc, score) : nil
            }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.target.displayName.localizedCaseInsensitiveCompare(rhs.0.target.displayName)
                    == .orderedAscending
            }
            .map(\.0)
    }

    /// Filters and ranks URL-scheme associations for the Settings browser.
    static func filterURLSchemes(
        _ associations: [DefaultAppAssociation],
        query: String
    ) -> [DefaultAppAssociation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let scoped = associations.filter { $0.target.category == .urlSchemes }
        guard !trimmed.isEmpty else { return scoped }
        return scoped
            .compactMap { assoc -> (DefaultAppAssociation, Int)? in
                let score = scoreAssociation(assoc, query: trimmed)
                return score > 0 ? (assoc, score) : nil
            }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.target.displayName.localizedCaseInsensitiveCompare(rhs.0.target.displayName)
                    == .orderedAscending
            }
            .map(\.0)
    }

    /// Filters installed apps in the Settings "By Application" browser.
    static func filterApps(
        _ summaries: [AppCentricSummary],
        query: String
    ) -> [AppCentricSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return summaries }
        return summaries.filter { summary in
            if summary.app.name.lowercased().contains(trimmed) { return true }
            if let bundleID = summary.app.bundleID?.lowercased(), bundleID.contains(trimmed) { return true }
            return summary.handledTargets.contains { scoreAssociation($0, query: trimmed) > 0 }
        }
    }

    /// Builds ranked top-level rows for `DefaultAppsScreen` (roles, types, schemes, custom lookup).
    static func paletteRows(
        roles: [DefaultAppRoleSummary],
        associations: [DefaultAppAssociation],
        query: String
    ) -> [PaletteRow] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return roles.map { .role($0) } + associations.map { .association($0) }
        }

        var scored: [(row: PaletteRow, score: Int, tieBreak: String)] = []
        for summary in roles {
            let score = scoreRole(summary, query: trimmed)
            if score > 0 {
                scored.append((.role(summary), score + 15, summary.role.title))
            }
        }
        for assoc in associations {
            let score = scoreAssociation(assoc, query: trimmed)
            if score > 0 {
                scored.append((.association(assoc), score, assoc.target.displayName))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.tieBreak.localizedCaseInsensitiveCompare(rhs.tieBreak) == .orderedAscending
        }

        var result = scored.map(\.row)

        if let custom = DefaultAppsCatalog.parseCustomTarget(from: trimmed),
            custom.isCustom,
            !associations.contains(where: { $0.id == custom.id })
        {
            result.insert(.customLookup(custom), at: 0)
        } else if result.isEmpty {
            // Bare token with no curated match: offer extension and scheme lookups if valid.
            if let ext = DefaultAppsCatalog.normalizeExtension(trimmed),
                !associations.contains(where: { $0.id == "ext:\(ext)" })
            {
                result.append(.customLookup(DefaultAppsCatalog.customExtensionTarget(ext)))
            }
            if let scheme = DefaultAppsCatalog.normalizeURLScheme(trimmed),
                !associations.contains(where: { $0.id == "scheme:\(scheme)" })
            {
                result.append(.customLookup(DefaultAppsCatalog.customURLSchemeTarget(scheme)))
            }
        }

        return result
    }

    /// Builds candidate-picker rows for a selected role, target, or the quick browser switcher.
    static func candidateRows(
        candidates: [DefaultAppDescriptor],
        currentApp: DefaultAppDescriptor?,
        query: String,
        includeChooseOther: Bool = true
    ) -> [PaletteRow] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let currentPath = currentApp.map { DefaultAppCandidateDeduplicator.normalizePath($0.bundlePath) }

        let filtered = candidates.filter { app in
            guard !trimmed.isEmpty else { return true }
            if app.name.lowercased().contains(trimmed) { return true }
            if let bundleID = app.bundleID?.lowercased(), bundleID.contains(trimmed) { return true }
            return false
        }

        var rows: [PaletteRow] = filtered.map { app in
            let isCurrent =
                DefaultAppCandidateDeduplicator.normalizePath(app.bundlePath) == currentPath
            return .candidateApp(
                app: app,
                isCurrent: isCurrent,
                disambiguatedName: app.disambiguatedName(within: candidates))
        }
        if includeChooseOther, trimmed.isEmpty {
            rows.append(.chooseOtherApp)
        }
        return rows
    }

    // MARK: - Scoring

    static func scoreRole(_ summary: DefaultAppRoleSummary, query: String) -> Int {
        let q = query.lowercased()
        let title = summary.role.title.lowercased()
        if title == q { return 120 }
        if title.hasPrefix(q) { return 95 }
        if title.contains(q) { return 70 }
        if summary.role.searchKeywords.contains(where: { $0 == q }) { return 90 }
        if summary.role.searchKeywords.contains(where: { $0.hasPrefix(q) }) { return 65 }
        if summary.role.subtitle.lowercased().contains(q) { return 45 }
        if let appName = summary.primaryApp?.name.lowercased(), appName.contains(q) { return 35 }
        return 0
    }

    static func scoreAssociation(_ assoc: DefaultAppAssociation, query: String) -> Int {
        let raw = query.lowercased()
        let strippedDot = raw.hasPrefix(".") ? String(raw.dropFirst()) : raw
        let strippedScheme =
            raw.hasSuffix("://")
            ? String(raw.dropLast(3))
            : (raw.hasSuffix(":") ? String(raw.dropLast()) : raw)

        if let ext = assoc.target.fileExtension?.lowercased() {
            if ext == strippedDot { return 140 }
            if ext.hasPrefix(strippedDot), !strippedDot.isEmpty { return 105 }
        }
        if let scheme = assoc.target.urlScheme?.lowercased() {
            if scheme == strippedScheme { return 140 }
            if scheme.hasPrefix(strippedScheme), !strippedScheme.isEmpty { return 105 }
        }
        if let uti = assoc.resolvedUTTypeID?.lowercased() ?? assoc.target.utTypeIdentifier?.lowercased() {
            if uti == raw { return 135 }
            if uti.contains(raw) { return 75 }
        }
        let subtitle = assoc.target.subtitle.lowercased()
        if subtitle == raw { return 100 }
        if subtitle.hasPrefix(raw) { return 80 }
        if subtitle.contains(raw) { return 55 }
        if assoc.target.searchKeywords.contains(where: { $0.lowercased() == raw }) { return 85 }
        if assoc.target.searchKeywords.contains(where: { $0.lowercased().contains(raw) }) { return 45 }
        if let appName = assoc.currentApp?.name.lowercased(), appName.contains(raw) { return 30 }
        return 0
    }
}
