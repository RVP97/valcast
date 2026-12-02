import SwiftUI

struct TimersSettingsSection: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Section {
            Toggle(isOn: $settings.timersPlaySound) {
                SettingsRowTitle(.utilitiesTimers, "Play a sound when a timer ends")
                Text("A notification is shown either way.")
            }
        } header: {
            SettingsSectionHeader(.utilitiesTimers)
        }
    }
}
