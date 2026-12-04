import AppKit

/// Watches NSWorkspace app lifecycle and frontmost switches only while a rule or session needs them.
@MainActor
final class KeepAwakeAppMonitor {
    struct RunningApp {
        let bundleID: String
        let name: String
        let icon: NSImage
    }

    private var launchToken: NotificationToken?
    private var terminateToken: NotificationToken?
    private var activateToken: NotificationToken?
    private var onChange: (() -> Void)?

    var isRunning: Bool { launchToken != nil }

    func start(trackFrontmost: Bool, onChange: @escaping () -> Void) {
        self.onChange = onChange
        let center = NSWorkspace.shared.notificationCenter
        if launchToken == nil {
            launchToken = NotificationToken(
                center.addObserver(
                    forName: NSWorkspace.didLaunchApplicationNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in self?.onChange?() }
                },
                center: center)
            terminateToken = NotificationToken(
                center.addObserver(
                    forName: NSWorkspace.didTerminateApplicationNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in self?.onChange?() }
                },
                center: center)
        }
        if trackFrontmost, activateToken == nil {
            activateToken = NotificationToken(
                center.addObserver(
                    forName: NSWorkspace.didActivateApplicationNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in self?.onChange?() }
                },
                center: center)
        } else if !trackFrontmost {
            activateToken = nil
        }
    }

    func stop() {
        launchToken = nil
        terminateToken = nil
        activateToken = nil
        onChange = nil
    }

    static func runningBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    static func frontmostBundleID() -> String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    static func runningRegularApps() -> [RunningApp] {
        let ownID = Bundle.main.bundleIdentifier
        var seen: Set<String> = []
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> RunningApp? in
                guard let bundleID = app.bundleIdentifier, bundleID != ownID,
                    seen.insert(bundleID).inserted
                else { return nil }
                let name = app.localizedName ?? bundleID
                let icon = app.icon ?? NSWorkspace.shared.icon(for: .application)
                return RunningApp(bundleID: bundleID, name: name, icon: icon)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
