import AppKit
import SwiftUI

struct MarkdownPreviewView: View {
    let document: PreviewMarkdownDocument
    let onCopyText: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                if !document.frontmatter.isEmpty {
                    frontmatterBar
                }
                MarkdownBlocksView(blocks: document.blocks, onCopyCode: onCopyText)
            }
            .frame(maxWidth: 780, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.xxxl)
            .padding(.vertical, Theme.Spacing.xxl)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var frontmatterBar: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Frontmatter")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            FlowLayoutRow(entries: document.frontmatter)
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
        )
    }
}

private struct FlowLayoutRow: View {
    let entries: [PreviewMarkdownFrontmatterEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            ForEach(entries) { entry in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                    Text(verbatim: entry.key)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: entry.value)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

struct MarkdownBlocksView: View {
    let blocks: [PreviewMarkdownBlock]
    let onCopyCode: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: PreviewMarkdownBlock) -> some View {
        switch block {
        case .heading(_, let level, let content):
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text(renderInlines(content))
                    .font(headingFont(for: level))
                    .foregroundStyle(level >= 6 ? .secondary : .primary)
                    .tracking(level == 1 ? -0.4 : (level == 2 ? -0.2 : 0))
                    .textSelection(.enabled)
                if level <= 2 {
                    Rectangle()
                        .fill(Theme.Colors.separator.opacity(level == 1 ? 0.9 : 0.6))
                        .frame(height: Theme.Size.hairline)
                }
            }
            .padding(.top, headingTopPadding(for: level))
            .padding(.bottom, level <= 2 ? Theme.Spacing.xs : 0)

        case .paragraph(_, let content):
            Text(renderInlines(content))
                .font(.body)
                .lineSpacing(5)
                .textSelection(.enabled)

        case .codeBlock(_, let language, let code):
            MarkdownCodeBlockCard(
                languageTag: language, code: code, isDark: colorScheme == .dark, onCopy: onCopyCode)

        case .blockquote(_, let nested):
            let isDark = colorScheme == .dark
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.accentColor.opacity(isDark ? 0.85 : 0.78))
                    .frame(width: 3.5)
                MarkdownBlocksView(blocks: nested, onCopyCode: onCopyCode)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.lg)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                    .fill(Color.accentColor.opacity(isDark ? 0.08 : 0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(isDark ? 0.16 : 0.12), lineWidth: 0.75)
            )

        case .bulletList(_, let items):
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Text(verbatim: "•")
                            .foregroundStyle(Color.accentColor.opacity(0.75))
                        Text(renderInlines(item.content))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, Theme.Spacing.md)

        case .numberedList(_, let start, let items):
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Text(verbatim: "\(start + offset).")
                            .font(.body.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(renderInlines(item.content))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, Theme.Spacing.md)

        case .taskList(_, let items):
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Image(systemName: item.checked ? "checkmark.square.fill" : "square")
                            .foregroundStyle(item.checked ? Color.accentColor : Color.secondary)
                        Text(renderInlines(item.content))
                            .strikethrough(item.checked)
                            .foregroundStyle(item.checked ? .secondary : .primary)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, Theme.Spacing.md)

        case .table(_, let headers, let alignments, let rows):
            MarkdownTableCard(
                headers: headers, alignments: alignments, rows: rows,
                isDark: colorScheme == .dark, renderInlines: renderInlines)

        case .thematicBreak:
            Rectangle()
                .fill(Theme.Colors.separator)
                .frame(height: Theme.Size.hairline)
                .padding(.vertical, Theme.Spacing.md)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: .system(size: 28, weight: .bold)
        case 2: .system(size: 21, weight: .semibold)
        case 3: .system(size: 17, weight: .semibold)
        case 4: .system(size: 15, weight: .semibold)
        default: .system(size: 13.5, weight: .semibold)
        }
    }

    private func headingTopPadding(for level: Int) -> CGFloat {
        switch level {
        case 1: Theme.Spacing.md
        case 2: Theme.Spacing.xl
        case 3: Theme.Spacing.md
        default: Theme.Spacing.sm
        }
    }

    private func renderInlines(_ inlines: [PreviewMarkdownInline]) -> AttributedString {
        var result = AttributedString()
        for inline in inlines {
            result.append(renderInline(inline))
        }
        return result
    }

    private func renderInline(_ inline: PreviewMarkdownInline) -> AttributedString {
        switch inline {
        case .text(let value):
            return AttributedString(value)
        case .bold(let children):
            var str = renderInlines(children)
            str.inlinePresentationIntent = .stronglyEmphasized
            return str
        case .italic(let children):
            var str = renderInlines(children)
            str.inlinePresentationIntent = .emphasized
            return str
        case .strikethrough(let children):
            var str = renderInlines(children)
            str.strikethroughStyle = .single
            return str
        case .code(let value):
            var str = AttributedString(" \(value) ")
            str.font = .system(.callout, design: .monospaced)
            str.backgroundColor = colorScheme == .dark
                ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
            return str
        case .link(let label, let destination):
            var str = renderInlines(label)
            str.foregroundColor = .accentColor
            str.underlineStyle = .single
            if let url = URL(string: destination), url.scheme == "http" || url.scheme == "https" {
                str.link = url
            }
            return str
        case .image(let alt, _):
            var str = AttributedString("[\(alt.isEmpty ? "Image" : alt)]")
            str.foregroundColor = .secondary
            return str
        }
    }
}

private struct MarkdownCodeBlockCard: View {
    let languageTag: String
    let code: String
    let isDark: Bool
    let onCopy: (String) -> Void

    @State private var didCopy = false
    @State private var isCopyHovered = false
    @State private var copyResetTask: Task<Void, Never>?

    var body: some View {
        let lang = CodeLanguage.fromFenceTag(languageTag)
        let highlighted = CodeSyntaxHighlighter.highlight(code, language: lang)
        let label = languageTag.isEmpty ? lang.displayName : languageTag

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: label)
                    .font(.caption2.monospaced().weight(.semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, 2.5)
                    .background(Theme.Colors.controlSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5))
                Spacer()
                Button {
                    onCopy(code)
                    didCopy = true
                    copyResetTask?.cancel()
                    copyResetTask = Task {
                        try? await Task.sleep(for: .milliseconds(1100))
                        guard !Task.isCancelled else { return }
                        didCopy = false
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(didCopy ? String(localized: "Copied") : String(localized: "Copy"))
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(didCopy ? Theme.Colors.success : Theme.Colors.textSecondary)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, 3)
                    .background(
                        didCopy
                            ? Theme.Colors.success.opacity(0.14)
                            : (isCopyHovered ? Theme.Colors.controlSurface : Color.clear),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .onHover { isCopyHovered = $0 }
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.md)
            .background(isDark ? Color.white.opacity(0.045) : Color.black.opacity(0.035))

            Rectangle()
                .fill(Theme.Colors.separator.opacity(0.75))
                .frame(height: Theme.Size.hairline)

            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(highlighted.lines) { line in
                        Text(
                            SyntaxTheme.attributedString(
                                text: line.text.isEmpty ? " " : line.text,
                                runs: line.runs,
                                isDark: isDark,
                                fontSize: 12.5)
                        )
                        .font(.system(size: 12.5, design: .monospaced))
                        .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, Theme.Spacing.xl + 2)
                .padding(.vertical, Theme.Spacing.xl)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous)
                .fill(isDark ? Color.black.opacity(0.32) : Color.black.opacity(0.028))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous))
        .onDisappear { copyResetTask?.cancel() }
    }
}

private struct MarkdownTableCard: View {
    let headers: [[PreviewMarkdownInline]]
    let alignments: [PreviewMarkdownTableAlignment]
    let rows: [[[PreviewMarkdownInline]]]
    let isDark: Bool
    let renderInlines: ([PreviewMarkdownInline]) -> AttributedString

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { col, header in
                        Text(renderInlines(header))
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .padding(.horizontal, Theme.Spacing.xl + 2)
                            .padding(.vertical, Theme.Spacing.lg)
                            .frame(maxWidth: .infinity, alignment: alignment(for: col))
                    }
                }
                .background(isDark ? Color.white.opacity(0.075) : Color.black.opacity(0.055))

                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(height: Theme.Size.hairline)

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    GridRow {
                        ForEach(0..<headers.count, id: \.self) { col in
                            let cell = col < row.count ? row[col] : []
                            Text(renderInlines(cell))
                                .font(.callout)
                                .padding(.horizontal, Theme.Spacing.xl + 2)
                                .padding(.vertical, Theme.Spacing.md)
                                .frame(maxWidth: .infinity, alignment: alignment(for: col))
                                .textSelection(.enabled)
                        }
                    }
                    .background(
                        rowIndex.isMultiple(of: 2)
                            ? Color.clear
                            : (isDark ? Color.white.opacity(0.035) : Color.black.opacity(0.025))
                    )
                    if rowIndex + 1 < rows.count {
                        Rectangle()
                            .fill(Theme.Colors.separator.opacity(0.55))
                            .frame(height: Theme.Size.hairline)
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    private func alignment(for col: Int) -> Alignment {
        guard col < alignments.count else { return .leading }
        switch alignments[col] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}
