import Foundation

/// One planned change before applying a default-app mutation.
struct DefaultAppPlannedChange: Hashable, Sendable {
    let target: DefaultAppTarget
    let previousApp: DefaultAppDescriptor?
    let newApp: DefaultAppDescriptor
}

/// Result of attempting to update one target's default handler.
struct DefaultAppChangeItem: Hashable, Sendable {
    let target: DefaultAppTarget
    let previousApp: DefaultAppDescriptor?
    let newApp: DefaultAppDescriptor
    let errorDescription: String?

    var succeeded: Bool { errorDescription == nil }
}

/// A single or batch change applied during the current session, supporting one-click Undo.
struct DefaultAppChangeBatch: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    let timestamp: Date
    let items: [DefaultAppChangeItem]

    init(id: UUID = UUID(), title: String, timestamp: Date, items: [DefaultAppChangeItem]) {
        self.id = id
        self.title = title
        self.timestamp = timestamp
        self.items = items
    }

    var succeededItems: [DefaultAppChangeItem] { items.filter(\.succeeded) }
    var failedItems: [DefaultAppChangeItem] { items.filter { !$0.succeeded } }

    /// Undo steps that restore every succeeded item that had a known previous default app.
    var restoreSteps: [DefaultAppPlannedChange] {
        succeededItems.compactMap { item in
            guard let previous = item.previousApp else { return nil }
            return DefaultAppPlannedChange(
                target: item.target,
                previousApp: item.newApp,
                newApp: previous)
        }
    }

    var canUndo: Bool { !restoreSteps.isEmpty }
}

/// Pure diff calculator and bounded session Undo stack for Default Apps changes.
struct DefaultAppUndoStack: Sendable {
    static let maxEntries = 30

    private(set) var batches: [DefaultAppChangeBatch] = []

    var canUndo: Bool { latestUndoable != nil }

    var latestUndoable: DefaultAppChangeBatch? {
        batches.last(where: \.canUndo)
    }

    /// Computes only the targets whose current handler actually differs from `newApp`.
    static func planChanges(
        targets: [DefaultAppTarget],
        associationsByID: [String: DefaultAppAssociation],
        newApp: DefaultAppDescriptor
    ) -> [DefaultAppPlannedChange] {
        let newPath = DefaultAppCandidateDeduplicator.normalizePath(newApp.bundlePath)
        var seen = Set<String>()
        var planned: [DefaultAppPlannedChange] = []

        for target in targets where seen.insert(target.id).inserted {
            let current = associationsByID[target.id]?.currentApp
            if let current,
                DefaultAppCandidateDeduplicator.normalizePath(current.bundlePath) == newPath
            {
                continue
            }
            planned.append(
                DefaultAppPlannedChange(
                    target: target,
                    previousApp: current,
                    newApp: newApp))
        }
        return planned
    }

    mutating func push(_ batch: DefaultAppChangeBatch) {
        guard batch.canUndo else { return }
        batches.append(batch)
        if batches.count > Self.maxEntries {
            batches.removeFirst(batches.count - Self.maxEntries)
        }
    }

    @discardableResult
    mutating func popLatestUndoable() -> DefaultAppChangeBatch? {
        guard let index = batches.lastIndex(where: \.canUndo) else { return nil }
        return batches.remove(at: index)
    }

    mutating func clear() {
        batches.removeAll()
    }
}
