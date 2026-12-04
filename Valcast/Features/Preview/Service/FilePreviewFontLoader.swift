import CoreGraphics
import CoreText
import Foundation

struct FontPreviewMetadata: Equatable, Sendable {
    let familyName: String
    let styleName: String
    let postScriptName: String
    let fullName: String
    let version: String?
    let copyright: String?
    let glyphCount: Int
    let sampleCharacters: [String]
}

/// Loads a process-local `CTFont` directly from disk with zero global registration side effects.
enum FilePreviewFontLoader {
    nonisolated static func loadFont(at url: URL, size: CGFloat = 24) -> CTFont? {
        if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
           let first = descriptors.first
        {
            return CTFontCreateWithFontDescriptor(first, size, nil)
        }
        guard let provider = CGDataProvider(url: url as CFURL),
              let cgFont = CGFont(provider)
        else { return nil }
        return CTFontCreateWithGraphicsFont(cgFont, size, nil, nil)
    }

    nonisolated static func inspectMetadata(at url: URL) -> FontPreviewMetadata {
        guard let ctFont = loadFont(at: url, size: 24) else {
            return FontPreviewMetadata(
                familyName: url.deletingPathExtension().lastPathComponent,
                styleName: String(localized: "Unsupported Format"),
                postScriptName: url.lastPathComponent,
                fullName: url.lastPathComponent,
                version: nil,
                copyright: nil,
                glyphCount: 0,
                sampleCharacters: []
            )
        }

        let family = CTFontCopyFamilyName(ctFont) as String
        let full = CTFontCopyFullName(ctFont) as String
        let postScript = CTFontCopyPostScriptName(ctFont) as String
        let style = (CTFontCopyName(ctFont, kCTFontSubFamilyNameKey) as String?) ?? "Regular"
        let version = CTFontCopyName(ctFont, kCTFontVersionNameKey) as String?
        let copyright = CTFontCopyName(ctFont, kCTFontCopyrightNameKey) as String?
        let glyphCount = CTFontGetGlyphCount(ctFont)
        let samples = extractSampleCharacters(for: ctFont, limit: 220)

        return FontPreviewMetadata(
            familyName: family,
            styleName: style,
            postScriptName: postScript,
            fullName: full,
            version: version,
            copyright: copyright,
            glyphCount: glyphCount,
            sampleCharacters: samples
        )
    }

    private nonisolated static func extractSampleCharacters(for font: CTFont, limit: Int) -> [String] {
        let charSet = CTFontCopyCharacterSet(font) as CharacterSet
        var result: [String] = []
        result.reserveCapacity(limit)

        // Prioritize printable ASCII, Latin-1 supplement, punctuation, math, and arrows.
        let ranges: [ClosedRange<UInt32>] = [
            0x0021...0x007E,
            0x00A1...0x00FF,
            0x2010...0x205E,
            0x2190...0x2265
        ]
        for range in ranges {
            for scalarValue in range {
                guard result.count < limit else { return result }
                guard let scalar = UnicodeScalar(scalarValue), charSet.contains(scalar) else {
                    continue
                }
                result.append(String(scalar))
            }
        }
        return result
    }
}
