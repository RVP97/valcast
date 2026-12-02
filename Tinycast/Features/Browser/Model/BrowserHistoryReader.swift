import Foundation
import SQLite3

/// Queries a private copy of a browser's history database; never the live, locked file.
enum BrowserHistoryReader {
    enum Schema: Sendable {
        /// `urls`, with `last_visit_time` in microseconds since 1601.
        case chromium
        /// `history_items` joined to `history_visits`, with `visit_time` in seconds since 2001.
        case safari
    }

    /// Per profile, most recent first: enough to search, small enough to rank on every keystroke.
    static let limit = 5_000

    /// Microseconds between 1601-01-01, Chromium's epoch, and 1970-01-01.
    static let chromiumEpochOffset: Int64 = 11_644_473_600 * 1_000_000

    static func query(for schema: Schema) -> String {
        switch schema {
        case .chromium:
            """
            SELECT url, title, visit_count, last_visit_time FROM urls
            WHERE hidden = 0 AND last_visit_time > 0
            ORDER BY last_visit_time DESC LIMIT ?
            """
        case .safari:
            // SQLite takes a bare column from the row holding MAX(), so the title is the latest.
            """
            SELECT i.url, v.title, i.visit_count, MAX(v.visit_time) FROM history_items i
            JOIN history_visits v ON v.history_item = i.id
            GROUP BY i.id ORDER BY MAX(v.visit_time) DESC LIMIT ?
            """
        }
    }

    static func date(_ raw: Int64, schema: Schema) -> Date {
        switch schema {
        case .chromium:
            Date(timeIntervalSince1970: Double(raw - chromiumEpochOffset) / 1_000_000)
        case .safari:
            Date(timeIntervalSinceReferenceDate: Double(raw))
        }
    }

    /// Nil when the file can't be opened or isn't the expected schema; empty when it has no rows.
    static func read(
        _ database: URL, schema: Schema, browser: BrowserApp, profile: String?,
        limit: Int = limit
    ) -> [BrowserItem]? {
        var handle: OpaquePointer?
        // Read-write on the copy, so SQLite can fold a copied write-ahead log into it.
        guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
            let db = handle
        else {
            sqlite3_close_v2(handle)
            return nil
        }
        defer { sqlite3_close_v2(db) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query(for: schema), -1, &statement, nil) == SQLITE_OK,
            let statement
        else { return nil }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(limit))

        var items: [BrowserItem] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let url = text(statement, 0), BrowserBookmarkParser.isWebAddress(url) else {
                continue
            }
            // Safari stores the timestamp as a REAL; reading it as one keeps the fraction.
            let raw =
                schema == .safari
                ? Int64(sqlite3_column_double(statement, 3)) : sqlite3_column_int64(statement, 3)
            items.append(
                BrowserItem(
                    browser: browser, profile: profile, title: text(statement, 1) ?? "", url: url,
                    kind: .history(
                        visitCount: Int(sqlite3_column_int64(statement, 2)),
                        lastVisit: date(raw, schema: schema))))
        }
        return items
    }

    private static func text(_ statement: OpaquePointer, _ column: Int32) -> String? {
        guard let bytes = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: bytes)
    }
}
