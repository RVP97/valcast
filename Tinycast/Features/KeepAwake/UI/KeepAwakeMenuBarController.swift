import AppKit

/// The persistent or active-only menu-bar cup with optional countdown and dynamic NSMenu.
@MainActor
final class KeepAwakeMenuBarController: NSObject, NSMenuDelegate {
    private static let inactiveSymbol = "cup.and.saucer"
    private static let activeSymbol = "cup.and.heat.waves.fill"
    private static let countdownFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize(for: .regular), weight: .regular)

    private unowned let coordinator: KeepAwakeCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var runningAppsByTag: [Int: (bundleID: String, name: String)] = [:]
    private var shownActive: Bool?
    private var shownTitle: String?? = .none

    init(coordinator: KeepAwakeCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "KeepAwake"
        menu.delegate = self
        if let button = status.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(handleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        update(isActive: false, status: String(localized: "Keep Awake Off"), countdown: nil, closedLid: false)
    }

    func update(isActive: Bool, status line: String, countdown: String?, closedLid: Bool) {
        guard let button = status.button else { return }
        // The countdown ticks through here; only a real change may touch the button.
        if shownActive != isActive {
            shownActive = isActive
            let image = NSImage(
                systemSymbolName: isActive ? Self.activeSymbol : Self.inactiveSymbol,
                accessibilityDescription: String(localized: "Keep Awake"))
            image?.isTemplate = true
            button.image = image
        }
        let title = isActive ? countdown.map { " " + $0 } : nil
        if shownTitle != title {
            shownTitle = title
            if let title {
                status.length = NSStatusItem.variableLength
                button.attributedTitle = NSAttributedString(
                    string: title, attributes: [.font: Self.countdownFont])
            } else {
                status.length = NSStatusItem.squareLength
                button.title = ""
            }
        }
        button.toolTip =
            closedLid
            ? "\(line) — \(String(localized: "Closed-Lid Mode Active"))"
            : line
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
        let shouldOpenMenu: Bool
        switch coordinator.clickAction {
        case .toggle: shouldOpenMenu = isSecondary
        case .menu: shouldOpenMenu = !isSecondary
        }
        guard shouldOpenMenu else {
            coordinator.toggle()
            return
        }
        coordinator.refreshClosedLidState()
        // Attached only for this click so plain toggle clicks don't trigger a menu open.
        status.menu = menu
        sender.performClick(nil)
        status.menu = nil
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        runningAppsByTag.removeAll()

        let header = NSMenuItem(title: coordinator.statusLine, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if coordinator.isClosedLidActive {
            let lidNote = NSMenuItem(
                title: String(localized: "Closed-Lid Mode Active"), action: nil, keyEquivalent: "")
            lidNote.isEnabled = false
            menu.addItem(lidNote)
        }

        if coordinator.session.isActive {
            menu.addItem(.separator())
            menu.addItem(makeItem(String(localized: "Turn Off Keep Awake"), action: #selector(turnOff)))
            let extend15 = makeItem(String(localized: "Extend +15 Minutes"), action: #selector(extend15Minutes))
            let extend60 = makeItem(String(localized: "Extend +1 Hour"), action: #selector(extend1Hour))
            menu.addItem(extend15)
            menu.addItem(extend60)
        }

        menu.addItem(.separator())
        menu.addItem(
            makeItem(String(localized: "Indefinitely"), action: #selector(startIndefinitely)))

        for seconds in coordinator.presets {
            let title = TimerFormatting.duration(seconds, locale: .current)
            let item = makeItem(title, action: #selector(startPreset(_:)))
            item.representedObject = seconds
            menu.addItem(item)
        }

        menu.addItem(
            makeItem(
                String(localized: "Custom Duration / Until Time…"),
                action: #selector(openCustomScreen)))

        menu.addItem(.separator())
        menu.addItem(buildWhileAppRunningSubmenu())
        menu.addItem(
            makeItem(
                String(localized: "While Downloading"), action: #selector(startWhileDownloading)))

        menu.addItem(.separator())
        let displaySleep = makeItem(
            String(localized: "Allow Display Sleep"), action: #selector(toggleDisplaySleep))
        displaySleep.state = coordinator.allowsDisplaySleep ? .on : .off
        menu.addItem(displaySleep)

        let closedLid = makeItem(
            String(localized: "Keep Awake With Lid Closed"), action: #selector(toggleClosedLid))
        closedLid.state = coordinator.isClosedLidActive ? .on : .off
        menu.addItem(closedLid)

        menu.addItem(.separator())
        menu.addItem(
            makeItem(String(localized: "Keep Awake Settings…"), action: #selector(openSettings)))
    }

    private func buildWhileAppRunningSubmenu() -> NSMenuItem {
        let parent = NSMenuItem(
            title: String(localized: "While App Is Running"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let apps = KeepAwakeAppMonitor.runningRegularApps()
        if apps.isEmpty {
            let empty = NSMenuItem(
                title: String(localized: "No Running Apps"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            for (index, app) in apps.enumerated() {
                let item = makeItem(app.name, action: #selector(startWhileAppRunning(_:)))
                item.tag = index
                let icon = app.icon.copy() as? NSImage ?? app.icon
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
                runningAppsByTag[index] = (app.bundleID, app.name)
                submenu.addItem(item)
            }
        }
        parent.submenu = submenu
        return parent
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func turnOff() { coordinator.turnOff() }
    @objc private func startIndefinitely() { coordinator.keepAwake(until: nil) }
    @objc private func openCustomScreen() { coordinator.showOptions() }
    @objc private func startWhileDownloading() { coordinator.keepAwakeWhileDownloading() }
    @objc private func extend15Minutes() { coordinator.extend(by: 15 * 60) }
    @objc private func extend1Hour() { coordinator.extend(by: 3600) }
    @objc private func toggleDisplaySleep() { coordinator.toggleAllowDisplaySleep() }
    @objc private func toggleClosedLid() { coordinator.toggleClosedLidMode() }
    @objc private func openSettings() { coordinator.openSettings() }

    @objc private func startPreset(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? Int else { return }
        coordinator.keepAwake(for: seconds)
    }

    @objc private func startWhileAppRunning(_ sender: NSMenuItem) {
        guard let app = runningAppsByTag[sender.tag] else { return }
        coordinator.keepAwakeWhileAppRunning(bundleID: app.bundleID, name: app.name)
    }
}
