import Foundation

/// Reads the two bookmark formats: Chromium's `Bookmarks` JSON and Safari's `Bookmarks.plist`.
enum BrowserBookmarkParser {
    /// Bounds one profile's walk, so a pathological file can't stall the screen.
    static let limit = 20_000

    static func chromium(_ data: Data, browser: BrowserApp, profile: String?) -> [BrowserItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let roots = root["roots"] as? [String: Any]
        else { return [] }
        var items: [BrowserItem] = []
        // Fixed order, so the bar's bookmarks list first, as the browser shows them.
        for key in ["bookmark_bar", "other", "synced"] {
            guard let node = roots[key] as? [String: Any] else { continue }
            let name = node["name"] as? String ?? ""
            walkChromium(node, folder: name, browser: browser, profile: profile, into: &items)
        }
        return items
    }

    private static func walkChromium(
        _ node: [String: Any], folder: String, browser: BrowserApp, profile: String?,
        into items: inout [BrowserItem]
    ) {
        for child in node["children"] as? [[String: Any]] ?? [] {
            guard items.count < limit else { return }
            let name = child["name"] as? String ?? ""
            switch child["type"] as? String {
            case "url":
                guard let url = child["url"] as? String, isWebAddress(url) else { continue }
                items.append(
                    BrowserItem(
                        browser: browser, profile: profile, title: name, url: url,
                        kind: .bookmark(folder: folder)))
            case "folder":
                walkChromium(
                    child, folder: joined(folder, name), browser: browser, profile: profile,
                    into: &items)
            default:
                continue
            }
        }
    }

    static func safari(_ data: Data) -> [BrowserItem] {
        guard
            let root = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any]
        else { return [] }
        var items: [BrowserItem] = []
        walkSafari(root, folder: "", into: &items)
        return items
    }

    private static func walkSafari(
        _ node: [String: Any], folder: String, into items: inout [BrowserItem]
    ) {
        for child in node["Children"] as? [[String: Any]] ?? [] {
            guard items.count < limit else { return }
            switch child["WebBookmarkType"] as? String {
            case "WebBookmarkTypeLeaf":
                guard let url = child["URLString"] as? String, isWebAddress(url) else { continue }
                let title = (child["URIDictionary"] as? [String: Any])?["title"] as? String ?? ""
                items.append(
                    BrowserItem(
                        browser: .safari, profile: nil, title: title, url: url,
                        kind: .bookmark(folder: folder)))
            case "WebBookmarkTypeList":
                let title = safariFolderTitle(child["Title"] as? String ?? "")
                walkSafari(child, folder: joined(folder, title), into: &items)
            default:
                continue
            }
        }
    }

    /// Safari names its three built-in lists by identifier, not by the title it shows.
    static func safariFolderTitle(_ title: String) -> String {
        switch title {
        case "BookmarksBar": String(localized: "Favorites")
        case "BookmarksMenu": String(localized: "Bookmarks Menu")
        case "com.apple.ReadingList": String(localized: "Reading List")
        default: title
        }
    }

    /// `javascript:` bookmarklets and internal pages are not places a search should open.
    static func isWebAddress(_ url: String) -> Bool {
        let lowered = url.lowercased()
        return lowered.hasPrefix("https://") || lowered.hasPrefix("http://")
            || lowered.hasPrefix("file://")
    }

    private static func joined(_ folder: String, _ name: String) -> String {
        guard !name.isEmpty else { return folder }
        return folder.isEmpty ? name : folder + " › " + name
    }
}
