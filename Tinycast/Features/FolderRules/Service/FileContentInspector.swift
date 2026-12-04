import CoreServices
import CryptoKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Reads file metadata, streamed SHA-256 hashes, and bounded text/PDF content off the main actor.
nonisolated enum FileContentInspector {
    private static let hashChunkSize = 65_536
    private static let maxTextReadBytes = 262_144
    private static let maxPDFPages = 20
    private static let maxExtractedCharacters = 131_072

    private static let snapshotKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .fileSizeKey, .addedToDirectoryDateKey,
        .creationDateKey, .contentModificationDateKey, .contentAccessDateKey,
        .tagNamesKey, .contentTypeKey, .isSymbolicLinkKey
    ]

    /// Streams 64 KB chunks so multi-GB files hash with flat memory overhead.
    static func sha256Hex(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let done: Bool = autoreleasepool {
                guard let chunk = try? handle.read(upToCount: hashChunkSize), !chunk.isEmpty else {
                    return true
                }
                hasher.update(data: chunk)
                return false
            }
            if done { break }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func snapshot(
        of url: URL, rootURL: URL, depth: Int, includeSubitemCount: Bool = true
    ) -> FolderFileSnapshot? {
        guard let values = try? url.resourceValues(forKeys: snapshotKeys) else { return nil }
        if values.isSymbolicLink == true { return nil }

        let isDirectory = values.isDirectory ?? false
        let isPackage = values.isPackage ?? false
        let fullName = url.lastPathComponent
        let ext = (isDirectory && !isPackage) ? "" : url.pathExtension
        let stem = ext.isEmpty ? fullName : url.deletingPathExtension().lastPathComponent
        let kind = fileKind(
            contentType: values.contentType, isDirectory: isDirectory,
            isPackage: isPackage, fileExtension: ext)

        let created = values.creationDate ?? .distantPast
        let modified = values.contentModificationDate ?? created
        let added = values.addedToDirectoryDate ?? created
        let relative = relativePath(of: url, under: rootURL)

        var subitemCount = 0
        if includeSubitemCount, isDirectory, !isPackage,
            let children = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil, options: [])
        {
            subitemCount = children.filter { $0.lastPathComponent != ".DS_Store" }.count
        }

        return FolderFileSnapshot(
            url: url,
            relativePath: relative,
            name: stem,
            fileExtension: ext,
            fullName: fullName,
            parentFolderName: url.deletingLastPathComponent().lastPathComponent,
            isDirectory: isDirectory,
            isPackage: isPackage,
            kind: kind,
            sizeBytes: Int64(values.fileSize ?? 0),
            dateAdded: added,
            dateCreated: created,
            dateModified: modified,
            dateLastOpened: lastUsedDate(of: url) ?? values.contentAccessDate,
            tags: values.tagNames ?? [],
            sourceDomains: sourceDomains(of: url),
            subitemCount: subitemCount,
            depth: depth)
    }


    private static func lastUsedDate(of url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
            let date = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        else { return nil }
        return date
    }

    /// Scans files up to `maxDepth` (0 = direct children only) without descending into packages.
    static func scanEntries(in rootURL: URL, maxDepth: Int = 0) -> [FolderFileSnapshot] {
        var results: [FolderFileSnapshot] = []
        collectEntries(in: rootURL, rootURL: rootURL, depth: 0, maxDepth: max(0, maxDepth), into: &results)
        return results
    }

    /// Walks all non-package subdirectories for bottom-up empty-folder pruning.
    static func scanFolderTree(in rootURL: URL) -> [FolderNode] {
        var nodes: [FolderNode] = []
        collectFolders(in: rootURL, rootURL: rootURL, depth: 0, into: &nodes)
        return nodes
    }

    static func scanDirectSubfolderNames(in rootURL: URL) -> [String] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isHiddenKey],
            options: [.skipsHiddenFiles])
        else { return [] }
        return urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            guard values?.isDirectory == true, values?.isPackage != true else { return nil }
            return url.lastPathComponent
        }.sorted()
    }

    /// Lazily extracts bounded text from plain text, XML/CFDI, CSV, code, or PDF files.
    static func extractText(from url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            return extractPDFText(from: url)
        }
        return extractPlainText(from: url)
    }

    static func sourceDomains(of url: URL) -> [String] {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
            let raw = MDItemCopyAttribute(item, kMDItemWhereFroms) as? [String]
        else { return [] }
        var seen = Set<String>()
        var domains: [String] = []
        for entry in raw {
            guard let host = URL(string: entry)?.host?.lowercased(), !host.isEmpty else { continue }
            if seen.insert(host).inserted { domains.append(host) }
        }
        return domains
    }

    static func fileKind(
        contentType: UTType?, isDirectory: Bool, isPackage: Bool, fileExtension: String
    ) -> FolderFileKind {
        let ext = fileExtension.lowercased()
        if isPackage {
            if ext == "app" || contentType?.conforms(to: .applicationBundle) == true {
                return .application
            }
            if ext == "key" { return .presentation }
            if ext == "numbers" { return .spreadsheet }
            if ext == "pages" || ext == "rtfd" { return .document }
        }
        if isDirectory && !isPackage { return .folder }
        if ext == "pdf" || contentType?.conforms(to: .pdf) == true { return .pdf }
        if ext == "dmg" || ext == "iso" || contentType?.conforms(to: .diskImage) == true {
            return .diskImage
        }
        if ext == "xml" || contentType?.conforms(to: .xml) == true { return .xml }
        if ["csv", "tsv", "xls", "xlsx", "xlsm", "numbers", "ods"].contains(ext)
            || contentType?.conforms(to: .spreadsheet) == true
            || contentType?.conforms(to: .commaSeparatedText) == true
        {
            return .spreadsheet
        }
        if ["key", "ppt", "pptx", "odp"].contains(ext)
            || contentType?.conforms(to: .presentation) == true
        {
            return .presentation
        }
        if SmartCategorizer.codeLanguageByExtension[ext] != nil
            || contentType?.conforms(to: .sourceCode) == true
        {
            return .sourceCode
        }
        if ["doc", "docx", "rtf", "pages", "odt"].contains(ext) { return .document }
        if contentType?.conforms(to: .application) == true { return .application }
        if contentType?.conforms(to: .image) == true { return .image }
        if contentType?.conforms(to: .movie) == true || contentType?.conforms(to: .video) == true {
            return .movie
        }
        if contentType?.conforms(to: .audio) == true { return .audio }
        if contentType?.conforms(to: .archive) == true { return .archive }
        if contentType?.conforms(to: .plainText) == true || contentType?.conforms(to: .text) == true {
            return .text
        }
        return .other
    }

    private static func collectEntries(
        in directory: URL, rootURL: URL, depth: Int, maxDepth: Int,
        into results: inout [FolderFileSnapshot]
    ) {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(snapshotKeys), options: [])
        else { return }

        for child in children {
            guard let snap = snapshot(of: child, rootURL: rootURL, depth: depth) else { continue }
            results.append(snap)
            if snap.isDirectory, !snap.isPackage, depth < maxDepth {
                collectEntries(
                    in: child, rootURL: rootURL, depth: depth + 1, maxDepth: maxDepth, into: &results)
            }
        }
    }

    private static func collectFolders(
        in directory: URL, rootURL: URL, depth: Int, into nodes: inout [FolderNode]
    ) {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey],
            options: [])
        else { return }

        for child in children {
            guard let values = try? child.resourceValues(
                forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]),
                values.isSymbolicLink != true,
                values.isDirectory == true
            else { continue }

            let isPackage = values.isPackage ?? false
            let rel = relativePath(of: child, under: rootURL)
            if isPackage {
                nodes.append(
                    FolderNode(
                        url: child, relativePath: rel, name: child.lastPathComponent,
                        depth: depth, isPackage: true, directFiles: [], directSubfolderPaths: []))
                continue
            }

            var directFiles: [String] = []
            var directSubfolders: [String] = []
            var isUnreadable = false
            do {
                let subchildren = try FileManager.default.contentsOfDirectory(
                    at: child,
                    includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey],
                    options: [])
                for sub in subchildren {
                    let subValues = try? sub.resourceValues(
                        forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
                    if subValues?.isSymbolicLink == true {
                        directFiles.append(sub.lastPathComponent)
                    } else if subValues?.isDirectory == true, subValues?.isPackage != true {
                        directSubfolders.append(relativePath(of: sub, under: rootURL))
                    } else {
                        directFiles.append(sub.lastPathComponent)
                    }
                }
            } catch {
                isUnreadable = true
            }

            nodes.append(
                FolderNode(
                    url: child, relativePath: rel, name: child.lastPathComponent,
                    depth: depth, isPackage: false, directFiles: directFiles,
                    directSubfolderPaths: directSubfolders, isUnreadable: isUnreadable))
            if !isUnreadable {
                collectFolders(in: child, rootURL: rootURL, depth: depth + 1, into: &nodes)
            }
        }
    }

    /// Computes a bounded aggregate size and newest mtime so mid-copy directories stay deferred.
    static func directoryStabilitySignature(of directory: URL, fallbackModified: Date) -> (sizeBytes: Int64, modified: Date) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        guard let enumerator = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants], errorHandler: nil)
        else { return (0, fallbackModified) }

        var totalBytes: Int64 = 0
        var latest = fallbackModified
        var visited = 0
        while let item = enumerator.nextObject() as? URL {
            visited += 1
            if visited > 2_000 { break }
            if let values = try? item.resourceValues(forKeys: Set(keys)) {
                totalBytes &+= Int64(values.fileSize ?? 0)
                if let modified = values.contentModificationDate, modified > latest {
                    latest = modified
                }
            }
        }
        return (totalBytes, latest)
    }

    private static func extractPlainText(from url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxTextReadBytes), !data.isEmpty else {
            return nil
        }
        // Reject binary payloads containing NUL bytes so huge media/executables aren't decoded.
        if data.prefix(2_048).contains(0) { return nil }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        return text.map { String($0.prefix(maxExtractedCharacters)) }
    }

    private static func extractPDFText(from url: URL) -> String? {
        autoreleasepool {
            guard let doc = PDFDocument(url: url) else { return nil }
            let limit = min(doc.pageCount, maxPDFPages)
            var chunks: [String] = []
            var totalChars = 0
            for index in 0..<limit {
                guard let pageText = doc.page(at: index)?.string, !pageText.isEmpty else { continue }
                chunks.append(pageText)
                totalChars += pageText.count
                if totalChars >= maxExtractedCharacters { break }
            }
            let joined = chunks.joined(separator: "\n")
            return joined.isEmpty ? nil : String(joined.prefix(maxExtractedCharacters))
        }
    }

    private static func relativePath(of url: URL, under rootURL: URL) -> String {
        let rootPath = rootURL.standardizedFileURL.path
        let itemPath = url.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if itemPath.hasPrefix(prefix) {
            return String(itemPath.dropFirst(prefix.count))
        }
        return url.lastPathComponent
    }
}
