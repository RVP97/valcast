import AppKit
import CoreServices
import Foundation

/// Owns FSEvents streams, per-folder debounce, hourly timer, and wake hook; zero cost when stopped.
@MainActor
final class FolderRulesMonitor {
    private static let debounceNanoseconds: UInt64 = 1_200_000_000
    private static let fastPeriodicIntervalSeconds: UInt64 = 60
    private static let hourlyPeriodicIntervalSeconds: UInt64 = 3_600

    private let queue = DispatchQueue(label: "com.rovapin.valcast.folder-rules", qos: .utility)
    private var watcher: FileSystemWatcher?
    private var watchedFolders: [WatchedFolder] = []
    private var debounceTasks: [UUID: Task<Void, Never>] = [:]
    private var periodicTask: Task<Void, Never>?
    private var wakeObserver: NotificationToken?

    var onFolderDirty: ((UUID) -> Void)?
    var onPeriodicTick: (() -> Void)?

    var isRunning: Bool { watcher != nil || periodicTask != nil }

    /// Starts watching active folders and schedules periodic ticks; stops everything if nothing active.
    func configure(folders: [WatchedFolder], trashEnabled: Bool) {
        stop()
        let active = folders.filter {
            $0.isEnabled && !$0.isPaused && FileManager.default.fileExists(atPath: $0.expandedPath)
        }
        guard !active.isEmpty || trashEnabled else { return }

        watchedFolders = active
        if !active.isEmpty {
            let paths = active.map(\.expandedPath)
            watcher = FileSystemWatcher(
                paths: paths,
                since: FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                queue: queue
            ) { [weak self] events in
                let eventPaths = events.map(\.path)
                Task { @MainActor [weak self] in
                    self?.handleEventPaths(eventPaths)
                }
            }
        }

        let needsFastCadence = active.contains { folder in
            folder.rules.contains { rule in
                rule.isEnabled && (rule.delaySeconds > 0 && rule.delaySeconds <= 3_600)
                    || Self.hasSubHourCondition(rule.conditionGroup)
            }
        }
        let interval = needsFastCadence
            ? Self.fastPeriodicIntervalSeconds : Self.hourlyPeriodicIntervalSeconds
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { break }
                self?.onPeriodicTick?()
            }
        }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        wakeObserver = NotificationToken(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.onPeriodicTick?()
                }
            },
            center: workspaceCenter)
    }

    /// Complete teardown: stops FSEvents stream, cancels every task, releases wake observer.
    func stop() {
        watcher = nil
        watchedFolders = []
        for task in debounceTasks.values { task.cancel() }
        debounceTasks.removeAll()
        periodicTask?.cancel()
        periodicTask = nil
        wakeObserver = nil
    }

    private func handleEventPaths(_ paths: [String]) {
        var affected = Set<UUID>()
        for rawPath in paths {
            let normalized = URL(filePath: rawPath).standardizedFileURL.path
            for folder in watchedFolders {
                let root = folder.url.standardizedFileURL.path
                if normalized == root || normalized.hasPrefix(root + "/") {
                    affected.insert(folder.id)
                }
            }
        }
        for folderID in affected {
            scheduleDebouncedRun(for: folderID)
        }
    }

    private func scheduleDebouncedRun(for folderID: UUID) {
        debounceTasks[folderID]?.cancel()
        debounceTasks[folderID] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            guard !Task.isCancelled else { return }
            self?.debounceTasks[folderID] = nil
            self?.onFolderDirty?(folderID)
        }
    }

    func scheduleStabilityRetry(for folderID: UUID) {
        debounceTasks[folderID]?.cancel()
        debounceTasks[folderID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.debounceTasks[folderID] = nil
            self?.onFolderDirty?(folderID)
        }
    }

    private static func hasSubHourCondition(_ group: RuleConditionGroup) -> Bool {
        for item in group.items {
            switch item {
            case .condition(let c):
                if [.dateAdded, .dateCreated, .dateModified, .dateLastOpened].contains(c.attribute), (c.dateUnit == .minutes || c.dateUnit == .hours) {
                    return true
                }
            case .group(let sub):
                if hasSubHourCondition(sub) { return true }
            }
        }
        return false
    }
}
