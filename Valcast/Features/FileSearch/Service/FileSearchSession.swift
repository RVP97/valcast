import Foundation

@MainActor
@Observable
final class FileSearchSession {
    typealias SearchOperation = @Sendable (String, FileSearchFilter) async -> [FileSearchResult]
    typealias ScopedSearchOperation = @Sendable (String, FileSearchFilter, URL?) async -> [FileSearchResult]
    typealias SpotlightOperation = @Sendable (String, FileSearchFilter, URL?) async -> [FileSearchResult]

    enum State: Equatable {
        case idle
        case searching
        case ready
    }

    private(set) var results: [FileSearchResult] = []
    private(set) var state: State = .idle
    private(set) var isSearchingContent = false
    /// The published search: the filter and folder scope belong to it, so changing either re-runs it.
    private var request: Request?
    private var revision = 0
    @ObservationIgnored private var pending: (request: Request, revision: Int)?
    @ObservationIgnored private var workerTask: Task<Void, Never>?
    @ObservationIgnored private var spotlightTask: Task<Void, Never>?
    @ObservationIgnored private let searchOperation: ScopedSearchOperation
    @ObservationIgnored private let spotlightOperation: SpotlightOperation?
    /// Kept across closes, so the blank screen opens on its rows instead of on nothing.
    @ObservationIgnored private var recent: [FileSearchResult]?
    @ObservationIgnored private var recentStamp = 0

    private static let spotlightDebounce: Duration = .milliseconds(110)

    private struct Request: Equatable {
        static let recent = Request(query: "", filter: .all, scopedFolder: nil)

        let query: String
        let filter: FileSearchFilter
        let scopedFolder: URL?
    }

    /// Two-phase search: local `FileIndex` answers in milliseconds; Spotlight content search merges asynchronously.
    init(index: FileIndex, includesHiddenFiles: @escaping @Sendable () -> Bool = { false }) {
        searchOperation = { query, filter, scopedFolder in
            await Task.detached(priority: .userInitiated) {
                let hidden = includesHiddenFiles()
                if let scopedFolder {
                    let direct = SpotlightFileSearch.listFolder(
                        scopedFolder, query: query, filter: filter, includesHiddenFiles: hidden)
                    guard let prepared = FileSearchQuery.prepare(query), !prepared.terms.isEmpty else {
                        return direct
                    }
                    let prefix = scopedFolder.path.hasSuffix("/")
                        ? scopedFolder.path : scopedFolder.path + "/"
                    let nested = index.search(prepared, filter: filter).filter {
                        $0.id.hasPrefix(prefix)
                    }
                    return Self.merge(primary: direct, secondary: nested)
                }
                guard let prepared = FileSearchQuery.prepare(query) else {
                    return index.recent(filter: filter)
                }
                return index.search(prepared, filter: filter)
            }.value
        }
        // Awaited in place, not detached, so cancelling `spotlightTask` stops the query in mds.
        spotlightOperation = { query, filter, scopedFolder in
            await SpotlightFileSearch.search(
                query,
                filter: filter,
                scopedFolder: scopedFolder,
                includesHiddenFiles: includesHiddenFiles())
        }
    }

    init(searchOperation: @escaping SearchOperation) {
        self.searchOperation = { query, filter, _ in await searchOperation(query, filter) }
        self.spotlightOperation = nil
    }

    /// An empty query is a request too: the blank screen lists what changed recently (or the scoped folder's contents).
    func search(_ rawQuery: String, filter: FileSearchFilter = .all, scopedFolder: URL? = nil) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = Request(query: query, filter: filter, scopedFolder: scopedFolder)
        guard request != self.request else { return }
        enqueue(request)
        guard request == .recent, let recent else { return }
        results = recent
        state = .ready
    }

    /// Re-runs the published request; Recent's kept rows follow even behind a typed query.
    func refresh() {
        if let request { enqueue(request) }
        if request != .recent { refreshRecent() }
    }

    /// Only the kept rows move, so a list on screen never shifts under the pointer.
    func refreshRecent() {
        Task { [weak self] in await self?.run(.recent) }
    }

    /// Idle already means no results and nothing that can publish, so it notifies no observer.
    func cancel() {
        guard request != nil else { return }
        revision &+= 1
        pending = nil
        request = nil
        spotlightTask?.cancel()
        spotlightTask = nil
        isSearchingContent = false
        results = []
        state = .idle
    }

    /// A trashed row names a file that is gone, so it leaves the published results with it.
    func remove(_ result: FileSearchResult) {
        results.removeAll { $0.id == result.id }
        recent?.removeAll { $0.id == result.id }
    }

    private func enqueue(_ request: Request) {
        revision &+= 1
        self.request = request
        state = .searching
        spotlightTask?.cancel()
        spotlightTask = nil
        isSearchingContent = false
        pending = (request, revision)
        guard workerTask == nil else { return }
        workerTask = Task { [weak self] in
            await self?.runWorker()
        }
    }

    private func runWorker() async {
        while let next = pending {
            pending = nil
            let found = await run(next.request)
            guard revision == next.revision, request == next.request else { continue }
            if results != found { results = found }
            state = .ready
            scheduleSpotlight(for: next.request, revision: next.revision, baseResults: found)
        }
        workerTask = nil
    }

    private func scheduleSpotlight(
        for request: Request, revision expectedRevision: Int, baseResults: [FileSearchResult]
    ) {
        guard let spotlightOperation,
              request.query.count >= SpotlightFileSearch.minimumQueryLength,
              !request.query.hasPrefix("/"),
              !request.query.hasPrefix("~"),
              !request.query.lowercased().hasPrefix("file:")
        else { return }

        spotlightTask?.cancel()
        isSearchingContent = true
        spotlightTask = Task { [weak self] in
            try? await Task.sleep(for: Self.spotlightDebounce)
            guard !Task.isCancelled else { return }
            let extra = await spotlightOperation(request.query, request.filter, request.scopedFolder)
            guard !Task.isCancelled, let self else { return }
            guard self.revision == expectedRevision, self.request == request else { return }
            self.isSearchingContent = false
            guard !extra.isEmpty else { return }
            let merged = Self.merge(primary: baseResults, secondary: extra)
            if self.results != merged {
                self.results = merged
            }
        }
    }

    /// Keeps filename matches ahead of content matches, deduplicating by path.
    private nonisolated static func merge(
        primary: [FileSearchResult], secondary: [FileSearchResult]
    ) -> [FileSearchResult] {
        var seen = Set(primary.map(\.id))
        var nameExtra: [FileSearchResult] = []
        var contentExtra: [FileSearchResult] = []
        for item in secondary where seen.insert(item.id).inserted {
            if item.matchKind == .name {
                nameExtra.append(item)
            } else {
                contentExtra.append(item)
            }
        }
        var merged = primary
        merged.append(contentsOf: nameExtra)
        merged.append(contentsOf: contentExtra)
        if merged.count > FileSearchQuery.resultLimit {
            merged.removeSubrange(FileSearchQuery.resultLimit...)
        }
        return merged
    }

    /// Recent's rows are kept whoever asked; stamped, so a late finisher never replaces newer rows.
    @discardableResult
    private func run(_ request: Request) async -> [FileSearchResult] {
        guard request == .recent else {
            return await searchOperation(request.query, request.filter, request.scopedFolder)
        }
        recentStamp &+= 1
        let stamp = recentStamp
        let found = await searchOperation(request.query, request.filter, nil)
        if stamp == recentStamp { recent = found }
        return found
    }
}
