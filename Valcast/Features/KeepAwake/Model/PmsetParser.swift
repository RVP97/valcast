import Foundation

/// Parses `pmset -g` output to read the live `SleepDisabled` system state.
enum PmsetParser {
    /// True when `SleepDisabled` is 1, false when 0, or nil when absent/unreadable.
    static func isSleepDisabled(in output: String) -> Bool? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("SleepDisabled") else { continue }
            let rest = line.dropFirst("SleepDisabled".count)
            guard let first = rest.first, first.isWhitespace else { continue }
            let token = rest.trimmingCharacters(in: .whitespaces)
                .prefix(while: { !$0.isWhitespace })
            if token == "1" { return true }
            if token == "0" { return false }
        }
        return nil
    }
}
