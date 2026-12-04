import AppKit
import SwiftUI

@MainActor
final class ScratchpadCalcMenuBarController: NSObject, NSPopoverDelegate {
    private unowned let coordinator: ScratchpadCalcCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var popover: NSPopover?

    init(coordinator: ScratchpadCalcCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "ScratchpadCalc"
        menu.addItem(makeItem(String(localized: "Open Scratchpad Window"), action: #selector(openWindow)))
        menu.addItem(makeItem(String(localized: "New Calculation Sheet"), action: #selector(newSheet)))
        menu.addItem(makeItem(String(localized: "Copy All with Results"), action: #selector(copyAll)))
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Settings…"), action: #selector(openSettings)))

        guard let button = status.button else { return }
        button.image = NSImage(
            systemSymbolName: "plus.forwardslash.minus",
            accessibilityDescription: String(localized: "Calculator Scratchpad")
        )
        button.target = self
        button.action = #selector(handleClick)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    var isPopoverShown: Bool { popover?.isShown ?? false }

    func closePopover() {
        popover?.performClose(nil)
    }

    func remove() {
        closePopover()
        popover?.contentViewController = nil
        popover = nil
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    func popoverDidClose(_ notification: Notification) {
        popover?.contentViewController = nil
        popover = nil
        coordinator.popoverDidClose()
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent,
            event.type == .rightMouseUp
                || !event.modifierFlags.isDisjoint(with: [.control, .option])
        else {
            togglePopover(from: sender)
            return
        }
        closePopover()
        // Attached only for this click so a normal left-click opens the instant popover.
        status.menu = menu
        sender.performClick(nil)
        status.menu = nil
    }

    private func togglePopover(from button: NSStatusBarButton) {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        coordinator.prepareSurface()
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = Motion.isEnabled
        pop.contentSize = NSSize(width: 440, height: 460)
        pop.delegate = self
        let hosting = NSHostingController(
            rootView: ScratchpadCalcView(compact: true).environment(coordinator))
        pop.contentViewController = hosting
        popover = pop
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openWindow() {
        coordinator.showWindow()
    }

    @objc private func newSheet() {
        coordinator.createNewSheet(openWindow: true)
    }

    @objc private func copyAll() {
        coordinator.prepareSurface()
        coordinator.copyAllWithResults()
    }

    @objc private func openSettings() {
        closePopover()
        coordinator.openSettings()
    }
}
