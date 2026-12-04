import Foundation

/// Transient on-demand session holding LaunchServices snapshots while a Default Apps surface is open.
@MainActor
@Observable
final class DefaultAppsSession {
    struct FeedbackBanner: Identifiable, Equatable {
        enum Tone { case success, warning, error }
        let id = UUID()
        let tone: Tone
        let message: String
        let details: [String]
    }

    private(set) var associationsByID: [String: DefaultAppAssociation] = [:]
    private(set) var customTargets: [DefaultAppTarget] = []
    private(set) var isLoading = false
    private(set) var isApplying = false
    private(set) var inspectedFile: InspectedFileAssociation?
    private(set) var undoStack = DefaultAppUndoStack()
    var feedback: FeedbackBanner?

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var generation: Int = 0

    var hasLoaded: Bool { !associationsByID.isEmpty }

    var orderedAssociations: [DefaultAppAssociation] {
        let targets = DefaultAppsCatalog.allTargets + customTargets
        return targets.compactMap { associationsByID[$0.id] }
    }

    var roleSummaries: [DefaultAppRoleSummary] {
        DefaultAppsCatalog.roles.map {
            DefaultAppRoleSummary.build(role: $0, associationsByID: associationsByID)
        }
    }

    var appCentricSummaries: [AppCentricSummary] {
        AppCentricSummary.buildAll(from: orderedAssociations)
    }

    var webBrowserSummary: DefaultAppRoleSummary {
        DefaultAppRoleSummary.build(
            role: DefaultAppsCatalog.webBrowserRole,
            associationsByID: associationsByID)
    }

    func loadIfNeeded() {
        guard !hasLoaded, !isLoading else { return }
        reloadAll()
    }

    func reloadAll() {
        loadTask?.cancel()
        generation &+= 1
        let expected = generation
        let targets = DefaultAppsCatalog.allTargets + customTargets
        isLoading = true

        loadTask = Task { [weak self] in
            let scanned = await DefaultAppsService.scan(targets: targets)
            guard let self, !Task.isCancelled, self.generation == expected else { return }
            self.associationsByID = scanned
            self.isLoading = false
        }
    }

    func lookupCustomTarget(_ target: DefaultAppTarget) async -> DefaultAppAssociation {
        if let existing = associationsByID[target.id] { return existing }
        let association = await DefaultAppsService.resolve(target: target)
        if !Task.isCancelled {
            if target.isCustom, !customTargets.contains(where: { $0.id == target.id }) {
                customTargets.insert(target, at: 0)
            }
            associationsByID[target.id] = association
        }
        return association
    }

    func inspectFile(at url: URL) async {
        let inspected = await DefaultAppsService.inspectFile(at: url)
        guard !Task.isCancelled else { return }
        inspectedFile = inspected
    }

    func clearInspectedFile() {
        inspectedFile = nil
    }

    @discardableResult
    func apply(
        title: String,
        targets: [DefaultAppTarget],
        newApp: DefaultAppDescriptor
    ) async -> DefaultAppChangeBatch {
        let planned = DefaultAppUndoStack.planChanges(
            targets: targets,
            associationsByID: associationsByID,
            newApp: newApp)
        guard !planned.isEmpty else {
            return DefaultAppChangeBatch(title: title, timestamp: Date(), items: [])
        }

        isApplying = true
        defer { isApplying = false }

        let items = await DefaultAppsService.apply(changes: planned)
        let batch = DefaultAppChangeBatch(title: title, timestamp: Date(), items: items)
        undoStack.push(batch)

        await refreshTargets(targets)
        publishFeedback(for: batch, isUndo: false)
        return batch
    }

    @discardableResult
    func undoLastChange() async -> DefaultAppChangeBatch? {
        guard let batch = undoStack.popLatestUndoable() else { return nil }
        let restoreSteps = batch.restoreSteps
        guard !restoreSteps.isEmpty else { return nil }

        isApplying = true
        defer { isApplying = false }

        let items = await DefaultAppsService.apply(changes: restoreSteps)
        let undoBatch = DefaultAppChangeBatch(
            title: String(localized: "Undid \(batch.title)"),
            timestamp: Date(),
            items: items)

        await refreshTargets(restoreSteps.map(\.target))
        publishFeedback(for: undoBatch, isUndo: true)
        return undoBatch
    }

    func applySingleFileOverride(_ app: DefaultAppDescriptor, fileURL: URL) async -> String? {
        isApplying = true
        defer { isApplying = false }
        do {
            try await DefaultAppsService.setDefaultApplication(app, forSingleFileAt: fileURL)
            await inspectFile(at: fileURL)
            feedback = FeedbackBanner(
                tone: .success,
                message: String(localized: "Set \(app.name) to open \(fileURL.lastPathComponent)"),
                details: [])
            return nil
        } catch {
            let description = error.localizedDescription
            feedback = FeedbackBanner(
                tone: .error,
                message: String(localized: "Could not change app for \(fileURL.lastPathComponent)"),
                details: [description])
            return description
        }
    }

    func applyContentTypeOfInspectedFile(_ app: DefaultAppDescriptor, inspected: InspectedFileAssociation) async -> String? {
        isApplying = true
        defer { isApplying = false }
        do {
            try await DefaultAppsService.setDefaultApplication(
                app, forContentTypeOfFileAt: inspected.fileURL)
            if let target = inspected.contentTypeTarget {
                let previous = inspected.contentTypeDefaultApp
                let batch = DefaultAppChangeBatch(
                    title: "\(target.displayName) → \(app.name)",
                    timestamp: Date(),
                    items: [
                        DefaultAppChangeItem(
                            target: target,
                            previousApp: previous,
                            newApp: app,
                            errorDescription: nil)
                    ])
                undoStack.push(batch)
                await refreshTargets([target])
            }
            await inspectFile(at: inspected.fileURL)
            let label = inspected.utTypeIdentifier ?? inspected.fileName
            feedback = FeedbackBanner(
                tone: .success,
                message: String(localized: "Set \(app.name) as default for \(label)"),
                details: [])
            return nil
        } catch {
            let description = error.localizedDescription
            feedback = FeedbackBanner(
                tone: .error,
                message: String(localized: "macOS refused to change this file type"),
                details: [description])
            return description
        }
    }

    /// Releases all cached associations, custom lookups and tasks so idle memory returns to zero.
    func clearCache(clearUndo: Bool = false) {
        loadTask?.cancel()
        loadTask = nil
        generation &+= 1
        associationsByID.removeAll()
        customTargets.removeAll()
        inspectedFile = nil
        isLoading = false
        isApplying = false
        feedback = nil
        if clearUndo {
            undoStack.clear()
        }
    }

    // MARK: - Helpers

    private func refreshTargets(_ targets: [DefaultAppTarget]) async {
        let refreshed = await DefaultAppsService.scan(targets: targets)
        guard !Task.isCancelled else { return }
        for (id, association) in refreshed {
            associationsByID[id] = association
        }
    }

    private func publishFeedback(for batch: DefaultAppChangeBatch, isUndo: Bool) {
        let succeeded = batch.succeededItems.count
        let failed = batch.failedItems
        if failed.isEmpty {
            let message =
                isUndo
                ? String(localized: "Restored \(succeeded) default handlers")
                : String(localized: "Updated \(batch.title)")
            feedback = FeedbackBanner(tone: .success, message: message, details: [])
        } else if succeeded > 0 {
            let details = failed.map { item in
                "\(item.target.badgeLabel): \(item.errorDescription ?? String(localized: "Refused by macOS"))"
            }
            feedback = FeedbackBanner(
                tone: .warning,
                message: String(
                    localized: "Updated \(succeeded) handlers; \(failed.count) refused by macOS"),
                details: details)
        } else {
            let details = failed.map { item in
                "\(item.target.badgeLabel): \(item.errorDescription ?? String(localized: "Refused by macOS"))"
            }
            feedback = FeedbackBanner(
                tone: .error,
                message: String(localized: "macOS refused to update \(batch.title)"),
                details: details)
        }
    }
}
