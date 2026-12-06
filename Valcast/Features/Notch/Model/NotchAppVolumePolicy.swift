import Foundation

/// One Core Audio process object as the HAL reports it; `objectID` is its `AudioObjectID`.
struct NotchAudioProcess: Equatable, Hashable, Sendable {
    let objectID: UInt32
    let pid: Int32
    let bundleID: String
    let isRunningOutput: Bool
}

/// An app producing audio right now, with every process of its that is playing.
struct NotchAudioApp: Equatable, Identifiable, Sendable {
    let bundleID: String
    let name: String
    let processObjectIDs: [UInt32]

    var id: String { bundleID }
}

/// One tap the mixer should hold: an app's playing processes, how to treat them, and where to play.
struct NotchAudioTapPlan: Equatable, Sendable {
    let bundleID: String
    let processObjectIDs: [UInt32]
    let isMuted: Bool
    let gain: Double
    let outputDeviceUID: String

    /// Anything here changing means a new tap; a gain change alone is applied live.
    func needsRebuild(from other: NotchAudioTapPlan) -> Bool {
        processObjectIDs != other.processObjectIDs || isMuted != other.isMuted
            || outputDeviceUID != other.outputDeviceUID
    }
}

/// Pure decisions for the per-app mixer: who owns a process, and which taps should exist.
enum NotchAppVolumePolicy {
    /// WebKit renders Safari's media in shared helpers whose bundle IDs never name Safari.
    static let webKitPrefix = "com.apple.WebKit."
    static let safariBundleID = "com.apple.Safari"

    /// The running app a process plays for: itself, or the app whose bundle ID prefixes its own.
    static func owner(ofProcessBundleID bundleID: String, runningApps: Set<String>) -> String? {
        if runningApps.contains(bundleID) { return bundleID }
        var best: String?
        for app in runningApps where bundleID.hasPrefix(app + ".") {
            if app.count > (best?.count ?? 0) { best = app }
        }
        if let best { return best }
        if bundleID.hasPrefix(webKitPrefix), runningApps.contains(safariBundleID) {
            return safariBundleID
        }
        return nil
    }

    /// Groups playing processes by owning app, skipping Valcast and anything no running app owns.
    static func apps(
        processes: [NotchAudioProcess],
        runningApps: [String: String],
        ownBundleID: String
    ) -> [NotchAudioApp] {
        let appIDs = Set(runningApps.keys)
        var grouped: [String: [UInt32]] = [:]
        for process in processes where process.isRunningOutput && !process.bundleID.isEmpty {
            guard let owner = owner(ofProcessBundleID: process.bundleID, runningApps: appIDs),
                owner != ownBundleID
            else { continue }
            grouped[owner, default: []].append(process.objectID)
        }
        return grouped.map { bundleID, objectIDs in
            NotchAudioApp(
                bundleID: bundleID,
                name: runningApps[bundleID] ?? bundleID,
                processObjectIDs: objectIDs.sorted())
        }
        .sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.bundleID < $1.bundleID : order == .orderedAscending
        }
    }

    /// Taps only for playing apps away from neutral; `suspended` apps wait for their next play.
    static func plans(
        apps: [NotchAudioApp],
        levels: [String: NotchAppVolumeLevel],
        outputDeviceUID: String?,
        suspended: Set<String>
    ) -> [NotchAudioTapPlan] {
        guard let outputDeviceUID, !outputDeviceUID.isEmpty else { return [] }
        return apps.compactMap { app in
            guard let level = levels[app.bundleID], !suspended.contains(app.bundleID) else {
                return nil
            }
            switch level.route {
            case .passthrough:
                return nil
            case .mute:
                return NotchAudioTapPlan(
                    bundleID: app.bundleID, processObjectIDs: app.processObjectIDs,
                    isMuted: true, gain: 0, outputDeviceUID: outputDeviceUID)
            case .gain(let gain):
                return NotchAudioTapPlan(
                    bundleID: app.bundleID, processObjectIDs: app.processObjectIDs,
                    isMuted: false, gain: gain, outputDeviceUID: outputDeviceUID)
            }
        }
    }

    /// Process discovery runs only while someone looks at the page or a level needs re-applying.
    static func needsMonitoring(isEnabled: Bool, isPageVisible: Bool, hasOverrides: Bool) -> Bool {
        isEnabled && (isPageVisible || hasOverrides)
    }
}
