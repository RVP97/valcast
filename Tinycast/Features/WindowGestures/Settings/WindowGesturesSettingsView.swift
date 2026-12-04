import SwiftUI

struct WindowGesturesSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppIndex.self) private var appIndex

    @State private var accessibilityTrusted = Permissions.isAccessibilityTrusted()
    @State private var systemTilesAtEdges = SystemWindowTiling.tilesAtScreenEdges
    @State private var pickingApp = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.windowGesturesEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .windowGesturesEnable,
                        title: "Enable Window Gestures",
                        subtitle: """
                            Control windows with two-finger swipes, pinches, and double-taps on \
                            titlebars, the menu bar, or the Dock.
                            """
                    )
                }

                if settings.windowGesturesEnabled && !accessibilityTrusted {
                    permissionRow
                }
            }
            .settingsAnchor(.windowGesturesEnable)

            FeatureCommandsSection(owner: .windowGestures, anchor: .windowGesturesCommands)
                .settingsEnabled(settings.windowGesturesEnabled)

            targetsSection(settings: $settings)
                .settingsEnabled(settings.windowGesturesEnabled)

            feedbackSection(settings: $settings)
                .settingsEnabled(settings.windowGesturesEnabled)

            actionsSection
                .settingsEnabled(settings.windowGesturesEnabled)

            exceptionsSection
                .settingsEnabled(settings.windowGesturesEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.windowGestures)
        .task {
            accessibilityTrusted = Permissions.isAccessibilityTrusted()
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                accessibilityTrusted = Permissions.isAccessibilityTrusted()
                systemTilesAtEdges = SystemWindowTiling.tilesAtScreenEdges
            }
        }
    }

    // MARK: - Sections

    private var permissionRow: some View {
        LabeledContent {
            Button("Grant Access…") {
                Permissions.openAccessibilitySettings()
            }
            .help("Opens Privacy & Security › Accessibility.")
        } label: {
            Label {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Accessibility access required")
                    Text("Required to read window titlebars and apply trackpad gestures.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var systemTilingRow: some View {
        LabeledContent {
            Button("Open Desktop & Dock…") {
                SystemWindowTiling.openDesktopAndDockSettings()
            }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("macOS is tiling dragged windows")
                    Text("Valcast stands aside until “Drag windows to screen edges to tile” is off.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func targetsSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.windowGesturesTitlebarEnabled) {
                SettingsRowTitle(.windowGesturesTargets, "Titlebar gestures")
                Text("Swipe, pinch, or double-tap on any window's titlebar or toolbar.")
            }

            Toggle(isOn: settings.windowGesturesMenuBarEnabled) {
                SettingsRowTitle(.windowGesturesTargets, "Menu bar gestures")
                Text("Perform gestures on the macOS menu bar to control the frontmost window.")
            }

            Toggle(isOn: settings.windowGesturesDockEnabled) {
                SettingsRowTitle(.windowGesturesTargets, "Dock gestures")
                Text("Swipe or pinch on a Dock icon to show, minimize, hide, or quit that app.")
            }

            Toggle(isOn: settings.windowGesturesDragSnapEnabled) {
                SettingsRowTitle(.windowGesturesTargets, "Drag to screen edges to snap")
                Text("Drag a window by its titlebar to an edge for a half, or a corner for a quarter.")
            }

            if self.settings.windowGesturesDragSnapEnabled, systemTilesAtEdges {
                systemTilingRow
            }

            Picker(selection: settings.windowGesturesSuperchargeModifier) {
                ForEach(WindowGestureModifier.allCases) { modifier in
                    Text(modifier.title).tag(modifier)
                }
            } label: {
                SettingsRowTitle(.windowGesturesTargets, "Supercharge modifier")
                Text("Hold this key to gesture anywhere inside a window, not just its titlebar.")
            }

            Picker(selection: settings.windowGesturesDisplaySwipeModifier) {
                ForEach(WindowGestureModifier.allCases) { modifier in
                    Text(modifier.title).tag(modifier)
                }
            } label: {
                SettingsRowTitle(.windowGesturesTargets, "Modifier swipe key")
                Text("Hold while swiping left or right to trigger your display or space swipe actions.")
            }

            VStack(alignment: .leading, spacing: 5) {
                SettingsRowTitle(.windowGesturesTargets, "Secondary & General modifiers")
                Text(
                    """
                    Hold ⇧ Shift while swiping for thirds, two-thirds, top/bottom halves, or ⇧ + pinch to quit. \
                    Hold ⌃ Control to close (↓), full screen (↑), switch spaces (←/→), or hide (double-tap). \
                    Combines freely with your Supercharge key.
                    """
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        } header: {
            SettingsSectionHeader(.windowGesturesTargets)
        }
    }

    @ViewBuilder
    private func feedbackSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.windowGesturesSensitivity) {
                ForEach(WindowGestureSensitivity.allCases) { sensitivity in
                    Text(sensitivity.title).tag(sensitivity)
                }
            } label: {
                SettingsRowTitle(.windowGesturesFeedback, "Gesture sensitivity")
                Text("Controls swipe distance and pinch threshold before an action engages.")
            }

            Toggle(isOn: settings.windowGesturesDiagonalsEnabled) {
                SettingsRowTitle(.windowGesturesFeedback, "Diagonal corner swipes")
                Text("Swipe toward any of the four corners to snap windows into quarters.")
            }

            Toggle(isOn: settings.windowGesturesPreviewEnabled) {
                SettingsRowTitle(.windowGesturesFeedback, "Preview overlay")
                Text("Shows a translucent destination frame or action badge while gesturing.")
            }

            Toggle(isOn: settings.windowGesturesHapticsEnabled) {
                SettingsRowTitle(.windowGesturesFeedback, "Tactile haptic feedback")
                Text("Plays a subtle trackpad click when entering or switching target zones.")
            }

            Toggle(
                isOn: Binding(
                    get: { self.settings.windowGesturesMappings.strongPinchQuitsApp },
                    set: { enabled in
                        var updated = self.settings.windowGesturesMappings
                        updated.setAction(enabled ? .quitApp : .none, for: .strongPinchIn)
                        self.settings.windowGesturesMappings = updated
                    }
                )
            ) {
                SettingsRowTitle(.windowGesturesFeedback, "Strong pinch-in quits app")
                Text("Keep pinching past Close Window to quit the target application.")
            }
        } header: {
            SettingsSectionHeader(.windowGesturesFeedback)
        }
    }

    @ViewBuilder
    private var actionsSection: some View {
        Section {
            ForEach(WindowGestureTrigger.grouped(), id: \.group) { groupSection in
                ForEach(groupSection.triggers) { trigger in
                    if trigger.group != .diagonalSwipes || settings.windowGesturesDiagonalsEnabled {
                        LabeledContent {
                            Picker(
                                trigger.title,
                                selection: Binding(
                                    get: { settings.windowGesturesMappings.action(for: trigger) },
                                    set: { newAction in
                                        var updated = settings.windowGesturesMappings
                                        updated.setAction(newAction, for: trigger)
                                        settings.windowGesturesMappings = updated
                                    }
                                )
                            ) {
                                ForEach(WindowGestureAction.allCases) { action in
                                    Text(action.title).tag(action)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 210)
                        } label: {
                            Label {
                                Text(trigger.title)
                            } icon: {
                                Image(systemName: trigger.sfSymbol)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if !settings.windowGesturesMappings.isDefault {
                HStack {
                    Spacer()
                    Button("Reset Default Gestures") {
                        settings.windowGesturesMappings = .default
                    }
                    .controlSize(.small)
                }
            }
        } header: {
            SettingsSectionHeader(.windowGesturesActions)
        }
    }

    @ViewBuilder
    private var exceptionsSection: some View {
        Section {
            ForEach(settings.windowGesturesExcludedBundleIDs, id: \.self) { bundleID in
                WindowGesturesExcludedAppRow(bundleID: bundleID) {
                    removeExcludedApp(bundleID)
                }
            }

            Button("Add Application…") { pickingApp = true }
                .popover(isPresented: $pickingApp, arrowEdge: .bottom) {
                    AppPickerPopover(
                        excluded: Set(settings.windowGesturesExcludedBundleIDs)
                    ) { bundleID in
                        addExcludedApp(bundleID)
                        pickingApp = false
                    }
                }
        } header: {
            SettingsSectionHeader(.windowGesturesExceptions)
        } footer: {
            Text(
                "Exclude games, remote desktop clients, or design tools where trackpad gestures should pass through untouched."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private func addExcludedApp(_ bundleID: String) {
        var list = settings.windowGesturesExcludedBundleIDs
        guard !list.contains(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame }) else {
            return
        }
        list.append(bundleID)
        settings.windowGesturesExcludedBundleIDs = list
    }

    private func removeExcludedApp(_ bundleID: String) {
        settings.windowGesturesExcludedBundleIDs.removeAll {
            $0.caseInsensitiveCompare(bundleID) == .orderedSame
        }
    }
}

private struct WindowGesturesExcludedAppRow: View {
    let bundleID: String
    let onRemove: () -> Void

    @Environment(AppIndex.self) private var appIndex

    var body: some View {
        let (name, icon) = AppPresentation.resolve(bundleID: bundleID, in: appIndex)
        LabeledContent {
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(name) exclusion")
        } label: {
            Label {
                Text(name).lineLimit(1)
            } icon: {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: SettingsListMetrics.iconSize, height: SettingsListMetrics.iconSize)
            }
        }
    }
}
