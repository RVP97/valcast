import SwiftUI

/// Keep Awake's options; typing "45m" or "17:30" adds a row ending then.
struct KeepAwakeScreen: PaletteScreen {
    enum Option: Identifiable, Equatable {
        case turnOff
        case until(Date)
        case indefinitely
        case duration(Int)
        case whileDownloading

        var id: String {
            switch self {
            case .turnOff: "off"
            case .until: "until"
            case .indefinitely: "indefinitely"
            case .duration(let seconds): "duration-\(seconds)"
            case .whileDownloading: "while-downloading"
            }
        }
    }

    let coordinator: KeepAwakeCoordinator
    let query: String

    var rows: [Option] {
        var options: [Option] = []
        if coordinator.session.isActive { options.append(.turnOff) }
        if let end = KeepAwakeRequest.end(for: query, now: .now, calendar: .current) {
            options.append(.until(end))
        } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            return options
        }
        options.append(.indefinitely)
        options += coordinator.presets.map(Option.duration)
        options.append(.whileDownloading)
        return options
    }

    var primaryActionTitle: String { String(localized: "Keep Awake") }

    func hasActions(at selection: Int) -> Bool { false }

    func activate(at selection: Int) {
        guard rows.indices.contains(selection) else { return }
        switch rows[selection] {
        case .turnOff: coordinator.turnOff()
        case .until(let end): coordinator.keepAwake(until: end)
        case .indefinitely: coordinator.keepAwake(until: nil)
        case .duration(let seconds): coordinator.keepAwake(for: seconds)
        case .whileDownloading: coordinator.keepAwakeWhileDownloading()
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let options = rows
        guard !options.isEmpty else {
            return AnyView(EmptyResults(text: String(localized: "Type a duration or a time, like 45m or 17:30")))
        }
        let selectedID = options.indices.contains(selection) ? options[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: options, selectedID: selectedID, scroll: scroll,
                onActivate: { option in
                    if let index = options.firstIndex(of: option) { activate(at: index) }
                }
            ) { option, selected in
                PaletteListRow(
                    title: title(option), trailing: trailing(option), selected: selected
                ) {
                    IconTile(symbol: symbol(option), tint: option == .turnOff ? .red : .orange)
                }
            })
    }

    private func title(_ option: Option) -> String {
        switch option {
        case .turnOff: String(localized: "Turn Off Keep Awake")
        case .until(let end): String(localized: "Keep Awake Until \(KeepAwakeCoordinator.endTime(end))")
        case .indefinitely: String(localized: "Keep Awake Indefinitely")
        case .duration(let seconds):
            String(localized: "Keep Awake for \(TimerFormatting.duration(seconds, locale: .current))")
        case .whileDownloading:
            String(localized: "Keep Awake While Downloading")
        }
    }

    private func trailing(_ option: Option) -> String? {
        switch option {
        case .turnOff: coordinator.statusLine
        case .duration(let seconds):
            KeepAwakeCoordinator.endTime(Date.now.addingTimeInterval(TimeInterval(seconds)))
        case .until, .indefinitely, .whileDownloading: nil
        }
    }

    private func symbol(_ option: Option) -> String {
        switch option {
        case .turnOff: "moon.zzz.fill"
        case .until: "clock.fill"
        case .indefinitely: "infinity"
        case .duration: "timer"
        case .whileDownloading: "arrow.down.circle.fill"
        }
    }
}
