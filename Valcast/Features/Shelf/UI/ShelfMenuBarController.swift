import AppKit

/// Optional menu bar item for Shelf: click spawns a shelf, drag drops into one, right-click opens menu.
@MainActor
final class ShelfMenuBarController: NSObject {
    private unowned let coordinator: ShelfCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var dropView: StatusItemDropView?

    init(coordinator: ShelfCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "Shelf"
        guard let button = status.button else { return }
        button.image = NSImage(
            systemSymbolName: "tray.2.fill",
            accessibilityDescription: String(localized: "Shelf")
        )
        button.setAccessibilityLabel(String(localized: "Shelf"))
        button.target = self
        button.action = #selector(handleClick)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let receiver = StatusItemDropView(frame: button.bounds)
        receiver.autoresizingMask = [.width, .height]
        receiver.onDrop = { [weak coordinator] info in
            coordinator?.handleMenuBarDrop(info) ?? false
        }
        button.addSubview(receiver)
        dropView = receiver
    }

    func remove() {
        dropView?.removeFromSuperview()
        dropView = nil
        NSStatusBar.system.removeStatusItem(status)
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent,
            event.type == .rightMouseUp || !event.modifierFlags.isDisjoint(with: [.control, .option])
        else {
            coordinator.newShelf()
            return
        }
        let menu = buildMenu()
        // Attached only for this click so a plain left-click always summons a new shelf.
        status.menu = menu
        sender.performClick(nil)
        status.menu = nil
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(makeItem(String(localized: "New Shelf"), action: #selector(newShelf)))
        menu.addItem(makeItem(String(localized: "New Shelf from Clipboard"), action: #selector(fromClipboard)))
        menu.addItem(makeItem(String(localized: "New Shelf from Finder Selection"), action: #selector(fromFinder)))

        let open = coordinator.store.openShelves
        if !open.isEmpty {
            menu.addItem(.separator())
            for shelf in open {
                let title = shelf.isPinned
                    ? "\(shelf.displayTitle) (\(shelf.items.count)) • ★"
                    : "\(shelf.displayTitle) (\(shelf.items.count))"
                let item = makeItem(title, action: #selector(focusShelf(_:)))
                item.representedObject = shelf.id
                menu.addItem(item)
            }
            menu.addItem(makeItem(String(localized: "Close All Shelves"), action: #selector(closeAll)))
        }

        let recent = coordinator.store.recentClosed
        if !recent.isEmpty {
            menu.addItem(.separator())
            let recentMenu = NSMenu()
            for shelf in recent {
                let item = makeItem(
                    "\(shelf.displayTitle) (\(shelf.items.count))",
                    action: #selector(reopenRecent(_:)))
                item.representedObject = shelf.id
                recentMenu.addItem(item)
            }
            let recentItem = NSMenuItem(
                title: String(localized: "Recently Closed"), action: nil, keyEquivalent: "")
            recentItem.submenu = recentMenu
            menu.addItem(recentItem)
        }

        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Shelf Settings…"), action: #selector(openSettings)))
        return menu
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func newShelf() { coordinator.newShelf() }
    @objc private func fromClipboard() { coordinator.newShelfFromClipboard() }
    @objc private func fromFinder() { coordinator.newShelfFromFinderSelection() }
    @objc private func closeAll() { coordinator.closeAllShelves() }
    @objc private func openSettings() { coordinator.openSettings() }

    @objc private func focusShelf(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        coordinator.focusShelf(id: id)
    }

    @objc private func reopenRecent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        coordinator.reopenShelf(id: id)
    }
}

private final class StatusItemDropView: NSView {
    var onDrop: ((NSDraggingInfo) -> Bool)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes(ShelfDropIngestor.registeredDragTypes())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onDrop?(sender) ?? false
    }
}
