import AppKit

/// Keyed by window identity, not a count: a repeated open or close can't strand the Dock icon.
@MainActor
final class ActivationPolicy {
    private var openWindows: Set<ObjectIdentifier> = []

    var allowsDockIcon = false {
        didSet { apply() }
    }

    var hasOpenWindows: Bool { !openWindows.isEmpty }

    /// Before the window exists: one built first joins a fullscreen Space its menus never reach.
    func windowWillOpen() {
        guard allowsDockIcon else { return }
        NSApp.setActivationPolicy(.regular)
    }

    func windowDidOpen(_ window: NSWindow) {
        openWindows.insert(ObjectIdentifier(window))
        apply()
    }

    func windowDidClose(_ window: NSWindow) {
        openWindows.remove(ObjectIdentifier(window))
        apply()
    }

    /// Each close reports back through `windowDidClose`, which drops the Dock icon after the last.
    func closeAll() {
        for window in NSApp.windows where openWindows.contains(ObjectIdentifier(window)) {
            window.close()
        }
    }

    private func apply() {
        let policy: NSApplication.ActivationPolicy =
            allowsDockIcon && !openWindows.isEmpty ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }
}
