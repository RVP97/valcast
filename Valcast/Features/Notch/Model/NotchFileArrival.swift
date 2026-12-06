import Foundation

enum NotchFileArrivalKind: Equatable, Sendable {
    case download
    case screenshot
}

/// A finished download or new screenshot the notch flashes and stages in the tray.
struct NotchFileArrival: Equatable, Sendable {
    let url: URL
    let kind: NotchFileArrivalKind

    var name: String { url.lastPathComponent }
}

/// One shallow directory listing row; `size` is nil for a folder.
struct NotchFolderEntry: Equatable, Sendable {
    let name: String
    let size: Int64?
    let modified: Date
}

/// Which names are a browser or the system still writing, never a finished file.
enum NotchFileNamePolicy {
    static let temporaryExtensions: Set<String> = [
        "download", "crdownload", "part", "partial", "opdownload", "filepart", "tmp", "temp"
    ]

    static func isTemporary(_ name: String) -> Bool {
        if name.hasPrefix(".") || name.hasPrefix("~$") || name.hasPrefix("Unconfirmed ") {
            return true
        }
        let ext = (name as NSString).pathExtension.lowercased()
        return temporaryExtensions.contains(ext)
    }

    /// Firefox keeps an empty `name` beside `name.part` until the download lands in it.
    static func isInProgress(_ name: String, among names: Set<String>) -> Bool {
        temporaryExtensions.contains { names.contains(name + "." + $0) }
    }
}

/// Reports a new file once its name is final and its size and date hold for `settleInterval`.
struct NotchFileSettler: Equatable, Sendable {
    let settleInterval: TimeInterval
    private var known: Set<String>
    private var pending: [String: Pending] = [:]

    private struct Pending: Equatable, Sendable {
        var size: Int64?
        var modified: Date
        var changedAt: Date
    }

    init(baseline: [NotchFolderEntry], settleInterval: TimeInterval = 1) {
        self.settleInterval = settleInterval
        known = Set(baseline.map(\.name))
    }

    var hasPending: Bool { !pending.isEmpty }

    func nextCheck() -> Date? {
        pending.values.map { $0.changedAt.addingTimeInterval(settleInterval) }.min()
    }

    /// Feeds a fresh listing; returns the names that just settled, in listing order.
    mutating func observe(_ entries: [NotchFolderEntry], now: Date) -> [NotchFolderEntry] {
        let names = Set(entries.map(\.name))
        known.formIntersection(names)
        pending = pending.filter { names.contains($0.key) }
        var settled: [NotchFolderEntry] = []
        for entry in entries where !known.contains(entry.name) {
            guard !NotchFileNamePolicy.isTemporary(entry.name) else { continue }
            if NotchFileNamePolicy.isInProgress(entry.name, among: names) {
                pending[entry.name] = Pending(size: entry.size, modified: entry.modified, changedAt: now)
                continue
            }
            guard var seen = pending[entry.name] else {
                pending[entry.name] = Pending(size: entry.size, modified: entry.modified, changedAt: now)
                continue
            }
            if seen.size != entry.size || seen.modified != entry.modified {
                seen.size = entry.size
                seen.modified = entry.modified
                seen.changedAt = now
                pending[entry.name] = seen
            } else if now.timeIntervalSince(seen.changedAt) >= settleInterval {
                pending[entry.name] = nil
                known.insert(entry.name)
                settled.append(entry)
            }
        }
        return settled
    }
}

/// Where `screencapture` saves: its `location` default, else the Desktop.
enum NotchScreenshotLocation {
    static func resolve(rawLocation: String?, home: URL, isDirectory: (URL) -> Bool) -> URL {
        let desktop = home.appending(path: "Desktop", directoryHint: .isDirectory)
        guard let raw = rawLocation?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty
        else { return desktop }
        let url: URL
        if raw.hasPrefix("file://"), let parsed = URL(string: raw) {
            url = parsed
        } else if raw == "~" || raw.hasPrefix("~/") {
            url = home.appending(path: String(raw.dropFirst(2)), directoryHint: .isDirectory)
        } else if raw.hasPrefix("/") {
            url = URL(filePath: raw, directoryHint: .isDirectory)
        } else {
            return desktop
        }
        return isDirectory(url) ? url.standardizedFileURL : desktop
    }
}
