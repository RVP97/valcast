import AppKit
import Foundation
import UniformTypeIdentifiers

/// Modern `NSWorkspace` + `UTType` service for inspecting and updating default app handlers.
enum DefaultAppsService {
    /// Resolves all given targets off-main and returns associations keyed by target ID.
    @concurrent
    static func scan(targets: [DefaultAppTarget]) async -> [String: DefaultAppAssociation] {
        var result: [String: DefaultAppAssociation] = [:]
        result.reserveCapacity(targets.count)
        for target in targets {
            if Task.isCancelled { return result }
            result[target.id] = resolveAssociation(for: target)
        }
        return result
    }

    /// Resolves a single target (curated or custom) off-main.
    @concurrent
    static func resolve(target: DefaultAppTarget) async -> DefaultAppAssociation {
        resolveAssociation(for: target)
    }

    /// Inspects any on-disk file's `UTType`, per-file handler, content-type handler and candidates.
    @concurrent
    static func inspectFile(at url: URL) async -> InspectedFileAssociation {
        let workspace = NSWorkspace.shared
        let standardized = url.standardizedFileURL
        let ext = standardized.pathExtension.isEmpty ? nil : standardized.pathExtension.lowercased()

        let resourceValues = try? standardized.resourceValues(forKeys: [.contentTypeKey])
        let contentType =
            resourceValues?.contentType
            ?? ext.flatMap { UTType(filenameExtension: $0) }

        let fileSpecificURL = workspace.urlForApplication(toOpen: standardized)
        let contentTypeURL = contentType.flatMap { workspace.urlForApplication(toOpen: $0) }

        var rawCandidates = workspace.urlsForApplications(toOpen: standardized)
        if let contentType {
            rawCandidates.append(contentsOf: workspace.urlsForApplications(toOpen: contentType))
        }

        let fileSpecificApp = fileSpecificURL.map(descriptor(for:))
        let contentTypeApp = contentTypeURL.map(descriptor(for:))
        let candidates = DefaultAppCandidateDeduplicator.deduplicate(
            rawCandidates.map(descriptor(for:)),
            current: fileSpecificApp ?? contentTypeApp)

        let supertypes = (contentType?.supertypes ?? [])
            .map(\.identifier)
            .sorted()

        return InspectedFileAssociation(
            filePath: standardized.path,
            fileName: standardized.lastPathComponent,
            fileExtension: ext,
            utTypeIdentifier: contentType?.identifier,
            utTypeDescription: contentType?.localizedDescription,
            supertypeIdentifiers: supertypes,
            fileSpecificApp: fileSpecificApp,
            contentTypeDefaultApp: contentTypeApp,
            candidates: candidates)
    }

    /// Applies one or more planned changes using modern `NSWorkspace` async APIs.
    @concurrent
    static func apply(changes: [DefaultAppPlannedChange]) async -> [DefaultAppChangeItem] {
        let workspace = NSWorkspace.shared
        var items: [DefaultAppChangeItem] = []
        items.reserveCapacity(changes.count)

        for change in changes {
            if Task.isCancelled { break }
            do {
                try await applySingle(change, workspace: workspace)
                items.append(
                    DefaultAppChangeItem(
                        target: change.target,
                        previousApp: change.previousApp,
                        newApp: change.newApp,
                        errorDescription: nil))
            } catch {
                items.append(
                    DefaultAppChangeItem(
                        target: change.target,
                        previousApp: change.previousApp,
                        newApp: change.newApp,
                        errorDescription: error.localizedDescription))
            }
        }
        return items
    }

    /// Sets the default application for one specific file on disk (`setDefaultApplication(at:toOpenFileAt:)`).
    @concurrent
    static func setDefaultApplication(
        _ app: DefaultAppDescriptor,
        forSingleFileAt fileURL: URL
    ) async throws {
        try await NSWorkspace.shared.setDefaultApplication(at: app.url, toOpenFileAt: fileURL)
    }

    /// Sets the default application for the content type of a specific file on disk.
    @concurrent
    static func setDefaultApplication(
        _ app: DefaultAppDescriptor,
        forContentTypeOfFileAt fileURL: URL
    ) async throws {
        try await NSWorkspace.shared.setDefaultApplication(
            at: app.url, toOpenContentTypeOfFileAt: fileURL)
    }

    /// Presents a native application picker sheet/panel on the main actor.
    @MainActor
    static func chooseApplication(
        title: String = String(localized: "Choose Default Application")
    ) -> DefaultAppDescriptor? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return descriptor(for: url)
    }

    /// Presents a native file picker for the File Inspector on the main actor.
    @MainActor
    static func chooseFileToInspect() -> URL? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose a File to Inspect")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate()
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Reads bundle metadata for an app URL into a pure `DefaultAppDescriptor`.
    static func descriptor(for appURL: URL) -> DefaultAppDescriptor {
        let standardized = appURL.standardizedFileURL
        let bundle = Bundle(url: standardized)
        let name =
            bundle?.installedAppName
            ?? standardized.deletingPathExtension().lastPathComponent
        let version = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return DefaultAppDescriptor(
            bundlePath: standardized.path,
            bundleID: bundle?.bundleIdentifier,
            name: name,
            version: version?.isEmpty == true ? nil : version)
    }

    // MARK: - Private resolution helpers

    private static func resolveAssociation(for target: DefaultAppTarget) -> DefaultAppAssociation {
        let workspace = NSWorkspace.shared
        switch target.kind {
        case .contentType(let identifier, let fileExtension):
            guard let utType = resolveUTType(identifier: identifier, fileExtension: fileExtension) else {
                return DefaultAppAssociation(
                    target: target,
                    resolvedUTTypeID: identifier.isEmpty ? nil : identifier,
                    resolvedDescription: nil,
                    currentApp: nil,
                    candidates: [])
            }
            let currentURL = workspace.urlForApplication(toOpen: utType)
            let candidateURLs = workspace.urlsForApplications(toOpen: utType)
            let current = currentURL.map(descriptor(for:))
            let candidates = DefaultAppCandidateDeduplicator.deduplicate(
                candidateURLs.map(descriptor(for:)),
                current: current)
            return DefaultAppAssociation(
                target: target,
                resolvedUTTypeID: utType.identifier,
                resolvedDescription: utType.localizedDescription,
                currentApp: current,
                candidates: candidates)

        case .urlScheme(let scheme):
            guard let probeURL = URL(string: DefaultAppsCatalog.probeURLString(forScheme: scheme)) else {
                return DefaultAppAssociation(
                    target: target,
                    resolvedUTTypeID: nil,
                    resolvedDescription: nil,
                    currentApp: nil,
                    candidates: [])
            }
            let currentURL = workspace.urlForApplication(toOpen: probeURL)
            let candidateURLs = workspace.urlsForApplications(toOpen: probeURL)
            let current = currentURL.map(descriptor(for:))
            let candidates = DefaultAppCandidateDeduplicator.deduplicate(
                candidateURLs.map(descriptor(for:)),
                current: current)
            return DefaultAppAssociation(
                target: target,
                resolvedUTTypeID: nil,
                resolvedDescription: nil,
                currentApp: current,
                candidates: candidates)
        }
    }

    private static func resolveUTType(identifier: String, fileExtension: String?) -> UTType? {
        if let fileExtension, !fileExtension.isEmpty {
            let fromExt = UTType(filenameExtension: fileExtension)
            if let fromExt, !fromExt.isDynamic { return fromExt }
            if !identifier.isEmpty, let declared = UTType(identifier), declared.isDeclared {
                return declared
            }
            return fromExt ?? (identifier.isEmpty ? nil : UTType(identifier))
        }
        guard !identifier.isEmpty else { return nil }
        return UTType(identifier)
    }

    private static func applySingle(
        _ change: DefaultAppPlannedChange,
        workspace: NSWorkspace
    ) async throws {
        switch change.target.kind {
        case .contentType(let identifier, let fileExtension):
            guard let utType = resolveUTType(identifier: identifier, fileExtension: fileExtension) else {
                throw DefaultAppsError.unresolvedType(change.target.displayName)
            }
            try await workspace.setDefaultApplication(at: change.newApp.url, toOpen: utType)
        case .urlScheme(let scheme):
            try await workspace.setDefaultApplication(
                at: change.newApp.url, toOpenURLsWithScheme: scheme)
        }
    }
}

enum DefaultAppsError: LocalizedError, Sendable {
    case unresolvedType(String)

    var errorDescription: String? {
        switch self {
        case .unresolvedType(let label):
            String(localized: "macOS could not resolve a Uniform Type Identifier for \(label).")
        }
    }
}
