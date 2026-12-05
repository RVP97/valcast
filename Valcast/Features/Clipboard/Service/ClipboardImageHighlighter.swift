import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Lightweight cached OCR geometry per clipboard image for instant preview highlighting.
enum ClipboardImageHighlighter {
    struct Span: Equatable, Sendable {
        let text: String
        /// Normalized top-left `[0, 1]` coordinates relative to the displayed image.
        let rect: CGRect
    }

    struct Line: Equatable, Sendable {
        let text: String
        let rect: CGRect
        let spans: [Span]
    }

    @MainActor private static var cache: [URL: [Line]] = [:]
    @MainActor private static var cacheOrder: [URL] = []
    private static let maxCachedImages = 16

    @MainActor
    static func cachedLines(for url: URL) -> [Line]? {
        cache[url]
    }

    @MainActor
    static func storeLines(_ lines: [Line], for url: URL) {
        cache[url] = lines
        cacheOrder.removeAll { $0 == url }
        cacheOrder.append(url)
        while cacheOrder.count > maxCachedImages {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    @MainActor
    static func purgeCache() {
        cache.removeAll()
        cacheOrder.removeAll()
    }

    /// Returns normalized top-left `[0, 1]` highlight rects matching any token in `query`.
    nonisolated static func matchRects(in lines: [Line], query: String) -> [CGRect] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return [] }
        var rects: [CGRect] = []
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

        for line in lines {
            var matchedWordSpans = false
            for span in line.spans {
                guard tokens.contains(where: { span.text.range(of: $0, options: options) != nil })
                else { continue }
                rects.append(span.rect)
                matchedWordSpans = true
            }
            if matchedWordSpans { continue }
            for token in tokens {
                guard let range = line.text.range(of: token, options: options) else { continue }
                rects.append(estimatedRect(for: range, in: line))
            }
        }
        return rects
    }

    /// Runs Vision text recognition off-main and returns pure value-type line/word geometry.
    @concurrent
    static func recognizeLines(at url: URL) async -> [Line] {
        guard !Task.isCancelled, let cgImage = loadCGImage(at: url, maxPixels: 2048) else {
            return []
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        guard !Task.isCancelled, let observations = request.results else { return [] }

        var lines: [Line] = []
        lines.reserveCapacity(observations.count)
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            guard !text.isEmpty else { continue }
            let lineRect = flipVisionRect(observation.boundingBox)
            var spans: [Span] = []
            let fullRange = text.startIndex..<text.endIndex
            text.enumerateSubstrings(in: fullRange, options: .byWords) { word, range, _, _ in
                guard let word, !word.isEmpty else { return }
                if let box = try? candidate.boundingBox(for: range) {
                    spans.append(Span(text: word, rect: flipVisionRect(box.boundingBox)))
                }
            }
            lines.append(Line(text: text, rect: lineRect, spans: spans))
        }
        return lines
    }

    nonisolated private static func flipVisionRect(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    nonisolated private static func estimatedRect(
        for range: Range<String.Index>, in line: Line
    ) -> CGRect {
        let total = max(1, line.text.count)
        let start = line.text.distance(from: line.text.startIndex, to: range.lowerBound)
        let length = max(1, line.text.distance(from: range.lowerBound, to: range.upperBound))
        let xFrac = CGFloat(start) / CGFloat(total)
        let wFrac = CGFloat(length) / CGFloat(total)
        return CGRect(
            x: line.rect.minX + line.rect.width * xFrac,
            y: line.rect.minY,
            width: max(line.rect.width * wFrac, 0.02),
            height: line.rect.height)
    }

    nonisolated private static func loadCGImage(at url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
