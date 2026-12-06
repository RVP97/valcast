import Foundation

/// One thread as T3 Code's database stores it: the latest run and any request still waiting.
struct T3CodeThreadRow: Equatable, Sendable {
    var threadID: String
    var title: String?
    var providerInstanceID: String?
    var projectTitle: String?
    var cwd: String?
    var runStatus: String?
    var runRequestedAt: String?
    var runCompletedAt: String?
    var requestKind: String?
    var requestCreatedAt: String?
}

/// What one read of T3 Code's data found, before it is mapped to sessions.
struct T3CodeSnapshot: Equatable, Sendable {
    var rows: [T3CodeThreadRow]
    /// The local environment's ID, which a thread link names; nil when its file is missing.
    var environmentID: String?
}

/// Where following T3 Code stands after the latest look at it.
enum T3CodeReading: Equatable, Sendable {
    case notRunning
    /// The database is missing, busy, or laid out differently from what this release reads.
    case unreadable
    case snapshot(T3CodeSnapshot)
}

/// A T3 Code thread worth showing in the notch.
struct T3CodeThread: Equatable, Sendable {
    let threadID: String
    let title: String?
    let providerName: String
    let projectTitle: String?
    let cwd: String?
    let phase: AgentSessionPhase
    let turnStartedAt: Date?
    let lastActivityAt: Date
    let turnDuration: TimeInterval?
}

/// Maps T3 Code's rows to threads; the statuses are T3 Code's own schema literals.
enum T3CodeThreadEngine {
    static let bundleIdentifier = AgentHost.t3CodeBundleIdentifier
    static let databaseName = "statev2.sqlite"
    static let environmentIDName = "environment-id"
    static let linkScheme = "t3code"

    /// A run in any of these has not finished; the reader skips `queued`, which waits behind another.
    static let activeRunStatuses: Set<String> = ["preparing", "starting", "running", "waiting"]
    static let questionRequestKind = "user_input"

    static func dataFolder(home: URL) -> URL {
        home.appending(path: ".t3/userdata", directoryHint: .isDirectory)
    }

    /// Threads with something to say now, newest first; a finished turn lingers as long as a hook's.
    static func threads(
        from rows: [T3CodeThreadRow], now: Date, doneLifetime: TimeInterval = AgentSessionBoard.doneLifetime
    ) -> [T3CodeThread] {
        rows.compactMap { thread(from: $0, now: now, doneLifetime: doneLifetime) }
            .sorted { $0.lastActivityAt > $1.lastActivityAt }
    }

    static func thread(from row: T3CodeThreadRow, now: Date, doneLifetime: TimeInterval) -> T3CodeThread? {
        let requested = date(row.runRequestedAt)
        let completed = date(row.runCompletedAt)
        let phase: AgentSessionPhase
        let activity: Date?
        if let kind = row.requestKind {
            phase = .needsYou(.t3Code(kind == questionRequestKind ? .question : .approval))
            activity = date(row.requestCreatedAt) ?? requested
        } else if let status = row.runStatus, activeRunStatuses.contains(status) {
            phase = .working
            activity = requested
        } else if row.runStatus == "completed" {
            phase = .done
            activity = completed ?? requested
        } else if row.runStatus == "failed" {
            phase = .failed(message: nil)
            activity = completed ?? requested
        } else {
            return nil
        }
        let lastActivityAt = activity ?? now
        if phase == .done || phase == .failed(message: nil),
            now.timeIntervalSince(lastActivityAt) >= doneLifetime
        {
            return nil
        }
        let isOpen = phase == .working || row.requestKind != nil
        return T3CodeThread(
            threadID: row.threadID,
            title: row.title.flatMap { $0.isEmpty ? nil : $0 },
            providerName: providerName(instanceID: row.providerInstanceID),
            projectTitle: row.projectTitle.flatMap { $0.isEmpty ? nil : $0 },
            cwd: row.cwd.flatMap { $0.isEmpty ? nil : $0 },
            phase: phase,
            turnStartedAt: isOpen ? requested : nil,
            lastActivityAt: lastActivityAt,
            turnDuration: phase == .done
                ? requested.flatMap { start in completed.map { $0.timeIntervalSince(start) } } : nil)
    }

    /// Longest names first, so `codexdeepseek` reads as DeepSeek rather than Codex.
    private static let providerNames: [(needle: String, name: String)] = [
        ("antigravity", "Antigravity"), ("deepseek", "DeepSeek"), ("claude", "Claude"),
        ("gemini", "Gemini"), ("codex", "Codex")
    ]

    /// An instance ID is a driver, or `driver_name` for a second instance of one, as `codex_codexdeepseek`.
    static func providerName(instanceID: String?) -> String {
        guard let instanceID, !instanceID.isEmpty else { return "T3 Code" }
        let parts = instanceID.lowercased().split(separator: "_")
        for part in parts.reversed() {
            if let match = providerNames.first(where: { part.contains($0.needle) }) { return match.name }
        }
        return instanceID.prefix(1).uppercased() + instanceID.dropFirst()
    }

    /// T3 Code's own `t3code://threads/<environment>/<thread>` link, as its desktop app parses it.
    static func threadLink(environmentID: String?, threadID: String) -> URL? {
        guard let environmentID, !environmentID.isEmpty, !threadID.isEmpty,
            let environment = componentEncoded(environmentID), let thread = componentEncoded(threadID)
        else { return nil }
        return URL(string: "\(linkScheme)://threads/\(environment)/\(thread)")
    }

    /// The characters JavaScript's `encodeURIComponent` leaves alone.
    private static let componentAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

    private static func componentEncoded(_ value: String) -> String? {
        value.addingPercentEncoding(withAllowedCharacters: componentAllowed)
    }

    private static let timestampStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// The UTC ISO 8601 text T3 Code writes, as `2026-12-06T20:54:39.627Z`.
    static func timestamp(_ date: Date) -> String {
        timestampStyle.format(date)
    }

    static func date(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        return (try? timestampStyle.parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
    }
}
