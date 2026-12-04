import SwiftUI

struct FilePreviewSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.filePreviewEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .filePreviewEnable,
                        title: "Enable File Preview",
                        subtitle:
                            "Preview source code, Markdown, JSON, CSV, archives, notebooks, fonts, SQLite, PDFs, media, and binaries in one fast native window."
                    )
                }

                if settings.filePreviewEnabled {
                    LabeledContent {
                        Button("Preview File…") {
                            mainApp.send(.previewFile)
                        }
                    } label: {
                        SettingsRowTitle(.filePreviewEnable, "Try Universal Preview")
                        Text("Zero background watchers; all memory releases the instant the window closes.")
                    }
                }
            }
            .settingsAnchor(.filePreviewEnable)

            FeatureCommandsSection(owner: .filePreview, anchor: .filePreviewCommands)
                .settingsEnabled(settings.filePreviewEnabled)

            integrationSection(settings: $settings)
                .settingsEnabled(settings.filePreviewEnabled)

            appearanceSection(settings: $settings)
                .settingsEnabled(settings.filePreviewEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.filePreview)
    }

    @ViewBuilder
    private func integrationSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.filePreviewReplacesFileSearchQuickLook) {
                SettingsRowTitle(.filePreviewIntegration, "Use Universal Preview for ⌘Y in File Search")
                Text("Pressing ⌘Y on a File Search result opens Universal File Preview instead of Quick Look.")
            }

            Toggle(isOn: settings.filePreviewReplacesShelfQuickLook) {
                SettingsRowTitle(.filePreviewIntegration, "Use Universal Preview in Shelf")
                Text("Previewing files from a floating Shelf opens Universal File Preview.")
            }

            Toggle(isOn: settings.filePreviewReplacesFinderSpace) {
                SettingsRowTitle(.filePreviewIntegration, "Use Universal Preview on Space in Finder")
                Text(
                    """
                    Pressing Space on a selected file in Finder opens Universal File Preview \
                    instead of Quick Look. Skips text fields, renaming, and dialogs.
                    """
                )
            }
        } header: {
            SettingsSectionHeader(.filePreviewIntegration)
        }
    }

    @ViewBuilder
    private func appearanceSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.filePreviewCodeFontSize) {
                ForEach(FilePreviewCodeFontSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            } label: {
                SettingsRowTitle(.filePreviewAppearance, "Code font size")
                Text("Applied to syntax-highlighted code, raw source, and hex views.")
            }

            Toggle(isOn: settings.filePreviewWordWrap) {
                SettingsRowTitle(.filePreviewAppearance, "Wrap long code lines")
                Text("Wraps code lines to the window width by default; toggleable per file.")
            }

            Toggle(isOn: settings.filePreviewShowInspector) {
                SettingsRowTitle(.filePreviewAppearance, "Show metadata inspector by default")
                Text("Opens the EXIF, file signature, permissions, and SHA-256 sidebar automatically.")
            }

            Picker(selection: settings.filePreviewImageBackdrop) {
                ForEach(FilePreviewBackdropStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            } label: {
                SettingsRowTitle(.filePreviewAppearance, "Default image backdrop")
                Text("Canvas background behind transparent images and SVGs.")
            }
        } header: {
            SettingsSectionHeader(.filePreviewAppearance)
        }
    }
}
