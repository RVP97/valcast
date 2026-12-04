import Foundation
import SQLite3
import os

final class SQLiteCancellationToken: @unchecked Sendable {
    private let cancelled = OSAllocatedUnfairLock(initialState: false)
    let deadline: ContinuousClock.Instant

    init(timeout: Duration = .seconds(3)) {
        self.deadline = ContinuousClock.now + timeout
    }

    func cancel() {
        cancelled.withLock { $0 = true }
    }

    var shouldInterrupt: Bool {
        if cancelled.withLock({ $0 }) { return true }
        return ContinuousClock.now >= deadline
    }
}

struct SQLiteTableSummary: Identifiable, Equatable, Sendable {
    let name: String
    let kind: String
    let rowCount: Int
    let columns: [String]
    let createSQL: String

    var id: String { name }
}

struct SQLiteTableRow: Identifiable, Equatable, Sendable {
    let index: Int
    let values: [String]

    var id: Int { index }
}

struct SQLiteTablePage: Equatable, Sendable {
    let tableName: String
    let columns: [String]
    let rows: [SQLiteTableRow]
    let offset: Int
    let limit: Int
    let totalRowCount: Int
}

struct SQLiteDatabaseDocument: Equatable, Sendable {
    let tables: [SQLiteTableSummary]
    let initialPage: SQLiteTablePage?
    let errorMessage: String?

    var totalRows: Int { tables.reduce(0) { $0 + $1.rowCount } }
}

/// Strictly read-only, immutable SQLite inspector with defensive schema settings and interruption.
enum SQLitePreviewModel {
    static func inspect(
        databaseURL: URL,
        initialRowLimit: Int = FilePreviewLimits.maxSQLitePreviewRows,
        cancellation: SQLiteCancellationToken? = nil
    ) -> SQLiteDatabaseDocument {
        let token = cancellation ?? SQLiteCancellationToken()
        guard let db = openHardenedReadOnly(databaseURL: databaseURL, errorMessage: nil) else {
            let err = openFailureMessage(databaseURL: databaseURL)
            return SQLiteDatabaseDocument(tables: [], initialPage: nil, errorMessage: err)
        }
        defer {
            sqlite3_progress_handler(db, 0, nil, nil)
            sqlite3_close_v2(db)
        }
        installProgressHandler(on: db, token: token)

        let objects = listTables(in: db)
        var summaries: [SQLiteTableSummary] = []
        summaries.reserveCapacity(objects.count)

        for obj in objects {
            if token.shouldInterrupt { break }
            let cols = listColumns(in: db, table: obj.name)
            // Omit `COUNT(*)` on views so untrusted view SQL cannot stall initial inspection.
            let count = obj.type == "table" ? countRows(in: db, table: obj.name) : 0
            summaries.append(
                SQLiteTableSummary(
                    name: obj.name, kind: obj.type, rowCount: count,
                    columns: cols, createSQL: obj.sql))
        }

        let firstPage: SQLiteTablePage?
        if !token.shouldInterrupt, let first = summaries.first(where: { $0.kind == "table" }) ?? summaries.first {
            firstPage = queryPage(
                in: db, table: first.name, totalRowCount: first.rowCount,
                offset: 0, limit: initialRowLimit)
        } else {
            firstPage = nil
        }

        return SQLiteDatabaseDocument(tables: summaries, initialPage: firstPage, errorMessage: nil)
    }

    static func readPage(
        databaseURL: URL,
        table: String,
        totalRowCount: Int,
        offset: Int = 0,
        limit: Int = FilePreviewLimits.maxSQLitePreviewRows,
        cancellation: SQLiteCancellationToken? = nil
    ) -> SQLiteTablePage? {
        let token = cancellation ?? SQLiteCancellationToken()
        guard let db = openHardenedReadOnly(databaseURL: databaseURL, errorMessage: nil) else {
            return nil
        }
        defer {
            sqlite3_progress_handler(db, 0, nil, nil)
            sqlite3_close_v2(db)
        }
        installProgressHandler(on: db, token: token)
        return queryPage(in: db, table: table, totalRowCount: totalRowCount, offset: offset, limit: limit)
    }

    @concurrent
    static func readPageAsync(
        databaseURL: URL,
        table: String,
        totalRowCount: Int,
        offset: Int = 0,
        limit: Int = FilePreviewLimits.maxSQLitePreviewRows
    ) async -> SQLiteTablePage? {
        let token = SQLiteCancellationToken()
        return await withTaskCancellationHandler {
            readPage(
                databaseURL: databaseURL, table: table, totalRowCount: totalRowCount,
                offset: offset, limit: limit, cancellation: token)
        } onCancel: {
            token.cancel()
        }
    }

    private static func immutableURI(for url: URL) -> String {
        let encoded = url.path
            .replacingOccurrences(of: "%", with: "%25")
            .replacingOccurrences(of: "?", with: "%3F")
            .replacingOccurrences(of: "#", with: "%23")
        return "file:\(encoded)?immutable=1"
    }

    private static func openHardenedReadOnly(databaseURL: URL, errorMessage: UnsafeMutablePointer<String?>?) -> OpaquePointer? {
        var handle: OpaquePointer?
        let uri = immutableURI(for: databaseURL)
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
        let status = sqlite3_open_v2(uri, &handle, flags, nil)
        guard status == SQLITE_OK, let db = handle else {
            if let errorMessage {
                errorMessage.pointee = handle.flatMap { String(cString: sqlite3_errmsg($0)) }
            }
            sqlite3_close_v2(handle)
            return nil
        }
        _ = sqlite3_exec(db, "PRAGMA trusted_schema = OFF; PRAGMA query_only = ON;", nil, nil, nil)
        return db
    }

    private static func openFailureMessage(databaseURL: URL) -> String {
        var handle: OpaquePointer?
        _ = sqlite3_open_v2(immutableURI(for: databaseURL), &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) }
            ?? String(localized: "Unable to open SQLite database.")
        sqlite3_close_v2(handle)
        return msg
    }

    private static func installProgressHandler(on db: OpaquePointer, token: SQLiteCancellationToken) {
        let raw = Unmanaged.passUnretained(token).toOpaque()
        sqlite3_progress_handler(
            db,
            10_000,
            { context in
                guard let context else { return 0 }
                let token = Unmanaged<SQLiteCancellationToken>.fromOpaque(context).takeUnretainedValue()
                return token.shouldInterrupt ? 1 : 0
            },
            raw)
    }

    private static func listTables(in db: OpaquePointer) -> [(name: String, type: String, sql: String)] {
        let sql = """
            SELECT name, type, COALESCE(sql, '') FROM sqlite_master
            WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%'
            ORDER BY type ASC, name ASC
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var result: [(String, String, String)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let name = columnString(stmt, 0)
            let type = columnString(stmt, 1)
            let create = columnString(stmt, 2)
            if !name.isEmpty { result.append((name, type, create)) }
        }
        return result
    }

    private static func listColumns(in db: OpaquePointer, table: String) -> [String] {
        let sql = "PRAGMA table_info(\(quoteIdentifier(table)))"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var cols: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            cols.append(columnString(stmt, 1))
        }
        return cols
    }

    private static func countRows(in db: OpaquePointer, table: String) -> Int {
        let sql = "SELECT COUNT(*) FROM \(quoteIdentifier(table))"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private static func queryPage(
        in db: OpaquePointer,
        table: String,
        totalRowCount: Int,
        offset: Int,
        limit: Int
    ) -> SQLiteTablePage {
        let clampedOffset = max(0, offset)
        let clampedLimit = max(1, min(limit, FilePreviewLimits.maxSQLitePreviewRows))
        let sql = "SELECT * FROM \(quoteIdentifier(table)) LIMIT ? OFFSET ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return SQLiteTablePage(
                tableName: table, columns: [], rows: [], offset: clampedOffset,
                limit: clampedLimit, totalRowCount: totalRowCount)
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(clampedLimit))
        sqlite3_bind_int64(stmt, 2, Int64(clampedOffset))

        let colCount = Int(sqlite3_column_count(stmt))
        var columns: [String] = []
        columns.reserveCapacity(colCount)
        for col in 0..<colCount {
            if let namePtr = sqlite3_column_name(stmt, Int32(col)) {
                columns.append(String(cString: namePtr))
            } else {
                columns.append("col_\(col + 1)")
            }
        }

        var rows: [SQLiteTableRow] = []
        var rowIndex = clampedOffset
        while sqlite3_step(stmt) == SQLITE_ROW {
            var values: [String] = []
            values.reserveCapacity(colCount)
            for col in 0..<colCount {
                values.append(formatCell(stmt, Int32(col)))
            }
            rows.append(SQLiteTableRow(index: rowIndex, values: values))
            rowIndex += 1
        }

        return SQLiteTablePage(
            tableName: table, columns: columns, rows: rows, offset: clampedOffset,
            limit: clampedLimit, totalRowCount: totalRowCount)
    }

    private static func formatCell(_ stmt: OpaquePointer, _ col: Int32) -> String {
        switch sqlite3_column_type(stmt, col) {
        case SQLITE_NULL:
            return "NULL"
        case SQLITE_INTEGER:
            return String(sqlite3_column_int64(stmt, col))
        case SQLITE_FLOAT:
            return String(sqlite3_column_double(stmt, col))
        case SQLITE_BLOB:
            let bytes = sqlite3_column_bytes(stmt, col)
            return "<BLOB \(HexDumpModel.formatByteCount(Int64(bytes)))>"
        default:
            let text = columnString(stmt, col)
            if text.count > 400 {
                return String(text.prefix(400)) + "…"
            }
            return text
        }
    }

    private static func columnString(_ stmt: OpaquePointer, _ col: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, col) else { return "" }
        return String(cString: ptr)
    }

    static func quoteIdentifier(_ name: String) -> String {
        "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}
