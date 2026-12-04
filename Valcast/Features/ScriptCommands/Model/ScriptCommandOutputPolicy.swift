import Foundation

/// What a finished run reports, by mode. `fullOutput` streams into its window and is not here.
enum ScriptCommandOutputPolicy {
    enum Report: Equatable, Sendable {
        case nothing
        /// nil when a compact script printed nothing; the caller still says it ran.
        case message(String?)
        /// The line that says what went wrong, when the script said anything at all.
        case failure(String?)
    }

    static func report(
        mode: ScriptCommand.Mode, succeeded: Bool, standardOutput: String?, standardError: String?
    ) -> Report {
        guard succeeded else {
            return .failure(lastLine(of: standardError) ?? lastLine(of: standardOutput))
        }
        switch mode {
        case .compact, .inline: return .message(lastLine(of: standardOutput))
        case .silent, .fullOutput: return .nothing
        }
    }

    /// An inline row shows the first line, and a run that failed shows why instead.
    static func inlineLine(
        succeeded: Bool, standardOutput: String?, standardError: String?
    ) -> String? {
        succeeded
            ? firstLine(of: standardOutput)
            : lastLine(of: standardError) ?? lastLine(of: standardOutput)
    }

    static func firstLine(of text: String?) -> String? {
        lines(of: text).first
    }

    static func lastLine(of text: String?) -> String? {
        lines(of: text).last
    }

    /// A row draws plain text, so colour codes Raycast would honour are dropped rather than shown.
    static func strippingEscapes(_ text: String) -> String {
        text.replacing(#/\x1B\[[0-9;?]*[ -/]*[@-~]/#, with: "")
            .replacing(#/\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)/#, with: "")
    }

    private static func lines(of text: String?) -> [String] {
        guard let text else { return [] }
        return strippingEscapes(text)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
