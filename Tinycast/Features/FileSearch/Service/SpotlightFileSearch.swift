import CoreServices
import Foundation
import UniformTypeIdentifiers

/// Queries macOS Spotlight (`MDQuery`) for file-content matches to supplement `FileIndex`'s filename search.
enum SpotlightFileSearch {
    static let minimumQueryLength = 3
    static let maxResults = 50

    private static let excludedPathFragments = [
        "/Library/Caches/",
        "/Library/Logs/",
        "/node_modules/",
        "/.git/",
        "/.Trash/",
        "/System/Volumes/Preboot/",
        "/System/Volumes/VM/",
        "/private/var/"
    ]

    static func search(
        _ rawQuery: String,
        filter: FileSearchFilter,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [FileSearchResult] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= minimumQueryLength,
              !query.hasPrefix("/"),
              !query.hasPrefix("~"),
              !query.lowercased().hasPrefix("file:")
        else { return [] }

        let escaped = query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let predicate = "kMDItemTextContent == \"*\(escaped)*\"cd"

        guard let mdQuery = MDQueryCreate(kCFAllocatorDefault, predicate as CFString, nil, nil) else {
            return []
        }
        MDQuerySetSearchScope(mdQuery, [kMDQueryScopeComputer] as CFArray, 0)
        MDQuerySetMaxCount(mdQuery, maxResults)

        guard MDQueryExecute(mdQuery, CFOptionFlags(kMDQuerySynchronous.rawValue)) else {
            return []
        }

        let count = MDQueryGetResultCount(mdQuery)
        var results: [FileSearchResult] = []
        results.reserveCapacity(min(count, maxResults))

        for index in 0..<count {
            if Task.isCancelled { break }
            guard let rawPtr = MDQueryGetResultAtIndex(mdQuery, index) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(rawPtr).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { continue }
            if excludedPathFragments.contains(where: { path.contains($0) }) { continue }

            let url = URL(fileURLWithPath: path)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            let isDirectory = isDir.boolValue

            if filter != .all {
                let contentType = FileSearchFilter.contentType(
                    extension: url.pathExtension, isDirectory: isDirectory)
                guard filter.accepts(contentType: contentType, isDirectory: isDirectory) else { continue }
            }

            results.append(FileSearchResult(url: url, isDirectory: isDirectory, homeDirectory: homeDirectory))
        }

        return results
    }
}
