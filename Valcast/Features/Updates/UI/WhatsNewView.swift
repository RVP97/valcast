import SwiftUI

struct WhatsNewView: View {
    let entries: [ReleaseNoteEntry]
    let runningVersion: AppVersion?
    let availableRelease: AvailableRelease?
    let initialVersion: AppVersion?
    let onInstallUpdate: () -> Void
    let onClose: () -> Void

    @State private var selectedID: String

    init(
        entries: [ReleaseNoteEntry],
        runningVersion: AppVersion?,
        availableRelease: AvailableRelease?,
        initialVersion: AppVersion?,
        onInstallUpdate: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.entries = entries
        self.runningVersion = runningVersion
        self.availableRelease = availableRelease
        self.initialVersion = initialVersion
        self.onInstallUpdate = onInstallUpdate
        self.onClose = onClose
        let initial = ReleaseNotesCatalog.preferredSelection(
            requested: initialVersion,
            running: runningVersion,
            in: entries
        )
        _selectedID = State(initialValue: initial?.id ?? entries.first?.id ?? "")
    }

    private var selectedEntry: ReleaseNoteEntry? {
        entries.first { $0.id == selectedID } ?? entries.first
    }

    private var canInstallSelected: Bool {
        guard let availableRelease, let selectedEntry else { return false }
        return availableRelease.version == selectedEntry.version
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if entries.count > 1 {
                versionStrip
                    .padding(.top, Theme.Spacing.md)
            }
            Divider()
                .overlay(Theme.Colors.separator)
                .padding(.top, Theme.Spacing.lg)

            if let entry = selectedEntry {
                ScrollView {
                    releaseBody(entry)
                        .padding(.horizontal, Theme.Spacing.xxl)
                        .padding(.vertical, Theme.Spacing.xl)
                }
            }

            Divider()
                .overlay(Theme.Colors.separator)
            footer
        }
        .background { BrandArtwork.Atmosphere().ignoresSafeArea() }
        .tint(Theme.Colors.brand)
    }

    private var header: some View {
        VStack(spacing: Theme.Spacing.md) {
            BrandArtwork.Mark(height: 44)
            VStack(spacing: Theme.Spacing.xs) {
                Text("What’s New in \(Bundle.main.appDisplayName)")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                if let entry = selectedEntry {
                    HStack(spacing: Theme.Spacing.sm) {
                        Text("v\(entry.version.description)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, Theme.Spacing.md)
                            .padding(.vertical, Theme.Spacing.xxs + 1)
                            .background(Theme.Colors.cardFill, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
                        if entry.version == runningVersion {
                            Text("Installed")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Theme.Colors.success)
                        } else if canInstallSelected {
                            Text("Available")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Theme.Colors.progress)
                        }
                        if let date = entry.date {
                            Text("· \(date)")
                                .font(.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                }
            }
        }
        .padding(.top, Theme.Spacing.md)
        .padding(.horizontal, Theme.Spacing.xxl)
    }

    private var versionStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(entries) { entry in
                    let isSelected = entry.id == selectedEntry?.id
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            selectedID = entry.id
                        }
                    } label: {
                        Text("v\(entry.version.description)")
                            .font(.caption.weight(isSelected ? .semibold : .medium).monospacedDigit())
                            .foregroundStyle(
                                isSelected ? Theme.Colors.textPrimary : Theme.Colors.textSecondary
                            )
                            .padding(.horizontal, Theme.Spacing.lg)
                            .padding(.vertical, Theme.Spacing.xs + 1)
                            .background(
                                Capsule().fill(
                                    isSelected ? Theme.Colors.controlSurface : Color.clear
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isSelected ? Theme.Colors.cardStroke : Color.clear,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Spacing.xxl)
        }
    }

    private func releaseBody(_ entry: ReleaseNoteEntry) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(entry.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                if !entry.summary.isEmpty {
                    Text(entry.summary)
                        .font(.callout)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !entry.highlights.isEmpty {
                VStack(spacing: Theme.Spacing.md) {
                    ForEach(entry.highlights) { highlight in
                        highlightCard(highlight)
                    }
                }
            }

            if !entry.changes.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text("More Changes")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .textCase(.uppercase)
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        ForEach(entry.changes, id: \.self) { change in
                            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                                Circle()
                                    .fill(Theme.Colors.textTertiary)
                                    .frame(width: 4.5, height: 4.5)
                                    .padding(.top, 6)
                                Text(change)
                                    .font(.callout)
                                    .foregroundStyle(Theme.Colors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(Theme.Spacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Theme.Colors.cardFill,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
                    )
                }
            }
        }
    }

    private func highlightCard(_ highlight: ReleaseNoteHighlight) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.lg) {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.brand.opacity(0.16))
                .frame(width: 34, height: 34)
                .overlay {
                    Image(systemName: highlight.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.Colors.brand)
                }

            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(highlight.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(highlight.detail)
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.Colors.cardFill,
            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
        )
    }

    private var footer: some View {
        HStack {
            Spacer()
            if canInstallSelected, let release = availableRelease {
                Button("Update to v\(release.version.description)") {
                    onInstallUpdate()
                    onClose()
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }
            Button("Done") { onClose() }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.lg)
    }
}
