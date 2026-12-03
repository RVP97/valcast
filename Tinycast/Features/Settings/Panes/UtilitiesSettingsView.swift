import SwiftUI

/// Timers and Processes & Ports: small tools that each need a switch or two.
struct UtilitiesSettingsView: View {
    var body: some View {
        Form {
            FeatureCommandsSection(owner: .utilities, anchor: .utilitiesCommands)
            TimersSettingsSection()
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.utilities)
    }
}
