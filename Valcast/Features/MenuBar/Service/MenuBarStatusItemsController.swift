import AppKit

/// Owns the Valcast-managed status items: toggle button, Hidden divider, and Always Hidden divider.
@MainActor
final class MenuBarStatusItemsController: NSObject {
    static let toggleAutosaveName = "Valcast.MenuBar.Toggle"
    static let hiddenDividerAutosaveName = "Valcast.MenuBar.HiddenDivider"
    static let alwaysHiddenDividerAutosaveName = "Valcast.MenuBar.AlwaysHiddenDivider"

    var onToggle: ((_ optionPressed: Bool) -> Void)?
    var onShowAlwaysHidden: (() -> Void)?
    var onSearchItems: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onEmptyBarClick: (() -> Void)?

    private var toggleItem: NSStatusItem?
    private var hiddenDividerItem: NSStatusItem?
    private var alwaysHiddenDividerItem: NSStatusItem?

    private var currentIcon: MenuBarToggleIcon = .chevron
    private var currentExpanded = false
    private var currentAlwaysHiddenEnabled = true

    var isInstalled: Bool { toggleItem != nil }

    func install(
        toggleIcon: MenuBarToggleIcon,
        alwaysHiddenEnabled: Bool,
        isExpanded: Bool
    ) {
        currentIcon = toggleIcon
        currentAlwaysHiddenEnabled = alwaysHiddenEnabled
        currentExpanded = isExpanded

        // Creation order places new items right-to-left: toggle, then Hidden, then Always Hidden.
        if toggleItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = Self.toggleAutosaveName
            if let button = item.button {
                button.target = self
                button.action = #selector(handleToggleClick(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            toggleItem = item
        }

        if hiddenDividerItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: MenuBarDividerLengths.expanded)
            item.autosaveName = Self.hiddenDividerAutosaveName
            configureDividerButton(item.button, symbol: "poweron", label: String(localized: "Hidden Items Divider"))
            hiddenDividerItem = item
        }

        applyAlwaysHiddenDividerPresence(alwaysHiddenEnabled)
        updateToggleAppearance(icon: toggleIcon, isExpanded: isExpanded)
    }

    func applyAlwaysHiddenDividerPresence(_ enabled: Bool) {
        currentAlwaysHiddenEnabled = enabled
        if enabled {
            guard alwaysHiddenDividerItem == nil, toggleItem != nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: MenuBarDividerLengths.expanded)
            item.autosaveName = Self.alwaysHiddenDividerAutosaveName
            configureDividerButton(
                item.button, symbol: "ellipsis",
                label: String(localized: "Always-Hidden Items Divider"))
            alwaysHiddenDividerItem = item
        } else if let item = alwaysHiddenDividerItem {
            item.length = MenuBarDividerLengths.expanded
            NSStatusBar.system.removeStatusItem(item)
            alwaysHiddenDividerItem = nil
        }
    }

    func updateToggleAppearance(icon: MenuBarToggleIcon, isExpanded: Bool) {
        currentIcon = icon
        currentExpanded = isExpanded
        guard let button = toggleItem?.button else { return }
        let symbol = icon.symbolName(isExpanded: isExpanded)
        let image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: String(localized: "Toggle Hidden Menu Bar Items"))
        image?.isTemplate = true
        button.image = image
        button.toolTip =
            isExpanded
            ? String(localized: "Click to hide menu bar items (Option-click for always-hidden)")
            : String(localized: "Click to show hidden menu bar items (Option-click for always-hidden)")
    }

    func applyLengths(_ lengths: MenuBarDividerLengths) {
        if let hidden = hiddenDividerItem {
            hidden.length = lengths.hidden
            let isCollapsed = lengths.hidden >= MenuBarDividerLengths.collapsedThreshold
            hidden.button?.alphaValue = isCollapsed ? 0 : 0.55
        }
        if let always = alwaysHiddenDividerItem {
            always.length = lengths.alwaysHidden
            let isCollapsed = lengths.alwaysHidden >= MenuBarDividerLengths.collapsedThreshold
            always.button?.alphaValue = isCollapsed ? 0 : 0.55
        }
    }

    /// Removes every Valcast-managed divider and restores normal lengths first so nothing stays off-screen.
    func tearDown() {
        if let always = alwaysHiddenDividerItem {
            always.length = MenuBarDividerLengths.expanded
            NSStatusBar.system.removeStatusItem(always)
            alwaysHiddenDividerItem = nil
        }
        if let hidden = hiddenDividerItem {
            hidden.length = MenuBarDividerLengths.expanded
            NSStatusBar.system.removeStatusItem(hidden)
            hiddenDividerItem = nil
        }
        if let toggle = toggleItem {
            NSStatusBar.system.removeStatusItem(toggle)
            toggleItem = nil
        }
    }

    func resetPositions(
        toggleIcon: MenuBarToggleIcon,
        alwaysHiddenEnabled: Bool
    ) {
        tearDown()
        let defaults = UserDefaults.standard
        for name in [
            Self.toggleAutosaveName,
            Self.hiddenDividerAutosaveName,
            Self.alwaysHiddenDividerAutosaveName
        ] {
            defaults.removeObject(forKey: "NSStatusItem Preferred Position \(name)")
        }
        install(
            toggleIcon: toggleIcon,
            alwaysHiddenEnabled: alwaysHiddenEnabled,
            isExpanded: false)
    }

    var toggleAppKitFrame: CGRect? {
        toggleItem?.button?.window?.frame
    }

    var dividerWindowIDs: Set<CGWindowID> {
        var ids: Set<CGWindowID> = []
        for item in [toggleItem, hiddenDividerItem, alwaysHiddenDividerItem] {
            // macOS 27 virtual status windows use 64-bit numbers above UInt32.max.
            if let number = item?.button?.window?.windowNumber, number > 0,
                let wid = CGWindowID(exactly: number)
            {
                ids.insert(wid)
            }
        }
        return ids
    }

    /// Returns divider frames in Quartz (top-left origin) display coordinates for safety and section checks.
    func dividerFramesInQuartz() -> MenuBarDividerFrames {
        let primaryHeight = NSScreen.primary?.frame.height ?? 0
        return MenuBarDividerFrames(
            toggle: quartzFrame(of: toggleItem, primaryHeight: primaryHeight),
            hiddenDivider: quartzFrame(of: hiddenDividerItem, primaryHeight: primaryHeight),
            alwaysHiddenDivider: quartzFrame(of: alwaysHiddenDividerItem, primaryHeight: primaryHeight))
    }

    private func quartzFrame(of item: NSStatusItem?, primaryHeight: CGFloat) -> CGRect? {
        guard let frame = item?.button?.window?.frame, primaryHeight > 0 else { return nil }
        return CGRect(
            x: frame.minX,
            y: primaryHeight - frame.maxY,
            width: frame.width,
            height: frame.height)
    }

    private func configureDividerButton(_ button: NSStatusBarButton?, symbol: String, label: String) {
        guard let button else { return }
        let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        button.image = image
        button.alphaValue = 0.65
        button.target = self
        button.action = #selector(handleDividerClick(_:))
        button.sendAction(on: [.leftMouseUp])
        button.toolTip = String(localized: "⌘-drag to position this menu bar divider")
    }

    @objc private func handleDividerClick(_ sender: NSStatusBarButton) {
        let isCollapsed = (sender.window?.frame.width ?? 0) >= MenuBarDividerLengths.collapsedThreshold
        guard isCollapsed else { return }
        onEmptyBarClick?()
    }

    @objc private func handleToggleClick(_ sender: NSStatusBarButton) {
        sender.highlight(false)
        guard let event = NSApp.currentEvent else {
            onToggle?(false)
            return
        }
        if event.type == .rightMouseUp {
            showContextMenu(from: sender)
            return
        }
        let optionPressed = event.modifierFlags.contains(.option)
        onToggle?(optionPressed)
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let toggleTitle =
            currentExpanded
            ? String(localized: "Hide Menu Bar Items")
            : String(localized: "Show Hidden Menu Bar Items")
        let toggleMenuItem = NSMenuItem(
            title: toggleTitle, action: #selector(menuToggleHidden), keyEquivalent: "")
        toggleMenuItem.target = self
        menu.addItem(toggleMenuItem)

        if currentAlwaysHiddenEnabled {
            let alwaysItem = NSMenuItem(
                title: String(localized: "Show Always-Hidden Items"),
                action: #selector(menuShowAlwaysHidden), keyEquivalent: "")
            alwaysItem.target = self
            menu.addItem(alwaysItem)
        }

        menu.addItem(.separator())

        let searchItem = NSMenuItem(
            title: String(localized: "Search Menu Bar Icons"),
            action: #selector(menuSearchItems), keyEquivalent: "")
        searchItem.target = self
        menu.addItem(searchItem)

        let settingsItem = NSMenuItem(
            title: String(localized: "Menu Bar Settings…"),
            action: #selector(menuOpenSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        // Temporarily attach the menu only for this right-click so left-click stays instant.
        guard let toggleItem else { return }
        toggleItem.menu = menu
        button.performClick(nil)
        toggleItem.menu = nil
    }

    @objc private func menuToggleHidden() { onToggle?(false) }
    @objc private func menuShowAlwaysHidden() { onShowAlwaysHidden?() }
    @objc private func menuSearchItems() { onSearchItems?() }
    @objc private func menuOpenSettings() { onOpenSettings?() }
}
