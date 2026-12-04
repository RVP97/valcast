import Foundation

/// The file **Create Script Command** writes: a runnable script carrying every common field.
enum ScriptCommandTemplate {
    static let baseName = "new-script-command"
    static let fileExtension = "sh"

    static let source = """
        #!/bin/bash

        # Required parameters:
        # @raycast.schemaVersion 1
        # @raycast.title New Script Command
        # @raycast.mode compact

        # Optional parameters:
        # @raycast.icon 🤖
        # @raycast.packageName Valcast
        # @raycast.argument1 { "type": "text", "placeholder": "Name", "optional": true }

        # Documentation:
        # @raycast.description Says hello. Edit this file to make it yours.

        echo "Hello, ${1:-world}!"

        """

    /// `new-script-command.sh`, then `-2`, `-3`, … so an existing script is never overwritten.
    static func fileName(avoiding existing: Set<String>) -> String {
        let first = "\(baseName).\(fileExtension)"
        guard existing.contains(first) else { return first }
        var counter = 2
        while existing.contains("\(baseName)-\(counter).\(fileExtension)") { counter += 1 }
        return "\(baseName)-\(counter).\(fileExtension)"
    }
}
