import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct OptimizedImagePayload: Sendable {
    let data: Data
    let utTypeIdentifier: String
    let outcome: MediaOptimizationOutcome
}

/// Off-main native ImageIO compressor for Auto-Optimize Clipboard (Clop-style).
enum MediaOptimizerService {
    @concurrent
    static func optimizeImageData(
        _ input: Data, jpegQuality: Double = MediaOptimizationPolicy.defaultJPEGQuality
    ) async -> OptimizedImagePayload? {
        guard MediaOptimizationPolicy.shouldAttempt(byteCount: input.count),
            let source = CGImageSourceCreateWithData(input as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let preserved = preservedProperties(from: properties)
        let hasAlpha = imageHasVisibleTransparency(image)
        var best: (data: Data, type: UTType, name: String)?

        if !hasAlpha,
            let jpeg = encode(image: image, type: .jpeg, quality: jpegQuality, metadata: preserved)
        {
            best = (jpeg, .jpeg, "JPEG")
        }

        if let png = encode(image: image, type: .png, quality: nil, metadata: preserved),
            best == nil || png.count < (best?.data.count ?? .max)
        {
            best = (png, .png, "PNG")
        }

        guard let candidate = best else { return nil }
        let outcome = MediaOptimizationOutcome(
            originalBytes: input.count, optimizedBytes: candidate.data.count,
            formatName: candidate.name)
        guard outcome.isWorthKeeping else { return nil }
        return OptimizedImagePayload(
            data: candidate.data, utTypeIdentifier: candidate.type.identifier, outcome: outcome)
    }

    nonisolated private static func preservedProperties(
        from source: [CFString: Any]
    ) -> [CFString: Any] {
        var result: [CFString: Any] = [:]
        for key in [
            kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight, kCGImagePropertyOrientation,
            kCGImagePropertyProfileName
        ] {
            if let value = source[key] { result[key] = value }
        }
        return result
    }

    /// Samples down to a small RGBA grid so opaque Retina screenshots with an alpha channel can use JPEG.
    nonisolated private static func imageHasVisibleTransparency(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        default:
            break
        }
        let sampleWidth = min(image.width, 64)
        let sampleHeight = min(image.height, 64)
        guard sampleWidth > 0, sampleHeight > 0 else { return true }
        var bytes = [UInt8](repeating: 255, count: sampleWidth * sampleHeight * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
                data: &bytes, width: sampleWidth, height: sampleHeight, bitsPerComponent: 8,
                bytesPerRow: sampleWidth * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return true }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
        for index in stride(from: 3, to: bytes.count, by: 4) where bytes[index] < 254 {
            return true
        }
        return false
    }

    nonisolated private static func encode(
        image: CGImage, type: UTType, quality: Double?, metadata: [CFString: Any]
    ) -> Data? {
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            buffer, type.identifier as CFString, 1, nil)
        else { return nil }
        var options = metadata
        if let quality {
            options[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return buffer as Data
    }
}
