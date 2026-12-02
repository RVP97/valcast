import AppKit

/// The menu-bar cup shown while Keep Awake holds its assertion; its menu states how long.
@MainActor
final class KeepAwakeMenuBarController: NSObject {
    private unowned let coordinator: KeepAwakeCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let statusItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    init(coordinator: KeepAwakeCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "KeepAwake"
        statusItem.isEnabled = false
        menu.addItem(statusItem)
        menu.addItem(.separator())
        let turnOff = NSMenuItem(
            title: String(localized: "Turn Off Keep Awake"), action: #selector(turnOff),
            keyEquivalent: "")
        turnOff.target = self
        menu.addItem(turnOff)
        status.menu = menu
        status.button?.image = NSImage(
            systemSymbolName: CommandID.toggleKeepAwake.sfSymbol,
            accessibilityDescription: String(localized: "Keep Awake"))
    }

    func update(status line: String) {
        statusItem.title = line
        status.button?.toolTip = line
    }

    func remove() {
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    @objc private func turnOff() {
        coordinator.turnOff()
    }
}
