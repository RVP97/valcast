import Foundation

enum FilePreviewViewMode: String, CaseIterable, Hashable, Sendable {
    case rendered
    case source
    case hex

    var title: String {
        switch self {
        case .rendered: String(localized: "Preview")
        case .source: String(localized: "Source")
        case .hex: String(localized: "Hex")
        }
    }
}

/// Transient observable state for the Universal File Preview window; fully emptied on close.
@MainActor
@Observable
final class FilePreviewSession {
    var urls: [URL] = []
    var currentIndex: Int = 0
    var document: FilePreviewDocument?
    var isLoading = false
    var errorMessage: String?

    var viewMode: FilePreviewViewMode = .rendered
    var showInspector = false
    var wordWrap = true
    var codeFontSize: FilePreviewCodeFontSize = .standard
    var imageBackdrop: FilePreviewBackdropStyle = .checkerboard

    var showFindBar = false
    var findQuery = ""

    var hexSlice: HexDumpSlice?
    var hexPage: Int = 0
    var isLoadingHex = false

    var selectedSQLiteTable: String?
    var sqliteTablePage: SQLiteTablePage?
    var isLoadingSQLitePage = false

    var computedSHA256: String?
    var isComputingSHA256 = false

    var currentURL: URL? {
        guard currentIndex >= 0, currentIndex < urls.count else { return nil }
        return urls[currentIndex]
    }

    var canStepPrevious: Bool { currentIndex > 0 }
    var canStepNext: Bool { currentIndex + 1 < urls.count }

    var availableViewModes: [FilePreviewViewMode] {
        guard let doc = document else { return [.rendered] }
        switch doc.payload {
        case .markdown, .structuredData, .delimitedTable, .jupyterNotebook:
            return [.rendered, .source, .hex]
        case .image(_, let isSVG, _):
            return isSVG ? [.rendered, .source, .hex] : [.rendered, .hex]
        case .code, .archive, .pdf, .media, .font, .sqlite:
            return [.rendered, .hex]
        case .quickLook:
            return doc.metadata.isDirectory ? [.rendered] : [.rendered, .hex]
        case .hexBinary, .directory:
            return [.rendered]
        }
    }

    func resetForNewFile() {
        document = nil
        errorMessage = nil
        viewMode = .rendered
        showFindBar = false
        findQuery = ""
        hexSlice = nil
        hexPage = 0
        isLoadingHex = false
        selectedSQLiteTable = nil
        sqliteTablePage = nil
        isLoadingSQLitePage = false
        computedSHA256 = nil
        isComputingSHA256 = false
    }

    func releaseAllMemory() {
        urls = []
        currentIndex = 0
        isLoading = false
        resetForNewFile()
    }
}
