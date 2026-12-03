import AppKit
import SwiftUI

struct CodePreviewView: View {
    let document: HighlightedCodeDocument
    @Binding var wordWrap: Bool
    @Binding var showFindBar: Bool
    @Binding var findQuery: String
    let fontSize: FilePreviewCodeFontSize
    let onCopyAll: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var activeMatchIndex = 0
    @State private var matches: [CodeSearchMatch] = []
    @FocusState private var findFieldFocused: Bool

    private var gutterWidth: CGFloat {
        let digits = max(3, String(document.lines.count).count)
        return CGFloat(digits) * 8.5 + 18
    }

    var body: some View {
        VStack(spacing: 0) {
            if showFindBar {
                findBar
                Divider()
            }

            ScrollViewReader { proxy in
                codeScrollArea
                    .onChange(of: activeMatchIndex) { _, newValue in
                        guard newValue >= 0, newValue < matches.count else { return }
                        let lineNumber = matches[newValue].lineIndex + 1
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(lineNumber, anchor: .center)
                        }
                    }
                    .onChange(of: findQuery) { _, query in
                        matches = CodeSyntaxHighlighter.findMatches(in: document.lines, query: query)
                        activeMatchIndex = 0
                        if let first = matches.first {
                            proxy.scrollTo(first.lineIndex + 1, anchor: .center)
                        }
                    }
            }

            Divider()
            statusFooter
        }
        .onChange(of: showFindBar) { _, isVisible in
            if isVisible {
                findFieldFocused = true
                matches = CodeSyntaxHighlighter.findMatches(in: document.lines, query: findQuery)
            } else {
                matches = []
                activeMatchIndex = 0
            }
        }
    }

    @ViewBuilder
    private var codeScrollArea: some View {
        if wordWrap {
            ScrollView(.vertical) {
                linesList
            }
        } else {
            ScrollView([.horizontal, .vertical]) {
                linesList
                    .frame(minWidth: 640, alignment: .leading)
            }
        }
    }

    private var linesList: some View {
        let activeLine = (activeMatchIndex >= 0 && activeMatchIndex < matches.count)
            ? matches[activeMatchIndex].lineIndex
            : -1
        let matchedLines = Set(matches.map(\.lineIndex))

        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(document.lines) { line in
                CodeLineRow(
                    line: line,
                    gutterWidth: gutterWidth,
                    fontSize: fontSize.pointSize,
                    wordWrap: wordWrap,
                    isDark: colorScheme == .dark,
                    isActiveMatchLine: line.number - 1 == activeLine,
                    hasSearchMatch: matchedLines.contains(line.number - 1),
                    searchQuery: showFindBar ? findQuery : ""
                )
                .id(line.number)
            }
        }
        .padding(.vertical, Theme.Spacing.sm)
    }

    private var findBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(String(localized: "Find in file…"), text: $findQuery)
                .textFieldStyle(.plain)
                .focused($findFieldFocused)
                .onSubmit { stepMatch(1) }

            if !findQuery.isEmpty {
                let matchLabel = matches.isEmpty
                    ? String(localized: "0 matches")
                    : "\(activeMatchIndex + 1) / \(matches.count)"
                Text(verbatim: matchLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button {
                stepMatch(-1)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .disabled(matches.isEmpty)
            .help("Previous Match")

            Button {
                stepMatch(1)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .disabled(matches.isEmpty)
            .help("Next Match")

            Button {
                showFindBar = false
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Close Find Bar")
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private var statusFooter: some View {
        HStack(spacing: Theme.Spacing.md) {
            Text(verbatim: document.language.displayName)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(verbatim: "·")
                .foregroundStyle(.quaternary)
            Text("\(document.lines.count) lines")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(verbatim: "·")
                .foregroundStyle(.quaternary)
            Text("\(document.characterCount) chars")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                wordWrap.toggle()
            } label: {
                Label(
                    wordWrap ? String(localized: "Wrap On") : String(localized: "Wrap Off"),
                    systemImage: "arrow.uturn.left"
                )
                .font(.caption)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(wordWrap ? Color.accentColor : Color.secondary)

            Button {
                showFindBar.toggle()
            } label: {
                Label("Find", systemImage: "magnifyingglass")
                    .font(.caption)
            }
            .buttonStyle(.borderless)

            Button(action: onCopyAll) {
                Label("Copy", systemImage: "doc.on.doc")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private func stepMatch(_ delta: Int) {
        guard !matches.isEmpty else { return }
        activeMatchIndex = (activeMatchIndex + delta + matches.count) % matches.count
    }
}

private struct CodeLineRow: View {
    let line: HighlightedCodeLine
    let gutterWidth: CGFloat
    let fontSize: Double
    let wordWrap: Bool
    let isDark: Bool
    let isActiveMatchLine: Bool
    let hasSearchMatch: Bool
    let searchQuery: String

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Text(verbatim: "\(line.number)")
                .font(.system(size: max(10, fontSize - 1.5), design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: gutterWidth, alignment: .trailing)
                .padding(.leading, Theme.Spacing.sm)

            Text(attributedLine)
                .font(.system(size: fontSize, design: .monospaced))
                .lineLimit(wordWrap ? nil : 1)
                .fixedSize(horizontal: !wordWrap, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, Theme.Spacing.xl)
        }
        .padding(.vertical, 1.5)
        .background(lineBackground)
    }

    private var lineBackground: Color {
        if isActiveMatchLine {
            return Color.yellow.opacity(isDark ? 0.22 : 0.32)
        }
        if hasSearchMatch {
            return Color.yellow.opacity(isDark ? 0.10 : 0.16)
        }
        if let kind = line.runs.first?.kind {
            switch kind {
            case .diffAdded:
                return Color.green.opacity(isDark ? 0.16 : 0.14)
            case .diffRemoved:
                return Color.red.opacity(isDark ? 0.16 : 0.14)
            case .diffHunk:
                return Color.blue.opacity(isDark ? 0.14 : 0.10)
            default:
                break
            }
        }
        return .clear
    }

    private var attributedLine: AttributedString {
        guard !line.text.isEmpty else { return AttributedString(" ") }
        return SyntaxTheme.attributedString(
            text: line.text, runs: line.runs, isDark: isDark, highlightQuery: searchQuery)
    }
}

enum SyntaxTheme {
    static func color(for kind: SyntaxTokenKind, isDark: Bool) -> Color {
        switch kind {
        case .plain:
            return isDark ? Color(white: 0.92) : Color(white: 0.12)
        case .keyword:
            return isDark ? Color(red: 0.99, green: 0.42, blue: 0.64) : Color(red: 0.68, green: 0.10, blue: 0.48)
        case .type:
            return isDark ? Color(red: 0.56, green: 0.85, blue: 0.98) : Color(red: 0.08, green: 0.42, blue: 0.64)
        case .string:
            return isDark ? Color(red: 0.99, green: 0.54, blue: 0.42) : Color(red: 0.76, green: 0.14, blue: 0.10)
        case .number:
            return isDark ? Color(red: 0.84, green: 0.78, blue: 0.48) : Color(red: 0.12, green: 0.22, blue: 0.78)
        case .comment:
            return isDark ? Color(red: 0.48, green: 0.56, blue: 0.60) : Color(red: 0.36, green: 0.44, blue: 0.38)
        case .preprocessor:
            return isDark ? Color(red: 0.98, green: 0.62, blue: 0.32) : Color(red: 0.52, green: 0.28, blue: 0.08)
        case .attribute:
            return isDark ? Color(red: 0.78, green: 0.60, blue: 0.98) : Color(red: 0.44, green: 0.16, blue: 0.68)
        case .property:
            return isDark ? Color(red: 0.44, green: 0.84, blue: 0.76) : Color(red: 0.10, green: 0.48, blue: 0.42)
        case .operatorToken:
            return isDark ? Color(white: 0.72) : Color(white: 0.35)
        case .diffAdded:
            return isDark ? Color(red: 0.46, green: 0.92, blue: 0.56) : Color(red: 0.08, green: 0.48, blue: 0.18)
        case .diffRemoved:
            return isDark ? Color(red: 1.00, green: 0.50, blue: 0.50) : Color(red: 0.72, green: 0.10, blue: 0.12)
        case .diffHunk:
            return isDark ? Color(red: 0.52, green: 0.78, blue: 1.00) : Color(red: 0.10, green: 0.36, blue: 0.74)
        case .diffMeta:
            return isDark ? Color(white: 0.65) : Color(white: 0.42)
        case .logTimestamp:
            return isDark ? Color(white: 0.55) : Color(white: 0.46)
        case .logError:
            return isDark ? Color(red: 1.00, green: 0.46, blue: 0.46) : Color(red: 0.76, green: 0.10, blue: 0.12)
        case .logWarn:
            return isDark ? Color(red: 1.00, green: 0.78, blue: 0.36) : Color(red: 0.68, green: 0.42, blue: 0.02)
        case .logInfo:
            return isDark ? Color(red: 0.54, green: 0.82, blue: 1.00) : Color(red: 0.08, green: 0.40, blue: 0.72)
        }
    }

    static func attributedString(
        text: String,
        runs: [SyntaxTokenRun],
        isDark: Bool,
        highlightQuery: String = ""
    ) -> AttributedString {
        var attributed = AttributedString(text)
        let utf16 = text.utf16

        for run in runs {
            guard run.length > 0, run.location >= 0, run.location + run.length <= utf16.count else {
                continue
            }
            let startUTF16 = utf16.index(utf16.startIndex, offsetBy: run.location)
            let endUTF16 = utf16.index(startUTF16, offsetBy: run.length)
            guard let startStr = startUTF16.samePosition(in: text),
                  let endStr = endUTF16.samePosition(in: text),
                  let attrRange = Range(startStr..<endStr, in: attributed)
            else { continue }
            attributed[attrRange].foregroundColor = color(for: run.kind, isDark: isDark)
        }

        if !highlightQuery.isEmpty {
            let ns = text as NSString
            var searchRange = NSRange(location: 0, length: ns.length)
            while searchRange.location < ns.length {
                let found = ns.range(of: highlightQuery, options: [.caseInsensitive], range: searchRange)
                if found.location == NSNotFound || found.length == 0 { break }
                let s16 = utf16.index(utf16.startIndex, offsetBy: found.location)
                let e16 = utf16.index(s16, offsetBy: found.length)
                if let s = s16.samePosition(in: text), let e = e16.samePosition(in: text),
                   let attrRange = Range(s..<e, in: attributed)
                {
                    attributed[attrRange].backgroundColor = Color.orange.opacity(isDark ? 0.55 : 0.45)
                }
                let next = found.location + found.length
                searchRange = NSRange(location: next, length: ns.length - next)
            }
        }
        return attributed
    }
}
