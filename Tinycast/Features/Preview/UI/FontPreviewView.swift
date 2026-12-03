import CoreText
import SwiftUI

struct FontPreviewView: View {
    let url: URL
    let metadata: FontPreviewMetadata
    let onCopyGlyph: (String) -> Void

    @State private var tab: FontPreviewTab = .waterfall
    @State private var sampleText = "The quick brown fox jumps over the lazy dog 0123456789"
    @State private var ctFont: CTFont?

    private enum FontPreviewTab: String, CaseIterable, Identifiable {
        case waterfall
        case glyphs

        var id: Self { self }

        var title: String {
            switch self {
            case .waterfall: String(localized: "Waterfall")
            case .glyphs: String(localized: "Glyphs")
            }
        }
    }

    private let specimenSizes: [CGFloat] = [12, 16, 20, 28, 36, 48]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if let baseFont = ctFont {
                switch tab {
                case .waterfall:
                    waterfallView(baseFont: baseFont)
                case .glyphs:
                    glyphGridView(baseFont: baseFont)
                }
            } else {
                ContentUnavailableView(
                    String(localized: "Font Preview Unavailable"),
                    systemImage: "textformat",
                    description: Text(
                        "CoreText could not render this font format directly. Inspect its raw bytes in Hex view."
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: url) {
            ctFont = FilePreviewFontLoader.loadFont(at: url, size: 24)
        }
        .onDisappear {
            ctFont = nil
        }
    }

    private var headerBar: some View {
        HStack(spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: metadata.familyName)
                    .font(.headline)
                Text(verbatim: "\(metadata.styleName) · \(metadata.glyphCount) glyphs")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Picker(selection: $tab) {
                ForEach(FontPreviewTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private func waterfallView(baseFont: CTFont) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                TextField(String(localized: "Type custom preview text…"), text: $sampleText)
                    .textFieldStyle(.roundedBorder)

                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    ForEach(specimenSizes, id: \.self) { size in
                        let sized = CTFontCreateCopyWithAttributes(baseFont, size, nil, nil)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(verbatim: "\(Int(size)) pt")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                            Text(verbatim: sampleText.isEmpty ? "AaBbCcDdEeFfGg" : sampleText)
                                .font(Font(sized))
                                .lineLimit(2)
                                .textSelection(.enabled)
                        }
                        Divider()
                    }
                }

                if let copyright = metadata.copyright, !copyright.isEmpty {
                    Text(verbatim: copyright)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, Theme.Spacing.sm)
                }
            }
            .padding(Theme.Spacing.xxl)
        }
    }

    private func glyphGridView(baseFont: CTFont) -> some View {
        let sized = CTFontCreateCopyWithAttributes(baseFont, 26, nil, nil)
        let columns = [GridItem(.adaptive(minimum: 56, maximum: 72), spacing: Theme.Spacing.sm)]

        return ScrollView {
            LazyVGrid(columns: columns, spacing: Theme.Spacing.sm) {
                ForEach(Array(metadata.sampleCharacters.enumerated()), id: \.offset) { _, glyph in
                    Button {
                        onCopyGlyph(glyph)
                    } label: {
                        VStack(spacing: Theme.Spacing.xxs) {
                            Text(verbatim: glyph)
                                .font(Font(sized))
                                .frame(height: 36)
                            if let scalar = glyph.unicodeScalars.first {
                                Text(verbatim: String(format: "U+%04X", scalar.value))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Theme.Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                                .fill(Theme.Colors.cardFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Click to Copy Glyph")
                }
            }
            .padding(Theme.Spacing.xl)
        }
    }
}
