import AppKit
import Foundation
import UniformTypeIdentifiers

/// Converts pasteboards, drag sessions and file promises into `ShelfItem`s and builds drag-out items.
enum ShelfDropIngestor {
    static let acceptedPasteboardTypes: [NSPasteboard.PasteboardType] = [
        .fileURL,
        .png,
        .tiff,
        NSPasteboard.PasteboardType(UTType.jpeg.identifier),
        NSPasteboard.PasteboardType(UTType.heic.identifier),
        NSPasteboard.PasteboardType(UTType.webP.identifier),
        .URL,
        .rtf,
        .rtfd,
        .string
    ]

    static func registeredDragTypes() -> [NSPasteboard.PasteboardType] {
        NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
            + acceptedPasteboardTypes
    }

    static func item(fromFileURL url: URL, isManagedFile: Bool = false) -> ShelfItem? {
        let standardized = url.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory) else {
            return nil
        }
        let values = try? standardized.resourceValues(forKeys: [.fileSizeKey, .isPackageKey])
        let isFolder = isDirectory.boolValue && values?.isPackage != true
        let bookmark = try? standardized.bookmarkData(
            options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let ext = standardized.pathExtension.lowercased()
        let kind: ShelfItemKind
        if isFolder {
            kind = .folder
        } else if ShelfItem.imageExtensions.contains(ext) {
            kind = .image
        } else {
            kind = .file
        }
        let size: Int64? = isFolder ? nil : values?.fileSize.map(Int64.init)
        return ShelfItem(
            kind: kind,
            title: standardized.lastPathComponent,
            url: standardized,
            bookmarkData: bookmark,
            isManagedFile: isManagedFile,
            fileSize: size
        )
    }

    /// Reads synchronous drag items plus any async `NSFilePromiseReceiver`s into `ShelfItem`s.
    @MainActor
    static func ingest(
        draggingInfo: NSDraggingInfo,
        stagingDirectory: URL,
        completion: @escaping @MainActor ([ShelfItem]) -> Void
    ) {
        let pasteboard = draggingInfo.draggingPasteboard
        let receivers = draggingInfo.draggingPasteboard.readObjects(
            forClasses: [NSFilePromiseReceiver.self], options: nil
        ) as? [NSFilePromiseReceiver] ?? []

        if !receivers.isEmpty {
            let syncFiles = PasteboardFiles.urls(on: pasteboard).compactMap { item(fromFileURL: $0) }
            try? FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
            receiveFilePromises(receivers, destination: stagingDirectory) { promisedURLs in
                let promisedItems = promisedURLs.compactMap { item(fromFileURL: $0, isManagedFile: true) }
                let combined = syncFiles + promisedItems
                if !combined.isEmpty {
                    completion(combined)
                } else {
                    completion(items(from: pasteboard, stagingDirectory: stagingDirectory))
                }
            }
            return
        }

        completion(items(from: pasteboard, stagingDirectory: stagingDirectory))
    }

    /// Reads files, images, URLs, rich text or plain text from any pasteboard (drop or clipboard).
    @MainActor
    static func items(from pasteboard: NSPasteboard, stagingDirectory: URL) -> [ShelfItem] {
        let fileURLs = PasteboardFiles.urls(on: pasteboard)
        if !fileURLs.isEmpty {
            return fileURLs.compactMap { item(fromFileURL: $0) }
        }

        if let imageItem = extractImageItem(from: pasteboard, stagingDirectory: stagingDirectory) {
            return [imageItem]
        }

        if let urlItem = extractWebURLItem(from: pasteboard) {
            return [urlItem]
        }

        if let richTextItem = extractRichTextItem(from: pasteboard, stagingDirectory: stagingDirectory) {
            return [richTextItem]
        }

        if let textItem = extractPlainTextItem(from: pasteboard, stagingDirectory: stagingDirectory) {
            return [textItem]
        }

        return []
    }

    /// Builds `NSDraggingItem`s for dragging one or many shelf items out to Finder or any app.
    @MainActor
    static func draggingItems(
        for items: [ShelfItem],
        stagingDirectory: URL,
        originFrame: NSRect
    ) -> [NSDraggingItem] {
        var result: [NSDraggingItem] = []
        for (index, item) in items.enumerated() {
            let writer: NSPasteboardWriting
            if let fileURL = materializedFileURL(for: item, stagingDirectory: stagingDirectory) {
                writer = fileURL as NSURL
            } else {
                let pbItem = NSPasteboardItem()
                if item.kind == .url, let url = item.url {
                    pbItem.setString(url.absoluteString, forType: .URL)
                    pbItem.setString(url.absoluteString, forType: .string)
                } else if let text = item.textContent {
                    pbItem.setString(text, forType: .string)
                } else {
                    pbItem.setString(item.title, forType: .string)
                }
                writer = pbItem
            }

            let dragItem = NSDraggingItem(pasteboardWriter: writer)
            let offset = CGFloat(min(index, 4)) * 4
            let frame = NSRect(
                x: originFrame.origin.x + offset,
                y: originFrame.origin.y - offset,
                width: min(max(originFrame.width, 48), 64),
                height: min(max(originFrame.height, 48), 64)
            )
            let icon = dragIcon(for: item)
            dragItem.setDraggingFrame(frame, contents: icon)
            result.append(dragItem)
        }
        return result
    }

    /// Writes items to a pasteboard for Copy (⌘C).
    @MainActor
    static func writeToPasteboard(_ items: [ShelfItem], pasteboard: NSPasteboard = .general) {
        guard !items.isEmpty else { return }
        pasteboard.clearContents()
        let fileURLs = items.compactMap { $0.isFileBacked ? $0.url : nil }
        if fileURLs.count == items.count {
            pasteboard.writeObjects(fileURLs as [NSURL])
            if fileURLs.count == 1 {
                pasteboard.setString(fileURLs[0].path, forType: .string)
            }
            return
        }
        let strings = items.compactMap { item -> String? in
            if let text = item.textContent, !text.isEmpty { return text }
            if let url = item.url { return url.isFileURL ? url.path : url.absoluteString }
            return item.title
        }
        if !strings.isEmpty {
            pasteboard.setString(strings.joined(separator: "\n"), forType: .string)
        }
    }

    private static func materializedFileURL(for item: ShelfItem, stagingDirectory: URL) -> URL? {
        if item.isFileBacked, let url = item.url, FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        if item.kind == .url, let url = item.url {
            try? FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
            let stem = ShelfFileNaming.sanitizedFilename(item.title, fallback: "Link")
            let target = ShelfFileNaming.uniqueURL(
                in: stagingDirectory, baseName: stem, extension: "webloc",
                exists: { FileManager.default.fileExists(atPath: $0.path) })
            let plist: [String: String] = ["URL": url.absoluteString]
            if let data = try? PropertyListSerialization.data(
                fromPropertyList: plist, format: .xml, options: 0
            ) {
                try? data.write(to: target, options: .atomic)
                return target
            }
        }
        return nil
    }

    @MainActor
    private static func dragIcon(for item: ShelfItem) -> NSImage {
        if item.isFileBacked, let url = item.url {
            if let cached = ShelfThumbnailCache.cached(url, maxPixel: 64) { return cached }
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: item.symbolName, accessibilityDescription: item.title)
            ?? NSWorkspace.shared.icon(for: .data)
    }

    private static func extractImageItem(
        from pasteboard: NSPasteboard,
        stagingDirectory: URL
    ) -> ShelfItem? {
        let candidates: [(NSPasteboard.PasteboardType, String)] = [
            (.png, "png"),
            (NSPasteboard.PasteboardType(UTType.jpeg.identifier), "jpg"),
            (NSPasteboard.PasteboardType(UTType.heic.identifier), "heic"),
            (NSPasteboard.PasteboardType(UTType.webP.identifier), "webp"),
            (.tiff, "png")
        ]
        for (type, ext) in candidates {
            guard let rawData = pasteboard.data(forType: type), !rawData.isEmpty else { continue }
            let outputData: Data
            if type == .tiff {
                guard let rep = NSBitmapImageRep(data: rawData),
                    let png = rep.representation(using: .png, properties: [:])
                else { continue }
                outputData = png
            } else {
                outputData = rawData
            }
            try? FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
            let suggested = pasteboard.string(forType: .URL)
                .flatMap { URL(string: $0)?.lastPathComponent }
            let stem = ShelfFileNaming.droppedImageStem(suggestedName: suggested, now: Date())
            let fileURL = ShelfFileNaming.uniqueURL(
                in: stagingDirectory, baseName: stem, extension: ext,
                exists: { FileManager.default.fileExists(atPath: $0.path) })
            do {
                try outputData.write(to: fileURL, options: .atomic)
                return item(fromFileURL: fileURL, isManagedFile: true)
            } catch {
                return nil
            }
        }
        return nil
    }

    private static func extractWebURLItem(from pasteboard: NSPasteboard) -> ShelfItem? {
        if let rawURL = pasteboard.string(forType: .URL),
            let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        {
            let title = pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name"))
                ?? url.host()
                ?? url.absoluteString
            return ShelfItem(kind: .url, title: title, url: url, textContent: url.absoluteString)
        }
        if let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.contains("\n"),
            let url = URL(string: text),
            let scheme = url.scheme?.lowercased(),
            (scheme == "http" || scheme == "https"),
            url.host() != nil
        {
            return ShelfItem(
                kind: .url, title: url.host() ?? text, url: url, textContent: url.absoluteString)
        }
        return nil
    }

    private static func extractRichTextItem(
        from pasteboard: NSPasteboard,
        stagingDirectory: URL
    ) -> ShelfItem? {
        guard let rtfData = pasteboard.data(forType: .rtf), !rtfData.isEmpty else { return nil }
        let plain = pasteboard.string(forType: .string)
            ?? (try? NSAttributedString(
                data: rtfData,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ).string)
            ?? String(localized: "Rich Text")
        let trimmed = plain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        let stem = ShelfFileNaming.droppedTextStem(from: trimmed, now: Date())
        let fileURL = ShelfFileNaming.uniqueURL(
            in: stagingDirectory, baseName: stem, extension: "rtf",
            exists: { FileManager.default.fileExists(atPath: $0.path) })
        try? rtfData.write(to: fileURL, options: .atomic)
        let size = Int64(rtfData.count)
        return ShelfItem(
            kind: .richText,
            title: String(trimmed.prefix(60)),
            url: fileURL,
            textContent: plain,
            isManagedFile: true,
            fileSize: size
        )
    }

    private static func extractPlainTextItem(
        from pasteboard: NSPasteboard,
        stagingDirectory: URL
    ) -> ShelfItem? {
        guard let text = pasteboard.string(forType: .string) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        let stem = ShelfFileNaming.droppedTextStem(from: trimmed, now: Date())
        let fileURL = ShelfFileNaming.uniqueURL(
            in: stagingDirectory, baseName: stem, extension: "txt",
            exists: { FileManager.default.fileExists(atPath: $0.path) })
        let data = Data(text.utf8)
        try? data.write(to: fileURL, options: .atomic)
        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        return ShelfItem(
            kind: .text,
            title: String(firstLine.prefix(60)),
            url: fileURL,
            textContent: text,
            isManagedFile: true,
            fileSize: Int64(data.count)
        )
    }

    @MainActor
    private static func receiveFilePromises(
        _ receivers: [NSFilePromiseReceiver],
        destination: URL,
        completion: @escaping @MainActor ([URL]) -> Void
    ) {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        let group = DispatchGroup()
        let collector = PromiseCollector()
        for receiver in receivers {
            group.enter()
            receiver.receivePromisedFiles(atDestination: destination, options: [:], operationQueue: queue) {
                url, error in
                if error == nil {
                    collector.append(url)
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            completion(collector.snapshot())
        }
    }
}

private final class PromiseCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        urls.append(url)
        lock.unlock()
    }

    func snapshot() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}
