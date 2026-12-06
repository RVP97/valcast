import Foundation
import SQLite3

/// Reads T3 Code's internal, undocumented state database, strictly read-only and one statement at a time.
enum T3CodeDatabaseReader {
    /// Every column the query names; a T3 Code that renamed any of them reads as unavailable.
    static let requiredColumns: [String: Set<String>] = [
        "orchestration_v2_projection_threads": [
            "thread_id", "project_id", "title", "provider_instance_id", "default_provider",
            "archived_at", "deleted_at", "payload_json"
        ],
        "orchestration_v2_projection_runs": [
            "run_id", "thread_id", "ordinal", "status", "provider_instance_id", "requested_at",
            "completed_at"
        ],
        "orchestration_v2_projection_runtime_requests": [
            "runtime_request_id", "thread_id", "kind", "status", "created_at"
        ],
        "projection_projects": ["project_id", "title", "workspace_root"]
    ]

    static let busyTimeout: Int32 = 250

    /// Child threads (subagents) are left out: T3 Code lists them under their parent.
    static let query = """
        SELECT t.thread_id, t.title,
          coalesce(r.provider_instance_id, t.provider_instance_id, t.default_provider),
          p.title,
          coalesce(CASE WHEN json_valid(t.payload_json)
            THEN json_extract(t.payload_json, '$.worktreePath') END, p.workspace_root),
          r.status, r.requested_at, r.completed_at, q.kind, q.created_at
        FROM orchestration_v2_projection_threads t
        LEFT JOIN projection_projects p ON p.project_id = t.project_id
        LEFT JOIN orchestration_v2_projection_runs r ON r.run_id = (
          SELECT x.run_id FROM orchestration_v2_projection_runs x
          WHERE x.thread_id = t.thread_id AND x.status NOT IN ('queued', 'rolled_back')
          ORDER BY x.ordinal DESC LIMIT 1)
        LEFT JOIN orchestration_v2_projection_runtime_requests q ON q.runtime_request_id = (
          SELECT y.runtime_request_id FROM orchestration_v2_projection_runtime_requests y
          WHERE y.thread_id = t.thread_id AND y.status = 'pending'
          ORDER BY y.created_at DESC LIMIT 1)
        WHERE t.thread_id IN (
            SELECT thread_id FROM orchestration_v2_projection_runs
            WHERE status IN ('preparing', 'starting', 'running', 'waiting')
            UNION SELECT thread_id FROM orchestration_v2_projection_runtime_requests
            WHERE status = 'pending'
            UNION SELECT thread_id FROM orchestration_v2_projection_runs WHERE completed_at >= ?1)
          AND t.archived_at IS NULL AND t.deleted_at IS NULL
          AND (CASE WHEN json_valid(t.payload_json)
            THEN json_extract(t.payload_json, '$.lineage.parentThreadId') END) IS NULL
        LIMIT 200
        """

    /// Nil when the database is missing, busy past the timeout, or no longer the layout read here.
    static func read(folder: URL, since cutoff: Date) -> T3CodeSnapshot? {
        let database = folder.appending(path: T3CodeThreadEngine.databaseName)
        var handle: OpaquePointer?
        guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
            let db = handle
        else {
            sqlite3_close_v2(handle)
            return nil
        }
        defer { sqlite3_close_v2(db) }
        sqlite3_busy_timeout(db, busyTimeout)
        guard hasRequiredColumns(db), let rows = rows(db, since: cutoff) else { return nil }
        return T3CodeSnapshot(rows: rows, environmentID: environmentID(in: folder))
    }

    private static func hasRequiredColumns(_ db: OpaquePointer) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT name FROM pragma_table_info(?1)", -1, &statement, nil)
            == SQLITE_OK, let statement
        else { return false }
        defer { sqlite3_finalize(statement) }
        for (table, required) in requiredColumns {
            sqlite3_reset(statement)
            sqlite3_bind_text(statement, 1, table, -1, sqliteTransient)
            var found: Set<String> = []
            while sqlite3_step(statement) == SQLITE_ROW {
                if let name = text(statement, 0) { found.insert(name) }
            }
            guard required.isSubset(of: found) else { return false }
        }
        return true
    }

    private static func rows(_ db: OpaquePointer, since cutoff: Date) -> [T3CodeThreadRow]? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK, let statement else {
            return nil
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, T3CodeThreadEngine.timestamp(cutoff), -1, sqliteTransient)
        var rows: [T3CodeThreadRow] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let threadID = text(statement, 0) else { continue }
                rows.append(
                    T3CodeThreadRow(
                        threadID: threadID, title: text(statement, 1),
                        providerInstanceID: text(statement, 2), projectTitle: text(statement, 3),
                        cwd: text(statement, 4), runStatus: text(statement, 5),
                        runRequestedAt: text(statement, 6), runCompletedAt: text(statement, 7),
                        requestKind: text(statement, 8), requestCreatedAt: text(statement, 9)))
            case SQLITE_DONE:
                return rows
            default:
                return nil
            }
        }
    }

    private static func environmentID(in folder: URL) -> String? {
        let url = folder.appending(path: T3CodeThreadEngine.environmentIDName)
        guard let data = try? Data(contentsOf: url), data.count <= 256,
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else { return nil }
        return text
    }

    private static func text(_ statement: OpaquePointer, _ column: Int32) -> String? {
        guard let bytes = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: bytes)
    }

    /// `SQLITE_TRANSIENT`, which Swift cannot import: SQLite copies the bound text at once.
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
}
