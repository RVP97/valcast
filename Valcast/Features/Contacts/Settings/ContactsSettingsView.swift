import AppKit
import SwiftUI

struct ContactsSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = ContactsStore()

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: enabledBinding) {
                    SettingsFeatureToggleLabel(
                        anchor: .contactsContacts, title: "Search contacts from Valcast",
                        subtitle: "Find a person and email, call or message them. Nothing leaves this Mac.")
                }
                Toggle("Show in launcher", isOn: $settings.contactsShowInLauncher)
                    .settingsEnabled(settings.contactsEnabled)
            }
            .settingsAnchor(.contactsContacts)

            if settings.contactsEnabled, store.access == .notDetermined {
                Section {
                    SettingsRow(
                        title: String(localized: "Contacts access is needed"),
                        subtitle: String(localized: "Needed to search your contacts.")
                    ) {
                        Button("Allow Contacts Access…") { requestAccess() }
                    }
                }
            } else if settings.contactsEnabled, store.access == .denied {
                Section {
                    SettingsRow(
                        title: String(localized: "Contacts access is off"),
                        subtitle: String(localized: "Allow it in Privacy & Security ▸ Contacts.")
                    ) {
                        Button("Open System Settings…") { ContactsCoordinator.openPrivacySettings() }
                    }
                }
            }

            FeatureCommandsSection(owner: .contacts, anchor: .contactsCommands)
                .settingsEnabled(settings.contactsEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.contacts)
        .task {
            store.refreshAccess()
            // Access is granted in System Settings, so coming back here re-reads it.
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                store.refreshAccess()
            }
        }
    }

    /// Turning it on is the consent, so access is asked for right away rather than on first search.
    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settings.contactsEnabled },
            set: { enabled in
                settings.contactsEnabled = enabled
                if enabled { requestAccess() }
            })
    }

    private func requestAccess() {
        store.refreshAccess()
        guard store.access == .notDetermined else { return }
        Task { _ = await store.requestAccess() }
    }
}
