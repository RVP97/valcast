import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Captures one region or window with ScreenCaptureKit; every call leaves the main actor.
enum ScreenCaptureRunner {
    enum Failure: Error {
        case noImage
        case windowClosed
        case encoding
    }

    @concurrent
    static func capture(_ target: ScreenCaptureTarget) async throws -> CGImage {
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        let output: SCScreenshotOutput
        switch target {
        case .region(let rect):
            output = try await SCScreenshotManager.captureScreenshot(
                rect: rect, configuration: configuration)
        case .window(let window):
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true)
            guard let match = content.windows.first(where: { $0.windowID == window.id }) else {
                throw Failure.windowClosed
            }
            configuration.ignoreShadows = true
            output = try await SCScreenshotManager.captureScreenshot(
                contentFilter: SCContentFilter(desktopIndependentWindow: match),
                configuration: configuration)
        }
        guard let image = output.sdrImage else { throw Failure.noImage }
        return image
    }

    @concurrent
    static func png(_ image: CGImage) async throws -> Data {
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure.encoding }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encoding }
        return data as Data
    }

    /// Decoded small from the PNG, so the pill never holds a full-size capture in memory.
    @concurrent
    static func thumbnail(of png: Data, maximumPixels: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixels
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Into a private scratch file the recognition helper can read; the caller removes it.
    @concurrent
    static func writeScratch(_ png: Data) async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "screen-capture-\(UUID().uuidString).png", directoryHint: .notDirectory)
        try png.write(to: url, options: .atomic)
        return url
    }

    @concurrent
    static func remove(_ url: URL) async {
        try? FileManager.default.removeItem(at: url)
    }

    /// Named after the moment, never over an existing file; returns where it landed.
    @concurrent
    static func save(_ png: Data, in folder: URL, baseName: String) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let name = ScreenCaptureFileName.unique(baseName, existing: existing)
        let url = folder.appending(path: name, directoryHint: .notDirectory)
        try png.write(to: url, options: .withoutOverwriting)
        return url
    }
}
