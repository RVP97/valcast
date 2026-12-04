import AppKit
import Foundation

/// Owns the menu bar `NSStatusItem`s for System Stats (separate items or single combined item).
@MainActor
final class SystemStatsMenuBarController: NSObject {
    var onSelectModule: ((_ module: SystemStatsModule?, _ button: NSStatusBarButton) -> Void)?
    var onOpenProcesses: (() -> Void)?
    var onToggleCombined: (() -> Void)?
    var onSelectInterval: ((SystemStatsUpdateInterval) -> Void)?
    var onHideMenuBar: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    private var moduleItems: [SystemStatsModule: NSStatusItem] = [:]
    private var combinedItem: NSStatusItem?
    private var activeEntries: [(module: SystemStatsModule, style: SystemStatsDisplayStyle)] = []
    private var isCombined = false
    private var currentInterval: SystemStatsUpdateInterval = .twoSeconds

    isolated deinit {
        removeAll()
    }

    func sync(
        entries: [(module: SystemStatsModule, style: SystemStatsDisplayStyle)],
        combined: Bool,
        interval: SystemStatsUpdateInterval,
        monitor: SystemStatsMonitor
    ) {
        currentInterval = interval
        let orderChanged =
            isCombined != combined
            || activeEntries.map(\.module) != entries.map(\.module)
        activeEntries = entries
        isCombined = combined

        if entries.isEmpty {
            removeAll()
            return
        }

        if orderChanged {
            rebuildStatusItems(entries: entries, combined: combined)
        }
        render(monitor: monitor)
    }

    func render(monitor: SystemStatsMonitor) {
        guard !activeEntries.isEmpty else { return }
        if isCombined {
            guard let button = combinedItem?.button else { return }
            let image = SystemStatsMenuBarGlyph.combinedImage(entries: activeEntries, monitor: monitor)
            button.image = image
            if let item = combinedItem { Self.setLength(image.size.width + 6, of: item) }
            let summary = String(localized: "System Stats")
            button.toolTip = summary
            button.setAccessibilityLabel(summary)
            return
        }

        for entry in activeEntries {
            guard let item = moduleItems[entry.module], let button = item.button else { continue }
            let image = SystemStatsMenuBarGlyph.image(
                for: entry.module, style: entry.style, monitor: monitor)
            button.image = image
            Self.setLength(image.size.width + 6, of: item)
            let tip = tooltip(for: entry.module, monitor: monitor)
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
        }
    }

    /// A tick that keeps the width skips the assignment, so the status bar is not asked to relayout.
    private static func setLength(_ length: CGFloat, of item: NSStatusItem) {
        guard item.length != length else { return }
        item.length = length
    }

    func removeAll() {
        if let item = combinedItem {
            NSStatusBar.system.removeStatusItem(item)
            combinedItem = nil
        }
        for item in moduleItems.values {
            NSStatusBar.system.removeStatusItem(item)
        }
        moduleItems.removeAll()
        activeEntries = []
    }

    private func rebuildStatusItems(
        entries: [(module: SystemStatsModule, style: SystemStatsDisplayStyle)],
        combined: Bool
    ) {
        if let item = combinedItem {
            NSStatusBar.system.removeStatusItem(item)
            combinedItem = nil
        }
        for item in moduleItems.values {
            NSStatusBar.system.removeStatusItem(item)
        }
        moduleItems.removeAll()

        if combined {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "SystemStats.combined"
            configureButton(item.button, tag: -1)
            combinedItem = item
            return
        }

        // Insert in reverse order so macOS places the first configured module leftmost.
        for entry in entries.reversed() {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "SystemStats.\(entry.module.rawValue)"
            let tag = SystemStatsModule.allCases.firstIndex(of: entry.module) ?? -1
            configureButton(item.button, tag: tag)
            moduleItems[entry.module] = item
        }
    }

    private func configureButton(_ button: NSStatusBarButton?, tag: Int) {
        guard let button else { return }
        button.imagePosition = .imageOnly
        button.tag = tag
        button.target = self
        button.action = #selector(handleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick =
            event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)
        if isRightClick {
            showContextMenu(from: sender)
            return
        }
        let module: SystemStatsModule? =
            sender.tag >= 0 && sender.tag < SystemStatsModule.allCases.count
            ? SystemStatsModule.allCases[sender.tag] : nil
        onSelectModule?(module, sender)
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(makeItem(String(localized: "Show System Stats"), action: #selector(menuShowStats)))
        menu.addItem(makeItem(String(localized: "Search Processes…"), action: #selector(menuOpenProcesses)))
        menu.addItem(.separator())

        let intervalItem = NSMenuItem(
            title: String(localized: "Update Interval"), action: nil, keyEquivalent: "")
        let intervalMenu = NSMenu()
        for choice in SystemStatsUpdateInterval.allCases {
            let option = makeItem(choice.title, action: #selector(menuSelectInterval(_:)))
            option.tag = choice.rawValue
            option.state = choice == currentInterval ? .on : .off
            intervalMenu.addItem(option)
        }
        intervalItem.submenu = intervalMenu
        menu.addItem(intervalItem)

        let combinedOption = makeItem(
            String(localized: "Combine Menu Bar Items"), action: #selector(menuToggleCombined))
        combinedOption.state = isCombined ? .on : .off
        menu.addItem(combinedOption)

        menu.addItem(makeItem(String(localized: "Hide Menu Bar Monitors"), action: #selector(menuHide)))
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "System Stats Settings…"), action: #selector(menuOpenSettings)))

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func menuShowStats() {
        if let button = combinedItem?.button ?? moduleItems.values.first?.button {
            onSelectModule?(nil, button)
        }
    }

    @objc private func menuOpenProcesses() {
        onOpenProcesses?()
    }

    @objc private func menuSelectInterval(_ sender: NSMenuItem) {
        if let interval = SystemStatsUpdateInterval(rawValue: sender.tag) {
            onSelectInterval?(interval)
        }
    }

    @objc private func menuToggleCombined() {
        onToggleCombined?()
    }

    @objc private func menuHide() {
        onHideMenuBar?()
    }

    @objc private func menuOpenSettings() {
        onOpenSettings?()
    }

    private func tooltip(for module: SystemStatsModule, monitor: SystemStatsMonitor) -> String {
        switch module {
        case .cpu:
            let pct = SystemStatsFormatting.wholePercent(monitor.cpu?.totalPercent ?? 0)
            return String(localized: "CPU: \(pct)")
        case .memory:
            let pct = SystemStatsFormatting.wholePercent(monitor.memory?.usedPercent ?? 0)
            return String(localized: "Memory: \(pct)")
        case .network:
            let down = SystemStatsFormatting.rate(monitor.network?.downloadBytesPerSec ?? 0)
            let up = SystemStatsFormatting.rate(monitor.network?.uploadBytesPerSec ?? 0)
            return String(localized: "Network: ↓ \(down)  ↑ \(up)")
        case .disk:
            let read = SystemStatsFormatting.rate(monitor.disk?.readBytesPerSec ?? 0)
            let write = SystemStatsFormatting.rate(monitor.disk?.writeBytesPerSec ?? 0)
            return String(localized: "Disk: R \(read)  W \(write)")
        case .battery:
            if let battery = monitor.battery, !battery.hasBattery {
                return String(localized: "Power: AC")
            }
            let pct = "\(monitor.battery?.chargePercent ?? 0)%"
            return String(localized: "Battery: \(pct)")
        }
    }
}
