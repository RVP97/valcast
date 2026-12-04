import AppKit
import SwiftUI

/// The Alfred counterpart of the pane's Raycast section; no passphrase, so the bundle is found itself.
struct AlfredImportSection: View {
    @Environment(AppCore.self) private var core
    @Environment(MainAppLink.self) private var mainApp
    @State private var bundle: URL?
    @State private var isPreferences = false
    @State private var selection: AlfredImportOptions = .all
    @State private var importing = false
    @State private var status: Result<String, ImportFailure>?

    struct ImportFailure: Error {
        let message: String
    }

    private var alfredRunning: Bool {
        core.runningApps.runningBundleIDs.contains(where: BackupActions.isAlfredBundleID)
    }

    private var subtitle: String {
        guard let bundle else {
            return String(localized: "No Alfred preferences found. Choose an Alfred.alfredpreferences.")
        }
        let path = (bundle.path as NSString).abbreviatingWithTildeInPath
        return isPreferences ? path : String(localized: "\(path) — not Alfred preferences")
    }

    var body: some View {
        Section {
            LabeledContent {
                Button("Choose…") { choose() }
            } label: {
                SettingsRowTitle(.backupImportFromAlfred, "Alfred Preferences")
                Text(subtitle)
            }
            AlfredImportSelection(selection: $selection)
            conflictNotice
            LabeledContent {
                if importing {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Import") { runImport() }
                        .disabled(!isPreferences || selection.isEmpty)
                }
            } label: {
                Text("Import")
            }
            switch status {
            case .success(let message):
                Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .failure(let failure):
                Label(failure.message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            case nil:
                EmptyView()
            }
        } header: {
            SettingsSectionHeader(.backupImportFromAlfred)
        }
        .task {
            guard bundle == nil else { return }
            let found = await Task.detached { AlfredImportReader.locate() }.value
            if bundle == nil, let found { select(found) }
        }
    }

    @ViewBuilder
    private var conflictNotice: some View {
        if alfredRunning {
            LabeledContent {
                Button("Quit Alfred") { BackupActions.quitAlfred() }
            } label: {
                Label(
                    "Alfred is running — quit it to avoid hotkey and snippet conflicts.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.orange)
            }
        }
    }

    private func choose() {
        guard let url = BackupActions.pickAlfredPreferences() else { return }
        select(url)
    }

    private func select(_ url: URL) {
        bundle = url
        isPreferences = AlfredImportReader.isPreferences(url)
        status = nil
    }

    private func runImport() {
        guard let bundle, isPreferences, !selection.isEmpty, !importing else { return }
        importing = true
        status = nil
        let options = selection
        Task {
            defer { importing = false }
            do {
                status = .success(try await mainApp.runBackup(.importAlfred(bundle, options: options)))
            } catch is CancellationError {
            } catch {
                status = .failure(ImportFailure(message: error.localizedDescription))
            }
        }
    }
}

struct AlfredImportSelection: View {
    @Binding var selection: AlfredImportOptions

    struct Category: Identifiable {
        let option: AlfredImportOptions
        let symbol: String
        let tint: IconTint
        let label: String
        var id: Int { option.rawValue }
    }

    static let categories: [Category] = [
        .init(
            option: .snippets, symbol: SettingsTab.snippets.systemImage, tint: SettingsTab.snippets.tint,
            label: String(localized: "Snippets")),
        .init(
            option: .webSearches, symbol: Quicklink.sfSymbol, tint: SettingsTab.quicklinks.tint,
            label: String(localized: "Web searches")),
        .init(
            option: .appHotkeys, symbol: "command", tint: SettingsTab.commands.tint,
            label: String(localized: "App hotkeys"))
    ]

    private func included(_ option: AlfredImportOptions) -> Binding<Bool> {
        Binding(
            get: { selection.contains(option) },
            set: { selection = $0 ? selection.union(option) : selection.subtracting(option) })
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.xl) {
            ForEach(Self.categories) { category in
                Toggle(isOn: included(category.option)) {
                    HStack(spacing: Theme.Spacing.sm) {
                        SettingsSymbolTile(symbol: category.symbol, tint: category.tint)
                        Text(category.label).lineLimit(1)
                    }
                }
                .toggleStyle(.checkbox)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
    }
}
