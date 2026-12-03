import SwiftUI

/// App-centric browser letting the user pick an installed app and toggle any type or scheme it supports.
struct DefaultAppsByAppSectionView: View {
    let session: DefaultAppsSession
    let enabled: Bool
    let onRequestBatchConfirm: (_ title: String, _ targets: [DefaultAppTarget], _ app: DefaultAppDescriptor) -> Void

    @State private var appQuery = ""
    @State private var selectedAppPath: String?

    private var filteredApps: [AppCentricSummary] {
        DefaultAppsSearch.filterApps(session.appCentricSummaries, query: appQuery)
    }

    private var selectedSummary: AppCentricSummary? {
        if let selectedAppPath,
            let match = filteredApps.first(where: { $0.app.bundlePath == selectedAppPath })
        {
            return match
        }
        return filteredApps.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            SettingsFilterField(prompt: "Search installed apps…", query: $appQuery)

            if filteredApps.isEmpty {
                Text(session.isLoading ? "Scanning installed apps…" : "No matching applications found.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, Theme.Spacing.sm)
            } else {
                appPickerStrip
                if let summary = selectedSummary {
                    appDetailPanel(summary)
                }
            }
        }
    }

    private var appPickerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.md) {
                ForEach(filteredApps.prefix(40)) { summary in
                    let isSelected = summary.app.bundlePath == selectedSummary?.app.bundlePath
                    Button {
                        selectedAppPath = summary.app.bundlePath
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            EntryIconView(
                                source: .file(stamp: FileIconStamp.value(for: summary.app.url)),
                                fileURL: summary.app.url)
                                .frame(width: 18, height: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: summary.app.name)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Text("\(summary.handledTargets.count) default · \(summary.totalSupportedCount) total")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, Theme.Spacing.lg)
                        .padding(.vertical, Theme.Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(summary.app.name)
                }
            }
            .padding(.vertical, Theme.Spacing.xxs)
        }
    }

    @ViewBuilder
    private func appDetailPanel(_ summary: AppCentricSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            HStack(spacing: Theme.Spacing.md) {
                EntryIconView(
                    source: .file(stamp: FileIconStamp.value(for: summary.app.url)),
                    fileURL: summary.app.url)
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: summary.app.name)
                        .font(.headline)
                    Text(verbatim: summary.app.bundleID ?? summary.app.bundlePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                if !summary.supportedOtherTargets.isEmpty {
                    Button("Make Default for All Supported") {
                        onRequestBatchConfirm(
                            summary.app.name,
                            summary.supportedOtherTargets.map(\.target),
                            summary.app)
                    }
                    .disabled(!enabled || session.isApplying)
                }
            }

            if !summary.handledTargets.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text("Currently default for (\(summary.handledTargets.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    FlowBadgeGrid(associations: summary.handledTargets)
                }
            }

            if !summary.supportedOtherTargets.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text("Can also handle (\(summary.supportedOtherTargets.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    VStack(spacing: Theme.Spacing.xs) {
                        ForEach(summary.supportedOtherTargets) { assoc in
                            HStack(spacing: Theme.Spacing.md) {
                                Text(verbatim: assoc.target.badgeLabel)
                                    .font(.caption.monospaced().weight(.medium))
                                    .frame(minWidth: 72, alignment: .leading)
                                Text(verbatim: assoc.target.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                if let current = assoc.currentApp {
                                    Text(verbatim: current.name)
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                                Button("Set Default") {
                                    Task {
                                        _ = await session.apply(
                                            title: "\(assoc.target.displayName) → \(summary.app.name)",
                                            targets: [assoc.target],
                                            newApp: summary.app)
                                    }
                                }
                                .controlSize(.small)
                                .disabled(!enabled || session.isApplying)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
        .padding(Theme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Color.secondary.opacity(0.05))
        )
    }
}

private struct FlowBadgeGrid: View {
    let associations: [DefaultAppAssociation]

    private let columns = [GridItem(.adaptive(minimum: 84), spacing: Theme.Spacing.sm)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.sm) {
            ForEach(associations) { assoc in
                Text(verbatim: assoc.target.badgeLabel)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.keyCap, style: .continuous)
                            .fill(Color.accentColor.opacity(0.12))
                    )
                    .help(assoc.target.subtitle)
            }
        }
    }
}
