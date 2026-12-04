import SwiftUI

struct ShelfSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.shelfEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .shelfShelf, title: "Enable Shelf",
                        subtitle: "Floating drag-and-drop shelves for files, images, text and links.")
                }
            }
            .settingsAnchor(.shelfShelf)

            Section {
                Toggle(isOn: $settings.shelfShakeToSummon) {
                    SettingsRowTitle(.shelfActivation, "Shake Cursor to Summon")
                    Text("Shake the cursor while dragging files, images, text or links.")
                }
                .settingsEnabled(settings.shelfEnabled)

                Picker(selection: $settings.shelfShakeSensitivity) {
                    ForEach(ShelfShakeSensitivity.allCases, id: \.self) { level in
                        Text(level.title).tag(level)
                    }
                } label: {
                    SettingsRowTitle(.shelfActivation, "Shake Sensitivity")
                }
                .settingsEnabled(settings.shelfEnabled && settings.shelfShakeToSummon)

                Picker(selection: $settings.shelfShakeModifier) {
                    ForEach(ShelfShakeModifier.allCases, id: \.self) { modifier in
                        Text(modifier.title).tag(modifier)
                    }
                } label: {
                    SettingsRowTitle(.shelfActivation, "Trigger Key")
                    Text("Press while dragging to summon a shelf immediately. Shaking works anytime.")
                }
                .settingsEnabled(settings.shelfEnabled && settings.shelfShakeToSummon)

                Toggle(isOn: $settings.shelfShowsInMenuBar) {
                    SettingsRowTitle(.shelfActivation, "Show in Menu Bar")
                    Text("Click to open a new shelf, drop files onto it, or right-click for open shelves.")
                }
                .settingsEnabled(settings.shelfEnabled)
            } header: {
                SettingsSectionHeader(.shelfActivation)
            }

            Section {
                Toggle(isOn: $settings.shelfAutoCloseWhenEmpty) {
                    SettingsRowTitle(.shelfBehavior, "Auto-Close When Emptied")
                    Text("Closes an unpinned shelf after all items have been dragged out.")
                }
                .settingsEnabled(settings.shelfEnabled)

                Picker(selection: $settings.shelfDefaultLayout) {
                    ForEach(ShelfLayoutMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    SettingsRowTitle(.shelfBehavior, "Default View")
                }
                .settingsEnabled(settings.shelfEnabled)

                Picker(selection: $settings.shelfDefaultResizePreset) {
                    ForEach(ShelfImageResizePreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                } label: {
                    SettingsRowTitle(.shelfBehavior, "Default Resize Preset")
                    Text("Used when dropping images onto the Resize Instant Action.")
                }
                .settingsEnabled(settings.shelfEnabled)
            } header: {
                SettingsSectionHeader(.shelfBehavior)
            }

            Section {
                ForEach(ShelfInstantActionID.allCases) { action in
                    Toggle(isOn: instantActionBinding(for: action)) {
                        Label(action.title, systemImage: action.systemImage)
                    }
                }
            } header: {
                SettingsSectionHeader(.shelfInstantActions)
            } footer: {
                Text("Shown at the bottom of an open shelf while dragging items over it.")
            }
            .settingsEnabled(settings.shelfEnabled)

            FeatureCommandsSection(owner: .shelf, anchor: .shelfCommands)
                .settingsEnabled(settings.shelfEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.shelf)
    }

    private func instantActionBinding(for action: ShelfInstantActionID) -> Binding<Bool> {
        Binding(
            get: {
                ShelfInstantActionID.decode(from: settings.shelfInstantActions).contains(action)
            },
            set: { enabled in
                var current = ShelfInstantActionID.decode(from: settings.shelfInstantActions)
                if enabled {
                    if !current.contains(action) { current.append(action) }
                } else {
                    current.removeAll { $0 == action }
                }
                settings.shelfInstantActions = current.map(\.rawValue)
            }
        )
    }
}
