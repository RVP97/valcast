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
                .font(.caption2.monospaced().weight(.semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.horizontal, Theme.Spacing.sm + 2)
                .padding(.vertical, 2)
                .background(Theme.Colors.controlSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5))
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

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(verbatim: "\(line.number)")
                .font(.system(size: max(10, fontSize - 1.5), design: .monospaced).monospacedDigit())
                .foregroundStyle(isHovered ? Theme.Colors.textSecondary : Theme.Colors.textTertiary)
                .frame(width: gutterWidth, alignment: .trailing)
                .padding(.leading, Theme.Spacing.sm)
                .padding(.trailing, Theme.Spacing.md)
                .padding(.vertical, 2)
                .background(
                    isDark ? Color.white.opacity(0.02) : Color.black.opacity(0.018)
                )

            Rectangle()
                .fill(Theme.Colors.separator.opacity(isDark ? 0.75 : 0.65))
                .frame(width: Theme.Size.hairline)

            Text(attributedLine)
                .font(.system(size: fontSize, design: .monospaced))
                .lineLimit(wordWrap ? nil : 1)
                .fixedSize(horizontal: !wordWrap, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, Theme.Spacing.xl)
                .padding(.trailing, Theme.Spacing.xl)
                .padding(.vertical, 2)
        }
        .background(lineBackground)
        .onHover { isHovered = $0 }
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
        return isHovered ? Theme.Colors.rowHover : .clear
    }

    private var attributedLine: AttributedString {
        guard !line.text.isEmpty else { return AttributedString(" ") }
        return SyntaxTheme.attributedString(
            text: line.text,
            runs: line.runs,
            isDark: isDark,
            fontSize: fontSize,
            highlightQuery: searchQuery)
    }
}

enum SyntaxTheme {
    static func color(for kind: SyntaxTokenKind, isDark: Bool) -> Color {
        switch kind {
        case .plain:
            return isDark ? Color(white: 0.93) : Color(white: 0.11)
        case .keyword:
            return isDark
                ? Color(red: 0.99, green: 0.37, blue: 0.64)
                : Color(red: 0.68, green: 0.12, blue: 0.52)
        case .type:
            return isDark
                ? Color(red: 0.36, green: 0.85, blue: 0.99)
                : Color(red: 0.06, green: 0.45, blue: 0.56)
        case .string:
            return isDark
                ? Color(red: 0.99, green: 0.43, blue: 0.35)
                : Color(red: 0.80, green: 0.14, blue: 0.10)
        case .number:
            return isDark
                ? Color(red: 0.89, green: 0.79, blue: 0.44)
                : Color(red: 0.62, green: 0.42, blue: 0.02)
        case .comment:
            return isDark
                ? Color(red: 0.50, green: 0.56, blue: 0.62)
                : Color(red: 0.38, green: 0.45, blue: 0.50)
        case .preprocessor:
            return isDark
                ? Color(red: 0.99, green: 0.58, blue: 0.28)
                : Color(red: 0.56, green: 0.30, blue: 0.08)
        case .attribute:
            return isDark
                ? Color(red: 0.81, green: 0.64, blue: 0.99)
                : Color(red: 0.45, green: 0.18, blue: 0.68)
        case .property:
            return isDark
                ? Color(red: 0.42, green: 0.84, blue: 0.72)
                : Color(red: 0.08, green: 0.47, blue: 0.44)
        case .operatorToken:
            return isDark ? Color(white: 0.74) : Color(white: 0.36)
        case .diffAdded:
            return isDark ? Color(red: 0.44, green: 0.92, blue: 0.55) : Color(red: 0.08, green: 0.48, blue: 0.18)
        case .diffRemoved:
            return isDark ? Color(red: 1.00, green: 0.48, blue: 0.48) : Color(red: 0.74, green: 0.10, blue: 0.12)
        case .diffHunk:
            return isDark ? Color(red: 0.52, green: 0.78, blue: 1.00) : Color(red: 0.10, green: 0.36, blue: 0.74)
        case .diffMeta:
            return isDark ? Color(white: 0.64) : Color(white: 0.42)
        case .logTimestamp:
            return isDark ? Color(white: 0.54) : Color(white: 0.46)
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
        fontSize: Double? = nil,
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
            if run.kind == .comment {
                if let fontSize {
                    attributed[attrRange].font = Font.system(size: fontSize, design: .monospaced).italic()
                } else {
                    attributed[attrRange].inlinePresentationIntent = .emphasized
                }
            } else if run.kind == .keyword, let fontSize {
                attributed[attrRange].font = Font.system(size: fontSize, weight: .medium, design: .monospaced)
            }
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
