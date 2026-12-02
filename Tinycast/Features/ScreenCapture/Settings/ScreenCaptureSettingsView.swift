import AppKit
import SwiftUI

struct ScreenCaptureSettingsView: View {
    @Environment(AppCore.self) private var core
    @Environment(AppSettings.self) private var settings
    @State private var hasScreenRecording = Permissions.hasScreenRecording()

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.screenCaptureEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .screenCaptureScreenCapture, title: "Enable Screen Capture",
                        subtitle: "Copy text, codes or a screenshot from any part of the screen.")
                }
                if settings.screenCaptureEnabled, !hasScreenRecording {
                    permissionRow
                }
            }
            .settingsAnchor(.screenCaptureScreenCapture)

            Section {
                Toggle(isOn: $settings.screenCaptureDetectsCodes) {
                    SettingsRowTitle(.screenCaptureOptions, "Copy QR codes and barcodes")
                    Text("Capture Text copies a code’s contents instead of the text around it.")
                }
                Toggle(isOn: $settings.screenCaptureSavesScreenshots) {
                    SettingsRowTitle(.screenCaptureOptions, "Save screenshots to a folder")
                    Text("Screenshots are always copied to the clipboard.")
                }
                LabeledContent {
                    if settings.screenCaptureFolder != nil {
                        Button(
                            String(
                                localized: "screen-capture-use-default-folder",
                                defaultValue: "Use Default"),
                            action: core.screenCaptureCoordinator.resetScreenshotFolder)
                    }
                    Button("Choose…", action: core.screenCaptureCoordinator.chooseScreenshotFolder)
                } label: {
                    SettingsRowTitle(.screenCaptureOptions, "Screenshots Folder")
                    Text(
                        (core.screenCaptureCoordinator.screenshotFolder.path as NSString)
                            .abbreviatingWithTildeInPath)
                }
                .settingsEnabled(settings.screenCaptureSavesScreenshots)
            } header: {
                SettingsSectionHeader(.screenCaptureOptions)
            }
            .settingsEnabled(settings.screenCaptureEnabled)

            FeatureCommandsSection(owner: .screenCapture, anchor: .screenCaptureCommands)
                .settingsEnabled(settings.screenCaptureEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.screenCapture)
        .task {
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                hasScreenRecording = Permissions.hasScreenRecording()
            }
        }
    }

    private var permissionRow: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.lg) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .frame(width: SettingsListMetrics.iconSize)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Screen Recording access required")
                    .foregroundStyle(.orange)
                Text("Needed to read the area you select.")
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
