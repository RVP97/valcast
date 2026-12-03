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
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: PreviewMarkdownBlock) -> some View {
        switch block {
        case .heading(_, let level, let content):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(renderInlines(content))
                    .font(headingFont(for: level))
                    .textSelection(.enabled)
                if level <= 2 {
                    Divider()
                }
            }
            .padding(.top, level == 1 ? Theme.Spacing.xs : Theme.Spacing.sm)

        case .paragraph(_, let content):
            Text(renderInlines(content))
                .font(.body)
                .lineSpacing(4)
                .textSelection(.enabled)

        case .codeBlock(_, let language, let code):
            MarkdownCodeBlockCard(
                languageTag: language, code: code, isDark: colorScheme == .dark, onCopy: onCopyCode)

        case .blockquote(_, let nested):
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.accentColor.opacity(0.65))
                    .frame(width: 3)
                MarkdownBlocksView(blocks: nested, onCopyCode: onCopyCode)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, Theme.Spacing.xs)

        case .bulletList(_, let items):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Text(verbatim: "•")
                            .foregroundStyle(.secondary)
                        Text(renderInlines(item.content))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, Theme.Spacing.sm)

        case .numberedList(_, let start, let items):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Text(verbatim: "\(start + offset).")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(renderInlines(item.content))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, Theme.Spacing.sm)

        case .taskList(_, let items):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Image(systemName: item.checked ? "checkmark.square.fill" : "square")
                            .foregroundStyle(item.checked ? Color.accentColor : Color.secondary)
                        Text(renderInlines(item.content))
                            .strikethrough(item.checked)
                            .foregroundStyle(item.checked ? .secondary : .primary)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, Theme.Spacing.sm)

        case .table(_, let headers, let alignments, let rows):
            MarkdownTableCard(
                headers: headers, alignments: alignments, rows: rows, renderInlines: renderInlines)

        case .thematicBreak:
            Divider()
                .padding(.vertical, Theme.Spacing.sm)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: .system(size: 26, weight: .bold)
        case 2: .system(size: 21, weight: .semibold)
        case 3: .system(size: 17, weight: .semibold)
        case 4: .system(size: 15, weight: .semibold)
        default: .system(size: 13.5, weight: .semibold)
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

    var body: some View {
        let lang = CodeLanguage.fromFenceTag(languageTag)
        let highlighted = CodeSyntaxHighlighter.highlight(code, language: lang)

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: languageTag.isEmpty ? lang.displayName : languageTag)
                    .font(.caption.monospaced().weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    onCopy(code)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.sm)
            .background(isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.04))

            Divider()

            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(highlighted.lines) { line in
                        Text(
                            SyntaxTheme.attributedString(
                                text: line.text.isEmpty ? " " : line.text,
                                runs: line.runs,
                                isDark: isDark)
                        )
                        .font(.system(size: 12.5, design: .monospaced))
                        .textSelection(.enabled)
                    }
                }
                .padding(Theme.Spacing.xl)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous)
                .fill(isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous))
    }
}

private struct MarkdownTableCard: View {
    let headers: [[PreviewMarkdownInline]]
    let alignments: [PreviewMarkdownTableAlignment]
    let rows: [[[PreviewMarkdownInline]]]
    let renderInlines: ([PreviewMarkdownInline]) -> AttributedString

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { col, header in
                        Text(renderInlines(header))
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, Theme.Spacing.xl)
                            .padding(.vertical, Theme.Spacing.md)
                            .frame(maxWidth: .infinity, alignment: alignment(for: col))
                    }
                }
                .background(Theme.Colors.cardFill)

                Divider()

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    GridRow {
                        ForEach(0..<headers.count, id: \.self) { col in
                            let cell = col < row.count ? row[col] : []
                            Text(renderInlines(cell))
                                .font(.callout)
                                .padding(.horizontal, Theme.Spacing.xl)
                                .padding(.vertical, Theme.Spacing.sm)
                                .frame(maxWidth: .infinity, alignment: alignment(for: col))
                                .textSelection(.enabled)
                        }
                    }
                    .background(rowIndex.isMultiple(of: 2) ? Color.clear : Theme.Colors.cardFill.opacity(0.5))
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
