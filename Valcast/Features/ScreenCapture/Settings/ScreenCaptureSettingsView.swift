import AVFoundation
import AppKit
import SwiftUI

struct ScreenCaptureSettingsView: View {
    @Environment(ScreenCaptureCoordinator.self) private var coordinator
    @Environment(AppSettings.self) private var settings
    @State private var hasScreenRecording = Permissions.hasScreenRecording()
    @State private var microphones: [ScreenCaptureMicrophoneOption] = []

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
                            action: coordinator.resetScreenshotFolder)
                    }
                    Button("Choose…", action: coordinator.chooseScreenshotFolder)
                } label: {
                    SettingsRowTitle(.screenCaptureOptions, "Screenshots Folder")
                    Text(
                        (coordinator.screenshotFolder.path as NSString)
                            .abbreviatingWithTildeInPath)
                }
                .settingsEnabled(settings.screenCaptureSavesScreenshots)
                Toggle(isOn: $settings.screenCaptureQuickAccess) {
                    SettingsRowTitle(.screenCaptureOptions, "Show Quick Access after a screenshot")
                    Text("A preview to copy, save, open or drag out waits in a corner of the screen.")
                }
                Picker(selection: $settings.screenCaptureQuickAccessCorner) {
                    ForEach(ScreenCaptureQuickAccessCorner.allCases) { corner in
                        Text(corner.title).tag(corner)
                    }
                } label: {
                    SettingsRowTitle(.screenCaptureOptions, "Quick Access Position")
                }
                .settingsEnabled(settings.screenCaptureQuickAccess)
                Picker(selection: $settings.screenCaptureTimerDelay) {
                    ForEach(ScreenCaptureTimerDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                } label: {
                    SettingsRowTitle(.screenCaptureOptions, "Self-Timer")
                }
                Toggle(isOn: $settings.screenCaptureFreezeScreen) {
                    SettingsRowTitle(.screenCaptureOptions, "Freeze screen during area selection")
                    Text("Keeps open menus and hover tooltips still while you drag.")
                }
                Toggle(isOn: $settings.screenCaptureHideDesktopIcons) {
                    SettingsRowTitle(.screenCaptureOptions, "Hide desktop icons while capturing")
                    Text("Temporarily clears desktop clutter and restores it right after.")
                }
                Picker(selection: $settings.screenCaptureRecordingFormat) {
                    ForEach(ScreenCaptureRecordingFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                } label: {
                    SettingsRowTitle(.screenCaptureOptions, "Recording Format")
                }
                Picker(selection: $settings.screenCaptureRecordingCountdown) {
                    ForEach(ScreenCaptureTimerDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                } label: {
                    SettingsRowTitle(.screenCaptureOptions, "Recording Countdown")
                    Text("Time to get ready before a recording starts.")
                }
                Toggle(isOn: $settings.screenCaptureRecordingAudio) {
                    SettingsRowTitle(.screenCaptureOptions, "Record system audio")
                    Text("Captures what your Mac plays in MP4 recordings, except Valcast’s own sounds.")
                }
                .settingsEnabled(settings.screenCaptureRecordingFormat == .mp4)
                Picker(selection: $settings.screenCaptureMicrophone) {
                    Text("Off").tag(ScreenCaptureMicrophone.off)
                    Text("System Default").tag(ScreenCaptureMicrophone.systemDefault)
                    if case .device(let id) = settings.screenCaptureMicrophone,
                        !microphones.contains(where: { $0.id == id })
                    {
                        Text("Unavailable Microphone").tag(settings.screenCaptureMicrophone)
                    }
                    Divider()
                    ForEach(microphones) { microphone in
                        Text(verbatim: microphone.name).tag(ScreenCaptureMicrophone.device(microphone.id))
                    }
                } label: {
                    SettingsRowTitle(.screenCaptureOptions, "Microphone")
                    Text("Your voice and system audio are mixed into one track.")
                }
                .settingsEnabled(settings.screenCaptureRecordingFormat == .mp4)
                Toggle(isOn: $settings.screenCaptureSavesRecordings) {
                    SettingsRowTitle(.screenCaptureOptions, "Save recordings to a folder")
                    Text("Recordings are always copied to the clipboard.")
                }
            } header: {
                SettingsSectionHeader(.screenCaptureOptions)
            }
            .settingsEnabled(settings.screenCaptureEnabled)

            FeatureCommandsSection(owner: .screenCapture, anchor: .screenCaptureCommands)
                .settingsEnabled(settings.screenCaptureEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.screenCapture)
        .task { microphones = ScreenCaptureMicrophoneOption.available() }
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

extension ScreenCaptureQuickAccessCorner {
    var title: String {
        switch self {
        case .bottomLeft: String(localized: "Bottom Left")
        case .bottomRight: String(localized: "Bottom Right")
        case .topLeft: String(localized: "Top Left")
        case .topRight: String(localized: "Top Right")
        }
    }
}

/// An audio input the Microphone picker lists by name.
struct ScreenCaptureMicrophoneOption: Identifiable {
    let id: String
    let name: String

    static func available() -> [Self] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices.map { Self(id: $0.uniqueID, name: $0.localizedName) }
    }
}

extension ScreenCaptureTimerDelay {
    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .three: String(localized: "3 seconds")
        case .five: String(localized: "5 seconds")
        case .ten: String(localized: "10 seconds")
        }
    }
}

extension ScreenCaptureRecordingFormat {
    var title: String {
        switch self {
        case .mp4: String(localized: "MP4 Video (60 fps)")
        case .gif: String(localized: "Animated GIF (15 fps)")
        }
    }
}
