import Foundation

/// Each app's mixer level by bundle ID, so a level set once re-applies whenever that app plays.
@MainActor
@Observable
final class NotchAppVolumeStore {
    private(set) var levels: [String: NotchAppVolumeLevel]

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(
        fileURL: URL = AppPaths.applicationSupport().appendingPathComponent("notch-app-volumes.json")
    ) {
        self.fileURL = fileURL
        levels = (try? Data(contentsOf: fileURL)).map(NotchAppVolumeFile.decode) ?? [:]
    }

    isolated deinit {
        flush()
    }

    var hasOverrides: Bool { !levels.isEmpty }

    func level(for bundleID: String) -> NotchAppVolumeLevel {
        levels[bundleID] ?? .neutral
    }

    func set(_ level: NotchAppVolumeLevel, for bundleID: String) {
        guard NotchAppVolumeFile.isValidBundleID(bundleID), level != self.level(for: bundleID) else {
            return
        }
        levels[bundleID] = level.isNeutral ? nil : level
        scheduleSave()
    }

    func resetAll() {
        guard !levels.isEmpty else { return }
        levels = [:]
        scheduleSave()
    }

    /// Writes now rather than after the slider-drag debounce, as on quit.
    func flush() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        write()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.saveTask = nil
            self.write()
        }
    }

    private func write() {
        guard let data = NotchAppVolumeFile.encode(levels) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
