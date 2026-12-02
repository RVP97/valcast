import SwiftUI

/// Search Processes: every visible process with its CPU and memory, resampled while it is up.
struct ProcessesScreen: PaletteScreen {
    let coordinator: ProcessesCoordinator
    let query: String
    let openActions: () -> Void
    let select: (Int) -> Void

    var rows: [RunningProcess] {
        ProcessRanking.ranked(coordinator.session.processes, query: query, sort: coordinator.session.sort)
    }

    var primaryActionTitle: String { String(localized: "Show Actions") }

    private func process(at selection: Int) -> RunningProcess? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool { process(at: selection) != nil }

    func hasActions(at selection: Int) -> Bool { process(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let process = process(at: selection) else { return nil }
        var items: [PopoverMenuItem] = []
        if !process.isProtected {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Quit Process"), systemImage: "power", shortcut: "⌃⇧Q"
                ) { coordinator.quit(process) })
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Force Quit Process"), systemImage: "xmark.octagon",
                    shortcut: "⌃⌥⇧Q", isDestructive: true
                ) { coordinator.forceQuit(process) })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Show in Finder"), systemImage: "folder",
                isEnabled: process.path != nil, startsSection: !items.isEmpty, shortcut: "⌘↵"
            ) { coordinator.reveal(process) })
        items.append(
            PopoverMenuItem(
                title: String(localized: "Copy PID"), systemImage: "number", shortcut: "⌃⌘C"
            ) { coordinator.copyPID(process) })
        for sort in ProcessSort.allCases where sort != coordinator.session.sort {
            items.append(
                PopoverMenuItem(
                    title: sort == .cpu ? String(localized: "Sort by CPU") : String(localized: "Sort by Memory"),
                    systemImage: "arrow.up.arrow.down", startsSection: true
                ) { coordinator.session.sort = sort })
        }
        return PopoverMenuContent(header: process.name, items: items)
    }

    /// Return opens the actions: quitting is never one keystroke away.
    func activate(at selection: Int) {
        guard process(at: selection) != nil else { return }
        openActions()
    }

    func secondary(at selection: Int) -> Bool {
        guard let process = process(at: selection), process.path != nil else { return false }
        coordinator.reveal(process)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard let process = process(at: selection) else { return false }
        switch shortcut {
        case .quit: coordinator.quit(process)
        case .forceQuit: coordinator.forceQuit(process)
        case .showInFinder: coordinator.reveal(process)
        case .copyPath: coordinator.copyPID(process)
        default: return false
        }
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            ProcessList(
                coordinator: coordinator, rows: rows, selection: selection, scroll: scroll,
                activate: { index in
                    select(index)
                    activate(at: index)
                }))
    }
}

private struct ProcessList: View {
    let coordinator: ProcessesCoordinator
    let rows: [RunningProcess]
    let selection: Int
    let scroll: ScrollIntent
    let activate: (Int) -> Void

    var body: some View {
        Group {
            if rows.isEmpty {
                if coordinator.session.isLoaded {
                    EmptyResults(text: String(localized: "No Matching Processes"))
                } else {
                    Color.clear
                }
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
        .task { await coordinator.session.run() }
    }
}

struct ProcessRow: View {
    let process: RunningProcess
    let selected: Bool

    var body: some View {
        PaletteListRow(
            title: process.name,
            detail: String(localized: "PID \(String(process.pid))"),
            trailing: trailing,
            selected: selected
        ) {
            if process.isApplication, let bundle = Self.bundlePath(process.path) {
                EntryIconView(source: .file(stamp: 0), fileURL: URL(fileURLWithPath: bundle))
            } else {
                IconTile(
                    symbol: process.isProtected ? "lock.fill" : "gearshape.fill",
                    tint: process.isProtected ? .graphite : CommandID.searchProcesses.tint)
            }
        }
    }

    private var trailing: String {
        let cpu = ProcessFormatting.cpu(process.cpuPercent, locale: .current)
        let memory = ProcessFormatting.memory(process.memory, locale: .current)
        return "\(cpu) · \(memory)"
    }

    /// The `.app` an app's executable sits in, whose icon is the one the Dock shows.
    static func bundlePath(_ path: String?) -> String? {
        guard let path, let range = path.range(of: ".app/", options: .backwards) else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }
}
