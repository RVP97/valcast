import Foundation
import ImageIO
import Synchronization

/// One link's preview; a row observes only its own, so another link's fetch never redraws it.
@MainActor
@Observable
final class LinkPreviewEntry {
    fileprivate(set) var record: LinkPreviewRecord?
    @ObservationIgnored private let iconPath: URL?
    @ObservationIgnored private let imagePath: URL

    fileprivate init(iconPath: URL?, imagePath: URL) {
        self.iconPath = iconPath
        self.imagePath = imagePath
    }

    var iconFile: URL? { record?.hasIcon == true ? iconPath : nil }
    var imageFile: URL? { record?.hasImage == true ? imagePath : nil }
}

/// Title, icon and image for copied links, fetched only once the user opts in (clipboard.md).
@MainActor
@Observable
final class LinkPreviewStore {
    private(set) var isEnabled = false

    let directory: URL
    @ObservationIgnored private var entries: [URL: LinkPreviewEntry] = [:]
    /// Links holding a record, oldest first, so memory stays capped.
    @ObservationIgnored private var order: [URL] = []
    @ObservationIgnored private var inFlight: [URL: Task<Void, Never>] = [:]
    @ObservationIgnored private var imageInFlight: [URL: Task<Void, Never>] = [:]
    @ObservationIgnored private var iconInFlight: [String: Task<Bool, Never>] = [:]
    /// Bumped by every disable and clear, so a fetch that started before one never lands after it.
    @ObservationIgnored private var generation = 0

    private static let memoryCap = 400

    init(directory: URL = AppPaths.caches().appendingPathComponent("LinkPreviews", isDirectory: true)) {
        self.directory = directory
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if enabled {
            let directory = directory
            Task.detached(priority: .utility) { Self.evict(in: directory, now: Date()) }
        } else {
            clear()
        }
    }

    /// Drops every preview, on disk too: a cleared history must not leave its links' pages behind.
    func clear() {
        generation &+= 1
        let pending = Array(inFlight.values) + Array(imageInFlight.values)
        let icons = Array(iconInFlight.values)
        for task in pending { task.cancel() }
        for task in icons { task.cancel() }
        inFlight = [:]
        imageInFlight = [:]
        iconInFlight = [:]
        for entry in entries.values { entry.record = nil }
        entries = [:]
        order = []
        let directory = directory
        // A cancelled fetch may still be mid-write; deleting first would let it recreate the folder.
        Task.detached(priority: .utility) {
            for task in pending { await task.value }
            for task in icons { _ = await task.value }
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// Looked up once per body; reading it observes this link alone, never the whole store.
    func entry(for url: URL) -> LinkPreviewEntry {
        if let entry = entries[url] { return entry }
        let entry = LinkPreviewEntry(
            iconPath: Self.iconFile(url, in: directory), imagePath: Self.file(url, "image", in: directory))
        entries[url] = entry
        return entry
    }

    /// Cheap when already known; a row calls it once it has been on screen for a beat.
    func request(_ url: URL) {
        guard isEnabled, inFlight[url] == nil else { return }
        if let record = entries[url]?.record, record.isFresh(now: Date()) { return }
        let generation = generation
        let directory = directory
        inFlight[url] = Task { [weak self] in
            let page = await Self.fetchPage(url, in: directory)
            guard let self, self.generation == generation else { return }
            let record: LinkPreviewRecord?
            switch page {
            case .cached(let cached):
                record = cached
            case .fetched(let metadata, let icons):
                let hasIcon = await self.siteIcon(for: url, candidates: icons)
                guard self.generation == generation else { return }
                record = Task.isCancelled ? nil : await Self.save(url, metadata, hasIcon, in: directory)
            case nil:
                record = nil
            }
            self.inFlight[url] = nil
            if let record { self.store(record) }
        }
    }

    /// The page's image is heavier than the rest, so only the preview pane asks for it.
    func requestImage(_ url: URL) {
        guard isEnabled, imageInFlight[url] == nil, let record = entries[url]?.record,
            record.hasImage == nil, let source = record.metadata?.imageURL
        else { return }
        let generation = generation
        let directory = directory
        imageInFlight[url] = Task { [weak self] in
            let updated = await Self.fetchImage(source, for: record, in: directory)
            guard let self, self.generation == generation else { return }
            self.imageInFlight[url] = nil
            // A fresher record may have replaced the one this started from.
            guard let updated, self.entries[url]?.record?.fetchedAt == record.fetchedAt else { return }
            self.store(updated)
        }
    }

    /// Two links on one site share one download: a second asker waits on the first.
    private func siteIcon(for url: URL, candidates: [URL]) async -> Bool {
        guard let key = LinkPreviewTarget.iconKey(for: url), let file = Self.iconFile(url, in: directory)
        else { return false }
        if let running = iconInFlight[key] { return await running.value }
        let generation = generation
        let directory = directory
        let task = Task { await Self.downloadIcon(candidates, to: file, in: directory) }
        iconInFlight[key] = task
        let landed = await task.value
        if self.generation == generation { iconInFlight[key] = nil }
        return landed
    }

    private func store(_ record: LinkPreviewRecord) {
        let entry = entry(for: record.url)
        if entry.record == nil { order.append(record.url) }
        entry.record = record
        guard order.count > Self.memoryCap else { return }
        let overflow = order.prefix(order.count - Self.memoryCap)
        for url in overflow {
            entries[url]?.record = nil
            entries[url] = nil
        }
        order.removeFirst(overflow.count)
    }

    // MARK: - Off the main actor

    private enum PageFetch: Sendable {
        case cached(LinkPreviewRecord)
        /// What the page said (nil when unsafe or unreadable) and where its site's icon may be.
        case fetched(LinkMetadata?, icons: [URL])
    }

    private nonisolated static func file(_ url: URL, _ suffix: String, in directory: URL) -> URL {
        directory.appendingPathComponent(LinkPreviewTarget.cacheKey(for: url) + "." + suffix)
    }

    private nonisolated static func iconFile(_ url: URL, in directory: URL) -> URL? {
        LinkPreviewTarget.iconKey(for: url).map { directory.appendingPathComponent($0 + ".icon") }
    }

    /// The site's icon counts only while as fresh as a record, so a changed favicon is seen in time.
    private nonisolated static func hasFreshIcon(_ file: URL?) -> Bool {
        guard let modified = try? file?.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate
        else { return false }
        let age = Date().timeIntervalSince(modified)
        return age >= 0 && age < LinkPreviewRecord.freshFor
    }

    /// The disk record when still fresh, else the page's head; nil only when cancelled.
    @concurrent
    private nonisolated static func fetchPage(_ url: URL, in directory: URL) async -> PageFetch? {
        let iconFile = iconFile(url, in: directory)
        if let data = try? Data(contentsOf: file(url, "json", in: directory)),
            let cached = try? JSONDecoder().decode(LinkPreviewRecord.self, from: data),
            cached.url == url, cached.isFresh(now: Date()),
            !cached.hasIcon || iconFile.map({ FileManager.default.fileExists(atPath: $0.path) }) == true
        {
            return .cached(cached)
        }
        let pageIsSafe = LinkPreviewTarget.pageIsSafeToFetch(url)
        // An unsafe page's origin is read only for its icon, so a cached one saves the request.
        let origin = hasFreshIcon(iconFile) ? nil : LinkPreviewTarget.origin(of: url)
        var metadata: LinkMetadata?
        if let page = pageIsSafe ? url : origin,
            let (data, response) = await body(of: page, limit: LinkMetadataParser.scanLimit, html: true)
        {
            let contentType = response.value(forHTTPHeaderField: "Content-Type")
            let html = LinkMetadataParser.decode(data, contentType: contentType)
            metadata = LinkMetadataParser.parse(html: html, baseURL: response.url ?? page)
        }
        guard !Task.isCancelled else { return nil }
        var icons: [URL] = []
        for candidate in [metadata?.iconURL, LinkPreviewTarget.origin(of: url)?.appending(path: "favicon.ico")] {
            if let candidate, !icons.contains(candidate) { icons.append(candidate) }
        }
        // A page that may hold a credential shows its site's icon and nothing it said.
        return .fetched(pageIsSafe ? metadata : nil, icons: icons)
    }

    @concurrent
    private nonisolated static func downloadIcon(
        _ candidates: [URL], to file: URL, in directory: URL
    ) async -> Bool {
        if hasFreshIcon(file) { return true }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for icon in candidates where !Task.isCancelled {
            if await download(icon, limit: iconLimit, to: file) { return true }
        }
        return false
    }

    @concurrent
    private nonisolated static func save(
        _ url: URL, _ metadata: LinkMetadata?, _ hasIcon: Bool, in directory: URL
    ) async -> LinkPreviewRecord {
        let record = LinkPreviewRecord(
            url: url, fetchedAt: Date(), metadata: metadata, hasIcon: hasIcon, hasImage: nil)
        // Offline looks like a dead page; only memory keeps that, so a relaunch asks again.
        if metadata != nil || hasIcon {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            write(record, to: file(url, "json", in: directory))
        }
        return record
    }

    @concurrent
    private nonisolated static func fetchImage(
        _ source: URL, for record: LinkPreviewRecord, in directory: URL
    ) async -> LinkPreviewRecord? {
        let landed = await download(source, limit: imageLimit, to: file(record.url, "image", in: directory))
        guard !Task.isCancelled else { return nil }
        var updated = record
        updated.hasImage = landed
        write(updated, to: file(record.url, "json", in: directory))
        return updated
    }

    private nonisolated static func write(_ record: LinkPreviewRecord, to file: URL) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        try? data.write(to: file, options: .atomic)
    }

    private nonisolated static let iconLimit = 256 * 1024
    private nonisolated static let imageLimit = 3 * 1024 * 1024

    /// Kept only when ImageIO can read it, so an HTML error page is never filed as an icon.
    private nonisolated static func download(_ url: URL, limit: Int, to destination: URL) async -> Bool {
        guard LinkPreviewTarget.isFetchable(url),
            let (data, _) = await body(of: url, limit: limit, html: false),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(source) > 0
        else { return false }
        return (try? data.write(to: destination, options: .atomic)) != nil
    }

    /// At most `limit` bytes; an image past it is refused, while a page is read up to its head.
    private nonisolated static func body(
        of url: URL, limit: Int, html: Bool
    ) async -> (Data, HTTPURLResponse)? {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(html ? "text/html,application/xhtml+xml" : "image/*", forHTTPHeaderField: "Accept")
        guard !Task.isCancelled, let host = url.host(percentEncoded: false), resolvesPublicly(host) else {
            return nil
        }
        return await BoundedFetch(limit: limit, html: html).run(session.dataTask(with: request))
    }

    /// A public name can still point at this network, so every address it resolves to is checked.
    nonisolated static func resolvesPublicly(_ host: String) -> Bool {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0, let list else { return false }
        defer { freeaddrinfo(list) }
        var found = false
        for node in sequence(first: list, next: { $0.pointee.ai_next }) {
            guard let address = node.pointee.ai_addr else { continue }
            let bytes: [UInt8]
            switch Int32(address.pointee.sa_family) {
            case AF_INET:
                bytes = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    withUnsafeBytes(of: $0.pointee.sin_addr) { Array($0) }
                }
            case AF_INET6:
                bytes = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                    withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) }
                }
            default:
                continue
            }
            guard LinkPreviewTarget.isPublicAddress(bytes) else { return false }
            found = true
        }
        return found
    }

    fileprivate nonisolated static func accepts(_ mimeType: String?, html: Bool) -> Bool {
        guard let mimeType = mimeType?.lowercased() else { return !html }
        if html { return mimeType == "text/html" || mimeType == "application/xhtml+xml" }
        return mimeType.hasPrefix("image/") || mimeType == "application/octet-stream"
    }

    /// A browser's, so a site serves the same head a person would see; nothing names this Mac.
    private nonisolated static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/26.0 Safari/605.1.15"

    /// Cacheless and cookieless, never `URLSession.shared`, so the folder here stays the only copy.
    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForResource = 12
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config)
    }()

    private nonisolated static func evict(in directory: URL, now: Date) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let names = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys)
        else { return }
        let files = names.compactMap { url -> LinkPreviewEviction.File? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return LinkPreviewEviction.File(
                name: url.lastPathComponent, modified: values.contentModificationDate ?? .distantPast,
                bytes: values.fileSize ?? 0)
        }
        let victims = LinkPreviewEviction.victims(files, now: now)
        for url in names where victims.contains(String(url.lastPathComponent.prefix { $0 != "." })) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

/// Every hop of a redirect passes the same test as the link itself, so none reaches an intranet.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = RedirectGuard()

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let url = request.url, LinkPreviewTarget.isFetchable(url),
            let host = url.host(percentEncoded: false), LinkPreviewStore.resolvesPublicly(host)
        else {
            return completionHandler(nil)
        }
        completionHandler(request)
    }
}

/// Collects a response in the chunks URLSession delivers, and stops the transfer at the cap.
private final class BoundedFetch: NSObject, URLSessionDataDelegate, Sendable {
    typealias Body = (Data, HTTPURLResponse)

    private struct State {
        var data = Data()
        var response: HTTPURLResponse?
        var continuation: CheckedContinuation<Body?, Never>?
    }

    private let limit: Int
    private let html: Bool
    private let state = Mutex(State())

    init(limit: Int, html: Bool) {
        self.limit = limit
        self.html = html
    }

    func run(_ task: URLSessionDataTask) async -> Body? {
        task.delegate = self
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                state.withLock { $0.continuation = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func finish(_ body: Body?) {
        let continuation = state.withLock { state in
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume(returning: body)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        RedirectGuard.shared.urlSession(
            session, task: task, willPerformHTTPRedirection: response, newRequest: request,
            completionHandler: completionHandler)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
            LinkPreviewStore.accepts(http.mimeType, html: html),
            html || http.expectedContentLength <= Int64(limit)
        else {
            completionHandler(.cancel)
            return finish(nil)
        }
        let expected = http.expectedContentLength > 0 ? Int(http.expectedContentLength) : 64 * 1024
        state.withLock {
            $0.response = http
            $0.data.reserveCapacity(min(limit, expected))
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var full = false
        let body: Body? = state.withLock { state in
            guard state.continuation != nil, let response = state.response else { return nil }
            state.data.append(data)
            full = state.data.count >= limit
            return full && html ? (Data(state.data.prefix(limit)), response) : nil
        }
        guard full else { return }
        dataTask.cancel()
        finish(body)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let body: Body? = state.withLock { state in
            guard error == nil, let response = state.response else { return nil }
            return (state.data, response)
        }
        finish(body)
    }
}
