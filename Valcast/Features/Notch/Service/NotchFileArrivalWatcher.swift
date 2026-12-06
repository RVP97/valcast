import CoreServices
import Foundation

/// Watches Downloads and the screenshot folder with FSEvents and reports files once they settle.
@MainActor
final class NotchFileArrivalWatcher {
    struct Folder: Equatable {
        let url: URL
        var kinds: Set<NotchFileArrivalKind>
    }

    var onArrival: ((NotchFileArrival) -> Void)?

    private static let debounce: Duration = .milliseconds(300)
    private let queue = DispatchQueue(label: "com.rovapin.valcast.notch-arrivals", qos: .utility)
    private var folders: [Folder] = []
    private var watcher: FileSystemWatcher?
    private var settlers: [URL: NotchFileSettler] = [:]
    private var scanTasks: [URL: Task<Void, Never>] = [:]
    private var generation = 0

    /// Rebuilds only when the folder set changes, so a settings pass never resets a baseline.
    func configure(_ next: [Folder]) {
        guard next != folders else { return }
        stop()
        guard !next.isEmpty else { return }
        folders = next
        generation += 1
        let expected = generation
        watcher = FileSystemWatcher(
            paths: next.map(\.url.path),
            since: FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            queue: queue
        ) { [weak self] events in
            let paths = events.map(\.path)
            Task { @MainActor [weak self] in self?.handle(paths, generation: expected) }
        }
        for folder in next {
            scanTasks[folder.url] = Task { [weak self] in
                let baseline = await Self.list(folder.url)
                guard !Task.isCancelled, let self, self.generation == expected else { return }
                self.settlers[folder.url] = NotchFileSettler(baseline: baseline)
                self.scanTasks[folder.url] = nil
            }
        }
    }

    func stop() {
        generation += 1
        watcher = nil
        for task in scanTasks.values { task.cancel() }
        scanTasks = [:]
        settlers = [:]
        folders = []
    }

    private func handle(_ paths: [String], generation expected: Int) {
        guard generation == expected else { return }
        let paths = paths.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
        for folder in folders {
            let root = folder.url.path
            if paths.contains(where: { $0 == root || $0.hasPrefix(root + "/") || root.hasPrefix($0) }) {
                scheduleScan(folder, after: Self.debounce)
            }
        }
    }

    private func scheduleScan(_ folder: Folder, after delay: Duration) {
        guard settlers[folder.url] != nil else { return }
        scanTasks[folder.url]?.cancel()
        let expected = generation
        scanTasks[folder.url] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let entries = await Self.list(folder.url)
            guard !Task.isCancelled, let self, self.generation == expected else { return }
            self.scanTasks[folder.url] = nil
            self.apply(entries, in: folder, generation: expected)
        }
    }

    private func apply(_ entries: [NotchFolderEntry], in folder: Folder, generation expected: Int) {
        guard var settler = settlers[folder.url] else { return }
        let now = Date()
        let settled = settler.observe(entries, now: now)
        settlers[folder.url] = settler
        if let next = settler.nextCheck() {
            scheduleScan(folder, after: .seconds(max(0.1, next.timeIntervalSince(now))))
        }
        guard !settled.isEmpty else { return }
        let urls = settled.map { folder.url.appending(path: $0.name) }
        Task { [weak self] in
            let screenshots = await Self.screenCaptures(urls)
            guard let self, self.generation == expected else { return }
            for url in urls {
                let kind: NotchFileArrivalKind? =
                    screenshots.contains(url) && folder.kinds.contains(.screenshot)
                    ? .screenshot
                    : folder.kinds.contains(.download) ? .download : nil
                if let kind { self.onArrival?(NotchFileArrival(url: url, kind: kind)) }
            }
        }
    }

    @concurrent
    private static func list(_ folder: URL) async -> [NotchFolderEntry] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        let urls =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: keys, options: [])) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return NotchFolderEntry(
                name: url.lastPathComponent,
                size: values.isDirectory == true ? nil : Int64(values.fileSize ?? 0),
                modified: values.contentModificationDate ?? .distantPast)
        }
    }

    /// `screencapture` tags its files with this Spotlight attribute; Valcast reports its own saves.
    @concurrent
    private static func screenCaptures(_ urls: [URL]) async -> Set<URL> {
        Set(urls.filter { url in
            getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
        })
    }
}
