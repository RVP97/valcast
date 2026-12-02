import SwiftUI

/// Free Port: the search field is the port, and Return quits whatever listens on it.
struct FreePortScreen: PaletteScreen {
    let coordinator: ProcessesCoordinator
    let query: String

    private var isCurrent: Bool {
        let port = PortNumber.parse(query)
        return port != nil && coordinator.ports.listenersPort == port
    }

    var rows: [RunningProcess] { isCurrent ? coordinator.ports.listeners : [] }

    var primaryActionTitle: String { String(localized: "Free Port") }

    private func process(at selection: Int) -> RunningProcess? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        process(at: selection).map { !$0.isProtected } ?? false
    }

    func hasActions(at selection: Int) -> Bool { process(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let process = process(at: selection), let port = coordinator.ports.port else { return nil }
        var items: [PopoverMenuItem] = []
        if !process.isProtected {
            items.append(
                PopoverMenuItem(title: String(localized: "Free Port"), systemImage: "bolt.horizontal", shortcut: "↵") {
                    coordinator.freePort(process, port: port)
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Show in Finder"), systemImage: "folder",
                isEnabled: process.path != nil, startsSection: !items.isEmpty, shortcut: "⌘↵"
            ) { coordinator.reveal(process) })
        items.append(
            PopoverMenuItem(title: String(localized: "Copy PID"), systemImage: "number", shortcut: "⌃⌘C") {
                coordinator.copyPID(process)
            })
        return PopoverMenuContent(header: process.name, items: items)
    }

    func activate(at selection: Int) {
        guard let process = process(at: selection), let port = coordinator.ports.listenersPort else {
            return
        }
        coordinator.freePort(process, port: port)
    }

    func secondary(at selection: Int) -> Bool {
        guard let process = process(at: selection), process.path != nil else { return false }
        coordinator.reveal(process)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard let process = process(at: selection) else { return false }
        switch shortcut {
        case .showInFinder: coordinator.reveal(process)
        case .copyPath: coordinator.copyPID(process)
        default: return false
        }
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            PortList(
                coordinator: coordinator, query: query, rows: rows, isCurrent: isCurrent,
                selection: selection, scroll: scroll, activate: { activate(at: $0) }))
    }
}

private struct PortList: View {
    let coordinator: ProcessesCoordinator
    let query: String
    let rows: [RunningProcess]
    let isCurrent: Bool
    let selection: Int
    let scroll: ScrollIntent
    let activate: (Int) -> Void

    private var emptyText: String? {
        guard let port = PortNumber.parse(query) else {
            return String(localized: "Type a port number, like 3000")
        }
        guard isCurrent, !coordinator.ports.isSearching else { return nil }
        return String(localized: "Nothing Is Listening on Port \(String(port))")
    }

    var body: some View {
        Group {
            if rows.isEmpty {
                if let emptyText { EmptyResults(text: emptyText) } else { Color.clear }
            } else {
                PaletteRowList(
                    items: rows, selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    scroll: scroll,
                    onActivate: { process in
                        if let index = rows.firstIndex(of: process) { activate(index) }
                    }
                ) { process, selected in
                    ProcessRow(process: process, selected: selected)
                }
            }
        }
        .task(id: query) { await coordinator.ports.lookUp(query) }
        .onDisappear { coordinator.ports.reset() }
    }
}
