import AppKit

/// Optional menu bar status item while Keystroke Overlay is enabled.
@MainActor
final class KeystrokeOverlayMenuBarController: NSObject, NSMenuDelegate {
    private unowned let coordinator: KeystrokeOverlayCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()

    init(coordinator: KeystrokeOverlayCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "KeystrokeOverlay"
        menu.delegate = self
        if let button = status.button {
            button.target = self
            button.action = #selector(handleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        update(isCasting: coordinator.isCasting, captureMode: coordinator.captureMode)
    }

    func update(isCasting: Bool, captureMode: KeystrokeCaptureMode) {
        guard let button = status.button else { return }
        if isCasting {
            button.image = Self.makeActiveImage()
            button.toolTip = String(
                localized: "Keystroke Overlay Casting (\(captureMode.title)) — Right-click to stop")
        } else {
            let image = NSImage(
                systemSymbolName: "keyboard",
                accessibilityDescription: String(localized: "Keystroke Overlay"))
            image?.isTemplate = true
            button.image = image
            button.toolTip = String(
                localized: "Keystroke Overlay Standby — Right-click to start casting")
        }
    }

    func remove() {
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary =
            event?.type == .rightMouseUp
            || !(event?.modifierFlags.isDisjoint(with: [.control, .option]) ?? true)
        if isSecondary {
            coordinator.toggleCasting()
            return
        }
        status.menu = menu
        sender.performClick(nil)
        status.menu = nil
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let statusTitle =
            coordinator.isCasting
            ? String(localized: "Casting Active")
            : String(localized: "Keystroke Overlay Standby")
        let header = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        menu.addItem(.separator())

        let toggleTitle =
            coordinator.isCasting
            ? String(localized: "Stop Casting")
            : String(localized: "Start Casting")
        let toggleItem = makeItem(toggleTitle, action: #selector(toggleCasting))
        toggleItem.image = NSImage(
            systemSymbolName: coordinator.isCasting ? "stop.circle.fill" : "record.circle",
            accessibilityDescription: nil)
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        let shortcutsItem = makeItem(
            KeystrokeCaptureMode.shortcutsOnly.title, action: #selector(selectShortcutsOnly))
        shortcutsItem.state = coordinator.captureMode == .shortcutsOnly ? .on : .off
        menu.addItem(shortcutsItem)

        let allKeysItem = makeItem(
            KeystrokeCaptureMode.allKeystrokes.title, action: #selector(selectAllKeystrokes))
        allKeysItem.state = coordinator.captureMode == .allKeystrokes ? .on : .off
        menu.addItem(allKeysItem)

        let mouseItem = makeItem(
            String(localized: "Show Mouse Clicks"), action: #selector(toggleMouseClicks))
        mouseItem.state = coordinator.showsMouseClicks ? .on : .off
        menu.addItem(mouseItem)

        menu.addItem(.separator())

        menu.addItem(
            makeItem(
                String(localized: "Keystroke Overlay Settings…"), action: #selector(openSettings)))
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleCasting() {
        coordinator.toggleCasting()
    }

    @objc private func selectShortcutsOnly() {
        coordinator.setCaptureMode(.shortcutsOnly)
    }

    @objc private func selectAllKeystrokes() {
        coordinator.setCaptureMode(.allKeystrokes)
    }

    @objc private func toggleMouseClicks() {
        coordinator.toggleMouseClicks()
    }

    @objc private func openSettings() {
        coordinator.openSettings()
    }

    /// Renders a keyboard glyph with a crisp red recording dot so live casting is unmistakable.
    private static func makeActiveImage() -> NSImage? {
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            if let symbol = NSImage(
                systemSymbolName: "keyboard.fill",
                accessibilityDescription: String(localized: "Keystroke Overlay Casting"))
            {
                let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                    .applying(.init(paletteColors: [.labelColor]))
                let configured = symbol.withSymbolConfiguration(config) ?? symbol
                let symbolSize = configured.size
                let rect = NSRect(
                    x: 1,
                    y: round((size.height - symbolSize.height) / 2),
                    width: symbolSize.width,
                    height: symbolSize.height)
                configured.draw(in: rect)
            }

            let dotRect = NSRect(x: size.width - 6, y: size.height - 7, width: 5.5, height: 5.5)
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
