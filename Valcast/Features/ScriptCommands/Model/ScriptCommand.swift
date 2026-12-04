import Foundation

/// One Raycast-format script found in a script folder. Its path is its identity.
struct ScriptCommand: Hashable, Identifiable, Sendable {
    enum Mode: String, CaseIterable, Sendable {
        case fullOutput, compact, silent, inline
    }

    enum Icon: Hashable, Sendable {
        case emoji(String)
        /// Resolved to an absolute path when the header is read.
        case file(path: String)
        /// Never fetched: a launcher row must not reach the network to draw itself.
        case remote(URL)
    }

    static let entryIDPrefix = "script-command:"
    static let sfSymbol = "scroll.fill"
    /// Raycast's own floor; anything faster would run a script more than once per glance.
    static let minimumRefreshSeconds = 10
    /// Raycast refreshes only this many inline scripts on its own; the rest refresh on ↵.
    static let refreshedInlineLimit = 10

    let path: String
    var title: String
    var mode: Mode
    /// What the row says it belongs to: the declared package, else the folder's name.
    var packageName: String
    var icon: Icon?
    var iconDark: Icon?
    /// Absolute; nil runs the script in its own folder.
    var currentDirectoryPath: String?
    var needsConfirmation = false
    var arguments: [ScriptCommandArgument] = []
    var refreshSeconds: Int?
    var author: String?
    var authorURL: String?
    var description: String?

    var id: String { path }

    var entryID: String { Self.entryIDPrefix + path }

    var fileName: String { (path as NSString).lastPathComponent }

    var directory: String { (path as NSString).deletingLastPathComponent }

    var workingDirectory: String { currentDirectoryPath ?? directory }

    /// Raycast runs an inline script with no refresh time as a compact one.
    var effectiveMode: Mode {
        mode == .inline && refreshSeconds == nil ? .compact : mode
    }

    /// The file runs itself, so its `#!` line, flags included, picks the interpreter.
    var shellCommand: String { Self.shellQuoted(path) + " \"$@\"" }

    func icon(isDark: Bool) -> Icon? { isDark ? iconDark ?? icon : icon }

    /// The values in `$n` order, keyed by `CustomCommandArgument.fieldID(at:)`; nil while owed.
    func positionalValues(from values: [String: String]) -> [String]? {
        var positional: [String] = []
        for (index, argument) in arguments.enumerated() {
            let typed = values[CustomCommandArgument.fieldID(at: index)] ?? ""
            guard argument.isOptional || !typed.isEmpty else { return nil }
            positional.append(argument.value(for: typed))
        }
        return positional
    }

    static func path(fromEntryID entryID: String) -> String? {
        guard entryID.hasPrefix(entryIDPrefix) else { return nil }
        let path = String(entryID.dropFirst(entryIDPrefix.count))
        return path.hasPrefix("/") ? path : nil
    }

    /// Single-quoted, so a path holding a space, a `$` or a quote is still one word to zsh.
    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Only a clean read or a removed folder says a script is gone; an unmounted one does not.
    static func staleEntryIDs(
        referencedBy keys: some Sequence<String>, live: Set<String>,
        readableDirectories: Set<String>, configuredDirectories: Set<String>
    ) -> Set<String> {
        Set(
            keys.filter { key in
                guard let path = path(fromEntryID: key), !live.contains(key) else { return false }
                let folder = (path as NSString).deletingLastPathComponent
                return readableDirectories.contains(folder) || !configuredDirectories.contains(folder)
            })
    }
}

struct ScriptCommandArgument: Hashable, Sendable {
    enum Kind: String, Sendable {
        case text, password, dropdown
    }

    struct Choice: Hashable, Sendable {
        let title: String
        let value: String
    }

    var kind: Kind
    var placeholder: String
    var isOptional = false
    var percentEncoded = false
    var choices: [Choice] = []

    /// A dropdown's field holds the title it shows; the script receives that choice's value.
    func value(for typed: String) -> String {
        let chosen = choices.first { $0.title == typed }?.value ?? typed
        guard percentEncoded else { return chosen }
        return chosen.addingPercentEncoding(withAllowedCharacters: Self.unreserved) ?? chosen
    }

    /// RFC 3986's unreserved set, what `encodeURIComponent` leaves alone apart from `!*'()`.
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

/// Why a file carrying Raycast metadata is not offered, shown beside its folder in Settings.
struct ScriptCommandIssue: Hashable, Sendable {
    enum Reason: Error, Hashable, Sendable {
        case missingSchemaVersion
        case unsupportedSchemaVersion(String)
        case missingTitle
        case missingMode
        case unknownMode(String)
        case invalidArgument(Int)
        case argumentGap(Int)
        case notExecutable
    }

    let path: String
    let reason: Reason

    var fileName: String { (path as NSString).lastPathComponent }

    var message: String {
        switch reason {
        case .missingSchemaVersion:
            String(localized: "Missing @raycast.schemaVersion.")
        case .unsupportedSchemaVersion(let version):
            String(localized: "Schema version \(version) isn’t supported; use 1.")
        case .missingTitle:
            String(localized: "Missing @raycast.title.")
        case .missingMode:
            String(localized: "Missing @raycast.mode.")
        case .unknownMode(let mode):
            String(localized: "Unknown mode “\(mode)”. Use fullOutput, compact, silent or inline.")
        case .invalidArgument(let index):
            String(localized: "@raycast.argument\(index) isn’t a valid argument.")
        case .argumentGap(let index):
            String(localized: "@raycast.argument\(index) is declared without the ones before it.")
        case .notExecutable:
            String(localized: "Not executable. Run chmod +x on it.")
        }
    }
}
