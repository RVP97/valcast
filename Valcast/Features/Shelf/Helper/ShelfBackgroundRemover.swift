import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Out-of-process foreground isolation so Vision's model memory leaves with the helper.
nonisolated enum ShelfBackgroundRemover {
    static let helperCommand = "remove-background"

    static func run(_ arguments: [String]) -> Bool {
        guard arguments.count == 2 else { return false }
        let inputURL = URL(fileURLWithPath: arguments[0])
        let outputURL = URL(fileURLWithPath: arguments[1])
        do {
            try removeBackground(from: inputURL, to: outputURL)
            return true
        } catch {
            return false
        }
    }

    private static func removeBackground(from inputURL: URL, to outputURL: URL) throws {
        guard let sourceImage = CIImage(contentsOf: inputURL, options: [.applyOrientationProperty: true]) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: sourceImage, options: [:])
        try handler.perform([request])
        guard let observation = request.results?.first else {
            throw CocoaError(.fileReadUnknown)
        }
        let maskBuffer = try observation.generateScaledMaskForImage(
            forInstances: observation.allInstances,
            from: handler
        )
        let maskImage = CIImage(cvPixelBuffer: maskBuffer)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = sourceImage
        blend.maskImage = maskImage
        blend.backgroundImage = CIImage.empty()
        guard let outputImage = blend.outputImage else {
            throw CocoaError(.fileWriteUnknown)
        }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(outputImage, from: sourceImage.extent) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let folder = outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
