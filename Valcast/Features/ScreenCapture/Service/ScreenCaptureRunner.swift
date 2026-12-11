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

    /// `hideOwnWindows` keeps Valcast's bars and overlays out of the frame, even inside `rect`.
    @concurrent
    static func capture(
        _ target: ScreenCaptureTarget, hideDesktopIcons: Bool = false, hideOwnWindows: Bool = false
    ) async throws -> CGImage {
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        let output: SCScreenshotOutput
        switch target {
        case .region(let rect):
            if hideDesktopIcons || hideOwnWindows {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false, onScreenWindowsOnly: true)
                let center = CGPoint(x: rect.midX, y: rect.midY)
                let display = content.displays.first(where: { $0.frame.contains(center) })
                    ?? content.displays.first(where: { $0.frame.intersects(rect) })
                var excluded = hideDesktopIcons ? desktopIconWindows(in: content) : []
                if hideOwnWindows {
                    let ownPID = ProcessInfo.processInfo.processIdentifier
                    excluded.append(contentsOf: content.windows.filter { $0.owningApplication?.processID == ownPID })
                }
                if let display, !excluded.isEmpty, display.frame.contains(rect) {
                    let filter = SCContentFilter(display: display, excludingWindows: excluded)
                    let sourceRect = CGRect(
                        x: rect.minX - display.frame.minX,
                        y: rect.minY - display.frame.minY,
                        width: rect.width,
                        height: rect.height)
                    let scale = CGFloat(filter.pointPixelScale)
                    configuration.sourceRect = sourceRect
                    configuration.width = max(1, Int((sourceRect.width * scale).rounded()))
                    configuration.height = max(1, Int((sourceRect.height * scale).rounded()))
                    output = try await SCScreenshotManager.captureScreenshot(
                        contentFilter: filter, configuration: configuration)
                } else {
                    output = try await SCScreenshotManager.captureScreenshot(
                        rect: rect, configuration: configuration)
                }
            } else {
                output = try await SCScreenshotManager.captureScreenshot(
                    rect: rect, configuration: configuration)
            }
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

    /// The whole display as it is now, minus Valcast's own windows (and optionally desktop icons).
    @concurrent
    static func snapshot(
        of displayID: CGDirectDisplayID, width: Int, height: Int, hideDesktopIcons: Bool = false
    ) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw Failure.noImage
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var excluded = content.windows.filter { $0.owningApplication?.processID == ownPID }
        if hideDesktopIcons {
            excluded.append(contentsOf: desktopIconWindows(in: content))
        }
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        configuration.width = width
        configuration.height = height
        let output = try await SCScreenshotManager.captureScreenshot(
            contentFilter: SCContentFilter(display: display, excludingWindows: excluded),
            configuration: configuration)
        guard let image = output.sdrImage else { throw Failure.noImage }
        return image
    }

    private static func desktopIconWindows(in content: SCShareableContent) -> [SCWindow] {
        let iconLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
        return content.windows.filter {
            $0.owningApplication?.bundleIdentifier == "com.apple.finder" && $0.windowLayer == iconLayer
        }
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

    /// In a folder of its own, so a file dragged out or opened keeps the screenshot's real name.
    @concurrent
    static func writeQuickAccessFile(_ png: Data, baseName: String) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "quick-access-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: ScreenCaptureFileName.unique(baseName, existing: []))
        try png.write(to: url, options: .atomic)
        return url
    }

    @concurrent
    static func read(_ url: URL) async throws -> Data {
        try Data(contentsOf: url)
    }

    @concurrent
    static func remove(_ url: URL) async {
        try? FileManager.default.removeItem(at: url)
    }

    /// Captures an entire display cleanly without Valcast's own windows.
    @concurrent
    static func captureDisplay(
        _ displayID: CGDirectDisplayID, width: Int, height: Int, hideDesktopIcons: Bool = false
    ) async throws -> CGImage {
        try await snapshot(of: displayID, width: width, height: height, hideDesktopIcons: hideDesktopIcons)
    }

    @concurrent
    static func decodeImage(from png: Data) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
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

    /// Toggles Finder desktop icons on the live desktop (used by Toolbox Presentation Mode).
    @concurrent
    static func setDesktopIconsHidden(_ hidden: Bool) async -> Bool {
        let defaults = UserDefaults(suiteName: "com.apple.finder")
        let wasVisible = defaults?.object(forKey: "CreateDesktop") as? Bool ?? true
        if hidden {
            guard wasVisible else { return false }
            defaults?.set(false, forKey: "CreateDesktop")
        } else {
            defaults?.set(true, forKey: "CreateDesktop")
        }
        let proc = Process()
        proc.executableURL = URL(filePath: "/usr/bin/killall")
        proc.arguments = ["Finder"]
        try? proc.run()
        proc.waitUntilExit()
        return wasVisible
    }
}
