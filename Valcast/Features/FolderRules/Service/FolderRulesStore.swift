import Foundation
import OSLog

/// Persists watched folders, rules, hygiene settings, and the bounded activity log.
@MainActor
@Observable
final class FolderRulesStore {
    private static let logger = Logger(subsystem: "com.rovapin.valcast", category: "FolderRules")

    private(set) var library = FolderRulesLibrary()
    private(set) var activity = FolderRuleActivityLog()
    /// Bumped on every persisted edit so `SharedStateMirror` syncs across processes.
    private(set) var rulesRevision = 0
    private(set) var activityRevision = 0

    @ObservationIgnored private let rulesURL: URL
    @ObservationIgnored private let activityURL: URL
    @ObservationIgnored private var hasLoadedActivity = false

    init(
        rulesURL: URL = AppPaths.applicationSupport().appending(path: "folder-rules.json"),
        activityURL: URL = AppPaths.applicationSupport().appending(path: "folder-rules-activity.json")
    ) {
        self.rulesURL = rulesURL
        self.activityURL = activityURL
    }

    func loadRules() {
        guard FileManager.default.fileExists(atPath: rulesURL.path) else {
            if library != FolderRulesLibrary() { library = FolderRulesLibrary() }
            return
        }
        do {
            let data = try Data(contentsOf: rulesURL)
            let decoded = try Self.decoder.decode(FolderRulesLibrary.self, from: data)
            if library != decoded { library = decoded }
        } catch {
            Self.logger.error("Failed to load folder rules: \(error.localizedDescription)")
        }
    }

    /// Activity stays unloaded while the feature is disabled to avoid needless startup memory.
    func loadActivityIfNeeded() {
        guard !hasLoadedActivity else { return }
        reloadActivity()
    }

    func reloadActivity() {
        hasLoadedActivity = true
        guard FileManager.default.fileExists(atPath: activityURL.path) else {
            if !activity.entries.isEmpty { activity = FolderRuleActivityLog() }
            return
        }
        do {
            let data = try Data(contentsOf: activityURL)
            let decoded = try Self.decoder.decode(FolderRuleActivityLog.self, from: data)
            if activity != decoded { activity = decoded }
        } catch {
            Self.logger.error("Failed to load folder rules activity: \(error.localizedDescription)")
        }
    }

    /// Drops the in-memory activity cache when the feature is switched off.
    func releaseActivityCache() {
        hasLoadedActivity = false
        if !activity.entries.isEmpty { activity = FolderRuleActivityLog() }
    }

    func updateLibrary(_ mutate: (inout FolderRulesLibrary) -> Void) {
        var copy = library
        mutate(&copy)
        guard copy != library else { return }
        library = copy
        saveRules()
        rulesRevision += 1
    }

    func addFolder(_ folder: WatchedFolder) {
        updateLibrary { $0.folders.append(folder) }
    }

    func updateFolder(_ folder: WatchedFolder) {
        updateLibrary { library in
            guard let index = library.folders.firstIndex(where: { $0.id == folder.id }) else { return }
            library.folders[index] = folder
        }
    }

    func removeFolder(id: UUID) {
        updateLibrary { $0.folders.removeAll { $0.id == id } }
    }

    func folder(id: UUID) -> WatchedFolder? {
        library.folders.first { $0.id == id }
    }

    func recordActivity(_ entries: [FolderRuleActivityEntry]) {
        guard !entries.isEmpty else { return }
        loadActivityIfNeeded()
        activity.append(contentsOf: entries)
        saveActivity()
        activityRevision += 1
    }

    func markActivityUndone(id: UUID) {
        loadActivityIfNeeded()
        activity.markUndone(id: id)
        saveActivity()
        activityRevision += 1
    }

    func clearActivity() {
        hasLoadedActivity = true
        guard !activity.entries.isEmpty else { return }
        activity.clear()
        saveActivity()
        activityRevision += 1
    }

    private func saveRules() {
        do {
            let data = try Self.encoder.encode(library)
            try data.write(to: rulesURL, options: .atomic)
        } catch {
            Self.logger.error("Failed to save folder rules: \(error.localizedDescription)")
        }
    }

    private func saveActivity() {
        do {
            let data = try Self.encoder.encode(activity)
            try data.write(to: activityURL, options: .atomic)
        } catch {
            Self.logger.error("Failed to save folder rules activity: \(error.localizedDescription)")
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
