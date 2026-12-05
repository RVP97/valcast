import Foundation

enum CodeLanguage: String, CaseIterable, Codable, Hashable, Sendable {
    case swift, typescript, javascript, tsx, jsx, python, rust, go
    case c, cpp, objc, java, kotlin, ruby, php, html, css, scss
    case sql, shell, dockerfile, makefile, ini, graphql, protobuf
    case zig, lua, dart, r, hcl, diff, log
    case json, yaml, toml, xml, markdown, plainText

    var displayName: String {
        switch self {
        case .swift: "Swift"
        case .typescript: "TypeScript"
        case .javascript: "JavaScript"
        case .tsx: "TSX"
        case .jsx: "JSX"
        case .python: "Python"
        case .rust: "Rust"
        case .go: "Go"
        case .c: "C"
        case .cpp: "C++"
        case .objc: "Objective-C"
        case .java: "Java"
        case .kotlin: "Kotlin"
        case .ruby: "Ruby"
        case .php: "PHP"
        case .html: "HTML"
        case .css: "CSS"
        case .scss: "SCSS"
        case .sql: "SQL"
        case .shell: "Shell"
        case .dockerfile: "Dockerfile"
        case .makefile: "Makefile"
        case .ini: "INI / Env"
        case .graphql: "GraphQL"
        case .protobuf: "Protobuf"
        case .zig: "Zig"
        case .lua: "Lua"
        case .dart: "Dart"
        case .r: "R"
        case .hcl: "Terraform / HCL"
        case .diff: "Diff / Patch"
        case .log: "Log"
        case .json: "JSON"
        case .yaml: "YAML"
        case .toml: "TOML"
        case .xml: "XML"
        case .markdown: "Markdown"
        case .plainText: "Plain Text"
        }
    }

    static func fromFenceTag(_ tag: String) -> Self {
        let key = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "swift": return .swift
        case "ts", "typescript": return .typescript
        case "js", "javascript", "mjs", "cjs": return .javascript
        case "tsx": return .tsx
        case "jsx": return .jsx
        case "py", "python", "python3": return .python
        case "rs", "rust": return .rust
        case "go", "golang": return .go
        case "c": return .c
        case "cpp", "c++", "cc", "cxx", "hpp": return .cpp
        case "objc", "objective-c", "objectivec", "m", "mm": return .objc
        case "java": return .java
        case "kt", "kts", "kotlin": return .kotlin
        case "rb", "ruby": return .ruby
        case "php": return .php
        case "html", "htm", "xhtml", "vue", "svelte": return .html
        case "css": return .css
        case "scss", "sass", "less": return .scss
        case "sql", "postgres", "postgresql", "mysql", "sqlite": return .sql
        case "sh", "bash", "zsh", "shell", "fish", "console": return .shell
        case "dockerfile", "docker": return .dockerfile
        case "makefile", "make", "mk": return .makefile
        case "ini", "env", "dotenv", "cfg", "conf", "properties": return .ini
        case "graphql", "gql": return .graphql
        case "proto", "protobuf": return .protobuf
        case "zig": return .zig
        case "lua": return .lua
        case "dart": return .dart
        case "r": return .r
        case "hcl", "tf", "terraform", "tfvars": return .hcl
        case "diff", "patch": return .diff
        case "log", "logs": return .log
        case "json", "jsonc", "json5": return .json
        case "yaml", "yml": return .yaml
        case "toml": return .toml
        case "xml", "plist", "svg": return .xml
        case "md", "mdx", "markdown": return .markdown
        default: return .plainText
        }
    }
}

enum StructuredDataFormat: String, Hashable, Sendable {
    case json, json5, yaml, toml, xml, plist

    var displayName: String {
        switch self {
        case .json: "JSON"
        case .json5: "JSON5"
        case .yaml: "YAML"
        case .toml: "TOML"
        case .xml: "XML"
        case .plist: "Property List"
        }
    }

    var codeLanguage: CodeLanguage {
        switch self {
        case .json, .json5: .json
        case .yaml: .yaml
        case .toml: .toml
        case .xml, .plist: .xml
        }
    }
}

enum DelimitedFormat: String, Hashable, Sendable {
    case csv, tsv

    var displayName: String {
        switch self {
        case .csv: "CSV"
        case .tsv: "TSV"
        }
    }

    var preferredDelimiter: Character? {
        switch self {
        case .csv: nil
        case .tsv: "\t"
        }
    }
}

enum ArchiveFormat: String, Hashable, Sendable {
    case zip, tar, tarGz, tarBz2, tarXz, sevenZip, jar, ipa, epub

    var displayName: String {
        switch self {
        case .zip: "ZIP Archive"
        case .tar: "TAR Archive"
        case .tarGz: "Gzip TAR"
        case .tarBz2: "Bzip2 TAR"
        case .tarXz: "XZ TAR"
        case .sevenZip: "7-Zip Archive"
        case .jar: "JAR Archive"
        case .ipa: "iOS App Archive"
        case .epub: "EPUB Book"
        }
    }

    var isZipContainer: Bool {
        switch self {
        case .zip, .jar, .ipa, .epub: true
        case .tar, .tarGz, .tarBz2, .tarXz, .sevenZip: false
        }
    }
}

enum DocumentFormat: String, Hashable, Sendable {
    case word, excel, powerPoint, pages, numbers, keynote, richText, openDocument

    var displayName: String {
        switch self {
        case .word: "Word Document"
        case .excel: "Excel Spreadsheet"
        case .powerPoint: "PowerPoint"
        case .pages: "Pages Document"
        case .numbers: "Numbers Spreadsheet"
        case .keynote: "Keynote Presentation"
        case .richText: "Rich Text"
        case .openDocument: "Document"
        }
    }

    var symbolName: String {
        switch self {
        case .word, .pages, .richText, .openDocument: "doc.richtext"
        case .excel, .numbers: "tablecells"
        case .powerPoint, .keynote: "play.rectangle"
        }
    }
}

/// Format classification driving which specialized renderer opens a file.
enum PreviewFileKind: Hashable, Sendable {
    case code(CodeLanguage)
    case markdown
    case structuredData(StructuredDataFormat)
    case delimitedTable(DelimitedFormat)
    case document(DocumentFormat)
    case archive(ArchiveFormat)
    case jupyterNotebook
    case image(isSVG: Bool, isAnimatedCandidate: Bool)
    case pdf
    case media(isVideo: Bool)
    case font
    case sqlite
    case hexBinary

    var formatBadge: String {
        switch self {
        case .code(let language): language.displayName
        case .markdown: "Markdown"
        case .structuredData(let format): format.displayName
        case .delimitedTable(let format): format.displayName
        case .document(let format): format.displayName
        case .archive(let format): format.displayName
        case .jupyterNotebook: "Jupyter Notebook"
        case .image(let isSVG, _): isSVG ? "SVG" : "Image"
        case .pdf: "PDF"
        case .media(let isVideo): isVideo ? "Video" : "Audio"
        case .font: "Font"
        case .sqlite: "SQLite"
        case .hexBinary: "Binary"
        }
    }

    var symbolName: String {
        switch self {
        case .code: "chevron.left.forwardslash.chevron.right"
        case .markdown: "doc.richtext"
        case .structuredData: "curlybraces"
        case .delimitedTable: "tablecells"
        case .document(let format): format.symbolName
        case .archive: "archivebox"
        case .jupyterNotebook: "book.pages"
        case .image: "photo"
        case .pdf: "doc.text.image"
        case .media(let isVideo): isVideo ? "film" : "waveform"
        case .font: "textformat"
        case .sqlite: "cylinder.split.1x2"
        case .hexBinary: "memorychip"
        }
    }

    static func classify(fileName: String, headerBytes: Data = Data()) -> Self {
        let lowerName = fileName.lowercased()
        if let compound = classifyCompoundName(lowerName) {
            return compound
        }
        let ext = (lowerName as NSString).pathExtension
        if let byExactName = classifyExactFileName(lowerName) {
            return byExactName
        }
        if !ext.isEmpty, let byExtension = classifyExtension(ext, headerBytes: headerBytes) {
            return byExtension
        }
        if let byMagic = classifyMagicBytes(headerBytes) {
            return byMagic
        }
        if let byShebang = classifyShebang(headerBytes) {
            return .code(byShebang)
        }
        if !headerBytes.isEmpty && isLikelyText(headerBytes) {
            return .code(.plainText)
        }
        return headerBytes.isEmpty ? .code(.plainText) : .hexBinary
    }

    private static func classifyCompoundName(_ lowerName: String) -> Self? {
        if lowerName.hasSuffix(".tar.gz") || lowerName.hasSuffix(".tgz") {
            return .archive(.tarGz)
        }
        if lowerName.hasSuffix(".tar.bz2") || lowerName.hasSuffix(".tbz2")
            || lowerName.hasSuffix(".tbz")
        {
            return .archive(.tarBz2)
        }
        if lowerName.hasSuffix(".tar.xz") || lowerName.hasSuffix(".txz") {
            return .archive(.tarXz)
        }
        if lowerName == "dockerfile" || lowerName.hasPrefix("dockerfile.") {
            return .code(.dockerfile)
        }
        if lowerName == ".env" || lowerName.hasPrefix(".env.") {
            return .code(.ini)
        }
        return nil
    }

    private static func classifyExactFileName(_ lowerName: String) -> Self? {
        switch lowerName {
        case "makefile", "gnumakefile", "cmakelists.txt", "justfile":
            return .code(.makefile)
        case "podfile", "gemfile", "rakefile", "fastfile", "vagrantfile", "brewfile":
            return .code(.ruby)
        case "package.resolved":
            return .structuredData(.json)
        case ".gitignore", ".dockerignore", ".editorconfig", ".npmrc", ".gitconfig", ".yarnrc":
            return .code(.ini)
        case ".zshrc", ".bashrc", ".bash_profile", ".zprofile", ".profile":
            return .code(.shell)
        case "cartfile", "pkgbuild":
            return .code(.shell)
        case "license", "readme", "changelog", "authors", "notice":
            return .code(.plainText)
        default:
            return nil
        }
    }

    private static func classifyExtension(_ ext: String, headerBytes: Data) -> Self? {
        switch ext {
        case "md", "mdx", "markdown", "mdown", "mkdn", "mkd", "rmd", "qmd":
            return .markdown
        case "ipynb":
            return .jupyterNotebook
        case "json", "geojson", "webmanifest", "xcstrings", "arb", "har":
            return .structuredData(.json)
        case "json5", "jsonc":
            return .structuredData(.json5)
        case "yaml", "yml":
            return .structuredData(.yaml)
        case "toml":
            return .structuredData(.toml)
        case "xml", "xhtml", "xsd", "xsl", "xslt", "csproj", "xaml", "entitlements", "storyboard",
            "xib", "xcscheme", "xcworkspacedata", "kml", "gpx", "rss", "atom":
            return .structuredData(.xml)
        case "plist":
            return .structuredData(.plist)
        case "csv":
            return .delimitedTable(.csv)
        case "tsv", "tab":
            return .delimitedTable(.tsv)
        case "docx", "doc", "docm", "dotx":
            return .document(.word)
        case "xlsx", "xls", "xlsm", "xlsb", "xltx":
            return .document(.excel)
        case "pptx", "ppt", "pptm", "potx":
            return .document(.powerPoint)
        case "pages":
            return .document(.pages)
        case "numbers":
            return .document(.numbers)
        case "key":
            return .document(.keynote)
        case "rtf", "rtfd":
            return .document(.richText)
        case "odt", "ods", "odp":
            return .document(.openDocument)
        case "zip", "whl", "apk", "xpi":
            return .archive(.zip)
        case "jar", "war", "ear":
            return .archive(.jar)
        case "ipa":
            return .archive(.ipa)
        case "epub":
            return .archive(.epub)
        case "tar":
            return .archive(.tar)
        case "bz2":
            return .archive(.tarBz2)
        case "xz":
            return .archive(.tarXz)
        case "7z":
            return .archive(.sevenZip)
        case "svg", "svgz":
            return .image(isSVG: true, isAnimatedCandidate: false)
        case "gif":
            return .image(isSVG: false, isAnimatedCandidate: true)
        case "png", "jpg", "jpeg", "heic", "heif", "webp", "tif", "tiff", "bmp", "ico", "icns",
            "psd", "raw", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "avif", "jxl":
            return .image(isSVG: false, isAnimatedCandidate: false)
        case "pdf":
            return .pdf
        case "mp4", "mov", "m4v", "webm", "mkv", "avi":
            return .media(isVideo: true)
        case "mp3", "m4a", "wav", "flac", "aac", "aiff", "aif", "caf", "ogg", "opus":
            return .media(isVideo: false)
        case "ttf", "otf", "ttc", "woff2", "dfont":
            return .font
        case "sqlite", "sqlite3", "db", "db3":
            if !headerBytes.isEmpty && !matchesPrefix(headerBytes, ascii: "SQLite format 3") {
                return isLikelyText(headerBytes) ? .code(.plainText) : .hexBinary
            }
            return .sqlite
        default:
            return classifyCodeExtension(ext).map { .code($0) }
        }
    }

    private static func classifyCodeExtension(_ ext: String) -> CodeLanguage? {
        switch ext {
        case "swift": .swift
        case "ts", "mts", "cts": .typescript
        case "js", "mjs", "cjs": .javascript
        case "tsx": .tsx
        case "jsx": .jsx
        case "py", "pyi", "pyw": .python
        case "rs": .rust
        case "go": .go
        case "c", "h": .c
        case "cc", "cpp", "cxx", "hpp", "hh", "hxx", "ipp": .cpp
        case "m", "mm": .objc
        case "java": .java
        case "kt", "kts": .kotlin
        case "rb", "gemspec", "rake": .ruby
        case "php", "phtml": .php
        case "html", "htm", "vue", "svelte", "astro": .html
        case "css": .css
        case "scss", "sass", "less": .scss
        case "sql": .sql
        case "sh", "bash", "zsh", "fish", "ksh", "command": .shell
        case "dockerfile": .dockerfile
        case "mk", "mak": .makefile
        case "ini", "env", "cfg", "conf", "cnf", "properties", "xcconfig", "pbxproj": .ini
        case "graphql", "gql": .graphql
        case "proto": .protobuf
        case "zig": .zig
        case "lua": .lua
        case "dart": .dart
        case "r", "rmd": .r
        case "tf", "tfvars", "hcl", "nomad": .hcl
        case "diff", "patch": .diff
        case "log", "out": .log
        case "txt", "text", "rst", "adoc", "tex", "bib", "srt", "vtt": .plainText
        default: nil
        }
    }

    static func classifyMagicBytes(_ data: Data) -> Self? {
        guard data.count >= 4 else { return nil }
        if matchesPrefix(data, ascii: "SQLite format 3\0") { return .sqlite }
        if matchesPrefix(data, ascii: "bplist00") { return .structuredData(.plist) }
        if matchesPrefix(data, ascii: "%PDF-") { return .pdf }
        if matchesPrefix(data, bytes: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return .image(isSVG: false, isAnimatedCandidate: false)
        }
        if matchesPrefix(data, bytes: [0xFF, 0xD8, 0xFF]) {
            return .image(isSVG: false, isAnimatedCandidate: false)
        }
        if matchesPrefix(data, ascii: "GIF87a") || matchesPrefix(data, ascii: "GIF89a") {
            return .image(isSVG: false, isAnimatedCandidate: true)
        }
        if matchesPrefix(data, ascii: "RIFF"), data.count >= 12 {
            let sub = data.subdata(in: 8..<12)
            if matchesPrefix(sub, ascii: "WEBP") {
                return .image(isSVG: false, isAnimatedCandidate: false)
            }
            if matchesPrefix(sub, ascii: "WAVE") {
                return .media(isVideo: false)
            }
        }
        if matchesPrefix(data, bytes: [0x49, 0x49, 0x2A, 0x00])
            || matchesPrefix(data, bytes: [0x4D, 0x4D, 0x00, 0x2A])
        {
            return .image(isSVG: false, isAnimatedCandidate: false)
        }
        if matchesPrefix(data, ascii: "8BPS") || matchesPrefix(data, ascii: "icns") {
            return .image(isSVG: false, isAnimatedCandidate: false)
        }
        if matchesPrefix(data, bytes: [0x50, 0x4B, 0x03, 0x04])
            || matchesPrefix(data, bytes: [0x50, 0x4B, 0x05, 0x06])
        {
            return .archive(.zip)
        }
        if matchesPrefix(data, bytes: [0x1F, 0x8B]) { return .archive(.tarGz) }
        if matchesPrefix(data, ascii: "BZh") { return .archive(.tarBz2) }
        if matchesPrefix(data, bytes: [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]) {
            return .archive(.tarXz)
        }
        if matchesPrefix(data, bytes: [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) {
            return .archive(.sevenZip)
        }
        if data.count >= 262, matchesPrefix(data.subdata(in: 257..<262), ascii: "ustar") {
            return .archive(.tar)
        }
        if matchesPrefix(data, bytes: [0x00, 0x01, 0x00, 0x00])
            || matchesPrefix(data, ascii: "OTTO")
            || matchesPrefix(data, ascii: "ttcf")
            || matchesPrefix(data, ascii: "wOF2")
        {
            return .font
        }
        if matchesPrefix(data, ascii: "fLaC") || matchesPrefix(data, ascii: "ID3") {
            return .media(isVideo: false)
        }
        if data.count >= 12, matchesPrefix(data.subdata(in: 4..<8), ascii: "ftyp") {
            let brand = String(data: data.subdata(in: 8..<12), encoding: .ascii) ?? ""
            if brand == "heic" || brand == "mif1" || brand == "avif" {
                return .image(isSVG: false, isAnimatedCandidate: false)
            }
            if brand == "M4A " {
                return .media(isVideo: false)
            }
            return .media(isVideo: true)
        }
        return nil
    }

    private static func classifyShebang(_ data: Data) -> CodeLanguage? {
        guard matchesPrefix(data, ascii: "#!"),
              let text = String(data: data.prefix(160), encoding: .utf8),
              let firstLine = text.split(whereSeparator: \.isNewline).first
        else { return nil }
        let line = firstLine.lowercased()
        if line.contains("python") { return .python }
        if line.contains("swift") { return .swift }
        if line.contains("node") || line.contains("deno") || line.contains("bun") { return .javascript }
        if line.contains("ruby") { return .ruby }
        if line.contains("php") { return .php }
        if line.contains("lua") { return .lua }
        if line.contains("bash") || line.contains("zsh") || line.contains("sh") { return .shell }
        return nil
    }

    static func isLikelyText(_ data: Data) -> Bool {
        let sample = data.prefix(4096)
        guard !sample.isEmpty else { return true }
        var controlCount = 0
        for byte in sample {
            if byte == 0 { return false }
            if byte < 0x09 || (byte > 0x0D && byte < 0x20 && byte != 0x1B) {
                controlCount += 1
            }
        }
        return Double(controlCount) / Double(sample.count) < 0.05
    }

    static func matchesPrefix(_ data: Data, ascii: String) -> Bool {
        matchesPrefix(data, bytes: Array(ascii.utf8))
    }

    static func matchesPrefix(_ data: Data, bytes: [UInt8]) -> Bool {
        guard data.count >= bytes.count else { return false }
        return data.prefix(bytes.count).elementsEqual(bytes)
    }
}
