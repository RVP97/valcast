import SwiftUI

struct ClipboardScreen: PaletteScreen {
    let store: ClipboardStore
    let core: AppCore
    let vm: PaletteState

    private var metrics: InterfaceMetrics { core.settings.interfaceSize.metrics }
    let openActions: () -> Void
    let scrollToFollow: () -> Void

    var rows: [ClipboardItem] {
        let base = store.search(vm.query, filter: vm.clipboardFilter)
        guard let sourceID = vm.clipboardSourceBundleID else { return base }
        return base.filter { $0.sourceBundleID == sourceID }
    }

    var landingSelection: Int { store.landingIndex(in: vm.query, filter: vm.clipboardFilter) }

    var primaryActionTitle: String {
        let defaultAction = core.settings.clipboardDefaultAction
        let action = item(at: vm.selection).flatMap { defaultAction.action(for: .return, on: $0) }
        return (action ?? defaultAction).title(pastingInto: vm.pasteTarget)
    }

    private func item(at selection: Int) -> ClipboardItem? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let item = item(at: selection) else { return nil }
        return ClipboardActionsMenu.content(
            item: item, core: core, store: store, target: vm.pasteTarget)
    }

    func activate(at selection: Int) {
        guard let item = item(at: selection) else { return }
        core.clipboardCoordinator.activate(item)
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        switch shortcut {
        case .commandDelete, .delete:
            delete(at: selection)
            return true
        case .deleteAll:
            deleteAll()
            return true
        case .pin: return pin(at: selection)
        case .quickLook:
            guard let item = item(at: selection) else { return false }
            return core.clipboardCoordinator.quickLook(item)
        case .favoriteSlot(let index):
            if activatePinned(at: index) { return true }
            let list = rows
            guard list.indices.contains(index) else { return false }
            core.clipboardCoordinator.activate(list[index])
            return true
        case .copyText:
            guard let item = item(at: selection), item.offersTextExtraction else { return false }
            core.clipboardCoordinator.copyImageText(item)
            return true
        case .showInFinder:
            guard let item = item(at: selection), item.kind != .text else { return false }
            core.clipboardCoordinator.revealClip(item)
            return true
        case .edit:
            guard let item = item(at: selection), item.kind == .text else { return false }
            Task { await core.clipboardCoordinator.editClip(item) }
            return true
        case .duplicate:
            guard let item = item(at: selection) else { return false }
            core.clipboardCoordinator.togglePasteDeck(item)
            return true
        case .pasteFile:
            guard core.clipboardCoordinator.pasteDeck.renderedText(from: store.items) != nil else {
                return false
            }
            core.clipboardCoordinator.pasteDeckToFrontmost()
            return true
        default: return false
        }
    }

    private func activatePinned(at index: Int) -> Bool {
        guard let item = store.pinnedItem(at: index, in: vm.query, filter: vm.clipboardFilter) else {
            return false
        }
        core.clipboardCoordinator.activate(item)
        return true
    }

    /// ⌘↵ — the action ↵ is not set to.
    func secondary(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        return core.clipboardCoordinator.activate(item, chord: .command)
    }

    /// ⌃⌘↵ — Paste as Plain Text, or Paste while that is the default.
    func tertiary(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        return core.clipboardCoordinator.activate(item, chord: .controlCommand)
    }

    /// ⌥↵ — the palette stays up, so a run of entries goes over without re-summoning it.
    func pasteKeepingWindowOpen(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        core.clipboardCoordinator.pasteKeepingWindowOpen(item)
        return true
    }

    private func pin(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        core.clipboardCoordinator.togglePinnedClip(item)
        return true
    }

    /// ⌘⌫ / ⌃X — the screen owns the chord whether or not a row sits under the selection.
    private func delete(at selection: Int) {
        guard let item = item(at: selection) else { return }
        core.clipboardCoordinator.pasteDeck.remove(item.id)
        store.remove(item)
    }

    /// ⌃⇧X — mirrors the Actions row, confirmation included; pinned entries go with the rest.
    private func deleteAll() {
        Task { await core.clipboardCoordinator.deleteAllClips() }
    }

    /// Follow a row the store moved; with a query typed the highlight stays put.
    private func follow(from old: ClipFollowKey, to new: ClipFollowKey) {
        // A nil `old.id` is the first load landing, not a row that moved.
        guard old.id != nil else { return }
        let rows = rows
        if vm.query.trimmingCharacters(in: .whitespaces).isEmpty, old.id != new.id, let id = new.id,
            let index = rows.firstIndex(where: { $0.id == id })
        {
            vm.selection = index
        }
        scrollToFollow()
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            content(selection: selection, scroll: scroll)
                .onChange(of: ClipFollowKey(id: store.items.first?.id, token: vm.followToken)) {
                    old, new in
                    follow(from: old, to: new)
                }
        )
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        let rows = rows
        // Empty history: centre one message across the panel, not in the list column.
        if rows.isEmpty {
            // Names the filter, so one hiding every entry doesn't read as an empty history.
            EmptyResults(text: vm.clipboardFilter.emptyMessage)
        } else {
            let selected = item(at: selection)
            let deckSession = core.clipboardCoordinator.pasteDeck
            let deckItems = deckSession.resolvedItems(from: store.items)
            let deckPositions = Dictionary(
                uniqueKeysWithValues: deckItems.enumerated().map { ($0.element.id, $0.offset + 1) })
            let deckText = deckSession.renderedText(from: store.items)
            HStack(spacing: 0) {
                ClipboardList(
                    results: rows,
                    selectedID: selected?.id,
                    deckPosition: { deckPositions[$0] },
                    scroll: scroll,
                    onSelect: { item in vm.selection = rows.firstIndex(of: item) ?? 0 },
                    onActivate: { activate(at: vm.selection) },
                    onActions: { item in
                        if let index = rows.firstIndex(of: item) { vm.selection = index }
                        openActions()
                    },
                    onDragPayload: { core.clipboardCoordinator.dragPayload(for: $0) },
                    onDropped: { core.paletteCoordinator.dragLanded() }
                )
                .frame(width: metrics.size.clipboardListWidth)
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(width: 1)
                if !deckItems.isEmpty, let deckText {
                    VStack(spacing: 0) {
                        HStack(spacing: metrics.spacing.xs) {
                            deckModeTab(
                                title: String(localized: "Paste Deck (\(deckItems.count))"),
                                active: deckSession.showsPreview
                            ) { deckSession.showsPreview = true }
                            deckModeTab(
                                title: String(localized: "Selected Entry"),
                                active: !deckSession.showsPreview
                            ) { deckSession.showsPreview = false }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, metrics.spacing.lg)
                        .padding(.vertical, metrics.spacing.sm)
                        Divider().overlay(Theme.Colors.separator)
                        if deckSession.showsPreview {
                            PasteDeckPreview(
                                items: deckItems,
                                renderedText: deckText,
                                format: deckSession.format,
                                pasteTitle: vm.pasteTarget?.pasteTitle ?? String(localized: "Paste Deck"),
                                onSelectFormat: { deckSession.setFormat($0) },
                                onRemove: { deckSession.remove($0) },
                                onClear: { core.clipboardCoordinator.clearPasteDeck() },
                                onPaste: { core.clipboardCoordinator.pasteDeckToFrontmost() },
                                onCopy: { core.clipboardCoordinator.copyPasteDeck() }
                            )
                        } else {
                            ClipboardPreview(item: selected, searchQuery: vm.query)
                        }
                    }
                } else {
                    ClipboardPreview(item: selected, searchQuery: vm.query)
                }
            }
        }
    }

    private func deckModeTab(
        title: String, active: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(metrics.typography.keyCap)
                .foregroundStyle(active ? .primary : .secondary)
                .padding(.horizontal, metrics.spacing.sm)
                .padding(.vertical, 3)
                .background(active ? Theme.Colors.selection : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Change key for the follow-the-moved-row handler, read from the store, not the results.
private struct ClipFollowKey: Equatable {
    let id: ClipboardItem.ID?
    let token: UUID
}

@MainActor
enum ClipboardActionsMenu {
    static func content(
        item: ClipboardItem, core: AppCore, store: ClipboardStore, target: PasteTarget?
    ) -> PopoverMenuContent {
        let defaultAction = core.settings.clipboardDefaultAction
        // Chord order puts the default first, beside the ↵ it answers.
        var items: [PopoverMenuItem] = ClipboardChord.allCases.compactMap { chord in
            defaultAction.action(for: chord, on: item).map { action in
                PopoverMenuItem(
                    title: action.title(pastingInto: target), icon: icon(for: action, target: target),
                    shortcut: chord.label
                ) {
                    core.clipboardCoordinator.perform(action, on: item)
                }
            }
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Paste and Keep Window Open"),
                icon: .paste(target, fallback: "macwindow"),
                shortcut: "⌥↵"
            ) {
                core.clipboardCoordinator.pasteKeepingWindowOpen(item)
            })
        if item.plainText != nil {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Paste as Typing"), systemImage: "keyboard.badge.ellipsis"
                ) {
                    core.clipboardCoordinator.pasteAsTyping(item)
                })
        }
        let deckSession = core.clipboardCoordinator.pasteDeck
        let queuedCount = deckSession.resolvedItems(from: store.items).count
        let inDeck = deckSession.position(of: item.id) != nil
        if item.plainText != nil {
            items.append(
                PopoverMenuItem(
                    title: inDeck
                        ? String(localized: "Remove from Paste Deck")
                        : String(localized: "Add to Paste Deck"),
                    systemImage: inDeck ? "square.stack.3d.up.slash" : "square.stack.3d.up",
                    sectionTitle: String(localized: "Paste Deck"),
                    startsSection: true,
                    shortcut: "⌘D"
                ) {
                    core.clipboardCoordinator.togglePasteDeck(item)
                })
        }
        if queuedCount > 0 {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Paste Deck (\(queuedCount))"),
                    icon: .paste(target, fallback: "doc.on.clipboard"),
                    sectionTitle: item.plainText == nil ? String(localized: "Paste Deck") : nil,
                    startsSection: item.plainText == nil,
                    shortcut: "⇧⌘V"
                ) {
                    core.clipboardCoordinator.pasteDeckToFrontmost()
                })
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Copy Paste Deck"),
                    systemImage: "doc.on.doc"
                ) {
                    core.clipboardCoordinator.copyPasteDeck()
                })
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Paste Deck Format: \(deckSession.format.title)"),
                    systemImage: "list.bullet"
                ) {
                    deckSession.cycleFormat()
                })
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Clear Paste Deck"),
                    systemImage: "xmark.circle"
                ) {
                    core.clipboardCoordinator.clearPasteDeck()
                })
        }
        if item.kind == .text {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Edit Entry"), systemImage: "pencil", startsSection: true,
                    shortcut: "⌘E"
                ) {
                    Task { await core.clipboardCoordinator.editClip(item) }
                })
        }
        items.append(
            PopoverMenuItem(
                title: item.isPinned ? String(localized: "Unpin Entry") : String(localized: "Pin Entry"),
                systemImage: item.isPinned ? "pin.slash" : "pin", startsSection: item.kind != .text,
                shortcut: "⌘."
            ) {
                core.clipboardCoordinator.togglePinnedClip(item)
            })
        if item.offersTextExtraction {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Copy Text"), systemImage: "doc.text.viewfinder",
                    shortcut: "⇧⌘T"
                ) {
                    core.clipboardCoordinator.copyImageText(item)
                })
        }
        if item.kind != .text {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Quick Look"), systemImage: "eye", shortcut: "⌘Y"
                ) {
                    _ = core.clipboardCoordinator.quickLook(item)
                })
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Show in Finder"), systemImage: "folder", shortcut: "⌘F"
                ) {
                    core.clipboardCoordinator.revealClip(item)
                })
        }
        if item.kind == .text, let text = item.text, !text.isEmpty {
            let transforms = ClipboardTextTransform.available(for: text)
            for (index, transform) in transforms.enumerated() {
                items.append(
                    PopoverMenuItem(
                        title: transform.title,
                        systemImage: transform.systemImage,
                        sectionTitle: index == 0 ? String(localized: "Transform") : nil,
                        startsSection: index == 0
                    ) {
                        core.clipboardCoordinator.applyTransform(
                            transform.output, label: transform.title)
                    })
            }
        }
        if item.kind == .file {
            items.append(
                PopoverMenuItem(title: String(localized: "Open"), systemImage: "arrow.up.forward.app") {
                    core.clipboardCoordinator.openClip(item)
                })
            items.append(
                PopoverMenuItem(title: String(localized: "Copy Path"), systemImage: "doc.on.clipboard") {
                    core.clipboardCoordinator.copyClipPath(item)
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Delete Entry"), systemImage: "trash", startsSection: true,
                shortcut: "⌃X", isDestructive: true
            ) {
                store.remove(item)
            })
        items.append(
            PopoverMenuItem(
                title: String(localized: "Delete All Entries"), systemImage: "trash", shortcut: "⌃⇧X",
                isDestructive: true
            ) {
                Task { await core.clipboardCoordinator.deleteAllClips() }
            })
        return PopoverMenuContent(header: headerText(item), items: items)
    }

    private static func icon(
        for action: ClipboardDefaultAction, target: PasteTarget?
    ) -> PopoverMenuIcon {
        switch action {
        case .paste: .paste(target, fallback: "doc.on.clipboard")
        case .copy: .symbol("doc.on.doc")
        case .pastePlainText: .paste(target, fallback: "doc.plaintext")
        }
    }

    private static func headerText(_ item: ClipboardItem) -> String {
        switch item.kind {
        case .text:
            // Collapse whitespace so a multi-line copy stays a clean one-line title.
            let oneLine = (item.text ?? "").split(whereSeparator: \.isWhitespace).joined(
                separator: " ")
            return String(oneLine.prefix(40))
        case .image: return String(localized: "Image")
        case .file: return (item.filePath as NSString?)?.lastPathComponent ?? String(localized: "File")
        }
    }
}

extension ClipboardDefaultAction {
    func title(pastingInto target: PasteTarget?) -> String {
        guard let target else { return title }
        switch self {
        case .paste: return String(localized: "Paste to \(target.name)")
        case .copy: return title
        case .pastePlainText: return String(localized: "Paste as Plain Text to \(target.name)")
        }
    }
}


enum ClipboardTextTransform {
    struct Option {
        let title: String
        let systemImage: String
        let output: String
    }

    static func available(for text: String) -> [Option] {
        var options: [Option] = []
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != text, !trimmed.isEmpty {
            options.append(Option(
                title: String(localized: "Trim Whitespace"),
                systemImage: "scissors",
                output: trimmed))
        }
        if let pretty = prettyJSON(from: trimmed) {
            options.append(Option(
                title: String(localized: "Format JSON"),
                systemImage: "curlybraces",
                output: pretty))
        }
        if let minified = minifiedJSON(from: trimmed) {
            options.append(Option(
                title: String(localized: "Minify JSON"),
                systemImage: "arrow.right.to.line.compact",
                output: minified))
        }
        let upper = text.localizedUppercase
        if upper != text {
            options.append(Option(
                title: String(localized: "UPPERCASE"),
                systemImage: "textformat.size.larger",
                output: upper))
        }
        let lower = text.localizedLowercase
        if lower != text {
            options.append(Option(
                title: String(localized: "lowercase"),
                systemImage: "textformat.size.smaller",
                output: lower))
        }
        let titled = text.localizedCapitalized
        if titled != text {
            options.append(Option(
                title: String(localized: "Title Case"),
                systemImage: "textformat",
                output: titled))
        }
        return options
    }

    static func prettyJSON(from text: String) -> String? {
        guard (text.hasPrefix("{") && text.hasSuffix("}"))
            || (text.hasPrefix("[") && text.hasSuffix("]")),
            let data = text.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data),
            let formatted = try? JSONSerialization.data(
                withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
            let str = String(data: formatted, encoding: .utf8)
        else { return nil }
        return str
    }

    static func minifiedJSON(from text: String) -> String? {
        guard (text.hasPrefix("{") && text.hasSuffix("}"))
            || (text.hasPrefix("[") && text.hasSuffix("]")),
            let data = text.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data),
            let compact = try? JSONSerialization.data(
                withJSONObject: obj, options: [.withoutEscapingSlashes]),
            let str = String(data: compact, encoding: .utf8),
            str != text
        else { return nil }
        return str
    }
}
