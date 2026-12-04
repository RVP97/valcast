import SwiftUI

/// The running timers, with a row on top that starts whatever the search field reads as one.
struct TimersScreen: PaletteScreen {
    enum Row: Identifiable, Equatable {
        case start(TimerRequest)
        case timer(TimerItem)

        var id: String {
            switch self {
            case .start: "start"
            case .timer(let timer): timer.id.uuidString
            }
        }
    }

    let coordinator: TimerCoordinator
    let query: String

    var rows: [Row] {
        let timers = TimerOrder.sorted(coordinator.store.timers, at: .now).map(Row.timer)
        guard let request = TimerRequest.parse(query) else { return timers }
        return [.start(request)] + timers
    }

    var primaryActionTitle: String { String(localized: "Start Timer") }

    private func row(at selection: Int) -> Row? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool { row(at: selection) != nil }

    func hasActions(at selection: Int) -> Bool {
        if case .timer = row(at: selection) { return true }
        return false
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard case .timer(let timer)? = row(at: selection) else { return nil }
        return PopoverMenuContent(
            header: TimerCoordinator.title(timer),
            items: [
                PopoverMenuItem(
                    title: timer.isPaused ? String(localized: "Resume Timer") : String(localized: "Pause Timer"),
                    systemImage: timer.isPaused ? "play.fill" : "pause.fill", shortcut: "↵"
                ) { coordinator.togglePause(timer) },
                PopoverMenuItem(
                    title: String(localized: "Cancel Timer"), systemImage: "xmark.circle",
                    startsSection: true, shortcut: "⌃X", isDestructive: true
                ) { coordinator.cancel(timer) }
            ])
    }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .start(let request)?: coordinator.start(request)
        case .timer(let timer)?: coordinator.togglePause(timer)
        case nil: break
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .delete, case .timer(let timer)? = row(at: selection) else { return false }
        coordinator.cancel(timer)
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        guard !rows.isEmpty else {
            return AnyView(
                EmptyResults(text: String(localized: "Type a duration to start a timer, like 25m or 5 min tea")))
        }
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: rows, selectedID: selectedID, scroll: scroll,
                onActivate: { row in
                    if let index = rows.firstIndex(of: row) { activate(at: index) }
                }
            ) { row, selected in
                TimerRowView(row: row, selected: selected)
            })
    }
}

private struct TimerRowView: View {
    let row: TimersScreen.Row
    let selected: Bool

    var body: some View {
        switch row {
        case .start(let request):
            PaletteListRow(
                title: String(localized: "Start Timer"),
                detail: request.label,
                trailing: TimerFormatting.duration(request.seconds, locale: .current),
                selected: selected
            ) {
                IconTile(symbol: CommandID.startTimer.sfSymbol, tint: CommandID.startTimer.tint)
            }
        case .timer(let timer):
            if let endDate = timer.endDate {
                TimelineView(.periodic(from: Self.tickOrigin(endDate), by: 1)) { context in
                    timerRow(timer, remaining: timer.remaining(at: context.date))
                }
            } else {
                timerRow(timer, remaining: timer.remaining(at: .now))
            }
        }
    }

    private func timerRow(_ timer: TimerItem, remaining: TimeInterval) -> some View {
        PaletteListRow(
            title: TimerCoordinator.title(timer),
            detail: timer.isPaused ? String(localized: "Paused") : nil,
            trailing: TimerFormatting.clock(remaining),
            selected: selected
        ) {
            IconTile(
                symbol: timer.isPaused ? "pause.fill" : "timer",
                tint: timer.isPaused ? .gray : CommandID.startTimer.tint)
        }
    }

    /// Ticks on the deadline's own second marks, so every row flips together and 0:00 lands on time.
    private static func tickOrigin(_ endDate: Date) -> Date {
        let whole = endDate.timeIntervalSinceNow.rounded(.up) + 1
        return endDate.addingTimeInterval(-whole + 0.001)
    }
}
