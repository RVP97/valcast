import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct FilePreviewMetadata: Equatable, Sendable {
    let fileName: String
    let filePath: String
    let byteCount: Int64
    let formattedSize: String
    let utTypeIdentifier: String
    let utTypeDescription: String
    let createdDate: Date?
    let modifiedDate: Date?
    let posixPermissions: String?
    let magicDescription: String?
    let isDirectory: Bool
}

struct ImagePreviewMetadata: Equatable, Sendable {
    let pixelWidth: Int?
    let pixelHeight: Int?
    let dpiWidth: Double?
    let dpiHeight: Double?
    let colorModel: String?
    let colorProfileName: String?
    let bitDepth: Int?
    let cameraMake: String?
    let cameraModel: String?
    let lensModel: String?
    let iso: Int?
    let exposureTime: String?
    let fNumber: String?
    let focalLength: String?
    let dateTaken: String?
    let frameCount: Int
}

struct MediaPreviewMetadata: Equatable, Sendable {
    let durationSeconds: Double
    let videoWidth: Int?
    let videoHeight: Int?
    let frameRate: Double?
    let videoCodec: String?
    let audioCodec: String?
    let bitrateKbps: Int?
    let sampleRateHz: Int?
    let channelCount: Int?
    let title: String?
    let artist: String?
    let album: String?
}

struct PreviewDirectoryItem: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let byteCount: Int64
    let modifiedDate: Date?

    var id: URL { url }
}

enum FilePreviewPayload: Equatable, Sendable {
    case code(HighlightedCodeDocument)
    case markdown(PreviewMarkdownDocument)
    case structuredData(StructuredDataDocument)
    case delimitedTable(DelimitedTableDocument)
    case quickLook
    case archive(ArchiveInspectionDocument)
    case jupyterNotebook(JupyterNotebookDocument)
    case image(ImagePreviewMetadata, isSVG: Bool, svgSource: String?)
    case pdf(pageCount: Int)
    case media(MediaPreviewMetadata, isVideo: Bool)
    case font(FontPreviewMetadata)
    case sqlite(SQLiteDatabaseDocument)
    case hexBinary(HexDumpSlice)
    case directory([PreviewDirectoryItem])
}

struct FilePreviewDocument: Equatable, Sendable {
    let url: URL
    let kind: PreviewFileKind
    let metadata: FilePreviewMetadata
    let payload: FilePreviewPayload
    let rawSourceText: String?
    let isTruncated: Bool
}

/// Off-main bounded file loader with cooperative cancellation across all supported formats.
enum FilePreviewLoader {
    @concurrent
    static func load(url: URL) async throws -> FilePreviewDocument {
        try Task.checkCancellation()
        let metadata = readMetadata(url: url)

        if metadata.isDirectory {
            let packageKind = PreviewFileKind.classify(fileName: url.lastPathComponent)
            if case .document = packageKind {
                return FilePreviewDocument(
                    url: url,
                    kind: packageKind,
                    metadata: metadata,
                    payload: .quickLook,
                    rawSourceText: nil,
                    isTruncated: false
                )
            }
            let entries = listDirectoryEntries(url: url)
            return FilePreviewDocument(
                url: url,
                kind: .code(.plainText),
                metadata: metadata,
                payload: .directory(entries),
                rawSourceText: nil,
                isTruncated: false
            )
        }

        let header = readPrefixBytes(url: url, limit: FilePreviewLimits.headerSniffBytes)
        try Task.checkCancellation()
        let kind = PreviewFileKind.classify(fileName: url.lastPathComponent, headerBytes: header)
        let enrichedMetadata = FilePreviewMetadata(
            fileName: metadata.fileName,
            filePath: metadata.filePath,
            byteCount: metadata.byteCount,
            formattedSize: metadata.formattedSize,
            utTypeIdentifier: metadata.utTypeIdentifier,
            utTypeDescription: metadata.utTypeDescription,
            createdDate: metadata.createdDate,
            modifiedDate: metadata.modifiedDate,
            posixPermissions: metadata.posixPermissions,
            magicDescription: HexDumpModel.magicDescription(for: header),
            isDirectory: false
        )

        switch kind {
        case .code(let language):
            let (text, truncated) = readBoundedText(url: url, totalBytes: metadata.byteCount)
            try Task.checkCancellation()
            let highlighted = CodeSyntaxHighlighter.highlight(
                text, language: language, isTruncated: truncated, totalByteCount: metadata.byteCount)
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .code(highlighted), rawSourceText: text, isTruncated: truncated)

        case .markdown:
            let (text, truncated) = readBoundedText(url: url, totalBytes: metadata.byteCount)
            try Task.checkCancellation()
            let doc = PreviewMarkdownDocument.parse(
                text, isTruncated: truncated, totalByteCount: metadata.byteCount)
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .markdown(doc), rawSourceText: text, isTruncated: truncated)

        case .structuredData(let format):
            let (data, truncated) = readBoundedData(url: url, limit: FilePreviewLimits.maxTextBytes)
            try Task.checkCancellation()
            let treeDoc = StructuredDataTree.parse(
                data: data, format: format, isTruncated: truncated, totalByteCount: metadata.byteCount)
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .structuredData(treeDoc), rawSourceText: treeDoc.prettySource,
                isTruncated: truncated)

        case .delimitedTable(let format):
            let (text, truncated) = readBoundedText(url: url, totalBytes: metadata.byteCount)
            try Task.checkCancellation()
            let table = DelimitedTableDocument.parse(
                text, preferredDelimiter: format.preferredDelimiter,
                isByteTruncated: truncated, totalByteCount: metadata.byteCount)
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .delimitedTable(table), rawSourceText: text,
                isTruncated: table.isTruncated)

        case .document:
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .quickLook, rawSourceText: nil, isTruncated: false)

        case .archive(let format):
            let archiveDoc = inspectArchive(url: url, format: format)
            try Task.checkCancellation()
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .archive(archiveDoc), rawSourceText: nil,
                isTruncated: archiveDoc.isTruncated)

        case .jupyterNotebook:
            let (data, truncated) = readBoundedData(url: url, limit: FilePreviewLimits.maxTextBytes * 2)
            try Task.checkCancellation()
            let nb = JupyterNotebookDocument.parse(data: data)
            let rawText = String(data: data, encoding: .utf8)
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .jupyterNotebook(nb), rawSourceText: rawText,
                isTruncated: truncated)

        case .image(let isSVG, _):
            let imageMeta = readImageMetadata(url: url)
            let svgSource: String?
            if isSVG {
                let (text, _) = readBoundedText(url: url, totalBytes: metadata.byteCount)
                svgSource = text
            } else {
                svgSource = nil
            }
            try Task.checkCancellation()
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .image(imageMeta, isSVG: isSVG, svgSource: svgSource),
                rawSourceText: svgSource, isTruncated: false)

        case .pdf:
            let pageCount = PDFDocument(url: url)?.pageCount ?? 0
            try Task.checkCancellation()
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .pdf(pageCount: pageCount), rawSourceText: nil, isTruncated: false)

        case .media(let isVideo):
            let mediaMeta = await readMediaMetadata(url: url)
            try Task.checkCancellation()
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .media(mediaMeta, isVideo: isVideo), rawSourceText: nil, isTruncated: false)

        case .font:
            let fontMeta = FilePreviewFontLoader.inspectMetadata(at: url)
            try Task.checkCancellation()
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .font(fontMeta), rawSourceText: nil, isTruncated: false)

        case .sqlite:
            let cancelToken = SQLiteCancellationToken()
            let dbDoc = await withTaskCancellationHandler {
                SQLitePreviewModel.inspect(databaseURL: url, cancellation: cancelToken)
            } onCancel: {
                cancelToken.cancel()
            }
            try Task.checkCancellation()
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .sqlite(dbDoc), rawSourceText: nil, isTruncated: false)

        case .hexBinary:
            let slice = readHexPage(url: url, pageIndex: 0, totalBytes: metadata.byteCount)
            try Task.checkCancellation()
            return FilePreviewDocument(
                url: url, kind: kind, metadata: enrichedMetadata,
                payload: .hexBinary(slice), rawSourceText: nil,
                isTruncated: metadata.byteCount > Int64(FilePreviewLimits.hexPageBytes))
        }
    }

    nonisolated static func readHexPage(
        url: URL,
        pageIndex: Int,
        pageSize: Int = FilePreviewLimits.hexPageBytes,
        totalBytes: Int64? = nil
    ) -> HexDumpSlice {
        let total = totalBytes ?? fileSize(url: url)
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return HexDumpModel.formatSlice(
                Data(), pageIndex: pageIndex, pageSize: pageSize, totalBytes: total)
        }
        defer { try? handle.close() }
        let offset = UInt64(max(0, Int64(pageIndex) * Int64(pageSize)))
        do {
            try handle.seek(toOffset: offset)
            let chunk = try handle.read(upToCount: pageSize) ?? Data()
            return HexDumpModel.formatSlice(
                chunk, pageIndex: pageIndex, pageSize: pageSize, totalBytes: total)
        } catch {
            return HexDumpModel.formatSlice(
                Data(), pageIndex: pageIndex, pageSize: pageSize, totalBytes: total)
        }
    }

    nonisolated static func computeSHA256(url: URL) async -> String? {
        await Task.detached(priority: .utility) {
            guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? handle.close() }
            var hasher = SHA256()
            while !Task.isCancelled {
                guard let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty else {
                    break
                }
                hasher.update(data: chunk)
            }
            guard !Task.isCancelled else { return nil }
            let digest = hasher.finalize()
            return digest.map { String(format: "%02x", $0) }.joined()
        }.value
    }

    // MARK: - Metadata & Bounded I/O

    private nonisolated static func readMetadata(url: URL) -> FilePreviewMetadata {
        let keys: Set<URLResourceKey> = [
            .fileSizeKey, .contentTypeKey, .creationDateKey,
            .contentModificationDateKey, .isDirectoryKey
        ]
        let values = try? url.resourceValues(forKeys: keys)
        let isDir = values?.isDirectory ?? false
        let bytes = Int64(values?.fileSize ?? 0)
        let utType = values?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
            ?? (isDir ? .folder : .data)
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let posix = (attrs?[.posixPermissions] as? Int).map { HexDumpModel.formatPOSIXPermissions($0) }

        return FilePreviewMetadata(
            fileName: url.lastPathComponent,
            filePath: url.path,
            byteCount: bytes,
            formattedSize: HexDumpModel.formatByteCount(bytes),
            utTypeIdentifier: utType.identifier,
            utTypeDescription: utType.localizedDescription ?? utType.identifier,
            createdDate: values?.creationDate,
            modifiedDate: values?.contentModificationDate,
            posixPermissions: posix,
            magicDescription: nil,
            isDirectory: isDir
        )
    }

    private nonisolated static func fileSize(url: URL) -> Int64 {
        let vals = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(vals?.fileSize ?? 0)
    }

    private nonisolated static func readPrefixBytes(url: URL, limit: Int) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: limit)) ?? Data()
    }

    private nonisolated static func readBoundedData(url: URL, limit: Int) -> (Data, Bool) {
        let total = fileSize(url: url)
        guard let handle = try? FileHandle(forReadingFrom: url) else { return (Data(), false) }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: limit)) ?? Data()
        return (data, total > Int64(data.count))
    }

    private nonisolated static func readBoundedText(url: URL, totalBytes: Int64) -> (String, Bool) {
        let (data, truncated) = readBoundedData(url: url, limit: FilePreviewLimits.maxTextBytes)
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .isoLatin1)
            ?? String(decoding: data, as: UTF8.self)
        return (text, truncated || totalBytes > Int64(FilePreviewLimits.maxTextBytes))
    }

    private nonisolated static func listDirectoryEntries(url: URL) -> [PreviewDirectoryItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else { return [] }
        return urls.prefix(500).map { itemURL in
            let vals = try? itemURL.resourceValues(forKeys: Set(keys))
            return PreviewDirectoryItem(
                url: itemURL,
                name: itemURL.lastPathComponent,
                isDirectory: vals?.isDirectory ?? false,
                byteCount: Int64(vals?.fileSize ?? 0),
                modifiedDate: vals?.contentModificationDate)
        }.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: - Archive Inspection

    private nonisolated static func inspectArchive(url: URL, format: ArchiveFormat) -> ArchiveInspectionDocument {
        if format.isZipContainer, let entries = inspectZipCentralDirectoryFromFile(url: url) {
            return ArchiveInspectorModel.buildDocument(format: format, entries: entries)
        }
        return inspectArchiveViaTar(url: url, format: format)
    }

    /// Reads only the ZIP tail + central directory so multi-GB archives inspect in milliseconds.
    private nonisolated static func inspectZipCentralDirectoryFromFile(url: URL) -> [ArchiveEntry]? {
        let total = fileSize(url: url)
        guard total >= 22, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        let tailSize = Int(min(total, 65_557))
        let tailOffset = UInt64(total - Int64(tailSize))
        guard (try? handle.seek(toOffset: tailOffset)) != nil,
              let tail = try? handle.read(upToCount: tailSize),
              tail.count >= 22
        else { return nil }

        var eocdLocal: Int?
        for offset in stride(from: tail.count - 22, through: 0, by: -1) {
            if tail[offset] == 0x50, tail[offset + 1] == 0x4B,
               tail[offset + 2] == 0x05, tail[offset + 3] == 0x06
            {
                eocdLocal = offset
                break
            }
        }
        guard let eocd = eocdLocal else { return nil }
        let cdSize = Int(ArchiveInspectorModel.readUInt32LE(tail, at: eocd + 12))
        let cdOffset = UInt64(ArchiveInspectorModel.readUInt32LE(tail, at: eocd + 16))
        // Guard against Zip64 sentinel or oversized central directory.
        guard cdSize > 0, cdSize <= 16 * 1024 * 1024, Int64(cdOffset) + Int64(cdSize) <= total else {
            return nil
        }
        guard (try? handle.seek(toOffset: cdOffset)) != nil,
              let cdData = try? handle.read(upToCount: cdSize)
        else { return nil }
        return ArchiveInspectorModel.parseCentralDirectorySlice(cdData, offset: 0, size: cdData.count)
    }

    private nonisolated static func inspectArchiveViaTar(
        url: URL,
        format: ArchiveFormat
    ) -> ArchiveInspectionDocument {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-tvf", url.path]
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            let exit = try process.runObservingExit()
            let maxOutput = 4 * 1024 * 1024
            var collected = Data()
            var truncated = false
            while true {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                if collected.count + chunk.count > maxOutput {
                    let remaining = max(0, maxOutput - collected.count)
                    if remaining > 0 { collected.append(chunk.prefix(remaining)) }
                    truncated = true
                    process.terminate()
                    break
                }
                collected.append(chunk)
            }
            exit.wait()
            let output = String(data: collected, encoding: .utf8)
                ?? String(decoding: collected, as: UTF8.self)
            let entries = ArchiveInspectorModel.parseTarVerboseOutput(output)
            if entries.isEmpty && process.terminationStatus != 0 {
                return ArchiveInspectorModel.buildDocument(
                    format: format, entries: [],
                    errorMessage: String(localized: "Unable to inspect archive contents."))
            }
            return ArchiveInspectorModel.buildDocument(
                format: format, entries: entries, isTruncated: truncated)
        } catch {
            return ArchiveInspectorModel.buildDocument(
                format: format, entries: [], errorMessage: error.localizedDescription)
        }
    }

    // MARK: - Image EXIF & Media Metadata

    private nonisolated static func readImageMetadata(url: URL) -> ImagePreviewMetadata {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return ImagePreviewMetadata(
                pixelWidth: nil, pixelHeight: nil, dpiWidth: nil, dpiHeight: nil, colorModel: nil,
                colorProfileName: nil, bitDepth: nil, cameraMake: nil, cameraModel: nil,
                lensModel: nil, iso: nil, exposureTime: nil, fNumber: nil, focalLength: nil,
                dateTaken: nil, frameCount: 0)
        }
        let frameCount = CGImageSourceGetCount(source)
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]

        let isoList = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int]
        let exposureRaw = exif[kCGImagePropertyExifExposureTime] as? Double
        let exposureText: String? = exposureRaw.map { val in
            if val > 0 && val < 1 {
                return "1/\(Int((1.0 / val).rounded()))s"
            }
            return String(format: "%.2fs", val)
        }
        let fNumberRaw = exif[kCGImagePropertyExifFNumber] as? Double
        let focalRaw = exif[kCGImagePropertyExifFocalLength] as? Double

        return ImagePreviewMetadata(
            pixelWidth: props[kCGImagePropertyPixelWidth] as? Int,
            pixelHeight: props[kCGImagePropertyPixelHeight] as? Int,
            dpiWidth: props[kCGImagePropertyDPIWidth] as? Double,
            dpiHeight: props[kCGImagePropertyDPIHeight] as? Double,
            colorModel: props[kCGImagePropertyColorModel] as? String,
            colorProfileName: props[kCGImagePropertyProfileName] as? String,
            bitDepth: props[kCGImagePropertyDepth] as? Int,
            cameraMake: tiff[kCGImagePropertyTIFFMake] as? String,
            cameraModel: tiff[kCGImagePropertyTIFFModel] as? String,
            lensModel: exif[kCGImagePropertyExifLensModel] as? String,
            iso: isoList?.first,
            exposureTime: exposureText,
            fNumber: fNumberRaw.map { String(format: "f/%.1f", $0) },
            focalLength: focalRaw.map { String(format: "%.0f mm", $0) },
            dateTaken: exif[kCGImagePropertyExifDateTimeOriginal] as? String,
            frameCount: frameCount
        )
    }

    private nonisolated static func readMediaMetadata(url: URL) async -> MediaPreviewMetadata {
        let asset = AVURLAsset(url: url)
        let durationTime = (try? await asset.load(.duration)) ?? .zero
        let durationSeconds = durationTime.isNumeric ? max(0, CMTimeGetSeconds(durationTime)) : 0
        let tracks = (try? await asset.load(.tracks)) ?? []

        var videoWidth: Int?
        var videoHeight: Int?
        var frameRate: Double?
        var videoCodec: String?
        var audioCodec: String?
        var bitrateTotal: Float = 0
        var sampleRate: Int?
        var channels: Int?

        for track in tracks {
            let mediaType = track.mediaType
            if let rate = try? await track.load(.estimatedDataRate), rate > 0 {
                bitrateTotal += rate
            }
            let descriptions = (try? await track.load(.formatDescriptions)) ?? []
            if mediaType == .video {
                if let size = try? await track.load(.naturalSize),
                   let transform = try? await track.load(.preferredTransform)
                {
                    let transformed = size.applying(transform)
                    videoWidth = Int(abs(transformed.width).rounded())
                    videoHeight = Int(abs(transformed.height).rounded())
                }
                if let fps = try? await track.load(.nominalFrameRate), fps > 0 {
                    frameRate = Double(fps)
                }
                if let desc = descriptions.first {
                    videoCodec = fourCCString(CMFormatDescriptionGetMediaSubType(desc))
                }
            } else if mediaType == .audio {
                if let desc = descriptions.first {
                    audioCodec = fourCCString(CMFormatDescriptionGetMediaSubType(desc))
                    if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
                        sampleRate = Int(asbd.mSampleRate.rounded())
                        channels = Int(asbd.mChannelsPerFrame)
                    }
                }
            }
        }

        let commonMeta = (try? await asset.load(.commonMetadata)) ?? []
        var title: String?
        var artist: String?
        var album: String?
        for item in commonMeta {
            guard let key = item.commonKey else { continue }
            let val = try? await item.load(.stringValue)
            switch key {
            case .commonKeyTitle: title = val
            case .commonKeyArtist: artist = val
            case .commonKeyAlbumName: album = val
            default: break
            }
        }

        return MediaPreviewMetadata(
            durationSeconds: durationSeconds,
            videoWidth: videoWidth,
            videoHeight: videoHeight,
            frameRate: frameRate,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            bitrateKbps: bitrateTotal > 0 ? Int((bitrateTotal / 1000.0).rounded()) : nil,
            sampleRateHz: sampleRate,
            channelCount: channels,
            title: title,
            artist: artist,
            album: album
        )
    }

    private nonisolated static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        let raw = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? ""
        switch raw.lowercased() {
        case "avc1": return "H.264 (AVC)"
        case "hvc1", "hev1": return "H.265 (HEVC)"
        case "av01": return "AV1"
        case "vp09": return "VP9"
        case "apch", "apcn", "apcs", "apco", "ap4h": return "Apple ProRes"
        case "aac ": return "AAC"
        case "aac": return "AAC"
        case ".mp3": return "MP3"
        case "alac": return "Apple Lossless"
        case "flac": return "FLAC"
        case "lpcm": return "Linear PCM"
        case "opus": return "Opus"
        default: return raw.uppercased()
        }
    }
}
