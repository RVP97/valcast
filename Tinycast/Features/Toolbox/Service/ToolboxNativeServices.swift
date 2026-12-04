import AppKit
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import PDFKit
import Speech
import UniformTypeIdentifiers
import Vision

/// Off-main native Apple framework services for Image Toolkit, PDF Studio, Mac Power Utilities, and Media/Speech.
enum ToolboxNativeServices {
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    // MARK: - QR Code Generator

    static func generateQRCode(payload: String, size: CGFloat = 512) -> CGImage? {
        guard let data = payload.data(using: .utf8), !data.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / max(output.extent.width, 1)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        return ctx.createCGImage(scaled, from: scaled.extent)
    }

    // MARK: - Image Toolkit (Vision + CoreImage + ImageIO)

    enum ImageOutputFormat: String, CaseIterable, Identifiable, Sendable {
        case png, jpeg, heic, tiff
        var id: String { rawValue }
        var label: String { rawValue.uppercased() }
        var utType: UTType {
            switch self {
            case .png: .png
            case .jpeg: .jpeg
            case .heic: .heic
            case .tiff: .tiff
            }
        }
        var fileExtension: String {
            switch self {
            case .png: "png"
            case .jpeg: "jpg"
            case .heic: "heic"
            case .tiff: "tiff"
            }
        }
    }

    enum FaceBlurMode: String, CaseIterable, Identifiable, Sendable {
        case pixelate, blur, solid
        var id: String { rawValue }
        var label: String {
            switch self {
            case .pixelate: String(localized: "Pixelate")
            case .blur: String(localized: "Blur")
            case .solid: String(localized: "Solid Black")
            }
        }
    }

    /// Lifts the foreground subject offline using Vision's VNGenerateForegroundInstanceMaskRequest.
    @concurrent
    static func removeBackground(from inputURL: URL) async throws -> CGImage {
        guard let source = loadCGImage(from: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not read image"))
        }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: source, options: [:])
        try handler.perform([request])
        guard let observation = request.results?.first else {
            throw ToolboxError.processingFailed(String(localized: "No foreground subject detected"))
        }
        let maskedBuffer = try observation.generateMaskedImage(
            ofInstances: observation.allInstances,
            from: handler,
            croppedToInstancesExtent: false)
        let ciImage = CIImage(cvPixelBuffer: maskedBuffer)
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        guard let out = ctx.createCGImage(ciImage, from: ciImage.extent) else {
            throw ToolboxError.processingFailed(String(localized: "Failed to render masked image"))
        }
        return out
    }

    /// Detects every face offline with Vision and irreversibly pixelates, blurs, or blacks them out.
    @concurrent
    static func blurFaces(
        in inputURL: URL, mode: FaceBlurMode, intensity: CGFloat = 24
    ) async throws -> (image: CGImage, faceCount: Int) {
        guard let source = loadCGImage(from: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not read image"))
        }
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: source, options: [:])
        try handler.perform([request])
        let faces = request.results ?? []
        guard !faces.isEmpty else { return (source, 0) }

        let width = source.width
        let height = source.height
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            throw ToolboxError.processingFailed(String(localized: "Failed to create graphics context"))
        }
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        let ciCtx = CIContext(options: [.useSoftwareRenderer: false])
        let fullCI = CIImage(cgImage: source)

        for face in faces {
            let box = face.boundingBox
            let padX = box.width * CGFloat(width) * 0.12
            let padY = box.height * CGFloat(height) * 0.14
            let rect = CGRect(
                x: box.minX * CGFloat(width) - padX,
                y: box.minY * CGFloat(height) - padY,
                width: box.width * CGFloat(width) + padX * 2,
                height: box.height * CGFloat(height) + padY * 2
            ).intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
            guard rect.width >= 4, rect.height >= 4 else { continue }

            ctx.saveGState()
            ctx.addEllipse(in: rect)
            ctx.clip()

            switch mode {
            case .solid:
                ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1))
                ctx.fill(rect)
            case .pixelate:
                let filter = CIFilter.pixellate()
                filter.inputImage = fullCI.clampedToExtent()
                filter.scale = Float(max(8, min(rect.width / 4, intensity)))
                if let out = filter.outputImage?.cropped(to: rect),
                    let cg = ciCtx.createCGImage(out, from: rect)
                {
                    ctx.draw(cg, in: rect)
                }
            case .blur:
                let filter = CIFilter.gaussianBlur()
                filter.inputImage = fullCI.clampedToExtent()
                filter.radius = Float(max(6, intensity))
                if let out = filter.outputImage?.cropped(to: rect),
                    let cg = ciCtx.createCGImage(out, from: rect)
                {
                    ctx.draw(cg, in: rect)
                }
            }
            ctx.restoreGState()
        }

        guard let finalImage = ctx.makeImage() else {
            throw ToolboxError.processingFailed(String(localized: "Failed to render face-blurred image"))
        }
        return (finalImage, faces.count)
    }

    /// Strips all EXIF, GPS, TIFF, and IPTC metadata by re-encoding raw pixels cleanly.
    @concurrent
    static func stripMetadata(from inputURL: URL, to outputURL: URL) async throws {
        guard let image = loadCGImage(from: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not read image"))
        }
        let ext = inputURL.pathExtension.lowercased()
        let format: ImageOutputFormat = (ext == "jpg" || ext == "jpeg") ? .jpeg : .png
        try writeCGImage(image, to: outputURL, format: format, quality: 0.92)
    }

    @concurrent
    static func convertImage(
        from inputURL: URL, to outputURL: URL,
        format: ImageOutputFormat, quality: Double, maxDimension: Int?
    ) async throws {
        guard var image = loadCGImage(from: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not read image"))
        }
        if let maxDim = maxDimension, maxDim >= 32 {
            let longest = max(image.width, image.height)
            if longest > maxDim {
                let ratio = CGFloat(maxDim) / CGFloat(longest)
                let newW = max(1, Int(round(CGFloat(image.width) * ratio)))
                let newH = max(1, Int(round(CGFloat(image.height) * ratio)))
                if let resized = resizeCGImage(image, width: newW, height: newH) {
                    image = resized
                }
            }
        }
        try writeCGImage(image, to: outputURL, format: format, quality: quality)
    }

    static func writeCGImage(
        _ image: CGImage, to url: URL, format: ImageOutputFormat, quality: Double = 0.9
    ) throws {
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, format.utType.identifier as CFString, 1, nil)
        else {
            throw ToolboxError.processingFailed(String(localized: "Could not create image file"))
        }
        var props: [CFString: Any] = [:]
        if format == .jpeg || format == .heic {
            props[kCGImageDestinationLossyCompressionQuality] = max(0.1, min(1.0, quality))
        }
        CGImageDestinationAddImage(dest, image, props.isEmpty ? nil : (props as CFDictionary))
        guard CGImageDestinationFinalize(dest) else {
            throw ToolboxError.processingFailed(String(localized: "Failed writing image file"))
        }
    }

    static func loadCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateImageAtIndex(source, 0, opts as CFDictionary)
    }

    private static func resizeCGImage(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    // MARK: - PDF Studio (PDFKit + Vision)

    @concurrent
    static func mergePDFsAndImages(urls: [URL], to outputURL: URL) async throws -> Int {
        let output = PDFDocument()
        var pageIndex = 0
        for url in urls {
            if url.pathExtension.lowercased() == "pdf", let doc = PDFDocument(url: url) {
                for i in 0..<doc.pageCount {
                    if let page = doc.page(at: i) {
                        output.insert(page, at: pageIndex)
                        pageIndex += 1
                    }
                }
            } else if let nsImage = NSImage(contentsOf: url), let page = PDFPage(image: nsImage) {
                output.insert(page, at: pageIndex)
                pageIndex += 1
            }
        }
        guard pageIndex > 0, output.write(to: outputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not write merged PDF"))
        }
        return pageIndex
    }

    @concurrent
    static func extractPDFPages(from inputURL: URL, rangeSpec: String, to outputURL: URL) async throws -> Int {
        guard let doc = PDFDocument(url: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not open PDF"))
        }
        let indices = ToolboxDevEngine.parsePageRanges(rangeSpec, pageCount: doc.pageCount)
        guard !indices.isEmpty else {
            throw ToolboxError.processingFailed(String(localized: "No valid page numbers in range"))
        }
        let output = PDFDocument()
        for (destIdx, srcIdx) in indices.enumerated() {
            if let page = doc.page(at: srcIdx) {
                output.insert(page, at: destIdx)
            }
        }
        guard output.write(to: outputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not save extracted PDF"))
        }
        return indices.count
    }

    @concurrent
    static func splitPDFEveryPage(from inputURL: URL, toFolder folderURL: URL) async throws -> Int {
        guard let doc = PDFDocument(url: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not open PDF"))
        }
        let stem = inputURL.deletingPathExtension().lastPathComponent
        var written = 0
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let single = PDFDocument()
            single.insert(page, at: 0)
            let outURL = folderURL.appendingPathComponent("\(stem)-page-\(i + 1).pdf")
            if single.write(to: outURL) { written += 1 }
        }
        return written
    }

    @concurrent
    static func protectPDF(from inputURL: URL, password: String, to outputURL: URL) async throws {
        guard let doc = PDFDocument(url: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not open PDF"))
        }
        let options: [PDFDocumentWriteOption: Any] = [
            .userPasswordOption: password,
            .ownerPasswordOption: password
        ]
        guard doc.write(to: outputURL, withOptions: options) else {
            throw ToolboxError.processingFailed(String(localized: "Could not save protected PDF"))
        }
    }

    @concurrent
    static func unlockPDF(from inputURL: URL, password: String, to outputURL: URL) async throws {
        guard let doc = PDFDocument(url: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not open PDF"))
        }
        if doc.isLocked, !doc.unlock(withPassword: password) {
            throw ToolboxError.processingFailed(String(localized: "Incorrect PDF password"))
        }
        guard doc.write(to: outputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not save unlocked PDF"))
        }
    }

    @concurrent
    static func exportPDFPagesToPNG(from inputURL: URL, toFolder folderURL: URL, dpiScale: CGFloat = 2.0) async throws -> Int {
        guard let doc = PDFDocument(url: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not open PDF"))
        }
        let stem = inputURL.deletingPathExtension().lastPathComponent
        var count = 0
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let w = max(1, Int(round(bounds.width * dpiScale)))
            let h = max(1, Int(round(bounds.height * dpiScale)))
            guard let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { continue }
            ctx.setFillColor(CGColor.white)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: dpiScale, y: dpiScale)
            page.draw(with: .mediaBox, to: ctx)
            if let cg = ctx.makeImage() {
                let outURL = folderURL.appendingPathComponent("\(stem)-page-\(i + 1).png")
                try writeCGImage(cg, to: outURL, format: .png)
                count += 1
            }
        }
        return count
    }

    @concurrent
    static func ocrPDF(from inputURL: URL) async throws -> String {
        guard let doc = PDFDocument(url: inputURL) else {
            throw ToolboxError.processingFailed(String(localized: "Could not open PDF"))
        }
        var pagesText: [String] = []
        let limit = min(doc.pageCount, 40)
        for i in 0..<limit {
            guard let page = doc.page(at: i) else { continue }
            if let native = page.string?.trimmingCharacters(in: .whitespacesAndNewlines), !native.isEmpty {
                pagesText.append(native)
                continue
            }
            let bounds = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2.0
            let w = max(1, Int(round(bounds.width * scale)))
            let h = max(1, Int(round(bounds.height * scale)))
            guard let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { continue }
            ctx.setFillColor(CGColor.white)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: ctx)
            guard let cg = ctx.makeImage() else { continue }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.automaticallyDetectsLanguage = true
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            try? handler.perform([req])
            let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            if !lines.isEmpty { pagesText.append(lines.joined(separator: "\n")) }
        }
        return pagesText.joined(separator: "\n\n")
    }

    // MARK: - Mac Power Utilities

    @concurrent
    static func runNetworkSpeedTest() async throws -> ToolboxDevEngine.NetworkSpeedResult {
        let proc = Process()
        proc.executableURL = URL(filePath: "/usr/bin/networkQuality")
        proc.arguments = ["-c"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let result = ToolboxDevEngine.parseNetworkQualityJSON(data) else {
            throw ToolboxError.processingFailed(String(localized: "Network quality test returned no data"))
        }
        return result
    }

    struct QuarantineReport: Sendable {
        let appName: String
        let hasQuarantine: Bool
        let quarantineValue: String?
        let signatureSummary: String
    }

    @concurrent
    static func inspectAppQuarantine(at url: URL) async -> QuarantineReport {
        let qProc = Process()
        qProc.executableURL = URL(filePath: "/usr/bin/xattr")
        qProc.arguments = ["-p", "com.apple.quarantine", url.path]
        let qPipe = Pipe()
        qProc.standardOutput = qPipe
        qProc.standardError = FileHandle.nullDevice
        try? qProc.run()
        let qData = qPipe.fileHandleForReading.readDataToEndOfFile()
        qProc.waitUntilExit()
        let qStr = String(decoding: qData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)

        let cProc = Process()
        cProc.executableURL = URL(filePath: "/usr/bin/codesign")
        cProc.arguments = ["-dv", url.path]
        let cPipe = Pipe()
        cProc.standardOutput = FileHandle.nullDevice
        cProc.standardError = cPipe
        try? cProc.run()
        let cData = cPipe.fileHandleForReading.readDataToEndOfFile()
        cProc.waitUntilExit()
        let cLines = String(decoding: cData, as: UTF8.self)
            .components(separatedBy: .newlines)
            .filter { $0.hasPrefix("Authority=") || $0.hasPrefix("Identifier=") || $0.hasPrefix("TeamIdentifier=") }
            .prefix(3)
            .joined(separator: " · ")

        return QuarantineReport(
            appName: url.lastPathComponent,
            hasQuarantine: qProc.terminationStatus == 0 && !qStr.isEmpty,
            quarantineValue: qStr.isEmpty ? nil : qStr,
            signatureSummary: cLines.isEmpty ? String(localized: "Unsigned / ad-hoc") : cLines)
    }

    @concurrent
    static func clearQuarantine(at url: URL) async throws {
        let proc = Process()
        proc.executableURL = URL(filePath: "/usr/bin/xattr")
        proc.arguments = ["-dr", "com.apple.quarantine", url.path]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            throw ToolboxError.processingFailed(String(localized: "Could not clear quarantine attribute"))
        }
    }

    @MainActor
    static func ejectAllExternalDisks() -> Int {
        let keys: [URLResourceKey] = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsLocalKey]
        guard let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes])
        else { return 0 }
        var ejected = 0
        for vol in volumes {
            guard let vals = try? vol.resourceValues(forKeys: Set(keys)) else { continue }
            if vals.volumeIsEjectable == true || vals.volumeIsRemovable == true {
                if (try? NSWorkspace.shared.unmountAndEjectDevice(at: vol)) != nil {
                    ejected += 1
                }
            }
        }
        return ejected
    }

    @concurrent
    static func applyBatchRename(
        _ items: [ToolboxDevEngine.BatchRenamePlanItem]
    ) async throws -> [(from: URL, to: URL)] {
        var applied: [(from: URL, to: URL)] = []
        let fm = FileManager.default
        for item in items where item.hasChange {
            guard !fm.fileExists(atPath: item.proposedURL.path) else {
                throw ToolboxError.processingFailed(
                    String(localized: "Destination already exists: \(item.proposedName)"))
            }
            try fm.moveItem(at: item.originalURL, to: item.proposedURL)
            applied.append((from: item.originalURL, to: item.proposedURL))
        }
        return applied
    }

    @concurrent
    static func undoBatchRename(_ applied: [(from: URL, to: URL)]) async {
        let fm = FileManager.default
        for pair in applied.reversed() {
            try? fm.moveItem(at: pair.to, to: pair.from)
        }
    }

    // MARK: - Media & On-Device Speech (AVFoundation + ImageIO + Speech)

    enum VideoExportPreset: String, CaseIterable, Identifiable, Sendable {
        case medium = "Medium (Smaller)"
        case high = "High Quality"
        case hevc1080 = "HEVC 1080p"

        var id: String { rawValue }
        var avPreset: String {
            switch self {
            case .medium: AVAssetExportPresetMediumQuality
            case .high: AVAssetExportPresetHighestQuality
            case .hevc1080: AVAssetExportPresetHEVC1920x1080
            }
        }
    }

    @concurrent
    static func compressVideo(input: URL, preset: VideoExportPreset, output: URL) async throws {
        let asset = AVURLAsset(url: input)
        guard let session = AVAssetExportSession(asset: asset, presetName: preset.avPreset) else {
            throw ToolboxError.processingFailed(String(localized: "Unsupported video preset"))
        }
        try? FileManager.default.removeItem(at: output)
        try await session.export(to: output, as: .mp4)
    }

    @concurrent
    static func extractAudioM4A(input: URL, output: URL) async throws {
        let asset = AVURLAsset(url: input)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw ToolboxError.processingFailed(String(localized: "Could not initialize audio export"))
        }
        try? FileManager.default.removeItem(at: output)
        try await session.export(to: output, as: .m4a)
    }

    @concurrent
    static func videoToGIF(input: URL, fps: Int = 12, maxWidth: CGFloat = 720, output: URL) async throws {
        let asset = AVURLAsset(url: input)
        let duration = try await asset.load(.duration)
        let totalSeconds = min(CMTimeGetSeconds(duration), 30.0)
        guard totalSeconds > 0.1 else {
            throw ToolboxError.processingFailed(String(localized: "Video is too short"))
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxWidth, height: maxWidth)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)

        let frameCount = max(2, Int(totalSeconds * Double(fps)))
        guard let dest = CGImageDestinationCreateWithURL(
            output as CFURL, UTType.gif.identifier as CFString, frameCount, nil)
        else {
            throw ToolboxError.processingFailed(String(localized: "Could not create GIF file"))
        }
        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)
        let delay = 1.0 / Double(fps)
        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: delay]
        ]
        for i in 0..<frameCount {
            let t = CMTime(seconds: Double(i) * delay, preferredTimescale: 600)
            if let cg = try? await generator.image(at: t).image {
                CGImageDestinationAddImage(dest, cg, frameProps as CFDictionary)
            }
        }
        guard CGImageDestinationFinalize(dest) else {
            throw ToolboxError.processingFailed(String(localized: "Failed to finalize GIF"))
        }
    }

    struct TranscriptResult: Sendable {
        let plainText: String
        let srtText: String
    }

    @concurrent
    static func transcribeOnDevice(url: URL) async throws -> TranscriptResult {
        let status = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard status == .authorized else {
            throw ToolboxError.processingFailed(String(localized: "Speech Recognition permission is required"))
        }
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
            throw ToolboxError.processingFailed(String(localized: "On-device speech recognizer unavailable"))
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.shouldReportPartialResults = false

        return try await withCheckedThrowingContinuation { cont in
            var resumed = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let error {
                    resumed = true
                    cont.resume(throwing: error)
                    return
                }
                if let result, result.isFinal {
                    resumed = true
                    let text = result.bestTranscription.formattedString
                    let srt = formatSRT(segments: result.bestTranscription.segments)
                    cont.resume(returning: TranscriptResult(plainText: text, srtText: srt))
                }
            }
        }
    }

    private static func formatSRT(segments: [SFTranscriptionSegment]) -> String {
        guard !segments.isEmpty else { return "" }
        var lines: [String] = []
        var chunkStart: TimeInterval = segments[0].timestamp
        var chunkEnd: TimeInterval = segments[0].timestamp + segments[0].duration
        var words: [String] = []
        var idx = 1

        func flush() {
            guard !words.isEmpty else { return }
            lines.append("\(idx)\n\(srtTime(chunkStart)) --> \(srtTime(chunkEnd))\n\(words.joined(separator: " "))\n")
            idx += 1
            words = []
        }

        for seg in segments {
            if words.isEmpty { chunkStart = seg.timestamp }
            words.append(seg.substring)
            chunkEnd = seg.timestamp + max(seg.duration, 0.2)
            if words.count >= 8 || seg.timestamp - chunkStart >= 4.0 {
                flush()
            }
        }
        flush()
        return lines.joined(separator: "\n")
    }

    private static func srtTime(_ t: TimeInterval) -> String {
        let ms = Int(round(t * 1000))
        let hours = ms / 3_600_000
        let mins = (ms % 3_600_000) / 60_000
        let secs = (ms % 60_000) / 1000
        let rem = ms % 1000
        return String(format: "%02d:%02d:%02d,%03d", hours, mins, secs, rem)
    }
}
