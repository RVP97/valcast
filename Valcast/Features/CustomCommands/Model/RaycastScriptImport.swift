import Foundation

enum RaycastScriptImport {
    /// Non-recursive, like Raycast's own script directories; a non-command file is skipped.
    nonisolated static func scan(
        directory: URL, fileManager: FileManager = .default
    ) -> [CustomCommand] {
        let contents =
            (try? fileManager.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])) ?? []
        return
            contents
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                // A symlink reports its own type, not its target's; script folders are often links.
                guard isRegularFile(url) || isRegularFile(url.resolvingSymlinksInPath()),
                    let source = ScriptCommandMetadata.head(of: url)
                else { return nil }
                return command(at: url, source: source)
            }
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    /// A file is a script command when it names an interpreter and declares a title.
    nonisolated static func command(at url: URL, source: String) -> CustomCommand? {
        guard let interpreter = shebang(in: source) else { return nil }
        let directives = ScriptCommandMetadata.directives(in: source)
        guard let title = directives["title"] else { return nil }
        // The runner's values land on zsh's positional list; unforwarded, the script sees none.
        return CustomCommand(
            name: title,
            command: "\(interpreter) \(ScriptCommand.shellQuoted(url.path)) \"$@\"",
            requiresConfirmation: directives["needsConfirmation"] == "true",
            arguments: arguments(in: directives),
            showsOutput: showsOutput(mode: directives["mode"]),
            workingDirectory: workingDirectory(directives["currentDirectoryPath"], script: url))
    }

    /// Raycast requires one, and naming it rather than relying on the exec bit leaves the file be.
    private static func shebang(in source: String) -> String? {
        let first = source.prefix { !$0.isNewline }
        guard first.hasPrefix("#!") else { return nil }
        let interpreter = first.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
        return interpreter.isEmpty ? nil : interpreter
    }

    private static func showsOutput(mode: String?) -> Bool {
        mode == "compact" || mode == "fullOutput"
    }

    /// Raycast allows three, each a JSON object whose placeholder is what we prompt with.
    private static func arguments(in directives: [String: String]) -> [CustomCommandArgument] {
        (1...3).compactMap { index in
            guard let json = directives["argument\(index)"]?.data(using: .utf8),
                let object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
                let placeholder = object["placeholder"] as? String, !placeholder.isEmpty
            else { return nil }
            return CustomCommandArgument(
                name: placeholder, isOptional: object["optional"] as? Bool ?? false)
        }
    }

    /// The script's own folder unless it says otherwise, which is what its relative paths mean.
    private static func workingDirectory(_ declared: String?, script: URL) -> String {
        let path = declared ?? script.deletingLastPathComponent().path
        return (path as NSString).abbreviatingWithTildeInPath
    }
}
