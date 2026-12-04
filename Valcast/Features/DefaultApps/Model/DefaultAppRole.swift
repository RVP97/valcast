import Foundation

/// Curated 1-click roles that synchronize one or more related URL schemes and file types.
enum DefaultAppRoleID: String, CaseIterable, Identifiable, Sendable {
    case webBrowser
    case emailClient
    case codeEditor
    case videoPlayer
    case audioPlayer
    case imageViewer
    case pdfViewer
    case archiveUtility
    case terminalSSH

    var id: String { rawValue }
}

/// A high-level role (e.g. Web Browser, Code Editor) bundling related default-handler targets.
struct DefaultAppRole: Identifiable, Hashable, Sendable {
    let id: DefaultAppRoleID
    let title: String
    let subtitle: String
    let sfSymbol: String
    let targets: [DefaultAppTarget]
    let searchKeywords: [String]

    /// True when changing this role updates more than one type or scheme at once.
    var isBatch: Bool { targets.count > 1 }
}
