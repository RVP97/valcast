import Foundation

/// Reads a script's `@raycast.` header. Foundation-only: the caller supplies the text and paths.
enum ScriptCommandMetadata {
    enum Outcome: Equatable, Sendable {
        case command(ScriptCommand)
        /// No `@raycast.` line at all: a helper script kept beside the commands.
        case notACommand
        case invalid(ScriptCommandIssue.Reason)
    }

    /// The shebang and the header are at the top; a script's body can run to megabytes.
    static let headSize = 8 * 1024
    static let argumentLimit = 3
    private static let directivePrefix = "@raycast."
    /// `#` and `//` are Raycast's; `--` is AppleScript's, which Raycast reads too.
    private static let commentMarkers = ["#", "//", "--"]
    private static let refreshUnits: [Character: Int] = ["s": 1, "m": 60, "h": 3600, "d": 86_400]

    /// Raycast's own rule: a `.template.` file still has values to fill in before it can run.
    static func isTemplate(fileName: String) -> Bool { fileName.contains(".template.") }

    static func parse(_ source: String, path: String, homeDirectory: String) -> Outcome {
        let directives = directives(in: source)
        guard !directives.isEmpty else { return .notACommand }
        guard let version = directives["schemaVersion"] else { return .invalid(.missingSchemaVersion) }
        guard version == "1" else { return .invalid(.unsupportedSchemaVersion(version)) }
        guard let title = directives["title"] else { return .invalid(.missingTitle) }
        guard let modeName = directives["mode"] else { return .invalid(.missingMode) }
        guard let mode = ScriptCommand.Mode(rawValue: modeName) else {
            return .invalid(.unknownMode(modeName))
        }
        let arguments: [ScriptCommandArgument]
        switch parseArguments(directives) {
        case .success(let parsed): arguments = parsed
        case .failure(let reason): return .invalid(reason)
        }
        let folder = (path as NSString).deletingLastPathComponent
        let resolve = { (value: String) in resolvedPath(value, folder: folder, home: homeDirectory) }
        return .command(
            ScriptCommand(
                path: path, title: title, mode: mode,
                packageName: directives["packageName"] ?? (folder as NSString).lastPathComponent,
                icon: directives["icon"].flatMap { icon($0, resolve: resolve) },
                iconDark: directives["iconDark"].flatMap { icon($0, resolve: resolve) },
                currentDirectoryPath: directives["currentDirectoryPath"].map(resolve),
                needsConfirmation: directives["needsConfirmation"] == "true",
                arguments: arguments,
                refreshSeconds: directives["refreshTime"].flatMap(refreshSeconds),
                author: directives["author"], authorURL: directives["authorURL"],
                description: directives["description"]))
    }

    /// The header ends where the code starts; past that, `@raycast.` is the script's own text.
    static func directives(in source: String) -> [String: String] {
        var values: [String: String] = [:]
        // `\r\n` is one Character, so splitting on `\n` alone would never split a CRLF file.
        for line in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            guard let body = commentBody(trimmed) else { break }
            guard body.hasPrefix(directivePrefix) else { continue }
            let field = body.dropFirst(directivePrefix.count)
            guard let separator = field.firstIndex(where: \.isWhitespace) else { continue }
            let key = String(field[..<separator])
            let value = field[separator...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
            values[key] = value
        }
        return values
    }

    /// `10s`, `1m`, `12h`, `1d`; clamped up to Raycast's ten-second floor, nil when unreadable.
    static func refreshSeconds(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let unit = trimmed.last, let scale = refreshUnits[unit],
            let count = Int(trimmed.dropLast().trimmingCharacters(in: .whitespaces)), count > 0
        else { return nil }
        let (seconds, overflow) = count.multipliedReportingOverflow(by: scale)
        return max(overflow ? Int.max : seconds, ScriptCommand.minimumRefreshSeconds)
    }

    /// Reads only the head: a full read of a large file lands mid-line, so it is cut at a newline.
    static func head(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard var data = try? handle.read(upToCount: headSize), !data.isEmpty else { return nil }
        if data.count == headSize, let end = data.lastIndex(of: UInt8(ascii: "\n")) {
            data = data[..<end]
        }
        return String(bytes: data, encoding: .utf8)
    }

    private static func commentBody(_ line: String) -> String? {
        guard let marker = commentMarkers.first(where: line.hasPrefix) else { return nil }
        return line.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
    }

    /// Positions are the script's `$n`, so a gap or a bad one rejects the script, never shifts it.
    private static func parseArguments(
        _ directives: [String: String]
    ) -> Result<[ScriptCommandArgument], ScriptCommandIssue.Reason> {
        var arguments: [ScriptCommandArgument] = []
        for index in 1...argumentLimit {
            guard let json = directives["argument\(index)"] else { continue }
            guard arguments.count == index - 1 else { return .failure(.argumentGap(index)) }
            guard let argument = argument(json) else { return .failure(.invalidArgument(index)) }
            arguments.append(argument)
        }
        return .success(arguments)
    }

    private static func argument(_ json: String) -> ScriptCommandArgument? {
        guard let data = json.data(using: .utf8),
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let placeholder = object["placeholder"] as? String,
            !placeholder.trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        // `secure` is the spelling `password` replaced; Raycast still honours it.
        let secure = object["secure"] as? Bool == true
        guard var kind = ScriptCommandArgument.Kind(rawValue: object["type"] as? String ?? "text")
        else { return nil }
        if secure, kind == .text { kind = .password }
        let choices = (object["data"] as? [[String: Any]] ?? []).compactMap { item in
            (item["title"] as? String).map {
                ScriptCommandArgument.Choice(title: $0, value: item["value"] as? String ?? $0)
            }
        }
        if kind == .dropdown, choices.isEmpty { return nil }
        return ScriptCommandArgument(
            kind: kind, placeholder: placeholder, isOptional: object["optional"] as? Bool ?? false,
            percentEncoded: object["percentEncoded"] as? Bool ?? false,
            choices: kind == .dropdown ? choices : [])
    }

    private static func icon(
        _ value: String, resolve: (String) -> String
    ) -> ScriptCommand.Icon? {
        let lowered = value.lowercased()
        if lowered.hasPrefix("https://") || lowered.hasPrefix("http://") {
            return URL(string: value).map(ScriptCommand.Icon.remote)
        }
        if value.contains("/") || value.contains(".") {
            return .file(path: resolve(value))
        }
        return .emoji(value)
    }

    /// Relative to the script's own folder, which is what a relative path in its header means.
    private static func resolvedPath(_ value: String, folder: String, home: String) -> String {
        let expanded: String
        if value == "~" {
            expanded = home
        } else if value.hasPrefix("~/") {
            expanded = (home as NSString).appendingPathComponent(String(value.dropFirst(2)))
        } else if value.hasPrefix("/") {
            expanded = value
        } else {
            expanded = (folder as NSString).appendingPathComponent(value)
        }
        return (expanded as NSString).standardizingPath
    }
}
