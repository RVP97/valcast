import AppKit
import Darwin

/// Re-reads T3 Code's database while T3 Code runs, folding a burst of its writes into one read.
@MainActor
final class T3CodeMonitor {
    private let home: URL
    private let folder: URL
    private let onRead: (T3CodeReading) -> Void
    private var launchToken: NotificationToken?
    private var terminateToken: NotificationToken?
    private var folderSource: DispatchSourceFileSystemObject?
    private var fileSources: [DispatchSourceFileSystemObject] = []
    private var readTask: Task<Void, Never>?
    private var needsRead = false
    private var isWatching = false

    /// A streaming agent writes many times a second; one read per window keeps up without churn.
    static let coalescingWindow = Duration.milliseconds(250)

    init(home: URL, onRead: @escaping (T3CodeReading) -> Void) {
        self.home = home
        self.folder = T3CodeThreadEngine.dataFolder(home: home)
        self.onRead = onRead
    }

    isolated deinit {
        stopWatching()
    }

    static var isT3CodeRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: T3CodeThreadEngine.bundleIdentifier)
            .contains { !$0.isTerminated }
    }

    func start() {
        guard launchToken == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        launchToken = observe(NSWorkspace.didLaunchApplicationNotification, on: center)
        terminateToken = observe(NSWorkspace.didTerminateApplicationNotification, on: center)
        appsDidChange()
    }

    func stop() {
        launchToken = nil
        terminateToken = nil
        stopWatching()
    }

    /// One read, off-main; the cutoff keeps finished turns only as long as the board shows them.
    @concurrent
    static func read(home: URL, now: Date) async -> T3CodeReading {
        let cutoff = now.addingTimeInterval(-AgentSessionBoard.doneLifetime)
        let folder = T3CodeThreadEngine.dataFolder(home: home)
        guard let snapshot = T3CodeDatabaseReader.read(folder: folder, since: cutoff) else { return .unreadable }
        return .snapshot(snapshot)
    }

    private func observe(_ name: Notification.Name, on center: NotificationCenter) -> NotificationToken {
        NotificationToken(
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == T3CodeThreadEngine.bundleIdentifier else { return }
                Task { @MainActor in self?.appsDidChange() }
            },
            center: center)
    }

    private func appsDidChange() {
        guard Self.isT3CodeRunning else {
            stopWatching()
            onRead(.notRunning)
            return
        }
        guard !isWatching else { return }
        isWatching = true
        folderSource = source(watching: folder, events: [.write, .delete, .rename, .revoke])
        armFiles()
        scheduleRead()
    }

    /// Reopened on every folder change: a checkpoint can delete and recreate the WAL file.
    private func armFiles() {
        for source in fileSources { source.cancel() }
        let database = folder.appending(path: T3CodeThreadEngine.databaseName)
        let wal = folder.appending(path: T3CodeThreadEngine.databaseName + "-wal")
        fileSources = [database, wal].compactMap {
            source(watching: $0, events: [.write, .extend, .delete, .rename, .revoke])
        }
    }

    private func source(
        watching url: URL, events: DispatchSource.FileSystemEvent
    ) -> DispatchSourceFileSystemObject? {
        let descriptor = Darwin.open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let isFolder = url == folder
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: events, queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.sourceDidFire(isFolder: isFolder) }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        return source
    }

    private func sourceDidFire(isFolder: Bool) {
        guard isWatching else { return }
        if isFolder { armFiles() }
        scheduleRead()
    }

    private func scheduleRead() {
        needsRead = true
        guard readTask == nil else { return }
        let home = home
        readTask = Task { [weak self] in
            while true {
                try? await Task.sleep(for: Self.coalescingWindow)
                guard !Task.isCancelled, let self, self.needsRead else { break }
                self.needsRead = false
                let reading = await Self.read(home: home, now: .now)
                guard !Task.isCancelled, self.isWatching else { return }
                self.onRead(reading)
            }
            if !Task.isCancelled { self?.readTask = nil }
        }
    }

    private func stopWatching() {
        isWatching = false
        needsRead = false
        readTask?.cancel()
        readTask = nil
        folderSource?.cancel()
        folderSource = nil
        for source in fileSources { source.cancel() }
        fileSources = []
    }
}
