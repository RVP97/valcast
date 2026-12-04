import Foundation

enum ShelfInstantActionID: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case airDrop
    case compressZip
    case copyToFolder
    case moveToFolder
    case resizeImages
    case convertToPNG
    case convertToJPEG
    case removeBackground
    case copyTextOCR
    case combineToPDF
    case copyToiCloudDrive
    case moveToTrash

    var id: String { rawValue }

    static let defaults: [Self] = [.airDrop, .compressZip, .copyToFolder, .resizeImages]

    var title: String {
        switch self {
        case .airDrop: return String(localized: "AirDrop")
        case .compressZip: return String(localized: "Compress to ZIP")
        case .copyToFolder: return String(localized: "Copy to Folder…")
        case .moveToFolder: return String(localized: "Move to Folder…")
        case .resizeImages: return String(localized: "Resize Images")
        case .convertToPNG: return String(localized: "Convert to PNG")
        case .convertToJPEG: return String(localized: "Convert to JPEG")
        case .removeBackground: return String(localized: "Remove Background")
        case .copyTextOCR: return String(localized: "Copy Text")
        case .combineToPDF: return String(localized: "Combine to PDF")
        case .copyToiCloudDrive: return String(localized: "Copy to iCloud Drive")
        case .moveToTrash: return String(localized: "Move to Trash")
        }
    }

    var shortTitle: String {
        switch self {
        case .airDrop: return String(localized: "AirDrop")
        case .compressZip: return String(localized: "ZIP")
        case .copyToFolder: return String(localized: "Copy To")
        case .moveToFolder: return String(localized: "Move To")
        case .resizeImages: return String(localized: "Resize")
        case .convertToPNG: return String(localized: "PNG")
        case .convertToJPEG: return String(localized: "JPEG")
        case .removeBackground: return String(localized: "No BG")
        case .copyTextOCR: return String(localized: "OCR")
        case .combineToPDF: return String(localized: "PDF")
        case .copyToiCloudDrive: return String(localized: "iCloud")
        case .moveToTrash: return String(localized: "Trash")
        }
    }

    var systemImage: String {
        switch self {
        case .airDrop: return "airplayaudio"
        case .compressZip: return "doc.zipper"
        case .copyToFolder: return "folder.badge.plus"
        case .moveToFolder: return "arrow.right.doc.on.clipboard"
        case .resizeImages: return "arrow.up.left.and.arrow.down.right"
        case .convertToPNG: return "photo"
        case .convertToJPEG: return "photo.on.rectangle"
        case .removeBackground: return "person.and.background.dotted"
        case .copyTextOCR: return "text.viewfinder"
        case .combineToPDF: return "doc.on.doc.fill"
        case .copyToiCloudDrive: return "icloud.and.arrow.up"
        case .moveToTrash: return "trash"
        }
    }

    var isDestructive: Bool {
        self == .moveToTrash
    }

    static func sanitize(_ raw: [String]) -> [Self] {
        var seen = Set<Self>()
        var result: [Self] = []
        for token in raw {
            guard let action = Self(rawValue: token), seen.insert(action).inserted else { continue }
            result.append(action)
        }
        return result
    }

    static func decode(from stored: [String]?) -> [Self] {
        guard let stored else { return defaults }
        return sanitize(stored)
    }
}

enum ShelfImageFormat: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case png
    case jpeg
    case heic
    case tiff

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        case .heic: return "HEIC"
        case .tiff: return "TIFF"
        }
    }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .tiff: return "tiff"
        }
    }

    var utiIdentifier: String {
        switch self {
        case .png: return "public.png"
        case .jpeg: return "public.jpeg"
        case .heic: return "public.heic"
        case .tiff: return "public.tiff"
        }
    }

    var compressionQuality: Double? {
        switch self {
        case .jpeg: return 0.88
        case .heic: return 0.85
        case .png, .tiff: return nil
        }
    }
}

enum ShelfImageResizePreset: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case width640
    case width1280
    case width1920
    case scale50
    case scale75

    var id: String { rawValue }

    var title: String {
        switch self {
        case .width640: return String(localized: "Small (640 px)")
        case .width1280: return String(localized: "Medium (1280 px)")
        case .width1920: return String(localized: "Large (1920 px)")
        case .scale50: return String(localized: "Half Size (50%)")
        case .scale75: return String(localized: "Three-Quarters (75%)")
        }
    }

    var filenameSuffix: String {
        switch self {
        case .width640: return "640px"
        case .width1280: return "1280px"
        case .width1920: return "1920px"
        case .scale50: return "50pct"
        case .scale75: return "75pct"
        }
    }

    func targetSize(fromWidth width: Int, height: Int) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (max(width, 1), max(height, 1)) }
        switch self {
        case .width640:
            return Self.fitLongestEdge(width: width, height: height, maxEdge: 640)
        case .width1280:
            return Self.fitLongestEdge(width: width, height: height, maxEdge: 1280)
        case .width1920:
            return Self.fitLongestEdge(width: width, height: height, maxEdge: 1920)
        case .scale50:
            return (max(1, Int((Double(width) * 0.5).rounded())), max(1, Int((Double(height) * 0.5).rounded())))
        case .scale75:
            return (max(1, Int((Double(width) * 0.75).rounded())), max(1, Int((Double(height) * 0.75).rounded())))
        }
    }

    static func customTargetSize(
        fromWidth width: Int,
        height: Int,
        requestedWidth: Int?,
        requestedHeight: Int?,
        preserveAspectRatio: Bool = true
    ) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else {
            return (max(requestedWidth ?? 1, 1), max(requestedHeight ?? 1, 1))
        }
        let aspect = Double(width) / Double(height)
        switch (requestedWidth, requestedHeight) {
        case let (w?, h?) where w > 0 && h > 0:
            if !preserveAspectRatio { return (w, h) }
            let scale = min(Double(w) / Double(width), Double(h) / Double(height))
            return (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
        case let (w?, nil) where w > 0:
            return (w, max(1, Int((Double(w) / aspect).rounded())))
        case let (nil, h?) where h > 0:
            return (max(1, Int((Double(h) * aspect).rounded())), h)
        default:
            return (width, height)
        }
    }

    private static func fitLongestEdge(
        width: Int, height: Int, maxEdge: Int
    ) -> (width: Int, height: Int) {
        let longest = max(width, height)
        guard longest > maxEdge else { return (width, height) }
        let scale = Double(maxEdge) / Double(longest)
        return (
            max(1, Int((Double(width) * scale).rounded())),
            max(1, Int((Double(height) * scale).rounded()))
        )
    }
}
