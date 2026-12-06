import CoreServices
import Foundation
import UniformTypeIdentifiers

/// Queries macOS Spotlight (`MDQuery`) for file-content and out-of-scope filename matches,
/// and lists immediate directory contents for folder-scoped browsing and previews.
enum SpotlightFileSearch {
    static let minimumQueryLength = 3
    static let maxResults = 60

    private static let excludedPathFragments = [
        "/Library/",
        "/node_modules/",
        "/.git/",
        "/.Trash/",
        "/System/",
        "/private/",
        "/usr/",
        "/var/",
        "/opt/"
    ]

    private static let excludedExtensions: Set<String> = [
        "hazeldb", "sqlite", "sqlite3", "db", "db-wal", "db-shm",
        "plist", "strings", "stringsdict", "nib", "car", "dylib", "o"
    ]

    /// Runs a multi-word Spotlight search (content + display name) sorted by most recent modification.
    /// Cancelling the caller stops the query; one that outlives `queryTimeout` returns what it gathered.
    static func search(
        _ rawQuery: String,
        filter: FileSearchFilter,
        scopedFolder: URL? = nil,
        includesHiddenFiles: Bool = false,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) async -> [FileSearchResult] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= minimumQueryLength,
              !query.hasPrefix("/"),
              !query.hasPrefix("~"),
              !query.lowercased().hasPrefix("file:")
        else { return [] }

        let tokens = query
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return [] }

        let escapedTokens = tokens.map { token in
            token
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "*", with: "\\*")
        }

        // Every word must appear in either the file's content or its display/file name.
        let contentClause = escapedTokens
            .map { "kMDItemTextContent == \"*\($0)*\"cd" }
            .joined(separator: " && ")
        let nameClause = escapedTokens
            .map { "(kMDItemFSName == \"*\($0)*\"cd || kMDItemDisplayName == \"*\($0)*\"cd)" }
            .joined(separator: " && ")
        let predicate = "(\(nameClause)) || (\(contentClause))"

        let sortingAttributes = [kMDItemFSContentChangeDate] as CFArray
        guard let mdQuery = MDQueryCreate(
            kCFAllocatorDefault, predicate as CFString, nil, sortingAttributes)
        else {
            return []
        }

        if let scopedFolder {
            MDQuerySetSearchScope(mdQuery, [scopedFolder.path as CFString] as CFArray, 0)
        } else {
            MDQuerySetSearchScope(mdQuery, [kMDQueryScopeComputer] as CFArray, 0)
        }
        MDQuerySetMaxCount(mdQuery, maxResults)

        let foldedTokens = tokens.map(FileSearchQuery.fold)
        let run = SpotlightQueryRun(query: mdQuery) { mdQuery in
            collect(
                mdQuery, foldedTokens: foldedTokens, filter: filter, scopedFolder: scopedFolder,
                includesHiddenFiles: includesHiddenFiles, homeDirectory: homeDirectory)
        }
        return await run.results(timeout: queryTimeout)
    }

    /// Past this, mds is stuck or the disk is huge; either way the palette has waited long enough.
    private static let queryTimeout: DispatchTimeInterval = .seconds(5)

    private static func collect(
        _ mdQuery: MDQuery,
        foldedTokens: [String],
        filter: FileSearchFilter,
        scopedFolder: URL?,
        includesHiddenFiles: Bool,
        homeDirectory: URL
    ) -> [FileSearchResult] {
        let count = MDQueryGetResultCount(mdQuery)
        var scored: [(result: FileSearchResult, modified: Date)] = []
        scored.reserveCapacity(min(count, maxResults))

        for index in 0..<count {
            guard let rawPtr = MDQueryGetResultAtIndex(mdQuery, index) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(rawPtr).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { continue }
            if scopedFolder == nil, excludedPathFragments.contains(where: { path.contains($0) }) {
                continue
            }

            let url = URL(fileURLWithPath: path)
            if !includesHiddenFiles, url.lastPathComponent.hasPrefix(".") { continue }
            if excludedExtensions.contains(url.pathExtension.lowercased()) { continue }

            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            let isDirectory = isDir.boolValue

            if filter != .all {
                let contentType = FileSearchFilter.contentType(
                    extension: url.pathExtension, isDirectory: isDirectory)
                guard filter.accepts(contentType: contentType, isDirectory: isDirectory) else { continue }
            }

            let foldedName = FileSearchQuery.fold(url.lastPathComponent)
            let isNameMatch = foldedTokens.allSatisfy { foldedName.contains($0) }
            // A sorting attribute comes back with the results, so this costs no call to mds.
            let modified =
                attribute(kMDItemFSContentChangeDate, of: mdQuery, at: index) as? Date ?? .distantPast
            let result = FileSearchResult(
                url: url,
                isDirectory: isDirectory,
                homeDirectory: homeDirectory,
                matchKind: isNameMatch ? .name : .content)
            scored.append((result, modified))
        }

        // Name matches first, then most recently modified.
        scored.sort { lhs, rhs in
            if lhs.result.matchKind != rhs.result.matchKind {
                return lhs.result.matchKind == .name
            }
            return lhs.modified > rhs.modified
        }
        return scored.map(\.result)
    }

    private static func attribute(_ name: CFString, of mdQuery: MDQuery, at index: CFIndex) -> Any? {
        guard let value = MDQueryGetAttributeValueOfResultAtIndex(mdQuery, name, index) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(value).takeUnretainedValue()
    }

    /// Lists immediate children of a folder (for Tab-into-folder browsing when query is empty,
    /// or filtered by query inside the folder).
    static func listFolder(
        _ folder: URL,
        query rawQuery: String,
        filter: FileSearchFilter,
        includesHiddenFiles: Bool = false,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [FileSearchResult] {
        let options: FileManager.DirectoryEnumerationOptions =
            includesHiddenFiles ? [] : [.skipsHiddenFiles]
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: options)
        else { return [] }

        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = query.split(whereSeparator: \.isWhitespace).map { FileSearchQuery.fold(String($0)) }

        var entries: [(result: FileSearchResult, modified: Date)] = []
        entries.reserveCapacity(urls.count)

        for url in urls {
            if Task.isCancelled { break }
            let values = try? url.resourceValues(forKeys: Set(keys))
            let isDirectory = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)

            if !tokens.isEmpty {
                let foldedName = FileSearchQuery.fold(url.lastPathComponent)
                guard tokens.allSatisfy({ foldedName.contains($0) }) else { continue }
            }

            if filter != .all {
                let contentType = FileSearchFilter.contentType(
                    extension: url.pathExtension, isDirectory: isDirectory)
                guard filter.accepts(contentType: contentType, isDirectory: isDirectory) else { continue }
            }

            let modified = values?.contentModificationDate ?? .distantPast
            let result = FileSearchResult(
                url: url, isDirectory: isDirectory, homeDirectory: homeDirectory, matchKind: .name)
            entries.append((result, modified))
        }

        // Most recently modified first, matching Raycast's File Search feel.
        entries.sort { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            return lhs.result.name.localizedStandardCompare(rhs.result.name) == .orderedAscending
        }
        return Array(entries.prefix(FileSearchQuery.resultLimit).map(\.result))
    }
}

/// An asynchronous `MDQuery`: no thread waits on mds, so a stuck one can't starve the Swift pool.
private final class SpotlightQueryRun: @unchecked Sendable {
    /// `MDQueryStop` waits on a sync hop onto `queue`, so stopping there would deadlock.
    private static let stopQueue = DispatchQueue(label: "com.rovapin.valcast.spotlight-stop", qos: .utility)

    /// One per run, so a slow collect never delays another run's cancellation.
    private let queue = DispatchQueue(label: "com.rovapin.valcast.spotlight-search", qos: .utility)
    private let query: MDQuery
    private let collect: (MDQuery) -> [FileSearchResult]
    // Why @unchecked: these two are read and written only on the serial `queue`.
    private var continuation: CheckedContinuation<[FileSearchResult], Never>?
    private var isFinished = false

    init(query: MDQuery, collect: @escaping (MDQuery) -> [FileSearchResult]) {
        self.query = query
        self.collect = collect
    }

    func results(timeout: DispatchTimeInterval) async -> [FileSearchResult] {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async { self.start(continuation, timeout: timeout) }
            }
        } onCancel: {
            queue.async { self.finish(collecting: false) }
        }
    }

    private func start(
        _ continuation: CheckedContinuation<[FileSearchResult], Never>, timeout: DispatchTimeInterval
    ) {
        guard !isFinished else { return continuation.resume(returning: []) }
        self.continuation = continuation
        MDQuerySetDispatchQueue(query, queue)
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetLocalCenter(), Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let run = Unmanaged<SpotlightQueryRun>.fromOpaque(observer).takeUnretainedValue()
                run.finish(collecting: true)
            },
            kMDQueryDidFinishNotification, Unmanaged.passUnretained(query).toOpaque(), .deliverImmediately)
        guard MDQueryExecute(query, 0) else { return finish(collecting: false) }
        queue.asyncAfter(deadline: .now() + timeout) { self.finish(collecting: true) }
    }

    private func finish(collecting: Bool) {
        guard !isFinished else { return }
        isFinished = true
        guard let continuation else { return }
        self.continuation = nil
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetLocalCenter(), Unmanaged.passUnretained(self).toOpaque())
        continuation.resume(returning: collecting ? collect(query) : [])
        Self.stopQueue.async { self.stop() }
    }

    private func stop() {
        MDQueryStop(query)
    }
}
