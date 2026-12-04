import SwiftUI

enum OnboardingSetupPages {
    struct LayoutChoice: View {
        @Environment(AppSettings.self) private var settings
        let compact: Bool

        var body: some View {
            VStack(spacing: compact ? Theme.Spacing.xl : Theme.Spacing.xxl) {
                Header(title: "Choose Your Style") {
                    Text("You can switch anytime in Settings › General.")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: Theme.Spacing.xl) {
                    LayoutCard(
                        title: "Full Window",
                        subtitle: "Opens expanded with favorites, recent apps, and suggestions.",
                        isCompactPreview: false,
                        selected: !settings.compactMode
                    ) { settings.compactMode = false }
                    LayoutCard(
                        title: "Compact Bar",
                        subtitle: "Opens as a slim bar and expands as soon as you type.",
                        isCompactPreview: true,
                        selected: settings.compactMode
                    ) { settings.compactMode = true }
                }
            }
            .frame(maxWidth: Theme.Onboarding.importOptionsWidth)
        }
    }

    private struct LayoutCard: View {
        let title: LocalizedStringKey
        let subtitle: LocalizedStringKey
        let isCompactPreview: Bool
        let selected: Bool
        let action: () -> Void

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous)
            Button(action: action) {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    preview
                        .frame(maxWidth: .infinity)
                        .frame(height: 112)
                        .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                    HStack(spacing: Theme.Spacing.sm) {
                        Text(title)
                            .font(.headline)
                        Spacer(minLength: 0)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.body)
                            .foregroundStyle(selected ? Theme.Colors.brand : Color.secondary.opacity(0.5))
                            .accessibilityHidden(true)
                    }
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Theme.Onboarding.fileCardInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(
                    selected ? Theme.Onboarding.importItemSelectedFill : Theme.Onboarding.fileCardFill,
                    in: shape
                )
                .overlay {
                    shape.strokeBorder(
                        selected ? Theme.Colors.brand : Color.primary.opacity(0.08),
                        lineWidth: selected ? Theme.Size.dropHintStroke : Theme.Size.hairline
                    )
                    .allowsHitTesting(false)
                }
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }

        private var preview: some View {
            VStack(spacing: Theme.Spacing.xs) {
                RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                    .fill(Color.primary.opacity(0.14))
                    .frame(height: 18)
                    .overlay(alignment: .leading) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Circle()
                                .fill(Theme.Colors.brand.opacity(0.8))
                                .frame(width: 6, height: 6)
                            Capsule()
                                .fill(Color.primary.opacity(0.28))
                                .frame(width: 56, height: 4)
                        }
                        .padding(.horizontal, Theme.Spacing.sm)
                    }
                if !isCompactPreview {
                    VStack(spacing: Theme.Spacing.xs) {
                        ForEach(0..<3, id: \.self) { index in
                            RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                                .fill(index == 0 ? Theme.Colors.brand.opacity(0.28) : Color.primary.opacity(0.06))
                                .frame(height: 14)
                                .overlay(alignment: .leading) {
                                    HStack(spacing: Theme.Spacing.xs) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.primary.opacity(0.24))
                                            .frame(width: 8, height: 8)
                                        Capsule()
                                            .fill(Color.primary.opacity(index == 0 ? 0.5 : 0.22))
                                            .frame(width: index == 1 ? 68 : 48, height: 3.5)
                                    }
                                    .padding(.horizontal, Theme.Spacing.sm)
                                }
                        }
                    }
                    .padding(.top, Theme.Spacing.xxs)
                }
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: 180)
            .background(
                Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: Theme.Size.hairline)
            }
            .accessibilityHidden(true)
        }
    }

    struct PermissionsPage: View {
        let accessibilityTrusted: Bool
        let fullDiskAccess: Bool
        let compact: Bool

        var body: some View {
            VStack(spacing: compact ? Theme.Spacing.xl : Theme.Spacing.xxl) {
                Header(title: "Grant Permissions") {
                    Text("Allow access so pasting, snippets, and file search work smoothly.")
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: Theme.Spacing.lg) {
                    PermissionCard(
                        symbol: "accessibility",
                        title: "Accessibility",
                        badge: accessibilityTrusted ? nil : "Required",
                        description: "Lets Valcast paste clipboard items, insert snippets, and manage windows.",
                        granted: accessibilityTrusted,
                        openSettings: { Permissions.openAccessibilitySettings() })
                    PermissionCard(
                        symbol: "externaldrive",
                        title: "Full Disk Access",
                        badge: fullDiskAccess ? nil : "Optional",
                        description: "Lets File Search index folders across your Mac for instant results.",
                        granted: fullDiskAccess,
                        openSettings: { Permissions.openFullDiskAccessSettings() })
                }
                if !accessibilityTrusted {
                    Text("Accessibility is required to finish setting up Valcast.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if !fullDiskAccess {
                    Text("You can grant Full Disk Access now or later in Settings › File Search.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: Theme.Onboarding.importOptionsWidth)
        }
    }

    private struct PermissionCard: View {
        let symbol: String
        let title: LocalizedStringKey
        let badge: LocalizedStringKey?
        let description: LocalizedStringKey
        let granted: Bool
        let openSettings: @MainActor () -> Void

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous)
            HStack(spacing: Theme.Spacing.xl) {
                Image(systemName: symbol)
                    .font(.system(size: Theme.Onboarding.fileGlyphSize * 0.85, weight: .semibold))
                    .foregroundStyle(Theme.Onboarding.emblemInk)
                    .frame(width: Theme.Onboarding.featureIconSize, height: Theme.Onboarding.featureIconSize)
                    .background(Theme.Onboarding.featureIconFill, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(spacing: Theme.Spacing.sm) {
                        Text(title).font(.headline)
                        if let badge {
                            Text(badge)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, Theme.Spacing.sm)
                                .padding(.vertical, Theme.Spacing.xxs)
                                .background(Theme.Colors.cardFill, in: Capsule())
                        }
                    }
                    Text(description)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if granted {
                    Label("Granted", systemImage: "checkmark.circle.fill")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Theme.Colors.success)
                } else {
                    Button("Grant Access", action: openSettings)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .padding(Theme.Onboarding.fileCardInset)
            .background(Theme.Onboarding.fileCardFill, in: shape)
            .overlay {
                shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: Theme.Size.hairline)
                    .allowsHitTesting(false)
            }
        }
    }

    struct Import: View {
        @Bindable var model: OnboardingModel
        let compact: Bool
        let contentHeight: CGFloat
        let scroll: ScrollViewProxy
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Namespace private var itemsAnchor
        @State private var showsItems = false
        @State private var collapsedHeight: CGFloat = 0
        @State private var targeted = false

        private var expansionAnimation: Animation? {
            reduceMotion || !Motion.isEnabled ? nil : Theme.Onboarding.pageMotion
        }

        var body: some View {
            VStack(spacing: Theme.Spacing.xxl) {
                switch model.source {
                case .raycast:
                    Header(title: "Import from Raycast") {
                        Text("Bring your shortcuts, aliases, snippets, quicklinks, and extensions along.")
                            .foregroundStyle(.secondary)
                    }
                case .alfred:
                    Header(title: "Import from Alfred") {
                        Text("Bring your snippets, web searches, and app hotkeys along.")
                            .foregroundStyle(.secondary)
                    }
                }
                if model.sources.count > 1 && !model.didImport {
                    Picker("Import from", selection: $model.source) {
                        Text(verbatim: "Raycast").tag(OnboardingModel.ImportSource.raycast)
                        Text(verbatim: "Alfred").tag(OnboardingModel.ImportSource.alfred)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                switch model.source {
                case .raycast:
                    VStack(spacing: Theme.Spacing.md) {
                        VStack(spacing: 0) {
                            fileCard
                            if model.isRaycastExport && !model.didImport { itemsDisclosure }
                        }
                        if !model.raycastExtensions.isEmpty && !model.didImport {
                            ExtensionsChoice(
                                count: model.raycastExtensions.count, isOn: $model.importsExtensions)
                        }
                    }
                case .alfred:
                    VStack(spacing: Theme.Spacing.xl) {
                        alfredCard
                        if model.alfredBundle != nil && !model.didImport {
                            ImportItems(
                                selection: $model.alfredSelection, all: .all,
                                items: AlfredImportSelection.categories.map {
                                    .init(option: $0.option, symbol: $0.symbol, tint: $0.tint, label: $0.label)
                                },
                                compact: compact)
                        }
                    }
                }
                switch model.status {
                case .success(let message):
                    Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.Colors.success)
                case .failure(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(
                        Theme.Colors.warning)
                case nil:
                    if model.source == .alfred || model.file == nil {
                        Text("Optional — you can import later in Settings › Backup.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(
                maxWidth: model.isRaycastExport || model.source == .alfred
                    ? Theme.Onboarding.importOptionsWidth : Theme.Onboarding.setupWidth
            )
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                if !showsItems { collapsedHeight = height }
            }
            // Keep the disclosure under the pointer as a centered page grows taller than its viewport.
            .padding(.top, showsItems ? max(0, (contentHeight - collapsedHeight) / 2) : 0)
            .disabled(model.importing)
            .onChange(of: model.file) { showsItems = false }
        }

        private var itemsDisclosure: some View {
            VStack(alignment: .leading, spacing: compact ? Theme.Spacing.md : Theme.Spacing.xl) {
                itemsButton
                if showsItems {
                    ImportItems(
                        selection: $model.selection, all: .all,
                        items: RaycastImportSelection.categories.map {
                            .init(option: $0.option, symbol: $0.symbol, tint: $0.tint, label: $0.label)
                        },
                        compact: compact)
                        .onGeometryChange(for: Bool.self) {
                            $0.size.height > 0
                        } action: { laidOut in
                            if laidOut, showsItems {
                                withAnimation(expansionAnimation) {
                                    scroll.scrollTo(itemsAnchor, anchor: .top)
                                }
                            }
                        }
                }
            }
            .padding(.top, compact ? Theme.Spacing.xxxl : Theme.Spacing.xl)
            .frame(minHeight: showsItems ? contentHeight : nil, alignment: .top)
            .id(itemsAnchor)
            .padding(.top, compact ? -Theme.Spacing.sm : Theme.Spacing.xxs)
        }

        private var itemsButton: some View {
            Button {
                setItemsExpanded(!showsItems)
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .frame(width: Theme.Spacing.xl, height: Theme.Spacing.xl)
                        .animation(expansionAnimation) { chevron in
                            chevron.rotationEffect(.degrees(showsItems ? 90 : 0))
                        }
                        .flipsForRightToLeftLayoutDirection(true)
                    Text("Items to import").fontWeight(.medium)
                    Spacer()
                    Text(model.selection.rawValue.nonzeroBitCount, format: .number)
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                .padding(.vertical, Theme.Spacing.xs)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation {
                DisclosureGroup(
                    "Items to import", isExpanded: Binding(get: { showsItems }, set: setItemsExpanded)
                ) {
                    EmptyView()
                }
            }
        }

        private func setItemsExpanded(_ expanded: Bool) {
            withAnimation(expanded ? nil : expansionAnimation) { showsItems = expanded }
        }

        private var fileCard: some View {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.dialog)
            return VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Button(action: model.chooseFile) {
                        fileLabel
                            .frame(maxWidth: .infinity)
                            .padding(model.file == nil ? Theme.Spacing.xxl : Theme.Onboarding.fileCardInset)
                            .contentShape(.rect)
                    }
                    .help("Choose a .rayconfig file exported from Raycast v2.0 or newer.")
                    if model.file != nil {
                        Button {
                            model.selectFile(nil)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.title3.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(Theme.Onboarding.fileCardInset)
                                .frame(maxHeight: .infinity)
                                .contentShape(.rect)
                        }
                        .accessibilityLabel("Remove File")
                        .help("Remove File")
                    }
                }
                .buttonStyle(.plain)
                if model.isRaycastExport && !model.didImport {
                    Divider().padding(.horizontal, Theme.Onboarding.fileCardInset)
                    HStack(spacing: Theme.Spacing.xxl) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text("Passphrase").font(.headline)
                            Text("Set during export.")
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        RevealableSecureField(
                            title: String(localized: "Passphrase"), text: $model.passphrase,
                            prompt: Text(verbatim: "")
                        )
                        .font(.body)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: Theme.Onboarding.passphraseWidth)
                        .id(model.file)
                    }
                    .padding(Theme.Onboarding.fileCardInset)
                }
            }
            .background(
                targeted ? Theme.Onboarding.featureIconFill : Theme.Onboarding.fileCardFill, in: shape
            )
            .overlay {
                if targeted {
                    shape.strokeBorder(Theme.Colors.brand, lineWidth: Theme.Size.dropHintStroke)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self, isEnabled: !model.importing) { files, _ in
                if files.count == 1, let file = files.first { model.selectFile(file) }
            }
            .dropConfiguration { DropConfiguration(operation: $0.itemsCount == 1 ? .copy : .forbidden) }
            .onDropSessionUpdated { session in
                targeted = session.itemsCount == 1 && (session.phase == .entering || session.phase == .active)
            }
        }

        private var alfredCard: some View {
            Button(action: model.chooseAlfredPreferences) {
                HStack(spacing: Theme.Spacing.xl) {
                    Image(systemName: "folder.badge.gearshape")
                        .font(.system(size: Theme.Onboarding.fileGlyphSize, weight: .light))
                        .foregroundStyle(Theme.Onboarding.emblemInk).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        if let bundle = model.alfredBundle {
                            Text(verbatim: bundle.lastPathComponent)
                                .font(.headline).lineLimit(1).truncationMode(.middle)
                            Text("Choose Another…").font(.callout).foregroundStyle(.secondary)
                        } else {
                            Text("Choose Alfred Preferences…").font(.headline)
                            Text("Usually Alfred.alfredpreferences in Alfred’s sync folder.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(Theme.Onboarding.fileCardInset)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .background(
                Theme.Onboarding.fileCardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.dialog))
            .help(model.alfredBundle.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "")
        }

        @ViewBuilder private var fileLabel: some View {
            if let file = model.file {
                HStack(spacing: Theme.Spacing.xl) {
                    Image(systemName: "doc.zipper")
                        .font(.system(size: Theme.Onboarding.fileGlyphSize, weight: .light))
                        .foregroundStyle(Theme.Onboarding.emblemInk).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(verbatim: file.lastPathComponent)
                            .font(.headline).lineLimit(1).truncationMode(.middle)
                        if model.isRaycastExport {
                            Text("Choose Another File…").font(.callout).foregroundStyle(.secondary)
                        } else {
                            Text("This doesn't look like a Raycast export (.rayconfig).")
                                .font(.callout).foregroundStyle(Theme.Colors.warning)
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: Theme.Spacing.xl) {
                    if !compact {
                        Icon(
                            symbol: "tray.and.arrow.down", compact: false, glyphScale: 0.4, weight: .regular)
                    }
                    VStack(spacing: Theme.Spacing.xs) {
                        Text("Choose File…").font(.headline)
                        Text("Or drop a .rayconfig file here.").font(.callout).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
            }
        }
    }

    private struct ImportItems<Option: OptionSet & Sendable>: View where Option.Element == Option {
        struct Item: Identifiable {
            let option: Option
            let symbol: String
            let tint: IconTint
            let label: String
            var id: String { label }
        }

        @Binding var selection: Option
        let all: Option
        let items: [Item]
        let compact: Bool

        var body: some View {
            let gap = compact ? Theme.Spacing.xs : Theme.Spacing.sm
            let columns = Array(repeating: GridItem(.flexible(), spacing: gap), count: 2)
            VStack(alignment: .leading, spacing: compact ? Theme.Spacing.xl : Theme.Spacing.dialogInset) {
                LazyVGrid(columns: columns, spacing: gap) {
                    ForEach(items) { category in
                        let selected = selection.contains(category.option)
                        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
                        Button {
                            selection.formSymmetricDifference(category.option)
                        } label: {
                            HStack(spacing: compact ? Theme.Spacing.xs : Theme.Spacing.md) {
                                SettingsSymbolTile(symbol: category.symbol, tint: category.tint)
                                    .opacity(selected ? 1 : 0.6)
                                    .accessibilityHidden(true)
                                Text(category.label)
                                    .font(.callout.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, compact ? Theme.Spacing.md : Theme.Spacing.lg)
                            .padding(
                                .vertical,
                                Theme.Onboarding.importItemPadding - (compact ? Theme.Spacing.xxs : 0)
                            )
                            .background(
                                selected ? Theme.Onboarding.importItemSelectedFill : Theme.Colors.cardFill,
                                in: shape
                            )
                            .contentShape(shape)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                Button(selection == all ? "Deselect All" : "Select All") {
                    selection = selection == all ? [] : all
                }
                .buttonStyle(.link)
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.Colors.brand)
            }
        }
    }

    /// Raycast's installed bundles copy over without the export, so they are offered on their own.
    private struct ExtensionsChoice: View {
        let count: Int
        @Binding var isOn: Bool

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.dialog)
            Button {
                isOn.toggle()
            } label: {
                HStack(spacing: Theme.Spacing.lg) {
                    SettingsSymbolTile(symbol: SettingsTab.extensions.systemImage, tint: SettingsTab.extensions.tint)
                        .opacity(isOn ? 1 : 0.6)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Extensions").font(.headline)
                        Text("\(count) installed in Raycast, copied as they are.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isOn ? Theme.Colors.brand : Color.secondary)
                        .accessibilityHidden(true)
                }
                .padding(Theme.Onboarding.fileCardInset)
                .background(
                    isOn ? Theme.Onboarding.importItemSelectedFill : Theme.Onboarding.fileCardFill, in: shape)
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }

    struct Header<Subtitle: View>: View {
        let title: LocalizedStringKey
        @ViewBuilder let subtitle: Subtitle

        var body: some View {
            VStack(spacing: Theme.Spacing.xl) {
                Text(title)
                    .font(.system(size: Theme.Onboarding.stepTitleSize, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                subtitle.font(.title3)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Icon: View {
        let symbol: String
        let compact: Bool
        var glyphScale: CGFloat = 0.5
        var weight: Font.Weight = .semibold

        var body: some View {
            let diameter = Theme.Onboarding.setupIconSize * (compact ? 0.6 : 1)
            Image(systemName: symbol)
                .font(.system(size: diameter * glyphScale, weight: weight))
                .foregroundStyle(Theme.Onboarding.emblemInk)
                .frame(width: diameter, height: diameter)
                .background(Theme.Onboarding.featureIconFill, in: Circle())
                .accessibilityHidden(true)
        }
    }
}
