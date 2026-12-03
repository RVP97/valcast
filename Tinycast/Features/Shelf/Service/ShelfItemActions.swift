import AppKit
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

enum ShelfActionFailure: LocalizedError {
    case noEligibleItems
    case iCloudDriveUnavailable
    case operationFailed(String)

    var errorDescription: String? {
        switch self {
        case .noEligibleItems:
            return String(localized: "No matching items for this action.")
        case .iCloudDriveUnavailable:
            return String(localized: "iCloud Drive folder is not available on this Mac.")
        case .operationFailed(let detail):
            return detail
        }
    }
}

/// Off-main file, image, PDF, archive, Vision and iCloud operations for shelf items.
nonisolated enum ShelfItemActions {
    static let iCloudShelfFolderName = "Valcast Shelf"

    static func iCloudDriveRoot(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory
            .appending(path: "Library", directoryHint: .isDirectory)
            .appending(path: "Mobile Documents", directoryHint: .isDirectory)
            .appending(path: "com~apple~CloudDocs", directoryHint: .isDirectory)
    }

    static func isICloudDriveAvailable(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        var isDir: ObjCBool = false
        let root = iCloudDriveRoot(homeDirectory: homeDirectory)
        return FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func compressToZip(
        items: [ShelfItem],
        stagingDirectory: URL
    ) async throws -> URL {
        let urls = items.compactMap { $0.isFileBacked ? $0.url : nil }
        guard !urls.isEmpty else { throw ShelfActionFailure.noEligibleItems }
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let fm = FileManager.default
            let outputDir = destinationDirectory(for: urls, fallback: stagingDirectory)
            try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
            let stem = ShelfFileNaming.archiveStem(for: items)
            let zipURL = ShelfFileNaming.uniqueURL(
                in: outputDir, baseName: stem, extension: "zip",
                exists: { fm.fileExists(atPath: $0.path) })

            if urls.count == 1 {
                try await runProcess(
                    "/usr/bin/ditto",
                    arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", urls[0].path, zipURL.path]
                )
            } else {
                let tempDir = fm.temporaryDirectory.appendingPathComponent(
                    "shelf-zip-\(UUID().uuidString)", isDirectory: true)
                try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: tempDir) }
                for url in urls {
                    try Task.checkCancellation()
                    let linkTarget = ShelfFileNaming.uniqueURL(
                        in: tempDir,
                        baseName: url.deletingPathExtension().lastPathComponent,
                        extension: url.pathExtension,
                        exists: { fm.fileExists(atPath: $0.path) })
                    try fm.copyItem(at: url, to: linkTarget)
                }
                try await runProcess(
                    "/usr/bin/ditto",
                    arguments: ["-c", "-k", "--sequesterRsrc", tempDir.path, zipURL.path]
                )
            }
            return zipURL
        }.value
    }

    static func extractArchive(
        item: ShelfItem,
        stagingDirectory: URL
    ) async throws -> URL {
        guard item.isArchiveFile, let archiveURL = item.url else {
            throw ShelfActionFailure.noEligibleItems
        }
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let fm = FileManager.default
            let parent = destinationDirectory(for: [archiveURL], fallback: stagingDirectory)
            let folderStem = ShelfFileNaming.extractedFolderStem(for: archiveURL)
            let targetDir = ShelfFileNaming.uniqueURL(
                in: parent, baseName: folderStem, extension: "",
                exists: { fm.fileExists(atPath: $0.path) })
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            do {
                if archiveURL.pathExtension.lowercased() == "zip" {
                    try await runProcess(
                        "/usr/bin/ditto",
                        arguments: ["-x", "-k", archiveURL.path, targetDir.path]
                    )
                } else {
                    try await runProcess(
                        "/usr/bin/tar",
                        arguments: ["-xf", archiveURL.path, "-C", targetDir.path]
                    )
                }
            } catch {
                try? fm.removeItem(at: targetDir)
                throw error
            }
            return targetDir
        }.value
    }

    static func resizeImages(
        items: [ShelfItem],
        preset: ShelfImageResizePreset?,
        customWidth: Int?,
        customHeight: Int?,
        preserveAspectRatio: Bool = true,
        stagingDirectory: URL,
        onProgress: @Sendable @escaping (Int, Int) -> Void
    ) async throws -> [URL] {
        let images = items.filter(\.isImageFile).compactMap(\.url)
        guard !images.isEmpty else { throw ShelfActionFailure.noEligibleItems }
        return try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            try fm.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
            var outputs: [URL] = []
            for (index, url) in images.enumerated() {
                try Task.checkCancellation()
                onProgress(index, images.count)
                let output = try resizeSingleImage(
                    at: url,
                    preset: preset,
                    customWidth: customWidth,
                    customHeight: customHeight,
                    preserveAspectRatio: preserveAspectRatio,
                    outputDirectory: destinationDirectory(for: [url], fallback: stagingDirectory)
                )
                outputs.append(output)
            }
            onProgress(images.count, images.count)
            return outputs
        }.value
    }

    static func convertImages(
        items: [ShelfItem],
        to format: ShelfImageFormat,
        stagingDirectory: URL,
        onProgress: @Sendable @escaping (Int, Int) -> Void
    ) async throws -> [URL] {
        let images = items.filter(\.isImageFile).compactMap(\.url)
        guard !images.isEmpty else { throw ShelfActionFailure.noEligibleItems }
        return try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            try fm.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
            var outputs: [URL] = []
            for (index, url) in images.enumerated() {
                try Task.checkCancellation()
                onProgress(index, images.count)
                let outputDir = destinationDirectory(for: [url], fallback: stagingDirectory)
                let stem = url.deletingPathExtension().lastPathComponent
                let target = ShelfFileNaming.uniqueURL(
                    in: outputDir, baseName: stem, extension: format.fileExtension,
                    exists: { fm.fileExists(atPath: $0.path) })
                guard let cgImage = loadOrientedImage(at: url) else {
                    throw ShelfActionFailure.operationFailed(
                        String(localized: "Could not read image \(url.lastPathComponent)."))
                }
                guard let destination = CGImageDestinationCreateWithURL(
                    target as CFURL, format.utiIdentifier as CFString, 1, nil
                ) else {
                    throw ShelfActionFailure.operationFailed(
                        String(localized: "Could not create \(format.title) destination."))
                }
                var options: [CFString: Any] = [:]
                if let quality = format.compressionQuality {
                    options[kCGImageDestinationLossyCompressionQuality] = quality
                }
                CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
                guard CGImageDestinationFinalize(destination) else {
                    throw ShelfActionFailure.operationFailed(
                        String(localized: "Could not convert \(url.lastPathComponent)."))
                }
                outputs.append(target)
            }
            onProgress(images.count, images.count)
            return outputs
        }.value
    }

    /// Runs foreground instance masking inside `ClipboardTextHelper` so Vision never stays in RAM.
    static func removeBackground(
        items: [ShelfItem],
        stagingDirectory: URL,
        onProgress: @Sendable @escaping (Int, Int) -> Void
    ) async throws -> [URL] {
        let images = items.filter(\.isImageFile).compactMap(\.url)
        guard !images.isEmpty else { throw ShelfActionFailure.noEligibleItems }
        let fm = FileManager.default
        try fm.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        var outputs: [URL] = []
        for (index, url) in images.enumerated() {
            try Task.checkCancellation()
            onProgress(index, images.count)
            let outputDir = destinationDirectory(for: [url], fallback: stagingDirectory)
            let stem = ShelfFileNaming.derivedStem(for: url, suffix: "nobg")
            let outputURL = ShelfFileNaming.uniqueURL(
                in: outputDir, baseName: stem, extension: "png",
                exists: { fm.fileExists(atPath: $0.path) })
            _ = try await ClipboardTextWorker.run(
                ["remove-background", url.path, outputURL.path],
                timeout: .seconds(60)
            )
            guard fm.fileExists(atPath: outputURL.path) else {
                throw ShelfActionFailure.operationFailed(
                    String(localized: "Could not isolate subject in \(url.lastPathComponent)."))
            }
            outputs.append(outputURL)
        }
        onProgress(images.count, images.count)
        return outputs
    }

    /// Reuses `ClipboardTextWorker` so OCR runs out-of-process with bounded memory.
    static func extractTextOCR(
        items: [ShelfItem],
        onProgress: @Sendable @escaping (Int, Int) -> Void
    ) async throws -> String {
        let eligible = items.filter(\.canOCR)
        guard !eligible.isEmpty else { throw ShelfActionFailure.noEligibleItems }
        var chunks: [String] = []
        for (index, item) in eligible.enumerated() {
            try Task.checkCancellation()
            onProgress(index, eligible.count)
            guard let url = item.url else { continue }
            let text = try await ClipboardTextWorker.extract(
                at: url, isPDF: item.isPDFFile, executable: ClipboardTextWorker.executable)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { chunks.append(trimmed) }
        }
        onProgress(eligible.count, eligible.count)
        return chunks.joined(separator: "\n\n")
    }

    static func combineToPDF(
        items: [ShelfItem],
        stagingDirectory: URL,
        onProgress: @Sendable @escaping (Int, Int) -> Void
    ) async throws -> URL {
        let eligible = items.filter(\.canCombineToPDF)
        guard !eligible.isEmpty else { throw ShelfActionFailure.noEligibleItems }
        return try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let urls = eligible.compactMap(\.url)
            let outputDir = destinationDirectory(for: urls, fallback: stagingDirectory)
            try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
            let stem = ShelfFileNaming.pdfCombineStem(for: eligible)
            let target = ShelfFileNaming.uniqueURL(
                in: outputDir, baseName: stem, extension: "pdf",
                exists: { fm.fileExists(atPath: $0.path) })

            let combined = PDFDocument()
            var pageIndex = 0
            for (index, item) in eligible.enumerated() {
                try Task.checkCancellation()
                onProgress(index, eligible.count)
                guard let url = item.url else { continue }
                if item.isPDFFile, let pdf = PDFDocument(url: url) {
                    for sourcePageIndex in 0..<pdf.pageCount {
                        if let page = pdf.page(at: sourcePageIndex) {
                            combined.insert(page, at: pageIndex)
                            pageIndex += 1
                        }
                    }
                } else if item.isImageFile, let image = NSImage(contentsOf: url),
                    let page = PDFPage(image: image)
                {
                    combined.insert(page, at: pageIndex)
                    pageIndex += 1
                }
            }
            guard combined.pageCount > 0, combined.write(to: target) else {
                throw ShelfActionFailure.operationFailed(
                    String(localized: "Could not write combined PDF."))
            }
            onProgress(eligible.count, eligible.count)
            return target
        }.value
    }

    static func copyOrMove(
        items: [ShelfItem],
        to folder: URL,
        move: Bool,
        onProgress: @Sendable @escaping (Int, Int) -> Void
    ) async throws -> [URL] {
        let urls = items.compactMap { $0.isFileBacked ? $0.url : nil }
        guard !urls.isEmpty else { throw ShelfActionFailure.noEligibleItems }
        return try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var results: [URL] = []
            for (index, url) in urls.enumerated() {
                try Task.checkCancellation()
                onProgress(index, urls.count)
                let target = ShelfFileNaming.uniqueURL(
                    in: folder,
                    baseName: url.deletingPathExtension().lastPathComponent,
                    extension: url.pathExtension,
                    exists: { fm.fileExists(atPath: $0.path) })
                if move {
                    try fm.moveItem(at: url, to: target)
                } else {
                    try fm.copyItem(at: url, to: target)
                }
                results.append(target)
            }
            onProgress(urls.count, urls.count)
            return results
        }.value
    }

    static func copyToICloudDrive(
        items: [ShelfItem],
        onProgress: @Sendable @escaping (Int, Int) -> Void
    ) async throws -> [URL] {
        guard isICloudDriveAvailable() else {
            throw ShelfActionFailure.iCloudDriveUnavailable
        }
        let targetFolder = iCloudDriveRoot()
            .appending(path: iCloudShelfFolderName, directoryHint: .isDirectory)
        return try await copyOrMove(items: items, to: targetFolder, move: false, onProgress: onProgress)
    }

    static func duplicate(items: [ShelfItem], stagingDirectory: URL) async throws -> [URL] {
        let urls = items.compactMap { $0.isFileBacked ? $0.url : nil }
        guard !urls.isEmpty else { throw ShelfActionFailure.noEligibleItems }
        return try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var created: [URL] = []
            for url in urls {
                try Task.checkCancellation()
                let dir = destinationDirectory(for: [url], fallback: stagingDirectory)
                let target = ShelfFileNaming.uniqueURL(
                    in: dir,
                    baseName: url.deletingPathExtension().lastPathComponent,
                    extension: url.pathExtension,
                    exists: { fm.fileExists(atPath: $0.path) })
                try fm.copyItem(at: url, to: target)
                created.append(target)
            }
            return created
        }.value
    }

    static func renameFile(at url: URL, to newName: String) throws -> URL {
        let fm = FileManager.default
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitized = ShelfFileNaming.sanitizedFilename(trimmed, fallback: url.lastPathComponent)
        let destination = url.deletingLastPathComponent().appendingPathComponent(sanitized)
        guard destination.standardizedFileURL.path != url.standardizedFileURL.path else { return url }
        if fm.fileExists(atPath: destination.path) {
            throw ShelfActionFailure.operationFailed(
                String(localized: "A file named “\(sanitized)” already exists."))
        }
        try fm.moveItem(at: url, to: destination)
        return destination
    }

    private static func resizeSingleImage(
        at url: URL,
        preset: ShelfImageResizePreset?,
        customWidth: Int?,
        customHeight: Int?,
        preserveAspectRatio: Bool,
        outputDirectory: URL
    ) throws -> URL {
        guard let cgImage = loadOrientedImage(at: url) else {
            throw ShelfActionFailure.operationFailed(
                String(localized: "Could not read image \(url.lastPathComponent)."))
        }
        let target: (width: Int, height: Int)
        let suffix: String
        if let preset {
            target = preset.targetSize(fromWidth: cgImage.width, height: cgImage.height)
            suffix = preset.filenameSuffix
        } else {
            target = ShelfImageResizePreset.customTargetSize(
                fromWidth: cgImage.width,
                height: cgImage.height,
                requestedWidth: customWidth,
                requestedHeight: customHeight,
                preserveAspectRatio: preserveAspectRatio
            )
            suffix = "\(target.width)x\(target.height)"
        }

        let colorSpace = cgImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: nil,
            width: target.width,
            height: target.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw ShelfActionFailure.operationFailed(
                String(localized: "Could not resize \(url.lastPathComponent)."))
        }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: target.width, height: target.height))
        guard let resized = context.makeImage() else {
            throw ShelfActionFailure.operationFailed(
                String(localized: "Could not render resized image."))
        }

        let fm = FileManager.default
        let sourceExt = url.pathExtension.lowercased()
        let outputFormat: ShelfImageFormat
        switch sourceExt {
        case "jpg", "jpeg": outputFormat = .jpeg
        case "heic", "heif": outputFormat = .heic
        case "tif", "tiff": outputFormat = .tiff
        default: outputFormat = .png
        }

        let stem = ShelfFileNaming.derivedStem(for: url, suffix: suffix)
        let outputURL = ShelfFileNaming.uniqueURL(
            in: outputDirectory, baseName: stem, extension: outputFormat.fileExtension,
            exists: { fm.fileExists(atPath: $0.path) })
        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL, outputFormat.utiIdentifier as CFString, 1, nil
        ) else {
            throw ShelfActionFailure.operationFailed(
                String(localized: "Could not write resized image."))
        }
        var options: [CFString: Any] = [:]
        if let quality = outputFormat.compressionQuality {
            options[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, resized, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ShelfActionFailure.operationFailed(
                String(localized: "Could not finalize resized image."))
        }
        return outputURL
    }

    private static func loadOrientedImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let height = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let maxEdge = max(width, height)
        if maxEdge > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge
            ]
            if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return oriented
            }
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func destinationDirectory(for urls: [URL], fallback: URL) -> URL {
        let parents = Set(urls.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        if parents.count == 1, let only = urls.first?.deletingLastPathComponent(),
            FileManager.default.isWritableFile(atPath: only.path)
        {
            return only
        }
        return fallback
    }

    private static func runProcess(_ executablePath: String, arguments: [String]) async throws {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let exit = try process.runObservingExit()
        try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                exit.wait()
            }.value
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else {
            throw ShelfActionFailure.operationFailed(
                String(localized: "Operation failed with exit code \(process.terminationStatus)."))
        }
    }
}
