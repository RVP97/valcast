import SwiftUI

struct DefaultAppsSettingsView: View {
    @Environment(AppSettings.self) private var settings

    @State private var session = DefaultAppsSession()
    @State private var fileTypeQuery = ""
    @State private var selectedCategory: DefaultAppCategory?
    @State private var customTypeInput = ""
    @State private var urlSchemeQuery = ""
    @State private var customSchemeInput = ""
    @State private var pendingBatch: PendingBatchChange?

    private struct PendingBatchChange: Identifiable {
        let id = UUID()
        let title: String
        let targets: [DefaultAppTarget]
        let newApp: DefaultAppDescriptor
    }

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.defaultAppsEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .defaultAppsEnable,
                        title: "Enable Default Apps",
                        subtitle:
                            """
                            Inspect and change default apps for web browsers, email, code editors, \
                            file extensions, UTTypes, and URL schemes with one-click Undo.
                            """
                    )
                }
            }
            .settingsAnchor(.defaultAppsEnable)

            FeatureCommandsSection(owner: .defaultApps, anchor: .defaultAppsCommands)
                .settingsEnabled(settings.defaultAppsEnabled)

            if settings.defaultAppsEnabled, session.feedback != nil || session.undoStack.canUndo {
                sessionStatusSection
            }

            quickRolesSection
                .settingsEnabled(settings.defaultAppsEnabled)

            fileInspectorSection
                .settingsEnabled(settings.defaultAppsEnabled)

            fileTypesSection
                .settingsEnabled(settings.defaultAppsEnabled)

            urlSchemesSection
                .settingsEnabled(settings.defaultAppsEnabled)

            byApplicationSection
                .settingsEnabled(settings.defaultAppsEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.defaultApps)
        .task(id: settings.defaultAppsEnabled) {
            if settings.defaultAppsEnabled {
                session.loadIfNeeded()
            } else {
                session.clearCache(clearUndo: true)
            }
        }
        .onDisappear {
            session.clearCache(clearUndo: false)
        }
        .confirmationDialog(
            pendingBatchTitle,
            isPresented: Binding(
                get: { pendingBatch != nil },
                set: { if !$0 { pendingBatch = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingBatch
        ) { batch in
            Button("Change \(batch.targets.count) Types") {
                pendingBatch = nil
                Task {
                    _ = await session.apply(
                        title: "\(batch.title) → \(batch.newApp.name)",
                        targets: batch.targets,
                        newApp: batch.newApp)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingBatch = nil
            }
        } message: { batch in
            Text(batchPreviewMessage(batch))
        }
    }

    // MARK: - Sections

    private var sessionStatusSection: some View {
        Section {
            if let feedback = session.feedback {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: feedbackSymbol(feedback.tone))
                            .foregroundStyle(feedbackColor(feedback.tone))
                        Text(verbatim: feedback.message)
                            .font(.subheadline)
                        Spacer()
                        Button {
                            session.feedback = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss status")
                    }
                    if !feedback.details.isEmpty {
                        ForEach(feedback.details, id: \.self) { detail in
                            Text(verbatim: detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if let latest = session.undoStack.latestUndoable {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Session Undo")
                            .font(.subheadline)
                        Text(verbatim: latest.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Undo") {
                        Task { _ = await session.undoLastChange() }
                    }
                    .disabled(session.isApplying)
                }
            }
        }
    }

    private var quickRolesSection: some View {
        Section {
            if session.isLoading, !session.hasLoaded {
                HStack(spacing: Theme.Spacing.md) {
                    ProgressView().controlSize(.small)
                    Text("Loading default applications…")
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(session.roleSummaries) { summary in
                    quickRoleRow(summary)
                }
            }
        } header: {
            HStack {
                SettingsSectionHeader(.defaultAppsRoles)
                Spacer()
                Button {
                    session.reloadAll()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Rescan default applications")
                .disabled(!settings.defaultAppsEnabled || session.isLoading)
            }
        }
    }

    private var fileInspectorSection: some View {
        Section {
            DefaultAppsFileInspectorView(
                session: session,
                enabled: settings.defaultAppsEnabled)
        } header: {
            SettingsSectionHeader(.defaultAppsFileInspector)
        }
    }

    private var fileTypesSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(spacing: Theme.Spacing.md) {
                    SettingsFilterField(prompt: "Search extensions or UTTypes…", query: $fileTypeQuery)

                    Picker("Category", selection: $selectedCategory) {
                        Text("All").tag(DefaultAppCategory?.none)
                        ForEach(DefaultAppCategory.fileTypeCategories) { category in
                            Text(category.title).tag(DefaultAppCategory?.some(category))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 130)
                }

                HStack(spacing: Theme.Spacing.md) {
                    TextField("Inspect custom extension (.rs) or UTI (public.xml)…", text: $customTypeInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { lookupCustomType() }
                    Button("Inspect") { lookupCustomType() }
                        .disabled(customTypeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            let matches = DefaultAppsSearch.filterFileTypes(
                session.orderedAssociations,
                category: selectedCategory,
                query: fileTypeQuery)

            if matches.isEmpty {
                Text(session.isLoading ? "Loading file types…" : "No matching file extensions or UTTypes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(matches) { assoc in
                    associationRow(assoc)
                }
            }
        } header: {
            SettingsSectionHeader(.defaultAppsFileTypes)
        }
    }

    private var urlSchemesSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                SettingsFilterField(prompt: "Search URL schemes…", query: $urlSchemeQuery)

                HStack(spacing: Theme.Spacing.md) {
                    TextField("Inspect custom URL scheme (e.g. figma, iterm2)…", text: $customSchemeInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { lookupCustomScheme() }
                    Button("Inspect") { lookupCustomScheme() }
                        .disabled(customSchemeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            let matches = DefaultAppsSearch.filterURLSchemes(
                session.orderedAssociations,
                query: urlSchemeQuery)

            if matches.isEmpty {
                Text(session.isLoading ? "Loading URL schemes…" : "No matching URL schemes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(matches) { assoc in
                    associationRow(assoc)
                }
            }
        } header: {
            SettingsSectionHeader(.defaultAppsURLSchemes)
        }
    }

    private var byApplicationSection: some View {
        Section {
            DefaultAppsByAppSectionView(
                session: session,
                enabled: settings.defaultAppsEnabled
            ) { title, targets, app in
                if targets.count > 1 {
                    pendingBatch = PendingBatchChange(title: title, targets: targets, newApp: app)
                } else {
                    Task {
                        _ = await session.apply(
                            title: "\(title) → \(app.name)",
                            targets: targets,
                            newApp: app)
                    }
                }
            }
        } header: {
            SettingsSectionHeader(.defaultAppsByApp)
        }
    }

    // MARK: - Rows

    private func quickRoleRow(_ summary: DefaultAppRoleSummary) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: summary.role.sfSymbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.sm) {
                    Text(verbatim: summary.role.title)
                    if summary.isMixed {
                        Text("Mixed")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.orange.opacity(0.18)))
                            .foregroundStyle(.orange)
                    }
                }
                Text(verbatim: summary.role.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Spacing.md)

            DefaultAppPickerMenu(
                currentApp: summary.primaryApp,
                isMixed: summary.isMixed,
                candidates: summary.candidates,
                changeCountProvider: summary.role.isBatch ? { summary.changeCount(to: $0) } : nil,
                disabled: !settings.defaultAppsEnabled || session.isApplying,
                onSelect: { app in handleRoleSelection(summary, app: app) },
                onChooseOther: {
                    guard let app = DefaultAppsService.chooseApplication(
                        title: String(localized: "Choose Default App for \(summary.role.title)")
                    ) else { return }
                    handleRoleSelection(summary, app: app)
                })
        }
    }

    private func associationRow(_ assoc: DefaultAppAssociation) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Text(verbatim: assoc.target.badgeLabel)
                .font(.caption.monospaced().weight(.semibold))
                .padding(.horizontal, Theme.Spacing.sm)
                .padding(.vertical, Theme.Spacing.xxs)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.keyCap, style: .continuous)
                        .fill(Color.secondary.opacity(0.10))
                )
                .frame(minWidth: 76, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: assoc.target.subtitle)
                    .lineLimit(1)
                Text(verbatim: assoc.technicalIdentifier)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Spacing.md)

            DefaultAppPickerMenu(
                currentApp: assoc.currentApp,
                candidates: assoc.candidates,
                disabled: !settings.defaultAppsEnabled || session.isApplying,
                onSelect: { app in
                    Task {
                        _ = await session.apply(
                            title: "\(assoc.target.displayName) → \(app.name)",
                            targets: [assoc.target],
                            newApp: app)
                    }
                },
                onChooseOther: {
                    guard let app = DefaultAppsService.chooseApplication(
                        title: String(localized: "Choose Default App for \(assoc.target.displayName)")
                    ) else { return }
                    Task {
                        _ = await session.apply(
                            title: "\(assoc.target.displayName) → \(app.name)",
                            targets: [assoc.target],
                            newApp: app)
                    }
                })
        }
    }

    // MARK: - Actions & Formatting

    private func handleRoleSelection(_ summary: DefaultAppRoleSummary, app: DefaultAppDescriptor) {
        let changing = summary.changingTargets(to: app)
        guard !changing.isEmpty else { return }

        if summary.role.id != .webBrowser, changing.count > 1 {
            pendingBatch = PendingBatchChange(
                title: summary.role.title,
                targets: changing,
                newApp: app)
        } else {
            Task {
                _ = await session.apply(
                    title: "\(summary.role.title) → \(app.name)",
                    targets: summary.role.targets,
                    newApp: app)
            }
        }
    }

    private func lookupCustomType() {
        let raw = customTypeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }

        let target: DefaultAppTarget? = {
            if let parsed = DefaultAppsCatalog.parseCustomTarget(from: raw),
                parsed.category != .urlSchemes
            {
                return parsed
            }
            if let ext = DefaultAppsCatalog.normalizeExtension(raw) {
                return DefaultAppsCatalog.targetsByID["ext:\(ext)"]
                    ?? DefaultAppsCatalog.customExtensionTarget(ext)
            }
            return nil
        }()
        guard let target else { return }

        customTypeInput = ""
        selectedCategory = nil
        fileTypeQuery = target.badgeLabel
        Task { _ = await session.lookupCustomTarget(target) }
    }

    private func lookupCustomScheme() {
        let raw = customSchemeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = DefaultAppsCatalog.normalizeURLScheme(raw) else { return }
        let target =
            DefaultAppsCatalog.targetsByID["scheme:\(scheme)"]
            ?? DefaultAppsCatalog.customURLSchemeTarget(scheme)
        customSchemeInput = ""
        urlSchemeQuery = scheme
        Task { _ = await session.lookupCustomTarget(target) }
    }

    private var pendingBatchTitle: String {
        guard let batch = pendingBatch else { return "" }
        return String(localized: "Change \(batch.targets.count) types to \(batch.newApp.name)?")
    }

    private func batchPreviewMessage(_ batch: PendingBatchChange) -> String {
        let preview = batch.targets.prefix(8).map(\.badgeLabel).joined(separator: ", ")
        let ellipsis = batch.targets.count > 8 ? "…" : ""
        return String(
            localized: "This updates \(preview)\(ellipsis). You can restore previous apps with Undo.")
    }

    private func feedbackSymbol(_ tone: DefaultAppsSession.FeedbackBanner.Tone) -> String {
        switch tone {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }

    private func feedbackColor(_ tone: DefaultAppsSession.FeedbackBanner.Tone) -> Color {
        switch tone {
        case .success: .green
        case .warning: .orange
        case .error: .red
        }
    }
}
