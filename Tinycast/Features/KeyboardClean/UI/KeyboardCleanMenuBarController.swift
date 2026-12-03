import AppKit

/// Optional menu bar item for quick keyboard cleaning lock access and live lock countdown.
@MainActor
final class KeyboardCleanMenuBarController: NSObject, NSMenuDelegate {
    private static let idleSymbol = "keyboard"
    private static let lockedSymbol = "lock.fill"
    private static let countdownFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize(for: .regular), weight: .regular)

    private unowned let coordinator: KeyboardCleanCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()

    init(coordinator: KeyboardCleanCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "KeyboardClean"
        menu.delegate = self
        status.menu = menu
        if let button = status.button {
            button.imagePosition = .imageLeading
        }
        update(isLocked: false, countdown: nil, lockPointer: false)
    }

    func update(isLocked: Bool, countdown: String?, lockPointer: Bool) {
        guard let button = status.button else { return }
        let symbol = isLocked ? Self.lockedSymbol : Self.idleSymbol
        let image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: String(localized: "Keyboard Clean")
        )
        image?.isTemplate = true
        button.image = image
        if isLocked, let countdown {
            status.length = NSStatusItem.variableLength
            button.attributedTitle = NSAttributedString(
                string: " " + countdown,
                attributes: [.font: Self.countdownFont]
            )
        } else {
            status.length = NSStatusItem.squareLength
            button.title = ""
        }
        if isLocked {
            button.toolTip =
                lockPointer
                ? String(localized: "Keyboard & Trackpad Locked")
                : String(localized: "Keyboard Locked")
        } else {
            button.toolTip = String(localized: "Keyboard Clean")
        }
    }

    func remove() {
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if coordinator.isLocked {
            let statusItem = NSMenuItem(
                title: coordinator.snapshot.lockPointer
                    ? String(localized: "Keyboard & Trackpad Locked")
                    : String(localized: "Keyboard Locked"),
                action: nil,
                keyEquivalent: ""
            )
            statusItem.isEnabled = false
            menu.addItem(statusItem)
            menu.addItem(.separator())
            menu.addItem(makeItem(String(localized: "Unlock Keyboard"), action: #selector(unlock)))
            if coordinator.snapshot.deadline != nil {
                menu.addItem(
                    makeItem(String(localized: "Extend +30 Seconds"), action: #selector(extend)))
            }
        } else {
            menu.addItem(
                makeItem(String(localized: "Clean Keyboard"), action: #selector(lockKeyboard)))
            menu.addItem(
                makeItem(
                    String(localized: "Clean Keyboard & Trackpad"),
                    action: #selector(lockKeyboardAndTrackpad)
                )
            )
        }

        menu.addItem(.separator())
        menu.addItem(
            makeItem(String(localized: "Keyboard Clean Settings…"), action: #selector(openSettings)))
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func lockKeyboard() {
        coordinator.startCleaning(lockPointer: false)
    }

    @objc private func lockKeyboardAndTrackpad() {
        coordinator.startCleaning(lockPointer: true)
    }

    @objc private func unlock() {
        coordinator.unlock(reason: .button)
    }

    @objc private func extend() {
        coordinator.extend()
    }

    @objc private func openSettings() {
        coordinator.openSettings()
    }
}
