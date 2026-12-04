import Foundation

enum ActivityUndoKind: String, Codable, Equatable, Sendable {
    case moveBack
    case restoreFromTrash
    case restoreTags
    case none
}

struct FolderRuleActivityEntry: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var timestamp = Date()
    var folderID: UUID?
    var folderName: String
    var ruleName: String
    var fileName: String
    var actionSummary: String
    var sourcePath: String
    var destinationPath: String?
    var previousTags: [String]?
    var previousColorLabel: Int?
    var undoKind: ActivityUndoKind = .none
    var isUndone = false
    var errorMessage: String?

    var canUndo: Bool {
        !isUndone && errorMessage == nil && undoKind != .none
    }
}

/// Bounded activity log persisted on disk; drops oldest entries past `maxEntries`.
struct FolderRuleActivityLog: Codable, Equatable, Sendable {
    static let maxEntries = 500

    var entries: [FolderRuleActivityEntry] = []

    mutating func append(_ entry: FolderRuleActivityEntry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.maxEntries {
            entries.removeLast(entries.count - Self.maxEntries)
        }
    }

    mutating func append(contentsOf newEntries: [FolderRuleActivityEntry]) {
        guard !newEntries.isEmpty else { return }
        let ordered = newEntries.sorted { $0.timestamp > $1.timestamp }
        entries.insert(contentsOf: ordered, at: 0)
        if entries.count > Self.maxEntries {
            entries.removeLast(entries.count - Self.maxEntries)
        }
    }

    mutating func markUndone(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isUndone = true
    }

    mutating func clear() {
        entries.removeAll()
    }

    func filtered(query: String) -> [FolderRuleActivityEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        return entries.filter { entry in
            entry.fileName.localizedCaseInsensitiveContains(trimmed)
                || entry.ruleName.localizedCaseInsensitiveContains(trimmed)
                || entry.folderName.localizedCaseInsensitiveContains(trimmed)
                || entry.actionSummary.localizedCaseInsensitiveContains(trimmed)
        }
    }
}
