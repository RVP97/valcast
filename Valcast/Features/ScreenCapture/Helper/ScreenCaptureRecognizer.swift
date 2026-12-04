import Foundation
import ImageIO
import Vision

/// The helper's `screen` mode: a QR code or barcode's payload when asked for, else the text.
nonisolated enum ScreenCaptureRecognizer {
    static func run(_ arguments: [String]) async -> Bool {
        guard arguments.count == 2 else { return false }
        let url = URL(fileURLWithPath: arguments[0])
        do {
            let reading: ScreenCaptureReading
            if ScreenCaptureReading.Mode(rawValue: arguments[1]) == .codes,
                let payload = try await code(at: url)
            {
                reading = .code(payload)
            } else {
                reading = .text(try await ClipboardTextExtractor.extract(at: url, isPDF: false))
            }
            try FileHandle.standardOutput.write(contentsOf: Data(reading.encoded.utf8))
            return true
        } catch {
            return false
        }
    }

    /// A screen region is display-bounded, so the full-size decode is safe in this short process.
    private static func code(at url: URL) async throws -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let observations = try await DetectBarcodesRequest().perform(on: image)
        return observations.lazy.compactMap(\.payloadString).first { !$0.isEmpty }
    }
}
