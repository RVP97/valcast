import AppKit
import SwiftUI

/// Live palette screen for Idle Apps: shows countdowns and quick pause/hide/reopen controls.
struct IdleAppsScreen: PaletteScreen {
    enum Row: Identifiable, Equatable {
        case togglePause(paused: Bool)
        case hideIdleNow
        case reopenLastQuit(IdleAppReopenRecord)
        case rule(IdleAppRule)
        case openSettings

        var id: String {
            switch self {
            case .togglePause: "toggle-pause"
            case .hideIdleNow: "hide-idle-now"
            case .reopenLastQuit(let record): "reopen-\(record.bundleID)"
            case .rule(let rule): "rule-\(rule.id)"
            case .openSettings: "open-settings"
            }
        }
    }

    let coordinator: IdleAppsCoordinator
    let settings: AppSettings
    let appIndex: AppIndex
    let query: String

    var rows: [Row] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var result: [Row] = []

        if trimmed.isEmpty {
            result.append(.togglePause(paused: settings.idleAppsPaused))
            if settings.idleAppsRules.contains(where: \.isEnabled) {
                result.append(.hideIdleNow)
            }
            if let record = coordinator.lastAutoQuitApp {
                result.append(.reopenLastQuit(record))
            }
        }

        let matchingRules = settings.idleAppsRules.filter { rule in
            guard !trimmed.isEmpty else { return true }
            let name = AppPresentation.resolve(bundleID: rule.bundleID, in: appIndex).name
            return name.localizedCaseInsensitiveContains(trimmed)
                || rule.bundleID.localizedCaseInsensitiveContains(trimmed)
                || rule.action.title.localizedCaseInsensitiveContains(trimmed)
        }
        result += matchingRules.map(Row.rule)

        if trimmed.isEmpty {
            result.append(.openSettings)
        }
        return result
    }

    var primaryActionTitle: String { String(localized: "Run") }

    private func row(at selection: Int) -> Row? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasActions(at selection: Int) -> Bool {
        if case .rule = row(at: selection) { return true }
        return false
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard case .rule(let rule)? = row(at: selection) else { return nil }
        let name = AppPresentation.resolve(bundleID: rule.bundleID, in: appIndex).name
        let snapshot = coordinator.snapshots[rule.id]
        var items: [PopoverMenuItem] = []

        if snapshot?.isRunning == true, snapshot?.isFrontmost == false {
            items.append(
                PopoverMenuItem(
                    title: rule.action == .hide
                        ? String(localized: "Hide Now") : String(localized: "Quit Now"),
                    systemImage: rule.action.symbol,
                    shortcut: "↵"
                ) { coordinator.actNow(rule: rule) })
        }

        items.append(
            PopoverMenuItem(
                title: String(localized: "Open App"),
                systemImage: "arrow.up.forward.app"
            ) { coordinator.openApp(bundleID: rule.bundleID) })

        items.append(
            PopoverMenuItem(
                title: rule.isEnabled
                    ? String(localized: "Disable Rule") : String(localized: "Enable Rule"),
                systemImage: rule.isEnabled ? "pause.circle" : "play.circle",
                startsSection: true
            ) { coordinator.toggleRuleEnabled(bundleID: rule.bundleID) })

        items.append(
            PopoverMenuItem(
                title: String(localized: "Configure in Settings"),
                systemImage: "gearshape"
            ) { coordinator.openSettings() })

        return PopoverMenuContent(header: name, items: items)
    }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .togglePause?:
            coordinator.togglePause()
        case .hideIdleNow?:
            coordinator.hideIdleAppsNow()
        case .reopenLastQuit?:
            coordinator.reopenLastAutoQuitApp()
        case .rule(let rule)?:
            let snapshot = coordinator.snapshots[rule.id]
            if snapshot?.isRunning == true, snapshot?.isFrontmost == false {
                coordinator.actNow(rule: rule)
            } else {
                coordinator.openApp(bundleID: rule.bundleID)
            }
        case .openSettings?:
            coordinator.openSettings()
        case nil:
            break
        }
    }

    func secondary(at selection: Int) -> Bool {
        guard case .rule(let rule)? = row(at: selection) else { return false }
        coordinator.toggleRuleEnabled(bundleID: rule.bundleID)
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let items = rows
        guard !items.isEmpty else {
            return AnyView(EmptyResults(text: String(localized: "No matching idle app rules")))
        }
        let selectedID = items.indices.contains(selection) ? items[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: items, selectedID: selectedID, scroll: scroll,
                onActivate: { item in
                    if let index = items.firstIndex(of: item) { activate(at: index) }
                }
            ) { item, selected in
                IdleAppsPaletteRowView(
                    row: item,
                    coordinator: coordinator,
                    settings: settings,
                    appIndex: appIndex,
                    selected: selected)
            })
    }
}

private struct IdleAppsPaletteRowView: View {
    let row: IdleAppsScreen.Row
    let coordinator: IdleAppsCoordinator
    let settings: AppSettings
    let appIndex: AppIndex
    let selected: Bool

    var body: some View {
        switch row {
        case .togglePause(let paused):
            PaletteListRow(
                title: paused
                    ? String(localized: "Resume Idle Apps") : String(localized: "Pause Idle Apps"),
                detail: paused
                    ? String(localized: "Automation is paused")
                    : String(localized: "Temporarily pause without losing idle timers"),
                selected: selected
            ) {
                IconTile(
                    symbol: paused ? "play.fill" : "pause.fill",
                    tint: paused ? .green : .orange)
            }

        case .hideIdleNow:
            PaletteListRow(
                title: String(localized: "Hide Idle Apps Now"),
                detail: String(localized: "Hides running non-frontmost ruled apps immediately"),
                selected: selected
            ) {
                IconTile(symbol: "eye.slash.fill", tint: .indigo)
            }

        case .reopenLastQuit(let record):
            let (_, icon) = AppPresentation.resolve(bundleID: record.bundleID, in: appIndex)
            PaletteListRow(
                title: String(localized: "Reopen \(record.appName)"),
                detail: String(localized: "Undo last automatic quit"),
                selected: selected
            ) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 24, height: 24)
            }

        case .rule(let rule):
            TimelineView(.periodic(from: .now, by: 5)) { context in
                let (name, icon) = AppPresentation.resolve(bundleID: rule.bundleID, in: appIndex)
                let snapshot = coordinator.snapshots[rule.id]
                let live = IdleAppScheduler.liveState(
                    for: rule,
                    snapshot: snapshot,
                    now: context.date,
                    isPaused: settings.idleAppsPaused,
                    pausedAt: coordinator.pausedAt)
                let summary =
                    "\(rule.action.title) · \(IdleAppsBounds.formatTimeout(minutes: rule.idleMinutes))"
                PaletteListRow(
                    title: name,
                    detail: summary,
                    trailing: IdleAppScheduler.statusLabel(for: live),
                    selected: selected
                ) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 24, height: 24)
                        .opacity(rule.isEnabled ? 1 : 0.45)
                }
            }

        case .openSettings:
            PaletteListRow(
                title: String(localized: "Configure Idle App Rules…"),
                detail: String(localized: "Add apps, adjust timeouts, and manage safety guards"),
                selected: selected
            ) {
                IconTile(symbol: SettingsTab.idleApps.systemImage, tint: SettingsTab.idleApps.tint)
            }
        }
    }
}
