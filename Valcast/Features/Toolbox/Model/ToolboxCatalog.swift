import Foundation

enum ToolboxCategory: String, CaseIterable, Identifiable, Sendable {
    case devAndText
    case images
    case pdf
    case mac
    case media

    var id: String { rawValue }

    var title: String {
        switch self {
        case .devAndText: String(localized: "Dev & Text")
        case .images: String(localized: "Images")
        case .pdf: String(localized: "PDF Studio")
        case .mac: String(localized: "Mac Utilities")
        case .media: String(localized: "Media & Speech")
        }
    }

    var symbol: String {
        switch self {
        case .devAndText: "curlybraces"
        case .images: "photo.stack"
        case .pdf: "doc.richtext"
        case .mac: "macbook"
        case .media: "film.stack"
        }
    }
}

enum ToolboxTool: String, CaseIterable, Identifiable, Sendable {
    // Dev & Text
    case jsonFormatter
    case jwtDecoder
    case base64URL
    case hashGenerator
    case uuidPassword
    case timestampConverter
    case regexTester
    case textTransform
    case qrCode

    // Images
    case removeBackground
    case blurFaces
    case stripMetadata
    case imageConverter

    // PDF Studio
    case mergePDF
    case splitPDF
    case protectPDF

    // Mac Utilities
    case networkSpeedTest
    case batchRename
    case fixQuarantine
    case presentationMode

    // Media & Speech
    case videoTools
    case transcribeAudio

    var id: String { rawValue }

    var category: ToolboxCategory {
        switch self {
        case .jsonFormatter, .jwtDecoder, .base64URL, .hashGenerator, .uuidPassword,
            .timestampConverter, .regexTester, .textTransform, .qrCode:
            return .devAndText
        case .removeBackground, .blurFaces, .stripMetadata, .imageConverter:
            return .images
        case .mergePDF, .splitPDF, .protectPDF:
            return .pdf
        case .networkSpeedTest, .batchRename, .fixQuarantine, .presentationMode:
            return .mac
        case .videoTools, .transcribeAudio:
            return .media
        }
    }

    var title: String {
        switch self {
        case .jsonFormatter: String(localized: "JSON & CSV Formatter")
        case .jwtDecoder: String(localized: "JWT Decoder")
        case .base64URL: String(localized: "Base64 & URL")
        case .hashGenerator: String(localized: "Hash Generator")
        case .uuidPassword: String(localized: "UUID & Password")
        case .timestampConverter: String(localized: "Unix Timestamp")
        case .regexTester: String(localized: "Regex Tester")
        case .textTransform: String(localized: "Text & Link Cleaner")
        case .qrCode: String(localized: "QR & Wi-Fi Code")
        case .removeBackground: String(localized: "Remove Background")
        case .blurFaces: String(localized: "Auto-Blur Faces")
        case .stripMetadata: String(localized: "Strip EXIF Metadata")
        case .imageConverter: String(localized: "Convert & Resize Images")
        case .mergePDF: String(localized: "Merge PDFs & Images")
        case .splitPDF: String(localized: "Split & Extract PDF")
        case .protectPDF: String(localized: "PDF Lock, Export & OCR")
        case .networkSpeedTest: String(localized: "Network Speed Test")
        case .batchRename: String(localized: "Batch Rename Files")
        case .fixQuarantine: String(localized: "Fix “App Is Damaged”")
        case .presentationMode: String(localized: "Presentation & Display")
        case .videoTools: String(localized: "Video Trim, GIF & Audio")
        case .transcribeAudio: String(localized: "Transcribe Audio & Video")
        }
    }

    var subtitle: String {
        switch self {
        case .jsonFormatter: String(localized: "Format, minify, validate JSON or convert CSV")
        case .jwtDecoder: String(localized: "Inspect JWT headers, payloads, and expiry offline")
        case .base64URL: String(localized: "Encode and decode Base64 and percent-encoded URLs")
        case .hashGenerator: String(localized: "Compute MD5, SHA-1, SHA-256, and SHA-512 digests")
        case .uuidPassword: String(localized: "Generate UUIDs and cryptographically secure passwords")
        case .timestampConverter: String(localized: "Convert Unix epochs to ISO-8601 and local dates")
        case .regexTester: String(localized: "Test regular expressions with live matches and captures")
        case .textTransform: String(localized: "Convert casing, count words, and strip URL tracking params")
        case .qrCode: String(localized: "Generate crisp QR codes for links, text, and Wi-Fi")
        case .removeBackground: String(localized: "Lift subjects from photos offline using Vision")
        case .blurFaces: String(localized: "Detect faces automatically and pixelate or blur them")
        case .stripMetadata: String(localized: "Remove GPS, camera, and EXIF metadata before sharing")
        case .imageConverter: String(localized: "Batch convert HEIC, PNG, JPEG, and resize images")
        case .mergePDF: String(localized: "Combine multiple PDFs and images into one document")
        case .splitPDF: String(localized: "Extract page ranges or split every page into its own PDF")
        case .protectPDF: String(localized: "Lock/unlock PDFs, export pages to PNG, or run OCR")
        case .networkSpeedTest: String(localized: "Measure download, upload, and responsiveness natively")
        case .batchRename: String(localized: "Rename many files with find/replace, numbers, and case")
        case .fixQuarantine: String(localized: "Inspect app signatures and clear download quarantine")
        case .presentationMode: String(localized: "Hide desktop icons, stay awake, eject disks, test pixels")
        case .videoTools: String(localized: "Compress MP4, extract M4A audio, or export animated GIF")
        case .transcribeAudio: String(localized: "On-device speech-to-text with plain text and SRT export")
        }
    }

    var symbol: String {
        switch self {
        case .jsonFormatter: "curlybraces.square"
        case .jwtDecoder: "key.viewfinder"
        case .base64URL: "arrow.left.arrow.right.square"
        case .hashGenerator: "number.square"
        case .uuidPassword: "lock.shield"
        case .timestampConverter: "clock.arrow.2.circlepath"
        case .regexTester: "text.magnifyingglass"
        case .textTransform: "textformat.abc"
        case .qrCode: "qrcode"
        case .removeBackground: "person.crop.rectangle.badge.plus"
        case .blurFaces: "face.smiling.inverse"
        case .stripMetadata: "eye.slash"
        case .imageConverter: "photo.on.rectangle.angled"
        case .mergePDF: "doc.on.doc"
        case .splitPDF: "scissors"
        case .protectPDF: "lock.doc"
        case .networkSpeedTest: "speedometer"
        case .batchRename: "pencil.and.list.clipboard"
        case .fixQuarantine: "checkmark.shield"
        case .presentationMode: "play.display"
        case .videoTools: "film"
        case .transcribeAudio: "waveform.and.mic"
        }
    }

    static func tools(in category: ToolboxCategory) -> [ToolboxTool] {
        allCases.filter { $0.category == category }
    }
}
