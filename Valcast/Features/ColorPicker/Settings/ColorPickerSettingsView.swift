import SwiftUI

struct ColorPickerSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = ColorPickerStore()

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.colorPickerEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Color Picker")
                        Text("Sample any color on screen with macOS's native loupe and browse picked color history.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Format") {
                Picker("Default copy format", selection: $settings.colorPickerFormat) {
                    ForEach(ColorPickerFormat.allCases) { format in
                        Text(format.title).tag(format.rawValue)
                    }
                }
            }
            .settingsEnabled(settings.colorPickerEnabled)

            FeatureCommandsSection(owner: .colorPicker, anchor: .colorPickerCommands)
                .settingsEnabled(settings.colorPickerEnabled)

            Section("History") {
                LabeledContent("Saved Colors") {
                    HStack(spacing: Theme.Spacing.md) {
                        Text("\(store.items.count)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Button("Clear History", role: .destructive) {
                            store.clear()
                        }
                        .disabled(store.items.isEmpty)
                    }
                }
            }
            .settingsEnabled(settings.colorPickerEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.colorPicker)
    }
}
