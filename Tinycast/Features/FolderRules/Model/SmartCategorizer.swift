import Foundation

/// Maps files into clean category folders without writing a rule per file extension.
enum SmartCategorizer {
    struct BuiltInCategory: Sendable {
        let folderName: String
        let extensions: Set<String>
        let kinds: Set<FolderFileKind>
    }

    static let builtInCategories: [BuiltInCategory] = [
        BuiltInCategory(folderName: "PDFs", extensions: ["pdf"], kinds: [.pdf]),
        BuiltInCategory(
            folderName: "Spreadsheets",
            extensions: ["csv", "tsv", "xls", "xlsx", "xlsm", "xlsb", "numbers", "ods"],
            kinds: [.spreadsheet]),
        BuiltInCategory(
            folderName: "Presentations",
            extensions: ["key", "ppt", "pptx", "pps", "ppsx", "odp"],
            kinds: [.presentation]),
        BuiltInCategory(
            folderName: "Documents",
            extensions: ["doc", "docx", "rtf", "rtfd", "pages", "odt", "txt", "md", "markdown", "epub"],
            kinds: [.document, .text]),
        BuiltInCategory(
            folderName: "Images",
            extensions: [
                "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "svg", "tif", "tiff",
                "bmp", "psd", "raw", "cr2", "nef", "dng", "ico", "avif", "icns"
            ],
            kinds: [.image]),
        BuiltInCategory(
            folderName: "Video",
            extensions: ["mp4", "mov", "mkv", "avi", "webm", "m4v", "wmv", "flv", "mpg", "mpeg"],
            kinds: [.movie]),
        BuiltInCategory(
            folderName: "Audio",
            extensions: ["mp3", "m4a", "wav", "flac", "aac", "ogg", "opus", "aif", "aiff", "wma"],
            kinds: [.audio]),
        BuiltInCategory(
            folderName: "Archives",
            extensions: ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "zst", "lz4"],
            kinds: [.archive]),
        BuiltInCategory(folderName: "Apps", extensions: ["app"], kinds: [.application])
    ]

    static let codeLanguageByExtension: [String: String] = [
        "py": "Python", "pyw": "Python", "ipynb": "Python",
        "js": "JavaScript", "mjs": "JavaScript", "cjs": "JavaScript", "jsx": "JavaScript",
        "ts": "TypeScript", "tsx": "TypeScript",
        "html": "HTML", "htm": "HTML",
        "css": "CSS", "scss": "CSS", "sass": "CSS", "less": "CSS",
        "sql": "SQL",
        "json": "JSON", "jsonc": "JSON", "jsonl": "JSON",
        "xml": "XML", "plist": "XML", "xsd": "XML", "xsl": "XML",
        "swift": "Swift",
        "rs": "Rust",
        "go": "Go",
        "c": "C", "h": "C", "cpp": "C++", "cc": "C++", "cxx": "C++", "hpp": "C++",
        "java": "Java", "kt": "Kotlin", "kts": "Kotlin",
        "rb": "Ruby",
        "php": "PHP",
        "sh": "Shell", "zsh": "Shell", "bash": "Shell", "fish": "Shell",
        "yml": "YAML", "yaml": "YAML",
        "toml": "TOML"
    ]

    static func categoryName(for file: FolderFileSnapshot, config: AutoCategorizeConfig) -> String? {
        if config.skipFolders, file.isDirectory, !file.isPackage {
            return nil
        }
        let ext = file.fileExtension.lowercased()
        if !ext.isEmpty, config.excludedExtensions.contains(where: { $0.lowercased() == ext }) {
            return nil
        }

        for mapping in config.customMappings where mapping.isEnabled {
            let trimmedFolder = mapping.folderName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedFolder.isEmpty else { continue }
            let extMatched = !ext.isEmpty
                && mapping.extensions.contains { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) == ext }
            let kindMatched = mapping.kinds.contains(file.kind)
            if extMatched || kindMatched {
                return trimmedFolder
            }
        }

        if let language = codeLanguageByExtension[ext] {
            return config.useCodeLanguageSubfolders ? "Code/\(language)" : "Code"
        }
        if file.kind == .sourceCode || file.kind == .xml {
            return "Code"
        }

        for category in builtInCategories {
            if (!ext.isEmpty && category.extensions.contains(ext)) || category.kinds.contains(file.kind) {
                return category.folderName
            }
        }
        return nil
    }

    static func resolveSubfolder(
        for file: FolderFileSnapshot,
        config: AutoCategorizeConfig,
        calendar: Calendar = .current
    ) -> String? {
        guard let base = categoryName(for: file, config: config) else { return nil }
        let sanitizedBase = PatternTokenExpander.sanitizeRelativeSubpath(base)
        guard !sanitizedBase.isEmpty else { return nil }
        guard config.groupByYearMonth else { return sanitizedBase }
        let components = calendar.dateComponents([.year, .month], from: file.dateAdded)
        guard let year = components.year, let month = components.month else { return sanitizedBase }
        return String(format: "%@/%04d/%02d", sanitizedBase, year, month)
    }

    /// Top-level folder names managed by SmartCategorizer, useful as an empty-folder keep list.
    static func rootCategoryNames(config: AutoCategorizeConfig) -> Set<String> {
        var names = Set(builtInCategories.map(\.folderName))
        names.insert("Code")
        for mapping in config.customMappings where mapping.isEnabled {
            let first = mapping.folderName
                .split(separator: "/")
                .first
                .map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let first, !first.isEmpty { names.insert(first) }
        }
        return names
    }
}
