import Darwin
import Foundation

/// Watches `~/Downloads` for in-progress downloads only while a "While Downloading" session runs.
@MainActor
final class KeepAwakeDownloadMonitor {
    private static let recheckInterval: Duration = .seconds(5)

    private var source: DispatchSourceFileSystemObject?
    private var recheckTask: Task<Void, Never>?
    private var tracker = KeepAwakeDownloadTracker()
    private var onComplete: (() -> Void)?
    private var checkToken: UInt64 = 0

    var isRunning: Bool { source != nil || recheckTask != nil }

    isolated deinit {
        stop()
    }

    func start(onComplete: @escaping () -> Void) {
        stop()
        self.onComplete = onComplete
        tracker = KeepAwakeDownloadTracker()
        checkToken &+= 1
        attachDirectorySource()
        evaluateNow()
        recheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.recheckInterval)
                guard !Task.isCancelled, let self else { return }
                self.evaluateNow()
            }
        }
    }

    func stop() {
        checkToken &+= 1
        recheckTask?.cancel()
        recheckTask = nil
        source?.cancel()
        source = nil
        onComplete = nil
    }

    private func attachDirectorySource() {
        let downloads = Self.downloadsDirectory
        let fd = open(downloads.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let monitor = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: DispatchQueue.global(qos: .utility))
        monitor.setEventHandler { [weak self] in
            Task { @MainActor in self?.evaluateNow() }
        }
        monitor.setCancelHandler {
            close(fd)
        }
        monitor.resume()
        source = monitor
    }

    private func evaluateNow() {
        let token = checkToken
        let directory = Self.downloadsDirectory
        Task { [weak self] in
            let active = await Self.scanDownloads(in: directory)
            guard let self, self.checkToken == token else { return }
            if self.tracker.update(hasActiveDownloads: active, now: .now) {
                let complete = self.onComplete
                self.stop()
                complete?()
            }
        }
    }

    @concurrent
    private static func scanDownloads(in directory: URL) async -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return false }
        return KeepAwakeDownloadTracker.hasInProgressDownloads(in: names)
    }

    private static var downloadsDirectory: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }
}
