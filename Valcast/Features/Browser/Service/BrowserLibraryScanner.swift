import Foundation
import OSLog

private let logger = Logger(subsystem: "Valcast", category: "BrowserLibrary")

/// Reads the bookmarks and history browsers keep on disk, off the main actor.
enum BrowserLibraryScanner {
    struct Listing: Sendable {
        var items: [BrowserItem] = []
        var notices: [BrowserNotice] = []
    }

    private struct Source {
        let file: URL
        let profile: String?
    }

    @concurrent
    static func bookmarks(_ browsers: [BrowserApp], home: URL) async -> Listing {
        var listing = Listing()
        for browser in browsers where browser.readsBookmarks {
            guard !Task.isCancelled else { break }
            if browser == .safari {
                let file = home.appending(path: "Library/Safari/Bookmarks.plist")
                switch read(file) {
                case .some(.success(let data)): listing.items += BrowserBookmarkParser.safari(data)
                case .some(.failure): listing.notices.append(fullDiskAccess(for: browser))
                case nil: continue
                }
                continue
            }
            guard case .sources(let sources) = chromiumSources(browser, home: home, file: "Bookmarks")
            else {
                listing.notices.append(fullDiskAccess(for: browser))
                continue
            }
            for source in sources {
                guard case .success(let data)? = read(source.file) else { continue }
                listing.items += BrowserBookmarkParser.chromium(
                    data, browser: browser, profile: source.profile)
            }
        }
        listing.items = BrowserQuery.deduplicated(listing.items)
        return listing
    }

    @concurrent
    static func history(_ browsers: [BrowserApp], home: URL) async -> Listing {
        var listing = Listing()
        var lists: [[BrowserItem]] = []
        for browser in browsers where browser.readsHistory {
            guard !Task.isCancelled else { break }
            if browser == .safari {
                let file = home.appending(path: "Library/Safari/History.db")
                switch readHistory(file, schema: .safari, browser: browser, profile: nil) {
                case .some(.success(let items)): lists.append(items)
                case .some(.failure): listing.notices.append(fullDiskAccess(for: browser))
                case nil: continue
                }
                continue
            }
            guard case .sources(let sources) = chromiumSources(browser, home: home, file: "History")
            else {
                listing.notices.append(fullDiskAccess(for: browser))
                continue
            }
            for source in sources {
                guard
                    case .success(let items)? = readHistory(
                        source.file, schema: .chromium, browser: browser, profile: source.profile)
                else { continue }
                lists.append(items)
            }
        }
        listing.items = BrowserQuery.mergedHistory(lists)
        return listing
    }

    private nonisolated static func fullDiskAccess(for browser: BrowserApp) -> BrowserNotice {
        BrowserNotice(browser: browser, reason: .fullDiskAccessRequired)
    }

    /// Nil when the file isn't there, which only means the browser was never used.
    private nonisolated static func read(_ file: URL) -> Result<Data, CocoaError>? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        do {
            return .success(try Data(contentsOf: file))
        } catch let error as CocoaError {
            return .failure(error)
        } catch {
            return .failure(CocoaError(.fileReadUnknown))
        }
    }

    /// macOS can keep another app's data folder behind Full Disk Access, as it does Safari's.
    private enum Sources {
        case sources([Source])
        case blocked
    }

    private nonisolated static func chromiumSources(
        _ browser: BrowserApp, home: URL, file: String
    ) -> Sources {
        guard let dataPath = browser.chromiumDataPath else { return .sources([]) }
        let root = home.appending(path: dataPath, directoryHint: .isDirectory)
        let directories: [String]
        do {
            directories = try FileManager.default.contentsOfDirectory(atPath: root.path)
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            return .blocked
        } catch {
            return .sources([])
        }
        let localState = try? Data(contentsOf: root.appending(path: "Local State"))
        let profiles = ChromiumProfiles.profiles(directories: directories, localState: localState)
        return .sources(
            profiles.compactMap { profile in
                let url = root.appending(path: profile.directory).appending(path: file)
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                return Source(
                    file: url, profile: ChromiumProfiles.label(for: profile, among: profiles))
            })
    }

    /// The browser holds its database open and locked, so a private copy is what gets queried.
    private nonisolated static func readHistory(
        _ file: URL, schema: BrowserHistoryReader.Schema, browser: BrowserApp, profile: String?
    ) -> Result<[BrowserItem], CocoaError>? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "BrowserHistory-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let copy = folder.appending(path: file.lastPathComponent)
            try FileManager.default.copyItem(at: file, to: copy)
            // A journal or log left beside the copy lets SQLite settle a write caught mid-way.
            for suffix in ["-wal", "-journal"] {
                let companion = URL(fileURLWithPath: file.path + suffix)
                guard FileManager.default.fileExists(atPath: companion.path) else { continue }
                try? FileManager.default.copyItem(
                    at: companion, to: URL(fileURLWithPath: copy.path + suffix))
            }
            guard
                let items = BrowserHistoryReader.read(
                    copy, schema: schema, browser: browser, profile: profile)
            else {
                logger.error("Unreadable history database for \(browser.name, privacy: .public)")
                return .success([])
            }
            return .success(items)
        } catch let error as CocoaError {
            return .failure(error)
        } catch {
            return .failure(CocoaError(.fileReadUnknown))
        }
    }
}
