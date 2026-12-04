import SwiftUI

struct MouseScrollSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppIndex.self) private var appIndex

    @State private var accessibilityTrusted = Permissions.isAccessibilityTrusted()
    @State private var inputMonitoringGranted = Permissions.hasInputMonitoring()
    @State private var pickingApp = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.mouseScrollEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .mouseScrollEnable, title: "Enable Mouse Scroll",
                        subtitle:
                            "Smooth 120 Hz scrolling, independent direction, modifiers, and side buttons for external mice."
                    )
                }

                if settings.mouseScrollEnabled && (!accessibilityTrusted || !inputMonitoringGranted) {
                    permissionRow
                }
            }
            .settingsAnchor(.mouseScrollEnable)

            FeatureCommandsSection(owner: .mouseScroll, anchor: .mouseScrollCommands)
                .settingsEnabled(settings.mouseScrollEnabled)

            directionSection(settings: $settings)
                .settingsEnabled(settings.mouseScrollEnabled)

            smoothSection(settings: $settings)
                .settingsEnabled(settings.mouseScrollEnabled)

            modifiersSection(settings: $settings)
                .settingsEnabled(settings.mouseScrollEnabled)

            buttonsSection(settings: $settings)
                .settingsEnabled(settings.mouseScrollEnabled)

            exceptionsSection(settings: $settings)
                .settingsEnabled(settings.mouseScrollEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.mouseScroll)
        .task {
            refreshPermissions()
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                refreshPermissions()
            }
        }
    }

    // MARK: - Sections

    private var permissionRow: some View {
        LabeledContent {
            HStack(spacing: Theme.Spacing.sm) {
                if !accessibilityTrusted {
                    Button("Grant Access…") {
                        Permissions.openAccessibilitySettings()
                    }
                    .help("Opens Privacy & Security › Accessibility.")
                }
                if !inputMonitoringGranted {
                    Button("Input Monitoring…") {
                        openInputMonitoringSettings()
                    }
                    .help("Opens Privacy & Security › Input Monitoring.")
                }
            }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Accessibility access required")
                    Text("Required to intercept mouse wheel ticks and emit smooth scroll events.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private func directionSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.mouseScrollReverseVertical) {
                SettingsRowTitle(.mouseScrollDirection, "Reverse vertical scroll")
                Text("Flips mouse wheel direction without changing trackpad Natural scrolling.")
            }

            Toggle(isOn: settings.mouseScrollReverseHorizontal) {
                SettingsRowTitle(.mouseScrollDirection, "Reverse horizontal scroll")
                Text("Flips mouse wheel tilt and Shift-scroll horizontal direction independently.")
            }
        } header: {
            SettingsSectionHeader(.mouseScrollDirection)
        }
    }

    @ViewBuilder
    private func smoothSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.mouseScrollSmoothEnabled) {
                SettingsRowTitle(.mouseScrollSmooth, "Smooth scrolling")
                Text("Interpolates notched mouse wheel ticks into 120 Hz continuous scrolling.")
            }

            Picker(
                selection: Binding(
                    get: { self.settings.mouseScrollPreset },
                    set: { applyPreset($0) }
                )
            ) {
                ForEach(MouseScrollPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            } label: {
                SettingsRowTitle(.mouseScrollSmooth, "Feel preset")
                Text("Applies tuned step size, glide smoothness, and rapid-scroll acceleration.")
            }
            .disabled(!self.settings.mouseScrollSmoothEnabled)

            LabeledContent {
                HStack(spacing: Theme.Spacing.md) {
                    Slider(
                        value: Binding(
                            get: { Double(effectiveStepSize) },
                            set: { newValue in
                                self.settings.mouseScrollPreset = .custom
                                self.settings.mouseScrollStepSize = MouseScrollBounds.clampedStepSize(
                                    Int(newValue.rounded()))
                            }
                        ),
                        in: Double(MouseScrollBounds.stepSizeRange.lowerBound)...Double(
                            MouseScrollBounds.stepSizeRange.upperBound),
                        step: 2
                    )
                    .frame(width: 150)
                    Text("\(effectiveStepSize) px")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                SettingsRowTitle(.mouseScrollSmooth, "Step size")
                Text("Distance scrolled for each discrete wheel notch.")
            }
            .disabled(!self.settings.mouseScrollSmoothEnabled)

            LabeledContent {
                HStack(spacing: Theme.Spacing.md) {
                    Slider(
                        value: Binding(
                            get: { Double(effectiveDurationMs) },
                            set: { newValue in
                                self.settings.mouseScrollPreset = .custom
                                self.settings.mouseScrollDurationMs = MouseScrollBounds.clampedDurationMs(
                                    Int(newValue.rounded()))
                            }
                        ),
                        in: Double(MouseScrollBounds.durationMsRange.lowerBound)...Double(
                            MouseScrollBounds.durationMsRange.upperBound),
                        step: 10
                    )
                    .frame(width: 150)
                    Text("\(effectiveDurationMs) ms")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                SettingsRowTitle(.mouseScrollSmooth, "Smoothness")
                Text("Lower values stop crisply; higher values glide longer.")
            }
            .disabled(!self.settings.mouseScrollSmoothEnabled)

            LabeledContent {
                HStack(spacing: Theme.Spacing.md) {
                    Slider(
                        value: Binding(
                            get: { Double(effectiveAccelerationPercent) },
                            set: { newValue in
                                self.settings.mouseScrollPreset = .custom
                                self.settings.mouseScrollAccelerationPercent =
                                    MouseScrollBounds.clampedAccelerationPercent(Int(newValue.rounded()))
                            }
                        ),
                        in: Double(MouseScrollBounds.accelerationPercentRange.lowerBound)...Double(
                            MouseScrollBounds.accelerationPercentRange.upperBound),
                        step: 10
                    )
                    .frame(width: 150)
                    Text(accelerationLabel(effectiveAccelerationPercent))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                SettingsRowTitle(.mouseScrollSmooth, "Rapid-scroll acceleration")
                Text("Peak multiplier reached during fast consecutive wheel flicks.")
            }
            .disabled(!self.settings.mouseScrollSmoothEnabled)
        } header: {
            SettingsSectionHeader(.mouseScrollSmooth)
        }
    }

    @ViewBuilder
    private func modifiersSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.mouseScrollHorizontalModifier) {
                ForEach(MouseScrollModifier.allCases) { modifier in
                    Text(modifier.title).tag(modifier)
                }
            } label: {
                SettingsRowTitle(.mouseScrollModifiers, "Horizontal scroll")
                Text("Hold while scrolling to pan horizontally.")
            }

            Picker(selection: settings.mouseScrollBoostModifier) {
                ForEach(MouseScrollModifier.allCases) { modifier in
                    Text(modifier.title).tag(modifier)
                }
            } label: {
                SettingsRowTitle(.mouseScrollModifiers, "Speed boost")
                Text("Hold while scrolling to move faster through long documents.")
            }

            Picker(selection: settings.mouseScrollBoostMultiplier) {
                ForEach(MouseScrollBounds.boostMultiplierRange, id: \.self) { factor in
                    Text("\(factor)×").tag(factor)
                }
            } label: {
                SettingsRowTitle(.mouseScrollModifiers, "Boost multiplier")
            }
            .disabled(self.settings.mouseScrollBoostModifier == .none)

            Picker(selection: settings.mouseScrollBypassModifier) {
                ForEach(MouseScrollModifier.allCases) { modifier in
                    Text(modifier.title).tag(modifier)
                }
            } label: {
                SettingsRowTitle(.mouseScrollModifiers, "Bypass Mouse Scroll")
                Text("Passes raw wheel events through untouched so ⌘+Scroll zoom stays native.")
            }
        } header: {
            SettingsSectionHeader(.mouseScrollModifiers)
        }
    }

    @ViewBuilder
    private func buttonsSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.mouseScrollSideButtons) {
                ForEach(MouseScrollSideButtonMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowTitle(.mouseScrollButtons, "Side buttons")
                Text("Maps mouse buttons 4 and 5 to Back (⌘[) and Forward (⌘]) navigation.")
            }

            Picker(selection: settings.mouseScrollMiddleClickAction) {
                ForEach(MouseScrollMiddleClickAction.allCases) { action in
                    Text(action.title).tag(action)
                }
            } label: {
                SettingsRowTitle(.mouseScrollButtons, "Middle click")
                Text("Optional action triggered by pressing the scroll wheel button.")
            }
        } header: {
            SettingsSectionHeader(.mouseScrollButtons)
        }
    }

    @ViewBuilder
    private func exceptionsSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.mouseScrollExceptionMode) {
                ForEach(MouseScrollExceptionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowTitle(.mouseScrollExceptions, "Exception mode")
            }

            ForEach(self.settings.mouseScrollAppRules) { rule in
                MouseScrollAppRuleRow(
                    rule: rule,
                    showsScope: self.settings.mouseScrollExceptionMode == .blocklist,
                    onChangeScope: { newScope in
                        updateScope(for: rule.bundleID, scope: newScope)
                    },
                    onRemove: {
                        removeRule(bundleID: rule.bundleID)
                    }
                )
            }

            Button("Add Application…") { pickingApp = true }
                .popover(isPresented: $pickingApp, arrowEdge: .bottom) {
                    AppPickerPopover(
                        excluded: Set(self.settings.mouseScrollAppRules.map(\.bundleID))
                    ) { bundleID in
                        addRule(bundleID: bundleID)
                        pickingApp = false
                    }
                }
        } header: {
            SettingsSectionHeader(.mouseScrollExceptions)
        } footer: {
            Text(
                self.settings.mouseScrollExceptionMode == .blocklist
                    ? "Exclude games, CAD apps, terminals, or remote desktop clients from smoothing or reversal."
                    : "Mouse Scroll only modifies events while one of these apps is frontmost."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private var effectiveStepSize: Int {
        settings.mouseScrollPreset == .custom
            ? settings.mouseScrollStepSize
            : settings.mouseScrollPreset.defaultStepSize
    }

    private var effectiveDurationMs: Int {
        settings.mouseScrollPreset == .custom
            ? settings.mouseScrollDurationMs
            : settings.mouseScrollPreset.defaultDurationMs
    }

    private var effectiveAccelerationPercent: Int {
        settings.mouseScrollPreset == .custom
            ? settings.mouseScrollAccelerationPercent
            : settings.mouseScrollPreset.defaultAccelerationPercent
    }

    private func applyPreset(_ preset: MouseScrollPreset) {
        settings.mouseScrollPreset = preset
        guard preset != .custom else { return }
        settings.mouseScrollStepSize = preset.defaultStepSize
        settings.mouseScrollDurationMs = preset.defaultDurationMs
        settings.mouseScrollAccelerationPercent = preset.defaultAccelerationPercent
    }

    private func accelerationLabel(_ percent: Int) -> String {
        if percent <= 100 { return String(localized: "Off") }
        let tenths = Double(percent) / 100.0
        return String(format: "%.1f×", tenths)
    }

    private func addRule(bundleID: String) {
        var rules = settings.mouseScrollAppRules
        guard !rules.contains(where: { $0.bundleID.lowercased() == bundleID.lowercased() }) else {
            return
        }
        rules.append(MouseScrollAppRule(bundleID: bundleID, scope: .all))
        settings.mouseScrollAppRules = rules
    }

    private func updateScope(for bundleID: String, scope: MouseScrollExceptionScope) {
        var rules = settings.mouseScrollAppRules
        guard let index = rules.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        rules[index].scope = scope
        settings.mouseScrollAppRules = rules
    }

    private func removeRule(bundleID: String) {
        settings.mouseScrollAppRules.removeAll { $0.bundleID == bundleID }
    }

    private func refreshPermissions() {
        accessibilityTrusted = Permissions.isAccessibilityTrusted()
        inputMonitoringGranted = Permissions.hasInputMonitoring()
    }

    private func openInputMonitoringSettings() {
        guard
            let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        else { return }
        NSWorkspace.shared.open(url)
    }
}

private struct MouseScrollAppRuleRow: View {
    let rule: MouseScrollAppRule
    let showsScope: Bool
    let onChangeScope: (MouseScrollExceptionScope) -> Void
    let onRemove: () -> Void

    @Environment(AppIndex.self) private var appIndex

    var body: some View {
        let (name, icon) = AppPresentation.resolve(bundleID: rule.bundleID, in: appIndex)
        LabeledContent {
            HStack(spacing: Theme.Spacing.sm) {
                if showsScope {
                    Picker(
                        "Exception scope",
                        selection: Binding(
                            get: { rule.scope },
                            set: { onChangeScope($0) }
                        )
                    ) {
                        ForEach(MouseScrollExceptionScope.allCases) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(maxWidth: 130)
                }

                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(name) rule")
            }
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
