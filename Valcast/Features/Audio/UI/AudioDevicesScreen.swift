import SwiftUI

/// Palette screen for switching audio outputs/inputs, managing mute, alerts, favorites and hiding.
struct AudioDevicesScreen: PaletteScreen {
    let coordinator: AudioCoordinator
    let query: String
    let select: (Int) -> Void

    var rows: [AudioDeviceRowItem] {
        AudioDeviceSearch.rows(
            snapshot: coordinator.snapshot,
            filter: coordinator.activeFilter,
            query: query,
            hiddenUIDs: coordinator.hiddenDeviceUIDs,
            favoriteOutputUIDs: Set(coordinator.favoriteOutputUIDs),
            includeHidden: coordinator.showHiddenDevices)
    }

    var primaryActionTitle: String {
        switch coordinator.activeFilter {
        case .inputs: String(localized: "Set Input")
        case .outputs: String(localized: "Set Output")
        case .all: String(localized: "Switch Device")
        }
    }

    private func item(at selection: Int) -> AudioDeviceRowItem? {
        let current = rows
        return current.indices.contains(selection) ? current[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool { item(at: selection) != nil }

    func hasActions(at selection: Int) -> Bool { item(at: selection) != nil }

    func activate(at selection: Int) {
        guard let item = item(at: selection) else { return }
        switch item.direction {
        case .output, .systemAlert:
            coordinator.setDefaultOutput(item.device, showHUD: true, dismissPalette: true)
        case .input:
            coordinator.setDefaultInput(item.device, showHUD: true, dismissPalette: true)
        }
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        if item.direction == .input {
            coordinator.toggleMicrophoneMute(for: item.device, showHUD: true)
        } else {
            coordinator.toggleOutputMute(for: item.device, showHUD: true)
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let item = item(at: selection) else { return nil }
        let device = item.device
        var menuItems: [PopoverMenuItem] = []

        if device.hasOutput {
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Set as Default Output"),
                    systemImage: "speaker.wave.2.fill",
                    shortcut: item.direction == .output ? "↵" : nil
                ) { coordinator.setDefaultOutput(device, showHUD: true, dismissPalette: true) })
        }

        if device.hasInput {
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Set as Default Input"),
                    systemImage: "mic.fill",
                    shortcut: item.direction == .input ? "↵" : nil
                ) { coordinator.setDefaultInput(device, showHUD: true, dismissPalette: true) })
        }

        if device.hasOutput {
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Set as System Alert Output"),
                    systemImage: "bell.fill"
                ) { coordinator.setSystemAlertOutput(device, showHUD: true, dismissPalette: true) })
        }

        if item.direction == .input, device.canMuteInput {
            let muted = coordinator.isInputMuted(for: device)
            menuItems.append(
                PopoverMenuItem(
                    title: muted
                        ? String(localized: "Unmute Microphone")
                        : String(localized: "Mute Microphone"),
                    systemImage: muted ? "mic.fill" : "mic.slash.fill",
                    startsSection: true,
                    shortcut: "⌘↵"
                ) { coordinator.toggleMicrophoneMute(for: device, showHUD: true) })
        } else if device.hasOutput, device.hasOutputMuteControl {
            menuItems.append(
                PopoverMenuItem(
                    title: device.isOutputMuted
                        ? String(localized: "Unmute Output")
                        : String(localized: "Mute Output"),
                    systemImage: device.isOutputMuted ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    startsSection: true,
                    shortcut: "⌘↵"
                ) { coordinator.toggleOutputMute(for: device, showHUD: true) })
        }

        if device.hasOutput {
            menuItems.append(
                PopoverMenuItem(
                    title: item.isFavoriteOutput
                        ? String(localized: "Remove from Favorite Outputs")
                        : String(localized: "Add to Favorite Outputs"),
                    systemImage: item.isFavoriteOutput ? "star.slash" : "star.fill",
                    startsSection: true
                ) { coordinator.toggleFavoriteOutput(device) })
        }

        menuItems.append(
            PopoverMenuItem(
                title: item.isHidden
                    ? String(localized: "Unhide Device")
                    : String(localized: "Hide Device"),
                systemImage: item.isHidden ? "eye" : "eye.slash",
                startsSection: !device.hasOutput
            ) { coordinator.toggleHiddenDevice(device) })

        for filter in AudioDeviceFilter.allCases where filter != coordinator.activeFilter {
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Show \(filter.title)"),
                    systemImage: filter == .inputs ? "mic" : "speaker.wave.2",
                    startsSection: filter == AudioDeviceFilter.allCases.first { $0 != coordinator.activeFilter }
                ) { coordinator.activeFilter = filter })
        }

        if !coordinator.hiddenDeviceUIDs.isEmpty {
            menuItems.append(
                PopoverMenuItem(
                    title: coordinator.showHiddenDevices
                        ? String(localized: "Hide Hidden Devices")
                        : String(localized: "Show Hidden Devices"),
                    systemImage: coordinator.showHiddenDevices ? "eye.slash" : "eye"
                ) { coordinator.showHiddenDevices.toggle() })
        }

        return PopoverMenuContent(header: device.name, items: menuItems)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let items = rows
        guard !items.isEmpty else {
            return AnyView(EmptyResults(text: String(localized: "No matching audio devices")))
        }
        let selectedID = items.indices.contains(selection) ? items[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: items, selectedID: selectedID, scroll: scroll,
                onActivate: { item in
                    if let index = items.firstIndex(of: item) {
                        select(index)
                        activate(at: index)
                    }
                }
            ) { item, selected in
                PaletteListRow(
                    title: item.device.name,
                    detail: detailText(for: item),
                    trailing: trailingText(for: item),
                    selected: selected
                ) {
                    IconTile(
                        symbol: symbol(for: item),
                        tint: tint(for: item))
                }
            })
    }

    private func symbol(for item: AudioDeviceRowItem) -> String {
        if item.direction == .input, coordinator.isInputMuted(for: item.device) {
            return "mic.slash.fill"
        }
        if item.direction == .output, item.device.isOutputMuted {
            return "speaker.slash.fill"
        }
        return item.device.sfSymbol(for: item.direction)
    }

    private func tint(for item: AudioDeviceRowItem) -> IconTint {
        if item.direction == .input, coordinator.isInputMuted(for: item.device) {
            return .red
        }
        if item.direction == .output, item.device.isOutputMuted {
            return .orange
        }
        if item.isActiveForDirection {
            return item.direction == .input ? .pink : .cyan
        }
        return item.isHidden ? .gray : .graphite
    }

    private func detailText(for item: AudioDeviceRowItem) -> String {
        var parts: [String] = [
            item.direction == .input
                ? String(localized: "Input")
                : String(localized: "Output"),
            item.device.transport.displayName
        ]
        if item.isActiveForDirection {
            parts.append(String(localized: "Active"))
        }
        if item.direction == .output, item.isSystemAlert {
            parts.append(String(localized: "Alerts"))
        }
        if item.direction == .output, item.isFavoriteOutput {
            parts.append("★")
        }
        if item.isHidden {
            parts.append(String(localized: "Hidden"))
        }
        return parts.joined(separator: " · ")
    }

    private func trailingText(for item: AudioDeviceRowItem) -> String? {
        switch item.direction {
        case .output, .systemAlert:
            if item.device.isOutputMuted { return String(localized: "Muted") }
            if let vol = item.device.outputVolume {
                return VolumeLevel.percentage(vol, locale: .current)
            }
            return nil
        case .input:
            if coordinator.isInputMuted(for: item.device) { return String(localized: "Muted") }
            if let vol = item.device.inputVolume {
                return VolumeLevel.percentage(vol, locale: .current)
            }
            return nil
        }
    }
}
