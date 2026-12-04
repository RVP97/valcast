import Foundation

/// Reads the script folders: one level deep, hidden files and `.template.` files skipped.
enum ScriptCommandScanner {
    struct Result: Equatable, Sendable {
        var commands: [ScriptCommand] = []
        var issues: [ScriptCommandIssue] = []
        /// Folders that listed cleanly; only these may say a script has gone.
        var readableDirectories: Set<String> = []
    }

    /// Opens every file in every folder, so it never runs on the main actor.
    @concurrent
    static func scan(directories: [String], homeDirectory: String) async -> Result {
        var result = Result()
        var seen = Set<String>()
        for directory in directories {
            let folder = expanded(directory, home: homeDirectory)
            guard
                let contents = try? FileManager.default.contentsOfDirectory(
                    at: URL(fileURLWithPath: folder, isDirectory: true),
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])
            else { continue }
            result.readableDirectories.insert(folder)
            for url in contents.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let path = url.standardizedFileURL.path
                guard !ScriptCommandMetadata.isTemplate(fileName: url.lastPathComponent),
                    isRegularFile(url), seen.insert(path).inserted,
                    let source = ScriptCommandMetadata.head(of: url)
                else { continue }
                switch ScriptCommandMetadata.parse(source, path: path, homeDirectory: homeDirectory) {
                case .notACommand:
                    continue
                case .invalid(let reason):
                    result.issues.append(ScriptCommandIssue(path: path, reason: reason))
                case .command(let command):
                    guard FileManager.default.isExecutableFile(atPath: path) else {
                        result.issues.append(ScriptCommandIssue(path: path, reason: .notExecutable))
                        continue
                    }
                    result.commands.append(command)
                }
            }
        }
        result.commands.sort {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        return result
    }

    static func expanded(_ directory: String, home: String) -> String {
        let path =
            directory.hasPrefix("~")
            ? home + directory.dropFirst() : directory
        return (path as NSString).standardizingPath
    }

    /// A symlink reports its own type, not its target's, and script folders are often links.
    private static func isRegularFile(_ url: URL) -> Bool {
        let regular = { (url: URL) in
            (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        return regular(url) || regular(url.resolvingSymlinksInPath())
    }
}
