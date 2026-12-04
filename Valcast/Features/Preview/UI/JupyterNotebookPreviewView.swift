import AppKit
import SwiftUI

struct JupyterNotebookPreviewView: View {
    let document: JupyterNotebookDocument
    let onCopyText: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            notebookHeader
            Divider()

            if let error = document.parseError {
                ContentUnavailableView(
                    String(localized: "Unable to Read Notebook"),
                    systemImage: "book.pages",
                    description: Text(verbatim: error)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                        ForEach(document.cells) { cell in
                            notebookCellView(cell)
                        }
                    }
                    .frame(maxWidth: 840, alignment: .leading)
                    .padding(.horizontal, Theme.Spacing.xxl)
                    .padding(.vertical, Theme.Spacing.xl)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
    }

    private var notebookHeader: some View {
        HStack(spacing: Theme.Spacing.md) {
            Label(document.kernelName, systemImage: "cpu")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
            Text(verbatim: "·")
                .foregroundStyle(.quaternary)
            Text(verbatim: "nbformat \(document.nbFormat)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(document.codeCellCount) code")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(verbatim: "·")
                .foregroundStyle(.quaternary)
            Text("\(document.markdownCellCount) markdown")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    @ViewBuilder
    private func notebookCellView(_ cell: NotebookCell) -> some View {
        switch cell.kind {
        case .markdown:
            let md = PreviewMarkdownDocument.parse(cell.source)
            MarkdownBlocksView(blocks: md.blocks, onCopyCode: onCopyText)
                .padding(.horizontal, Theme.Spacing.xs)

        case .code:
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                codeInputBox(cell)
                ForEach(cell.outputs) { output in
                    notebookOutputView(output)
                }
            }

        case .raw:
            Text(verbatim: cell.source)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(Theme.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .fill(Theme.Colors.cardFill)
                )
        }
    }

    private func codeInputBox(_ cell: NotebookCell) -> some View {
        let highlighted = CodeSyntaxHighlighter.highlight(cell.source, language: document.language)
        let isDark = colorScheme == .dark
        let execLabel = cell.executionCount.map { "In [\($0)]:" } ?? "In [ ]:"

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: execLabel)
                    .font(.caption.monospaced().weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Spacer()
                Button {
                    onCopyText(cell.source)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.xs)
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
                .padding(Theme.Spacing.md)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous)
                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.codeBlock, style: .continuous))
    }

    @ViewBuilder
    private func notebookOutputView(_ output: NotebookOutput) -> some View {
        switch output.kind {
        case .stream(let name, let text):
            Text(verbatim: text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(name == "stderr" ? Color.orange : Color.primary)
                .textSelection(.enabled)
                .padding(Theme.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .fill(name == "stderr" ? Color.orange.opacity(0.10) : Theme.Colors.cardFill)
                )

        case .plainText(let text):
            Text(verbatim: text)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .padding(Theme.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .fill(Theme.Colors.cardFill)
                )

        case .imagePNG(let data):
            if let nsImage = NSImage(data: data) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 420)
                    .padding(Theme.Spacing.sm)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .fill(Color.white)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            }

        case .error(let name, let value, let traceback):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(verbatim: "\(name): \(value)")
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.red)
                if !traceback.isEmpty {
                    Text(verbatim: traceback.joined(separator: "\n"))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.red.opacity(0.9))
                        .textSelection(.enabled)
                }
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(Color.red.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Color.red.opacity(0.3), lineWidth: 1)
            )
        }
    }
}
