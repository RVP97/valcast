import Foundation

enum ShelfItemKind: String, Codable, Equatable, Sendable {
    case file
    case folder
    case image
    case text
    case richText
    case url
}

struct ShelfItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var kind: ShelfItemKind
    var title: String
    var url: URL?
    var bookmarkData: Data?
    var textContent: String?
    /// True for files Tinycast wrote to its staging folder, so cleanup never touches user originals.
    var isManagedFile: Bool
    var fileSize: Int64?
    var addedAt: Date
    var wasDraggedOut: Bool

    init(
        id: UUID = UUID(),
        kind: ShelfItemKind,
        title: String,
        url: URL? = nil,
        bookmarkData: Data? = nil,
        textContent: String? = nil,
        isManagedFile: Bool = false,
        fileSize: Int64? = nil,
        addedAt: Date = Date(),
        wasDraggedOut: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.url = url
        self.bookmarkData = bookmarkData
        self.textContent = textContent
        self.isManagedFile = isManagedFile
        self.fileSize = fileSize
        self.addedAt = addedAt
        self.wasDraggedOut = wasDraggedOut
    }

    var fileExtension: String {
        url?.isFileURL == true ? url!.pathExtension.lowercased() : ""
    }

    var isFileBacked: Bool {
        url?.isFileURL == true
    }

    var isImageFile: Bool {
        guard isFileBacked else { return false }
        return Self.imageExtensions.contains(fileExtension) || kind == .image
    }

    var isPDFFile: Bool {
        isFileBacked && fileExtension == "pdf"
    }

    var isArchiveFile: Bool {
        guard isFileBacked else { return false }
        let name = url?.lastPathComponent.lowercased() ?? ""
        return Self.archiveExtensions.contains(fileExtension)
            || name.hasSuffix(".tar.gz")
            || name.hasSuffix(".tar.bz2")
            || name.hasSuffix(".tar.xz")
    }

    var isTextBased: Bool {
        kind == .text || kind == .richText
    }

    var canQuickLook: Bool {
        isFileBacked
    }

    var canOCR: Bool {
        isImageFile || isPDFFile
    }

    var canRemoveBackground: Bool {
        isImageFile
    }

    var canCombineToPDF: Bool {
        isImageFile || isPDFFile
    }

    var symbolName: String {
        switch kind {
        case .folder: return "folder.fill"
        case .image: return "photo.fill"
        case .text: return "doc.plaintext.fill"
        case .richText: return "doc.richtext.fill"
        case .url: return "link"
        case .file:
            if isPDFFile { return "doc.text.fill" }
            if isArchiveFile { return "doc.zipper" }
            if isImageFile { return "photo.fill" }
            return "doc.fill"
        }
    }

    var subtitle: String {
        switch kind {
        case .url:
            if let host = url?.host(), !host.isEmpty { return host }
            return url?.absoluteString ?? String(localized: "Link")
        case .text:
            return String(localized: "Text")
        case .richText:
            return String(localized: "Rich Text")
        case .folder:
            return String(localized: "Folder")
        case .image, .file:
            if let fileSize, fileSize >= 0 {
                return ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
            }
            return fileExtension.isEmpty ? String(localized: "File") : fileExtension.uppercased()
        }
    }

    static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "webp", "gif", "bmp", "jp2"
    ]

    static let archiveExtensions: Set<String> = [
        "zip", "tar", "tgz", "gz", "bz2", "xz", "tbz2", "txz"
    ]
}
