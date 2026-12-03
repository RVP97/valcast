import Foundation

/// Expands Hazel-style `{token}` patterns for rename, subfolder sort, and notifications.
enum PatternTokenExpander {
    static let availableTokens: [(token: String, label: String)] = [
        ("{name}", String(localized: "Original Name")),
        ("{extension}", String(localized: "Extension")),
        ("{kind}", String(localized: "Kind")),
        ("{year}", String(localized: "Year")),
        ("{month}", String(localized: "Month")),
        ("{day}", String(localized: "Day")),
        ("{dateAdded:yyyy-MM-dd}", String(localized: "Date Added")),
        ("{dateCreated:yyyy-MM-dd}", String(localized: "Date Created")),
        ("{dateModified:yyyy-MM-dd}", String(localized: "Date Modified")),
        ("{parent}", String(localized: "Parent Folder")),
        ("{counter}", String(localized: "Counter")),
        ("{match:1}", String(localized: "Regex Group 1"))
    ]

    static func expand(
        pattern: String,
        file: FolderFileSnapshot,
        captures: [String] = [],
        counter: Int = 1,
        calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "en_US_POSIX")
    ) -> String {
        var output = ""
        var index = pattern.startIndex

        while index < pattern.endIndex {
            guard pattern[index] == "{" else {
                output.append(pattern[index])
                index = pattern.index(after: index)
                continue
            }
            guard let closeIndex = pattern[index...].firstIndex(of: "}") else {
                output.append(contentsOf: pattern[index...])
                break
            }
            let inner = String(pattern[pattern.index(after: index)..<closeIndex])
            if let replacement = resolveToken(
                inner, file: file, captures: captures, counter: counter,
                calendar: calendar, locale: locale)
            {
                output.append(replacement)
            } else {
                output.append(contentsOf: pattern[index...closeIndex])
            }
            index = pattern.index(after: closeIndex)
        }
        return output
    }

    static func expandFileName(
        pattern: String,
        file: FolderFileSnapshot,
        captures: [String] = [],
        counter: Int = 1,
        calendar: Calendar = .current
    ) -> String {
        let raw = expand(
            pattern: pattern, file: file, captures: captures, counter: counter, calendar: calendar)
        let sanitized = sanitizePathComponent(raw)
        guard !sanitized.isEmpty else { return file.fullName }
        // Preserve extension unless the pattern explicitly placed `{extension}` or already ends with it.
        if !pattern.contains("{extension}"), !pattern.contains("{ext}"), !file.fileExtension.isEmpty,
            !sanitized.lowercased().hasSuffix(".\(file.fileExtension.lowercased())")
        {
            return "\(sanitized).\(file.fileExtension)"
        }
        return sanitized
    }

    static func expandSubfolder(
        pattern: String,
        file: FolderFileSnapshot,
        captures: [String] = [],
        counter: Int = 1,
        calendar: Calendar = .current
    ) -> String {
        let raw = expand(
            pattern: pattern, file: file, captures: captures, counter: counter, calendar: calendar)
        return sanitizeRelativeSubpath(raw)
    }

    /// Strips path separators and traversal segments so a crafted token cannot escape a folder.
    static func sanitizePathComponent(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned == "." || cleaned == ".." { return "" }
        return cleaned
    }

    static func sanitizeRelativeSubpath(_ raw: String) -> String {
        raw.split(separator: "/")
            .map { sanitizePathComponent(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: "/")
    }

    private static func resolveToken(
        _ token: String,
        file: FolderFileSnapshot,
        captures: [String],
        counter: Int,
        calendar: Calendar,
        locale: Locale
    ) -> String? {
        let parts = token.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let key = parts[0].lowercased()
        let arg = parts.count > 1 ? String(parts[1]) : nil

        switch key {
        case "name":
            return file.name
        case "extension", "ext":
            return file.fileExtension
        case "fullname":
            return file.fullName
        case "kind":
            return file.kind.title
        case "parent":
            return file.parentFolderName
        case "year":
            let year = calendar.component(.year, from: file.dateAdded)
            return String(format: "%04d", year)
        case "month":
            let month = calendar.component(.month, from: file.dateAdded)
            return String(format: "%02d", month)
        case "day":
            let day = calendar.component(.day, from: file.dateAdded)
            return String(format: "%02d", day)
        case "dateadded", "date":
            return formatDate(file.dateAdded, format: arg ?? "yyyy-MM-dd", calendar: calendar, locale: locale)
        case "datecreated":
            return formatDate(file.dateCreated, format: arg ?? "yyyy-MM-dd", calendar: calendar, locale: locale)
        case "datemodified":
            return formatDate(file.dateModified, format: arg ?? "yyyy-MM-dd", calendar: calendar, locale: locale)
        case "counter":
            let width = arg.flatMap(Int.init) ?? 0
            return width > 1 ? String(format: "%0\(width)d", counter) : String(counter)
        case "match":
            guard let index = arg.flatMap(Int.init), index >= 1, index <= captures.count else {
                return ""
            }
            return captures[index - 1]
        default:
            return nil
        }
    }

    private static func formatDate(
        _ date: Date, format: String, calendar: Calendar, locale: Locale
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

enum ConflictResolution: Equatable, Sendable {
    case write(URL)
    case replace(URL)
    case skip
    case trashSourceAsDuplicate
}

/// Pure conflict decision for Move, Copy, Rename, Sort into Subfolder, and Auto-Categorize.
enum ConflictResolver {
    static func resolve(
        desiredURL: URL,
        existingNamesInDirectory: Set<String>,
        policy: ConflictPolicy,
        isIdentical: () -> Bool = { false }
    ) -> ConflictResolution {
        let lowerExisting = Set(existingNamesInDirectory.map { $0.lowercased() })
        let desiredName = desiredURL.lastPathComponent
        guard lowerExisting.contains(desiredName.lowercased()) else {
            return .write(desiredURL)
        }

        switch policy {
        case .skip:
            return .skip
        case .replace:
            return .replace(desiredURL)
        case .throwAwayIfIdentical:
            if isIdentical() { return .trashSourceAsDuplicate }
            return .write(nextAvailableURL(for: desiredURL, existingLowercased: lowerExisting))
        case .renameWithCounter:
            return .write(nextAvailableURL(for: desiredURL, existingLowercased: lowerExisting))
        }
    }

    static func nextAvailableURL(for desiredURL: URL, existingLowercased: Set<String>) -> URL {
        let directory = desiredURL.deletingLastPathComponent()
        let ext = desiredURL.pathExtension
        let stem = ext.isEmpty
            ? desiredURL.lastPathComponent
            : desiredURL.deletingPathExtension().lastPathComponent

        var counter = 2
        while counter < 10_000 {
            let candidateName = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            if !existingLowercased.contains(candidateName.lowercased()) {
                return directory.appending(path: candidateName)
            }
            counter += 1
        }
        let fallback = ext.isEmpty ? "\(stem)-\(UUID().uuidString)" : "\(stem)-\(UUID().uuidString).\(ext)"
        return directory.appending(path: fallback)
    }
}
