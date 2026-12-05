import AppKit
import SwiftUI

struct MenuBarSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp
    @State private var hasScreenRecording = Permissions.hasScreenRecording()
    @State private var hasAccessibility = Permissions.isAccessibilityTrusted()
    @State private var spacing = MenuBarSpacingStore.load()

    private var menuBarStatus: MainAppStatus.MenuBar { mainApp.status.menuBar }

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.menuBarEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .menuBarMenuBar,
                        title: "Enable Menu Bar Manager",
                        subtitle: "Hide, arrange, and search menu bar icons with a floating bar.")
                }

                if settings.menuBarEnabled, !hasAccessibility {
                    accessibilityRow
                }

                if settings.menuBarEnabled {
                    layoutEditor
                }
            }
            .settingsAnchor(.menuBarMenuBar)

            Section {
                Picker(selection: $settings.menuBarDisplayMode) {
                    ForEach(MenuBarDisplayMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    SettingsRowTitle(.menuBarDisplay, "Show hidden items")
                    Text(
                        "Menu Bar Panel shows hidden icons in a floating bar below the menu bar, avoiding the camera notch."
                    )
                    .foregroundStyle(.secondary)
                }

                if settings.menuBarEnabled, settings.menuBarDisplayMode == .panel, !hasScreenRecording
                {
                    screenRecordingRow
                }

                Toggle(isOn: $settings.menuBarAlwaysHiddenEnabled) {
                    SettingsRowTitle(.menuBarDisplay, "Always-hidden section")
                    Text("Adds a third lane for items revealed only on Option-click or command.")
                        .foregroundStyle(.secondary)
                }

                Picker(selection: $settings.menuBarToggleIcon) {
                    ForEach(MenuBarToggleIcon.allCases, id: \.self) { icon in
                        Label(icon.title, systemImage: icon.symbolName(isExpanded: false))
                            .tag(icon)
                    }
                } label: {
                    SettingsRowTitle(.menuBarDisplay, "Toggle icon")
                }
            } header: {
                SettingsSectionHeader(.menuBarDisplay)
            }
            .settingsEnabled(settings.menuBarEnabled)

            Section {
                Toggle(isOn: $settings.menuBarShowOnHover) {
                    SettingsRowTitle(.menuBarTriggers, "Show on hover")
                    Text("Reveal hidden icons after resting the pointer on the right side of the menu bar.")
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $settings.menuBarShowOnClick) {
                    SettingsRowTitle(.menuBarTriggers, "Show on clicking empty space")
                    Text("Reveal hidden icons when clicking blank space in the menu bar.")
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $settings.menuBarShowOnScroll) {
                    SettingsRowTitle(.menuBarTriggers, "Show on scrolling")
                    Text("Scroll or swipe over the menu bar to toggle hidden icons.")
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $settings.menuBarAutoRehide) {
                    SettingsRowTitle(.menuBarTriggers, "Automatically rehide")
                    Text("Pauses while the pointer is in the menu bar or a menu is open.")
                        .foregroundStyle(.secondary)
                }

                Picker(selection: $settings.menuBarRehideDelay) {
                    ForEach(MenuBarRehideDelay.allCases, id: \.self) { delay in
                        Text(delay.title).tag(delay)
                    }
                } label: {
                    SettingsRowTitle(.menuBarTriggers, "Rehide after")
                }
                .settingsEnabled(settings.menuBarAutoRehide)
            } header: {
                SettingsSectionHeader(.menuBarTriggers)
            }
            .settingsEnabled(settings.menuBarEnabled)

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        Slider(
                            value: spacingBinding,
                            in: Double(MenuBarSpacing.range.lowerBound)...Double(
                                MenuBarSpacing.range.upperBound),
                            step: 1
                        )
                        .frame(width: 140)
                        Text(spacingLabel(spacing.spacing))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                } label: {
                    SettingsRowTitle(.menuBarSpacing, "Item spacing")
                    Text("Horizontal gap between menu bar icons.")
                        .foregroundStyle(.secondary)
                }

                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        Slider(
                            value: paddingBinding,
                            in: Double(MenuBarSpacing.range.lowerBound)...Double(
                                MenuBarSpacing.range.upperBound),
                            step: 1
                        )
                        .frame(width: 140)
                        Text(spacingLabel(spacing.selectionPadding))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                } label: {
                    SettingsRowTitle(.menuBarSpacing, "Selection padding")
                    Text("Horizontal padding around a clicked icon highlight.")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Spacer()
                    Button("Reset to System Defaults") {
                        MenuBarSpacingStore.reset()
                        spacing = MenuBarSpacingStore.load()
                    }
                    .disabled(!spacing.isCustomized)
                }
            } header: {
                SettingsSectionHeader(.menuBarSpacing)
            } footer: {
                Text(
                    """
                    Applies macOS NSStatusItemSpacing and NSStatusItemSelectionPadding preferences. \
                    Menu bar apps and Control Center must relaunch, or you can log out and back in, \
                    for changes to take effect.
                    """
                )
            }

            FeatureCommandsSection(owner: .menuBar, anchor: .menuBarCommands)
                .settingsEnabled(settings.menuBarEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.menuBar)
        .task(id: settings.menuBarEnabled) {
            if settings.menuBarEnabled {
                mainApp.send(.refreshMenuBarLayout)
            }
        }
        .task(id: settings.menuBarAlwaysHiddenEnabled) {
            if settings.menuBarEnabled {
                mainApp.send(.refreshMenuBarLayout)
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                hasScreenRecording = Permissions.hasScreenRecording()
                hasAccessibility = Permissions.isAccessibilityTrusted()
                spacing = MenuBarSpacingStore.load()
                if settings.menuBarEnabled {
                    mainApp.send(.refreshMenuBarLayout)
                }
            }
        }
    }

    // MARK: - Visual Menu Bar Layout Board

    private var layoutEditor: some View {
        let visibleItems = menuBarStatus.items.filter { $0.section == .visible }
        let hiddenItems = menuBarStatus.items.filter { $0.section == .hidden }
        let alwaysHiddenItems = menuBarStatus.items.filter { $0.section == .alwaysHidden }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SettingsRowTitle(.menuBarMenuBar, "Menu bar layout")
                if menuBarStatus.isArranging {
                    ProgressView()
                        .controlSize(.small)
                    Text("Arranging…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    mainApp.send(.toggleMenuBarHidden)
                } label: {
                    Label(
                        menuBarStatus.isRevealed ? "Hide" : "Preview Bar",
                        systemImage: menuBarStatus.isRevealed ? "eye.slash" : "eye")
                }
                .controlSize(.small)
                .disabled(menuBarStatus.isArranging)

                Button {
                    mainApp.send(.refreshMenuBarLayout)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .controlSize(.small)
                .help("Rescan menu bar icons")
                .disabled(menuBarStatus.isArranging)

                Button("Reset") {
                    mainApp.send(.resetMenuBarDividers)
                }
                .controlSize(.small)
                .help("Put dividers back in default order")
                .disabled(menuBarStatus.isArranging)
            }

            MenuBarLayoutLane(
                title: String(localized: "Always Visible"),
                subtitle: String(localized: "Shown in your menu bar"),
                emptyHint: String(localized: "Drag icons here to keep them visible"),
                tint: .accentColor,
                section: .visible,
                items: visibleItems,
                allowsAlwaysHidden: settings.menuBarAlwaysHiddenEnabled,
                isBusy: menuBarStatus.isArranging,
                onMove: moveItem)

            MenuBarLayoutLane(
                title: String(localized: "Hidden"),
                subtitle: String(localized: "Revealed via click, hover, or floating panel"),
                emptyHint: String(localized: "Drag icons here or click any icon above to hide it"),
                tint: .secondary,
                section: .hidden,
                items: hiddenItems,
                allowsAlwaysHidden: settings.menuBarAlwaysHiddenEnabled,
                isBusy: menuBarStatus.isArranging,
                onMove: moveItem)

            if settings.menuBarAlwaysHiddenEnabled {
                MenuBarLayoutLane(
                    title: String(localized: "Always Hidden"),
                    subtitle: String(localized: "Shown only on Option-click or command"),
                    emptyHint: String(localized: "Drag icons here to keep them tucked away"),
                    tint: .orange,
                    section: .alwaysHidden,
                    items: alwaysHiddenItems,
                    allowsAlwaysHidden: true,
                    isBusy: menuBarStatus.isArranging,
                    onMove: moveItem)
            }

            Text(
                """
                Drag icons between sections or click an icon to toggle Hidden. \
                You can also ⌘-drag icons directly in the menu bar.
                """
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func moveItem(_ id: String, to section: MenuBarSection) {
        mainApp.send(.moveMenuBarItem(id: id, section: section))
    }

    // MARK: - Spacing & Permissions

    private var spacingBinding: Binding<Double> {
        Binding(
            get: { Double(spacing.effectiveSpacing) },
            set: { newValue in
                spacing.spacing = MenuBarSpacing.clamped(Int(newValue.rounded()))
                MenuBarSpacingStore.save(spacing)
            })
    }

    private var paddingBinding: Binding<Double> {
        Binding(
            get: { Double(spacing.effectiveSelectionPadding) },
            set: { newValue in
                spacing.selectionPadding = MenuBarSpacing.clamped(Int(newValue.rounded()))
                MenuBarSpacingStore.save(spacing)
            })
    }

    private func spacingLabel(_ value: Int?) -> String {
        guard let value else { return String(localized: "Default") }
        return String(localized: "\(value) pt")
    }

    private var accessibilityRow: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.lg) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.orange)
                .frame(width: SettingsListMetrics.iconSize)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Accessibility access required to arrange icons")
                    .foregroundStyle(.orange)
                Text("Valcast needs Accessibility permission to discover and move menu bar icons.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Theme.Spacing.lg)
            Button("Open System Settings") {
                Permissions.ensureAccessibility()
            }
        }
    }

    private var screenRecordingRow: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.lg) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .frame(width: SettingsListMetrics.iconSize)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Screen Recording access required for Menu Bar Panel")
                    .foregroundStyle(.orange)
                Text("Without it, hidden icons expand directly in the menu bar instead.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Theme.Spacing.lg)
            Button("Open System Settings") {
                Permissions.requestScreenRecording()
                Permissions.openScreenRecordingSettings()
            }
        }
    }
}

// MARK: - Layout Lanes & Chips

private struct MenuBarLayoutLane: View {
    let title: String
    let subtitle: String
    let emptyHint: String
    let tint: Color
    let section: MenuBarSection
    let items: [MenuBarLayoutItem]
    let allowsAlwaysHidden: Bool
    let isBusy: Bool
    let onMove: (String, MenuBarSection) -> Void

    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text("\(items.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(.quaternary))
                Spacer()
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Group {
                if items.isEmpty {
                    Text(emptyHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .center)
                } else {
                    MenuBarWrapLayout(spacing: 6) {
                        ForEach(items) { item in
                            MenuBarLayoutChip(
                                item: item,
                                allowsAlwaysHidden: allowsAlwaysHidden,
                                isBusy: isBusy,
                                onMove: onMove)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isDropTargeted ? tint.opacity(0.14) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor : Color.primary.opacity(0.08),
                        style: StrokeStyle(
                            lineWidth: isDropTargeted ? 1.5 : 1,
                            dash: items.isEmpty ? [4, 3] : []))
            )
            .dropDestination(for: String.self) { droppedIDs, _ in
                guard !isBusy, let id = droppedIDs.first else { return false }
                onMove(id, section)
                return true
            } isTargeted: { targeted in
                isDropTargeted = targeted
            }
        }
    }
}

private struct MenuBarLayoutChip: View {
    let item: MenuBarLayoutItem
    let allowsAlwaysHidden: Bool
    let isBusy: Bool
    let onMove: (String, MenuBarSection) -> Void

    @State private var hovered = false

    private var quickTarget: MenuBarSection {
        item.section == .visible ? .hidden : .visible
    }

    var body: some View {
        let chip = HStack(spacing: 5) {
            itemIcon
            Text(item.displayName)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            if item.isPinned {
                Image(systemName: "lock.fill")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
            } else if hovered, !isBusy {
                Image(systemName: quickTarget == .hidden ? "eye.slash" : "eye")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(hovered && !item.isPinned ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .onHover { hovered = $0 }
        .help(chipHelpText)

        if item.isPinned {
            chip
        } else {
            chip
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .onTapGesture {
                    guard !isBusy else { return }
                    onMove(item.id, quickTarget)
                }
                .draggable(item.id)
                .contextMenu {
                    if item.section != .visible {
                        Button("Move to Always Visible", systemImage: "eye") {
                            onMove(item.id, .visible)
                        }
                    }
                    if item.section != .hidden {
                        Button("Move to Hidden", systemImage: "eye.slash") {
                            onMove(item.id, .hidden)
                        }
                    }
                    if allowsAlwaysHidden, item.section != .alwaysHidden {
                        Button("Move to Always Hidden", systemImage: "eye.slash.fill") {
                            onMove(item.id, .alwaysHidden)
                        }
                    }
                }
        }
    }

    private var chipHelpText: String {
        if item.isPinned {
            return String(localized: "Pinned by macOS")
        }
        return quickTarget == .hidden
            ? String(localized: "Click or drag to hide \(item.displayName)")
            : String(localized: "Click or drag to show \(item.displayName)")
    }

    @ViewBuilder
    private var itemIcon: some View {
        if let appIcon = resolvedAppIcon {
            Image(nsImage: appIcon)
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
        } else {
            Image(systemName: symbolName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 14, height: 14)
        }
    }

    private var resolvedAppIcon: NSImage? {
        guard !MenuBarItem.isSystemHost(item.ownerName) else { return nil }
        if let bundleID = item.bundleID,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSRunningApplication(processIdentifier: item.ownerPID)?.icon
    }

    private var symbolName: String {
        switch item.identifier {
        case "com.apple.menuextra.wifi": "wifi"
        case "com.apple.menuextra.battery": "battery.100percent"
        case "com.apple.menuextra.clock": "clock"
        case "com.apple.menuextra.controlcenter": "switch.2"
        case "com.apple.menuextra.audiovideo": "video.fill"
        case "com.apple.menuextra.bluetooth": "dot.radiowaves.left.and.right"
        case "com.apple.menuextra.sound": "speaker.wave.2.fill"
        case "com.apple.menuextra.focus": "moon.fill"
        case "com.apple.menuextra.airdrop": "airplayaudio"
        default: "menubar.rectangle"
        }
    }
}

private struct MenuBarWrapLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            usedWidth = max(usedWidth, x + size.width)
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: min(usedWidth, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}
