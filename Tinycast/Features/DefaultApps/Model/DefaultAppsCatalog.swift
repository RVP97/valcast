import Foundation

/// Curated catalog of quick roles, file extensions, UTTypes, URL schemes and custom input parsers.
enum DefaultAppsCatalog {
    // MARK: - File Types

    static let fileTypes: [DefaultAppTarget] = [
        // Code
        fileType("swift", uti: "public.swift-source", title: String(localized: "Swift Source"), category: .code, keywords: ["code", "source"]),
        fileType("ts", uti: "public.typescript-source", title: String(localized: "TypeScript"), category: .code, keywords: ["code", "js", "script"]),
        fileType("tsx", uti: "public.tsx-source", title: String(localized: "TypeScript JSX"), category: .code, keywords: ["code", "react"]),
        fileType("js", uti: "com.netscape.javascript-source", title: String(localized: "JavaScript"), category: .code, keywords: ["code", "script"]),
        fileType("jsx", uti: "public.jsx-source", title: String(localized: "JavaScript JSX"), category: .code, keywords: ["code", "react"]),
        fileType("py", uti: "public.python-script", title: String(localized: "Python Script"), category: .code, keywords: ["code", "python"]),
        fileType("sh", uti: "public.shell-script", title: String(localized: "Shell Script"), category: .code, keywords: ["code", "bash", "zsh"]),
        fileType("css", uti: "public.css", title: String(localized: "CSS Stylesheet"), category: .code, keywords: ["code", "web", "style"]),
        fileType("html", uti: "public.html", title: String(localized: "HTML Document"), category: .code, keywords: ["code", "web", "browser", "htm"]),
        fileType("c", uti: "public.c-source", title: String(localized: "C Source"), category: .code, keywords: ["code"]),
        fileType("cpp", uti: "public.c-plus-plus-source", title: String(localized: "C++ Source"), category: .code, keywords: ["code"]),
        fileType("h", uti: "public.c-header", title: String(localized: "C Header"), category: .code, keywords: ["code"]),
        fileType("rs", uti: "public.rust-source", title: String(localized: "Rust Source"), category: .code, keywords: ["code", "rust"]),
        fileType("go", uti: "public.go-source", title: String(localized: "Go Source"), category: .code, keywords: ["code", "golang"]),
        fileType("rb", uti: "public.ruby-script", title: String(localized: "Ruby Script"), category: .code, keywords: ["code", "ruby"]),
        fileType("java", uti: "com.sun.java-source", title: String(localized: "Java Source"), category: .code, keywords: ["code"]),
        fileType("sql", uti: "public.sql", title: String(localized: "SQL Query"), category: .code, keywords: ["code", "database"]),

        // Data
        fileType("json", uti: "public.json", title: String(localized: "JSON Data"), category: .data, keywords: ["code", "config", "data"]),
        fileType("yaml", uti: "public.yaml", title: String(localized: "YAML Configuration"), category: .data, keywords: ["code", "yml", "config"]),
        fileType("toml", uti: "public.toml", title: String(localized: "TOML Configuration"), category: .data, keywords: ["code", "config"]),
        fileType("xml", uti: "public.xml", title: String(localized: "XML Document"), category: .data, keywords: ["code", "data"]),
        fileType("csv", uti: "public.comma-separated-values-text", title: String(localized: "CSV Spreadsheet"), category: .data, keywords: ["data", "table"]),
        fileType("plist", uti: "com.apple.property-list", title: String(localized: "Property List"), category: .data, keywords: ["data", "config", "apple"]),
        fileType("log", uti: "public.log", title: String(localized: "Log File"), category: .data, keywords: ["text", "debug"]),

        // Documents
        fileType("txt", uti: "public.plain-text", title: String(localized: "Plain Text"), category: .documents, keywords: ["text", "editor", "note"]),
        fileType("md", uti: "net.daringfireball.markdown", title: String(localized: "Markdown"), category: .documents, keywords: ["text", "editor", "markdown", "doc"]),
        fileType("pdf", uti: "com.adobe.pdf", title: String(localized: "PDF Document"), category: .documents, keywords: ["document", "reader", "viewer"]),
        fileType("rtf", uti: "public.rtf", title: String(localized: "Rich Text"), category: .documents, keywords: ["document", "text"]),
        fileType("docx", uti: "org.openxmlformats.wordprocessingml.document", title: String(localized: "Word Document"), category: .documents, keywords: ["document", "office"]),
        fileType("xlsx", uti: "org.openxmlformats.spreadsheetml.sheet", title: String(localized: "Excel Spreadsheet"), category: .documents, keywords: ["document", "spreadsheet"]),
        fileType("pptx", uti: "org.openxmlformats.presentationml.presentation", title: String(localized: "PowerPoint Presentation"), category: .documents, keywords: ["document", "slides"]),
        fileType("epub", uti: "org.idpf.epub-container", title: String(localized: "EPUB Book"), category: .documents, keywords: ["book", "ebook"]),

        // Images
        fileType("png", uti: "public.png", title: String(localized: "PNG Image"), category: .images, keywords: ["image", "picture", "photo"]),
        fileType("jpg", uti: "public.jpeg", title: String(localized: "JPEG Image"), category: .images, keywords: ["image", "jpeg", "photo"]),
        fileType("webp", uti: "org.webmproject.webp", title: String(localized: "WebP Image"), category: .images, keywords: ["image", "web"]),
        fileType("heic", uti: "public.heic", title: String(localized: "HEIC Image"), category: .images, keywords: ["image", "photo", "apple"]),
        fileType("gif", uti: "com.compuserve.gif", title: String(localized: "GIF Image"), category: .images, keywords: ["image", "animation"]),
        fileType("svg", uti: "public.svg-image", title: String(localized: "SVG Vector"), category: .images, keywords: ["image", "vector"]),
        fileType("tiff", uti: "public.tiff", title: String(localized: "TIFF Image"), category: .images, keywords: ["image", "photo"]),
        fileType("ico", uti: "com.microsoft.ico", title: String(localized: "ICO Icon"), category: .images, keywords: ["image", "icon"]),
        fileType("psd", uti: "com.adobe.photoshop-image", title: String(localized: "Photoshop Document"), category: .images, keywords: ["image", "design"]),

        // Video
        fileType("mp4", uti: "public.mpeg-4", title: String(localized: "MP4 Video"), category: .video, keywords: ["video", "movie", "media"]),
        fileType("mov", uti: "com.apple.quicktime-movie", title: String(localized: "QuickTime Movie"), category: .video, keywords: ["video", "movie", "apple"]),
        fileType("mkv", uti: "org.matroska.mkv", title: String(localized: "Matroska Video"), category: .video, keywords: ["video", "movie"]),
        fileType("webm", uti: "org.webmproject.webm", title: String(localized: "WebM Video"), category: .video, keywords: ["video", "web"]),
        fileType("avi", uti: "public.avi", title: String(localized: "AVI Video"), category: .video, keywords: ["video", "movie"]),
        fileType("m4v", uti: "com.apple.m4v-video", title: String(localized: "M4V Video"), category: .video, keywords: ["video", "movie"]),

        // Audio
        fileType("mp3", uti: "public.mp3", title: String(localized: "MP3 Audio"), category: .audio, keywords: ["audio", "music", "sound"]),
        fileType("m4a", uti: "public.mpeg-4-audio", title: String(localized: "M4A Audio"), category: .audio, keywords: ["audio", "music", "aac"]),
        fileType("flac", uti: "org.xiph.flac", title: String(localized: "FLAC Lossless Audio"), category: .audio, keywords: ["audio", "music", "lossless"]),
        fileType("wav", uti: "com.microsoft.waveform-audio", title: String(localized: "WAV Audio"), category: .audio, keywords: ["audio", "sound"]),
        fileType("ogg", uti: "org.xiph.ogg-vorbis", title: String(localized: "Ogg Audio"), category: .audio, keywords: ["audio", "music"]),
        fileType("aac", uti: "public.aac-audio", title: String(localized: "AAC Audio"), category: .audio, keywords: ["audio", "music"]),

        // Archives
        fileType("zip", uti: "public.zip-archive", title: String(localized: "ZIP Archive"), category: .archives, keywords: ["archive", "compress"]),
        fileType("tar", uti: "public.tar-archive", title: String(localized: "TAR Archive"), category: .archives, keywords: ["archive", "unix"]),
        fileType("gz", uti: "org.gnu.gnu-zip-archive", title: String(localized: "Gzip Archive"), category: .archives, keywords: ["archive", "gzip"]),
        fileType("7z", uti: "org.7-zip.7-zip-archive", title: String(localized: "7-Zip Archive"), category: .archives, keywords: ["archive", "compress"]),
        fileType("rar", uti: "com.rarlab.rar-archive", title: String(localized: "RAR Archive"), category: .archives, keywords: ["archive", "compress"]),
        fileType("bz2", uti: "public.bzip2-archive", title: String(localized: "Bzip2 Archive"), category: .archives, keywords: ["archive"]),
        fileType("xz", uti: "org.tukaani.xz-archive", title: String(localized: "XZ Archive"), category: .archives, keywords: ["archive"]),
        fileType("dmg", uti: "com.apple.disk-image-udif", title: String(localized: "Disk Image"), category: .archives, keywords: ["disk", "installer", "apple"])
    ]

    // MARK: - URL Schemes

    static let urlSchemes: [DefaultAppTarget] = [
        urlScheme("http", title: String(localized: "Web Links (HTTP)"), keywords: ["browser", "web", "internet"]),
        urlScheme("https", title: String(localized: "Secure Web Links (HTTPS)"), keywords: ["browser", "web", "internet"]),
        urlScheme("mailto", title: String(localized: "Email Links"), keywords: ["email", "mail"]),
        urlScheme("tel", title: String(localized: "Phone Numbers"), keywords: ["phone", "call"]),
        urlScheme("facetime", title: String(localized: "FaceTime Video Calls"), keywords: ["call", "video"]),
        urlScheme("ftp", title: String(localized: "FTP File Transfers"), keywords: ["file", "server"]),
        urlScheme("ssh", title: String(localized: "SSH Sessions"), keywords: ["terminal", "shell", "remote"]),
        urlScheme("sftp", title: String(localized: "SFTP File Transfers"), keywords: ["file", "ssh", "server"]),
        urlScheme("feed", title: String(localized: "RSS & Atom Feeds"), keywords: ["rss", "news", "reader"]),
        urlScheme("magnet", title: String(localized: "Magnet Links"), keywords: ["torrent", "download"]),
        urlScheme("itms", title: String(localized: "Apple Media Store Links"), keywords: ["itunes", "music", "store"]),
        urlScheme("slack", title: String(localized: "Slack Links"), keywords: ["chat", "messaging"]),
        urlScheme("zoommtg", title: String(localized: "Zoom Meetings"), keywords: ["meeting", "video", "call"]),
        urlScheme("vscode", title: String(localized: "VS Code Links"), keywords: ["editor", "code"]),
        urlScheme("cursor", title: String(localized: "Cursor Links"), keywords: ["editor", "code", "ai"]),
        urlScheme("obsidian", title: String(localized: "Obsidian Vault Links"), keywords: ["notes", "markdown"]),
        urlScheme("raycast", title: String(localized: "Raycast Links"), keywords: ["launcher", "deeplink"]),
        urlScheme("tinycast", title: String(localized: "Tinycast Links"), keywords: ["launcher", "deeplink", "valcast"]),
        urlScheme("git", title: String(localized: "Git Links"), keywords: ["code", "repository"]),
        urlScheme("vnc", title: String(localized: "Screen Sharing (VNC)"), keywords: ["remote", "screen"]),
        urlScheme("smb", title: String(localized: "SMB Network Shares"), keywords: ["network", "file", "server"])
    ]

    static let allTargets: [DefaultAppTarget] = fileTypes + urlSchemes

    static let targetsByID: [String: DefaultAppTarget] = Dictionary(
        uniqueKeysWithValues: allTargets.map { ($0.id, $0) })

    // MARK: - Quick Roles

    static let roles: [DefaultAppRole] = [
        DefaultAppRole(
            id: .webBrowser,
            title: String(localized: "Web Browser"),
            subtitle: String(localized: "http, https, and .html synchronized together"),
            sfSymbol: "globe",
            targets: lookup(["scheme:http", "scheme:https", "ext:html"]),
            searchKeywords: ["browser", "web", "http", "https", "html", "internet"]),
        DefaultAppRole(
            id: .emailClient,
            title: String(localized: "Email Client"),
            subtitle: String(localized: "mailto links"),
            sfSymbol: "envelope.fill",
            targets: lookup(["scheme:mailto"]),
            searchKeywords: ["email", "mail", "mailto"]),
        DefaultAppRole(
            id: .codeEditor,
            title: String(localized: "Code & Text Editor"),
            subtitle: String(localized: ".txt, .md, .json, .yaml, .toml, .xml, .swift, .ts, .js, .py, .sh, .css, .html"),
            sfSymbol: "chevron.left.forwardslash.chevron.right",
            targets: lookup([
                "ext:txt", "ext:md", "ext:json", "ext:yaml", "ext:toml", "ext:xml",
                "ext:swift", "ext:ts", "ext:js", "ext:py", "ext:sh", "ext:css", "ext:html"
            ]),
            searchKeywords: ["code", "editor", "text", "ide", "programming", "source"]),
        DefaultAppRole(
            id: .videoPlayer,
            title: String(localized: "Video Player"),
            subtitle: String(localized: ".mp4, .mov, .mkv, .webm, .avi"),
            sfSymbol: "film.fill",
            targets: lookup(["ext:mp4", "ext:mov", "ext:mkv", "ext:webm", "ext:avi"]),
            searchKeywords: ["video", "movie", "player", "media"]),
        DefaultAppRole(
            id: .audioPlayer,
            title: String(localized: "Audio Player"),
            subtitle: String(localized: ".mp3, .m4a, .flac, .wav, .ogg"),
            sfSymbol: "music.note",
            targets: lookup(["ext:mp3", "ext:m4a", "ext:flac", "ext:wav", "ext:ogg"]),
            searchKeywords: ["audio", "music", "player", "sound"]),
        DefaultAppRole(
            id: .imageViewer,
            title: String(localized: "Image Viewer"),
            subtitle: String(localized: ".png, .jpg, .webp, .heic, .gif, .svg"),
            sfSymbol: "photo.fill",
            targets: lookup(["ext:png", "ext:jpg", "ext:webp", "ext:heic", "ext:gif", "ext:svg"]),
            searchKeywords: ["image", "photo", "picture", "viewer"]),
        DefaultAppRole(
            id: .pdfViewer,
            title: String(localized: "PDF Viewer"),
            subtitle: String(localized: ".pdf documents"),
            sfSymbol: "doc.richtext.fill",
            targets: lookup(["ext:pdf"]),
            searchKeywords: ["pdf", "document", "reader"]),
        DefaultAppRole(
            id: .archiveUtility,
            title: String(localized: "Archive Utility"),
            subtitle: String(localized: ".zip, .tar, .gz, .7z, .rar"),
            sfSymbol: "doc.zipper",
            targets: lookup(["ext:zip", "ext:tar", "ext:gz", "ext:7z", "ext:rar"]),
            searchKeywords: ["archive", "zip", "unzip", "extract", "compress"]),
        DefaultAppRole(
            id: .terminalSSH,
            title: String(localized: "Terminal & SSH"),
            subtitle: String(localized: "ssh links"),
            sfSymbol: "terminal.fill",
            targets: lookup(["scheme:ssh"]),
            searchKeywords: ["terminal", "ssh", "shell", "console"])
    ]

    static var webBrowserRole: DefaultAppRole {
        roles.first { $0.id == .webBrowser }!
    }

    // MARK: - Normalization & Custom Target Parsing

    /// Returns a lowercase extension with leading dots stripped, or nil if invalid.
    static func normalizeExtension(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "." })
            .lowercased()
        guard !trimmed.isEmpty, trimmed.count <= 32 else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "+-_"))
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return trimmed
    }

    /// Returns a lowercase RFC 3986 URL scheme with trailing `:` or `://` stripped, or nil if invalid.
    static func normalizeURLScheme(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let colonIndex = trimmed.firstIndex(of: ":") {
            let suffix = trimmed[colonIndex...]
            guard suffix == ":" || suffix == "://" else { return nil }
            trimmed = String(trimmed[..<colonIndex])
        }
        guard let first = trimmed.unicodeScalars.first,
            CharacterSet.letters.contains(first),
            trimmed.count <= 64
        else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "+-."))
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return trimmed
    }

    /// Returns a valid reverse-DNS UTType identifier (e.g. `public.plain-text`), or nil.
    static func normalizeUTTypeIdentifier(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("."), !trimmed.hasPrefix("."), !trimmed.hasSuffix("."),
            trimmed.count <= 128
        else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return trimmed
    }

    /// Builds a valid probe URL string for `NSWorkspace.urlForApplication(toOpen:)`.
    static func probeURLString(forScheme scheme: String) -> String {
        switch scheme.lowercased() {
        case "mailto": "mailto:user@example.com"
        case "tel", "facetime", "facetime-audio": "\(scheme.lowercased()):+10000000000"
        default: "\(scheme.lowercased())://example"
        }
    }

    /// Parses a free-form query into a custom file extension, UTType, or URL scheme target.
    static func parseCustomTarget(from raw: String) -> DefaultAppTarget? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }

        // Explicit URL scheme syntax (`foo:` or `foo://`)
        if trimmed.hasSuffix(":") || trimmed.hasSuffix("://") {
            guard let scheme = normalizeURLScheme(trimmed) else { return nil }
            if let existing = targetsByID["scheme:\(scheme)"] { return existing }
            return customURLSchemeTarget(scheme)
        }

        // Explicit extension syntax (`.foo`)
        if trimmed.hasPrefix(".") {
            guard let ext = normalizeExtension(trimmed) else { return nil }
            if let existing = targetsByID["ext:\(ext)"] { return existing }
            return customExtensionTarget(ext)
        }

        // Dotted reverse-DNS identifier (`public.plain-text`, `com.adobe.pdf`)
        if let uti = normalizeUTTypeIdentifier(trimmed) {
            if let existing = fileTypes.first(where: { $0.utTypeIdentifier?.caseInsensitiveCompare(uti) == .orderedSame }) {
                return existing
            }
            return customUTTypeTarget(uti)
        }

        return nil
    }

    static func customExtensionTarget(_ ext: String) -> DefaultAppTarget {
        DefaultAppTarget(
            id: "ext:\(ext)",
            displayName: ".\(ext)",
            subtitle: String(localized: "Custom file extension"),
            kind: .contentType(identifier: "", fileExtension: ext),
            category: .data,
            searchKeywords: [ext, ".\(ext)"],
            isCustom: true)
    }

    static func customUTTypeTarget(_ identifier: String) -> DefaultAppTarget {
        DefaultAppTarget(
            id: "uti:\(identifier)",
            displayName: identifier,
            subtitle: String(localized: "Custom Uniform Type Identifier"),
            kind: .contentType(identifier: identifier, fileExtension: nil),
            category: .data,
            searchKeywords: [identifier],
            isCustom: true)
    }

    static func customURLSchemeTarget(_ scheme: String) -> DefaultAppTarget {
        DefaultAppTarget(
            id: "scheme:\(scheme)",
            displayName: "\(scheme)://",
            subtitle: String(localized: "Custom URL scheme"),
            kind: .urlScheme(scheme),
            category: .urlSchemes,
            searchKeywords: [scheme, "\(scheme):", "\(scheme)://"],
            isCustom: true)
    }

    // MARK: - Helpers

    private static func fileType(
        _ ext: String,
        uti: String,
        title: String,
        category: DefaultAppCategory,
        keywords: [String]
    ) -> DefaultAppTarget {
        DefaultAppTarget(
            id: "ext:\(ext)",
            displayName: ".\(ext)",
            subtitle: title,
            kind: .contentType(identifier: uti, fileExtension: ext),
            category: category,
            searchKeywords: [ext, ".\(ext)", uti, title] + keywords)
    }

    private static func urlScheme(
        _ scheme: String,
        title: String,
        keywords: [String]
    ) -> DefaultAppTarget {
        DefaultAppTarget(
            id: "scheme:\(scheme)",
            displayName: "\(scheme)://",
            subtitle: title,
            kind: .urlScheme(scheme),
            category: .urlSchemes,
            searchKeywords: [scheme, "\(scheme):", "\(scheme)://", title] + keywords)
    }

    private static func lookup(_ ids: [String]) -> [DefaultAppTarget] {
        ids.compactMap { targetsByID[$0] }
    }
}
