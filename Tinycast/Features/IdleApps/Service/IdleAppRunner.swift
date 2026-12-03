import AppKit

/// Performs graceful hide, graceful quit (never force-kill), and app reopen operations.
@MainActor
enum IdleAppRunner {
    enum Outcome: Equatable {
        case hidden(appName: String)
        case quitRequested(record: IdleAppReopenRecord)
        case terminationRefused
        case notRunning
        case alreadyHidden
        case frontmost
    }

    static func perform(_ action: IdleAppAction, bundleID: String, now: Date = .now) -> Outcome {
        guard bundleID != Bundle.main.bundleIdentifier else { return .frontmost }
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { !$0.isTerminated }
        guard !instances.isEmpty else { return .notRunning }

        // Double-check live frontmost state right before acting.
        if instances.contains(where: \.isActive)
            || NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
        {
            return .frontmost
        }

        let appName = instances.first?.localizedName ?? bundleID

        switch action {
        case .hide:
            let visible = instances.filter { !$0.isHidden }
            guard !visible.isEmpty else { return .alreadyHidden }
            var hidAny = false
            for app in visible where app.hide() {
                hidAny = true
            }
            return hidAny ? .hidden(appName: appName) : .alreadyHidden

        case .quit:
            let bundlePath = instances.first?.bundleURL?.path
            var accepted = false
            // Graceful ⌘Q only so apps with unsaved documents can prompt or cancel cleanly.
            for app in instances where app.terminate() {
                accepted = true
            }
            guard accepted else { return .terminationRefused }
            let record = IdleAppReopenRecord(
                bundleID: bundleID,
                appName: appName,
                bundlePath: bundlePath,
                quitAt: now)
            return .quitRequested(record: record)
        }
    }

    @discardableResult
    static func reopen(_ record: IdleAppReopenRecord) async -> Bool {
        let appURL: URL?
        if let path = record.bundlePath, FileManager.default.fileExists(atPath: path) {
            appURL = URL(fileURLWithPath: path)
        } else {
            appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.bundleID)
        }
        guard let appURL else { return false }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func activateOrLaunch(bundleID: String) async -> Bool {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated })
        {
            running.unhide()
            return running.activate()
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return false
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
            return true
        } catch {
            return false
        }
    }
}
