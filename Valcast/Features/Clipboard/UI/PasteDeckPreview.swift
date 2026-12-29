import SwiftUI

/// Right-hand Paste Deck composer and live combined preview inside Clipboard History.
struct PasteDeckPreview: View {
    @Environment(\.metrics) private var metrics
    let items: [ClipboardItem]
    let renderedText: String
    let format: PasteDeckFormat
    let pasteTitle: String
    let onSelectFormat: (PasteDeckFormat) -> Void
    let onRemove: (UUID) -> Void
    let onClear: () -> Void
    let onPaste: () -> Void
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            formatStrip
                .padding(.horizontal, metrics.spacing.lg)
                .padding(.vertical, metrics.spacing.sm)
            Divider().overlay(Theme.Colors.separator)
            queuedChips
                .padding(.horizontal, metrics.spacing.lg)
                .padding(.vertical, metrics.spacing.sm)
            Divider().overlay(Theme.Colors.separator)
            ScrollView {
                Text(renderedText)
                    .font(metrics.typography.rowTitle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(metrics.spacing.lg)
                    .hideNativeScrollers()
            }
            .edgeDissolve()
            .thinScrollbar()
            Divider().overlay(Theme.Colors.separator)
            actionBar
                .padding(.horizontal, metrics.spacing.lg)
                .padding(.vertical, metrics.spacing.sm)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var formatStrip: some View {
        HStack(spacing: metrics.spacing.xs) {
            ForEach(PasteDeckFormat.allCases) { option in
                let active = option == format
                Button {
                    onSelectFormat(option)
                } label: {
                    Text(option.shortTitle)
                        .font(metrics.typography.keyCap)
                        .foregroundStyle(active ? .primary : .secondary)
                        .padding(.horizontal, metrics.spacing.sm)
                        .padding(.vertical, 3)
                        .background(
                            active ? Theme.Colors.selection : Theme.Colors.cardFill,
                            in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            Button("Clear", action: onClear)
                .font(metrics.typography.keyCap)
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
        }
    }

    private var queuedChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: metrics.spacing.xs) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 4) {
                        Text(verbatim: "\(index + 1).")
                            .font(metrics.typography.keyCap.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(Self.chipLabel(for: item))
                            .font(metrics.typography.keyCap)
                            .lineLimit(1)
                            .frame(maxWidth: 140, alignment: .leading)
                        Button {
                            onRemove(item.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "Remove from Paste Deck"))
                    }
                    .padding(.horizontal, metrics.spacing.sm)
                    .padding(.vertical, 3)
                    .background(Theme.Colors.cardFill, in: Capsule())
                }
            }
            .hideNativeScrollers()
        }
    }

    private var actionBar: some View {
        HStack(spacing: metrics.spacing.sm) {
            Text("\(items.count) queued")
                .font(metrics.typography.rowTrailing.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button("Copy Deck", action: onCopy)
                .font(metrics.typography.keyCap)
                .padding(.horizontal, metrics.spacing.md)
                .padding(.vertical, 4)
                .background(Theme.Colors.cardFill, in: Capsule())
                .buttonStyle(.plain)
            Button(action: onPaste) {
                HStack(spacing: 4) {
                    Text(pasteTitle)
                    Text(verbatim: "⇧⌘V")
                        .foregroundStyle(.secondary)
                }
                .font(metrics.typography.keyCap)
                .padding(.horizontal, metrics.spacing.md)
                .padding(.vertical, 4)
                .background(Theme.Colors.selection, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private static func chipLabel(for item: ClipboardItem) -> String {
        let raw = item.plainText ?? ""
        let trimmed = String(raw.prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.replacingOccurrences(of: "\n", with: " ")
    }
}
