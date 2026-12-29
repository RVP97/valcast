import SwiftUI

struct TranslateScreen: PaletteScreen {
    let coordinator: TranslateCoordinator
    let target: PasteTarget?

    struct PlaceholderRow: Identifiable { let id = 0 }

    var rows: [PlaceholderRow] { [] }
    var hidesSearchField: Bool { true }
    var actsWithoutRows: Bool { true }
    var primaryActionTitle: String { String(localized: "Copy Translation") }

    private var hasTranslation: Bool {
        coordinator.session.hasFreshTranslation
    }

    func hasPrimaryAction(at selection: Int) -> Bool { hasTranslation }
    func isPrimaryActionEnabled(at selection: Int) -> Bool { hasTranslation }
    func hasActions(at selection: Int) -> Bool { true }

    func actions(at selection: Int) -> PopoverMenuContent? {
        var items: [PopoverMenuItem] = []
        if hasTranslation {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Copy Translation"), systemImage: "doc.on.doc",
                    shortcut: "⌘↵"
                ) {
                    coordinator.copyTranslation()
                })
            items.append(
                PopoverMenuItem(
                    title: target?.pasteTitle ?? String(localized: "Paste Translation"),
                    icon: .paste(target, fallback: "doc.on.clipboard"),
                    shortcut: "⌥↵"
                ) {
                    coordinator.pasteTranslation()
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Swap Languages"),
                systemImage: "arrow.left.arrow.right",
                isEnabled: coordinator.session.pair.canSwap,
                startsSection: !items.isEmpty
            ) {
                coordinator.swapLanguages()
            })
        items.append(
            PopoverMenuItem(
                title: String(localized: "Paste from Clipboard"),
                systemImage: "clipboard"
            ) {
                coordinator.pasteFromClipboard()
            })
        if !coordinator.session.inputText.isEmpty {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Clear Text"), systemImage: "xmark.circle",
                    startsSection: true
                ) {
                    coordinator.clear()
                })
        }
        return PopoverMenuContent(header: String(localized: "Translate"), items: items)
    }

    func activate(at selection: Int) {
        guard hasTranslation else { return }
        coordinator.copyTranslation()
    }

    func secondary(at selection: Int) -> Bool {
        guard hasTranslation else { return false }
        coordinator.copyTranslation()
        return true
    }

    func pasteKeepingWindowOpen(at selection: Int) -> Bool {
        guard hasTranslation else { return false }
        coordinator.pasteTranslation()
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(TranslateBodyView(coordinator: coordinator))
    }
}

private struct TranslateBodyView: View {
    @Environment(\.metrics) private var metrics
    let coordinator: TranslateCoordinator
    @FocusState private var editorFocused: Bool

    private var session: TranslateSession { coordinator.session }

    var body: some View {
        VStack(spacing: 0) {
            languageBar
                .padding(.horizontal, metrics.spacing.lg)
                .padding(.vertical, metrics.spacing.sm)
            Divider().overlay(Theme.Colors.separator)
            HStack(spacing: 0) {
                sourcePane
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(width: 1)
                targetPane
            }
        }
        .onAppear { editorFocused = true }
    }

    private var languageBar: some View {
        HStack(spacing: metrics.spacing.md) {
            Menu {
                Button("Auto-Detect") { session.setSource(.auto) }
                Divider()
                ForEach(session.supportedLanguages, id: \.minimalIdentifier) { language in
                    Button(TextTranslator.displayName(of: language)) {
                        session.setSource(.language(language.minimalIdentifier))
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(sourceLabel)
                        .font(metrics.typography.menuRow)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, metrics.spacing.sm)
                .padding(.vertical, 4)
                .background(Theme.Colors.cardFill, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button {
                coordinator.swapLanguages()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(session.pair.canSwap ? .primary : .tertiary)
                    .padding(6)
                    .background(Theme.Colors.cardFill, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!session.pair.canSwap)
            .accessibilityLabel(String(localized: "Swap Languages"))

            Menu {
                ForEach(session.supportedLanguages, id: \.minimalIdentifier) { language in
                    Button(TextTranslator.displayName(of: language)) {
                        session.setTarget(language.minimalIdentifier)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(targetLabel)
                        .font(metrics.typography.menuRow)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, metrics.spacing.sm)
                .padding(.vertical, 4)
                .background(Theme.Colors.cardFill, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer(minLength: 0)

            if !session.inputText.isEmpty {
                Button("Clear") { coordinator.clear() }
                    .font(metrics.typography.keyCap)
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
            }
        }
    }

    private var sourcePane: some View {
        ZStack(alignment: .topLeading) {
            if session.inputText.isEmpty {
                Text("Type or paste text to translate…")
                    .font(metrics.typography.rowTitle)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, metrics.spacing.lg + 5)
                    .padding(.vertical, metrics.spacing.lg)
                    .allowsHitTesting(false)
            }
            TextEditor(
                text: Binding(
                    get: { session.inputText },
                    set: { session.updateInput($0) })
            )
            .font(metrics.typography.rowTitle)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, metrics.spacing.lg)
            .padding(.vertical, metrics.spacing.md)
            .focused($editorFocused)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var targetPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.spacing.sm) {
                if let error = session.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(.secondary)
                } else if !session.outputText.isEmpty {
                    Text(session.outputText)
                        .font(metrics.typography.rowTitle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                } else if session.isTranslating {
                    HStack(spacing: metrics.spacing.sm) {
                        ProgressView().controlSize(.small)
                        Text("Translating…")
                            .font(metrics.typography.rowTrailing)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Translation appears here")
                        .font(metrics.typography.rowTitle)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(metrics.spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hideNativeScrollers()
        }
        .edgeDissolve()
        .thinScrollbar()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sourceLabel: String {
        switch session.pair.source {
        case .auto:
            if let detected = session.pair.detectedSourceIdentifier {
                let name = TextTranslator.displayName(of: Locale.Language(identifier: detected))
                return String(localized: "Auto (\(name))")
            }
            return String(localized: "Auto-Detect")
        case .language(let id):
            return TextTranslator.displayName(of: Locale.Language(identifier: id))
        }
    }

    private var targetLabel: String {
        TextTranslator.displayName(of: Locale.Language(identifier: session.pair.targetIdentifier))
    }
}
