import SwiftUI

struct KeepAwakeSettingsSection: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Section {
            Picker(selection: $settings.keepAwakeMode) {
                ForEach(KeepAwakeMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowTitle(.utilitiesKeepAwake, "Prevent")
                Text("Letting the display sleep saves power while downloads and builds keep running.")
            }
            Toggle(isOn: $settings.keepAwakeShowsInMenuBar) {
                SettingsRowTitle(.utilitiesKeepAwake, "Show in menu bar")
                Text("A cup in the menu bar while your Mac is kept awake.")
            }
        } header: {
            SettingsSectionHeader(.utilitiesKeepAwake)
        }
    }
}

extension KeepAwakeMode {
    var title: String {
        switch self {
        case .display: String(localized: "Display and system sleep")
        case .system: String(localized: "System sleep only")
        }
    }
}
