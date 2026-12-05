import SwiftUI

/// Search 1Password: instant fuzzy lookup over RAM-only metadata with concealed on-demand secret copy.
struct OnePasswordScreen: PaletteScreen {
    let coordinator: OnePasswordCoordinator
    let query: String

    var rows: [OnePasswordItemSummary] {
        OnePasswordRanking.ranked(
            coordinator.store.items,
            query: query,
            vaultID: coordinator.store.selectedVaultID,
            category: coordinator.store.selectedCategory)
    }

    var primaryActionTitle: String { coordinator.defaultAction.title }

    private func item(at selection: Int) -> OnePasswordItemSummary? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        item(at: selection) != nil
    }

    func hasActions(at selection: Int) -> Bool {
        item(at: selection) != nil
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        item(at: selection).map(coordinator.actions(for:))
    }

    func activate(at selection: Int) {
        guard let item = item(at: selection) else { return }
        coordinator.performDefaultAction(on: item)
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        coordinator.openIn1Password(item)
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        return AnyView(
            OnePasswordPaletteView(
                coordinator: coordinator,
                rows: rows,
                selection: selection,
                scroll: scroll,
                onActivate: { chosen in
                    coordinator.performDefaultAction(on: chosen)
                })
        )
    }
}

private struct OnePasswordPaletteView: View {
    let coordinator: OnePasswordCoordinator
    let rows: [OnePasswordItemSummary]
    let selection: Int
    let scroll: ScrollIntent
    let onActivate: (OnePasswordItemSummary) -> Void

    @Environment(\.metrics) private var metrics

    var body: some View {
        VStack(spacing: 0) {
            if let detail = coordinator.inspectedDetail {
                detailView(detail)
                    .transition(.opacity)
            } else {
                listView
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.14), value: coordinator.inspectedDetail?.summary.id)
        .onAppear {
            coordinator.store.loadIfNeeded(customPath: coordinator.cliPath)
        }
        .onDisappear {
            coordinator.clearInspectedDetail()
        }
    }

    @ViewBuilder
    private var listView: some View {
        let store = coordinator.store
        if store.status == .ready && (!store.vaults.isEmpty || !store.items.isEmpty) {
            filterBar
            Divider().overlay(Theme.Colors.separator)
        }

        switch store.status {
        case .idle, .loading:
            VStack(spacing: Theme.Spacing.md) {
                ProgressView()
                    .controlSize(.small)
                Text("Unlocking 1Password…")
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .missingCLI:
            setupNotice(
                symbol: "terminal.fill",
                title: String(localized: "1Password CLI Required"),
                message: String(
                    localized: """
                        Install the official CLI with `brew install 1password-cli`, then enable \
                        CLI integration in 1Password ▸ Settings ▸ Developer.
                        """
                ),
                actionTitle: String(localized: "Retry")
            ) {
                coordinator.refresh(force: true)
            }

        case .needsAppIntegration:
            setupNotice(
                symbol: "touchid",
                title: String(localized: "Connect 1Password App"),
                message: String(
                    localized:
                        "Open 1Password ▸ Settings ▸ Developer and enable “Integrate with 1Password CLI” for Touch ID unlock."
                ),
                actionTitle: String(localized: "Open 1Password")
            ) {
                coordinator.open1PasswordApp()
            }

        case .error(let message):
            setupNotice(
                symbol: "exclamationmark.triangle.fill",
                title: String(localized: "Couldn’t Read 1Password"),
                message: message,
                actionTitle: String(localized: "Try Again")
            ) {
                coordinator.refresh(force: true)
            }

        case .ready:
            if rows.isEmpty {
                EmptyResults(text: String(localized: "No Matching Items"))
            } else {
                PaletteRowList(
                    items: rows,
                    selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    scroll: scroll,
                    onActivate: onActivate
                ) { item, selected in
                    PaletteListRow(
                        title: item.title,
                        detail: item.subtitle,
                        trailing: item.favorite ? "★ \(item.category.title)" : item.category.title,
                        selected: selected
                    ) {
                        IconTile(symbol: item.category.systemImage, tint: tint(for: item.category))
                    }
                }
            }
        }
    }

    private var filterBar: some View {
        let store = coordinator.store
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.xs) {
                filterChip(
                    title: String(localized: "All"),
                    active: store.selectedVaultID == nil && store.selectedCategory == nil
                ) {
                    store.selectedVaultID = nil
                    store.selectedCategory = nil
                }

                ForEach([OnePasswordCategory.login, .apiCredential, .secureNote, .creditCard, .sshKey]) { cat in
                    if store.items.contains(where: { $0.category == cat }) {
                        filterChip(
                            title: cat.title,
                            active: store.selectedCategory == cat
                        ) {
                            store.selectedCategory = store.selectedCategory == cat ? nil : cat
                        }
                    }
                }

                if store.vaults.count > 1 {
                    Divider().frame(height: 14).overlay(Theme.Colors.separator)
                    ForEach(store.vaults) { vault in
                        filterChip(
                            title: vault.name,
                            active: store.selectedVaultID == vault.id
                        ) {
                            store.selectedVaultID = store.selectedVaultID == vault.id ? nil : vault.id
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.xs)
        }
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? .white : Theme.Colors.textSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(active ? Theme.Colors.brand : Theme.Colors.controlSurface)
                )
        }
        .buttonStyle(.plain)
    }

    private func detailView(_ detail: OnePasswordItemDetail) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.sm) {
                Button {
                    coordinator.clearInspectedDetail()
                } label: {
                    HStack(spacing: 4) {
                        SymbolImage(name: "chevron.left", size: 11)
                        Text("Back")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Theme.Colors.controlSurface))
                }
                .buttonStyle(.plain)

                IconTile(symbol: detail.summary.category.systemImage, tint: tint(for: detail.summary.category))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: detail.summary.title)
                        .font(metrics.typography.rowTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                    Text(verbatim: detail.summary.vault.name)
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
                Spacer()
                Button("Open in 1Password") {
                    coordinator.openIn1Password(detail.summary)
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Theme.Colors.controlSurface))
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)

            Divider().overlay(Theme.Colors.separator)

            ScrollView {
                VStack(spacing: Theme.Spacing.xs) {
                    ForEach(detail.fields) { field in
                        let revealed = !field.isConcealed || coordinator.revealedFieldIDs.contains(field.id)
                        HStack(spacing: Theme.Spacing.md) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: field.label)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(Theme.Colors.textTertiary)
                                Text(verbatim: revealed ? field.copyValue : "••••••••••••")
                                    .font(metrics.typography.rowTitle.monospaced(field.isConcealed))
                                    .foregroundStyle(Theme.Colors.textPrimary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            if field.isConcealed {
                                Button {
                                    coordinator.toggleFieldReveal(field.id)
                                } label: {
                                    SymbolImage(name: revealed ? "eye.slash" : "eye", size: 12)
                                        .foregroundStyle(Theme.Colors.textSecondary)
                                        .frame(width: 26, height: 26)
                                        .background(Circle().fill(Theme.Colors.controlSurface))
                                }
                                .buttonStyle(.plain)
                                .help(revealed ? String(localized: "Hide") : String(localized: "Reveal"))
                            }
                            Button {
                                coordinator.copyField(field)
                            } label: {
                                Text("Copy")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Theme.Colors.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Theme.Colors.controlSurface))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, Theme.Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                                .fill(Theme.Colors.controlSurface.opacity(0.65))
                        )
                    }
                }
                .padding(Theme.Spacing.lg)
            }
        }
    }

    private func setupNotice(
        symbol: String, title: String, message: String, actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: Theme.Spacing.md) {
            SymbolImage(name: symbol, size: 28)
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(verbatim: title)
                .font(metrics.typography.rowTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
            Text(verbatim: message)
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button(actionTitle, action: action)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tint(for category: OnePasswordCategory) -> IconTint {
        switch category {
        case .login, .password: .blue
        case .secureNote: .yellow
        case .apiCredential, .sshKey, .database, .server: .purple
        case .creditCard, .bankAccount: .green
        case .identity, .document: .cyan
        case .softwareLicense: .orange
        case .other: .gray
        }
    }
}
