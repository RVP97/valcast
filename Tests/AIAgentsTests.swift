import Darwin
import Foundation
import SQLite3

@main
@MainActor
struct AIAgentsTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() async {
        jsonKeepsOrderAndNumberSpelling()
        jsonRejectsMalformedInput()
        claudeEventsDecode()
        codexNotifyDecodes()
        toolSummariesStayShort()
        wireRoundTripsAndPrintsDocumentedOutput()
        claudeInstallMergesWithoutClobbering()
        claudeRemoveReversesExactly()
        codexNotifyInstallsAndReverses()
        boardTracksATurn()
        boardRoutesUnanswerablePrompts()
        boardPrunesAndOrders()
        boardReportsFailuresAndTallies()
        diffStatParses()
        t3CodeSessionsAreFollowedNotAnswered()
        t3CodeRowsMapToThreads()
        t3CodeProvidersReadAsTheirNames()
        t3CodeThreadLinksMatchItsParser()
        t3CodeDatabaseOwnsItsThreads()
        t3CodeDatabaseReadsAFixture()
        roleArgumentMatchesProcessRole()
        await socketCarriesDecisionsAndReportsHangUps()

        print("\(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func json(_ text: String) -> AgentJSON {
        (try? AgentJSON.parse(Data(text.utf8))) ?? .null
    }

    static func install(_ root: AgentJSON, _ command: String) -> ClaudeHookSettingsEngine.Plan {
        (try? ClaudeHookSettingsEngine.install(into: root, command: command))
            ?? .init(updated: .null, changedEvents: [])
    }

    static func remove(_ root: AgentJSON) -> ClaudeHookSettingsEngine.Plan {
        (try? ClaudeHookSettingsEngine.remove(from: root)) ?? .init(updated: .null, changedEvents: [])
    }

    // MARK: - JSON

    static func jsonKeepsOrderAndNumberSpelling() {
        let text = """
            {
              "z": 1,
              "a": [
                true,
                null,
                1.50,
                "x\\"yé😀"
              ],
              "m": {}
            }
            """
        guard let parsed = try? AgentJSON.parse(Data(text.utf8)) else {
            expect(false, "pretty JSON parses")
            return
        }
        expect(parsed.members?.map(\.key) == ["z", "a", "m"], "object keeps its key order")
        expect(parsed["a"]?.items?[2] == .number("1.50"), "number keeps its literal spelling")
        expect(parsed["a"]?.items?[3].string == "x\"yé😀", "an escaped quote decodes")
        let escaped = try? AgentJSON.parse(Data(#"["\u00e9\ud83d\ude00\n"]"#.utf8))
        expect(escaped?.items?.first?.string == "é😀\n", "unicode escapes and surrogate pairs decode")
        expect(parsed.pretty() == text, "pretty printing round-trips two-space JSON byte for byte")
        expect(
            parsed.compact() == #"{"z":1,"a":[true,null,1.50,"x\"yé😀"],"m":{}}"#,
            "compact printing is one line")
        let edited = parsed.setting("a", to: .int(2)).setting("new", to: .bool(false))
        expect(edited.members?.map(\.key) == ["z", "a", "m", "new"], "setting replaces in place")
        expect(parsed.setting("z", to: nil).members?.map(\.key) == ["a", "m"], "nil removes a key")
    }

    static func jsonRejectsMalformedInput() {
        for bad in ["{", "{\"a\":}", "[1,]", "{\"a\":1}x", "\"\u{01}\"", "tru", "{'a':1}", "-"] {
            expect((try? AgentJSON.parse(Data(bad.utf8))) == nil, "rejects \(bad.debugDescription)")
        }
        let deep = String(repeating: "[", count: 200) + String(repeating: "]", count: 200)
        expect((try? AgentJSON.parse(Data(deep.utf8))) == nil, "rejects pathological nesting")
    }

    // MARK: - Events

    static func claude(_ fields: String) -> AgentHookEvent? {
        AgentHookEvent.claude(json("{\"session_id\":\"s1\",\"cwd\":\"/p/app\",\(fields)}"))
    }

    static func claudeEventsDecode() {
        let permission = claude(
            #""hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"},"#
                + #""permission_suggestions":[{"type":"addRules","behavior":"allow"}]"#)
        expect(permission?.kind == .permissionRequest, "PermissionRequest decodes")
        expect(permission?.awaitsDecision == true, "only PermissionRequest awaits a decision")
        expect(permission?.permissionSuggestions.count == 1, "suggestions carry through")
        expect(permission?.cwd == "/p/app", "cwd carries through")
        let note = claude(#""hook_event_name":"Notification","notification_type":"permission_prompt","message":"hi""#)
        expect(note?.kind == .notification(type: "permission_prompt"), "Notification keeps its type")
        expect(note?.message == "hi", "Notification keeps its message")
        expect(claude(#""hook_event_name":"Stop""#)?.kind == .stop, "Stop decodes")
        expect(claude(#""hook_event_name":"Stop""#)?.awaitsDecision == false, "Stop never waits")
        expect(claude(#""hook_event_name":"SubagentStop""#) == nil, "events we never install drop")
        let noSession = AgentHookEvent.claude(
            json(#"{"hook_event_name":"Stop"}"#))
        expect(noSession == nil, "an event without a session drops")
    }

    static func codexNotifyDecodes() {
        let payload = json(
            #"{"type":"agent-turn-complete","thread-id":"t9","turn-id":"1","cwd":"/w","#
                + #""input-messages":[],"last-assistant-message":"ok"}"#)
        let event = AgentHookEvent.codex(payload)
        expect(event?.kind == .turnComplete && event?.sessionID == "t9", "Codex turn decodes by thread")
        expect(event?.agent == .codex && event?.cwd == "/w", "Codex keeps agent and cwd")
        let other = json(#"{"type":"something-else","thread-id":"t"}"#)
        expect(AgentHookEvent.codex(other) == nil, "other Codex types drop")
    }

    static func toolSummariesStayShort() {
        let bash = AgentToolSummary(
            toolName: "Bash", input: .object([.init(key: "command", value: .string("git status\nrm -rf x"))]))
        expect(bash.detail == "git status", "Bash shows the command's first line")
        expect(bash.filePath == nil && bash.interaction == .permission, "Bash is a plain permission")
        let long = AgentToolSummary(
            toolName: "Bash",
            input: .object([.init(key: "command", value: .string(String(repeating: "a", count: 400)))]))
        expect(long.detail?.count == 160, "long commands truncate")
        let edit = AgentToolSummary(
            toolName: "Edit", input: .object([.init(key: "file_path", value: .string("/p/a.swift"))]))
        expect(edit.filePath == "/p/a.swift" && edit.detail == "/p/a.swift", "Edit names its file")
        expect(
            AgentToolSummary(toolName: "mcp__github__create_issue", input: nil).displayToolName
                == "github · create_issue", "MCP tools read as server · tool")
        expect(AgentToolSummary(toolName: "AskUserQuestion", input: nil).interaction == .question,
            "questions route to the terminal")
        expect(AgentToolSummary(toolName: "ExitPlanMode", input: nil).interaction == .planApproval,
            "plan approval routes to the terminal")
    }

    // MARK: - T3 Code

    static func t3CodeSessionsAreFollowedNotAnswered() {
        expect(AgentHost.detect(environment: [:]) == .terminal, "a bare shell is a terminal")
        expect(
            AgentHost.detect(environment: ["T3CODE_THREAD_ID": "th_1"]) == .t3Code(threadID: "th_1"),
            "T3 Code's thread variable names the host and thread")
        expect(
            AgentHost.detect(environment: ["T3CODE_CLI_PATH": "/x", "T3CODE_THREAD_ID": ""])
                == .t3Code(threadID: nil),
            "an empty thread id still means T3 Code")
        expect(AgentHost.t3Code(threadID: nil).bundleIdentifier == "com.t3tools.t3code", "T3 Code opens")

        let envelope = AgentHookWire.Envelope(
            agent: .codex, ancestry: [3], termProgram: nil, payload: .object([]),
            host: .t3Code(threadID: "th_9"))
        expect(
            AgentHookWire.decodeEnvelope(AgentHookWire.encode(envelope).dropLast()) == envelope,
            "the host survives the wire")
        let plain = AgentHookWire.Envelope(agent: .claude, ancestry: [], termProgram: nil, payload: .object([]))
        expect(
            !String(decoding: AgentHookWire.encode(plain), as: UTF8.self).contains("host"),
            "a terminal session sends no host field")

        var board = AgentSessionBoard()
        let outcome = board.apply(
            claude(#""hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"}"#)!,
            ancestry: [], termProgram: nil, host: .t3Code(threadID: "th_9"), now: Date())
        expect(outcome == .updated, "T3 Code keeps its own approvals, so nothing waits on the notch")
        expect(board.prompts.isEmpty, "no notch prompt for a T3 Code session")
        let session = board.sessions.values.first
        expect(session?.host == .t3Code(threadID: "th_9"), "the session remembers its host")
        expect(session?.phase == .needsYou(.terminal(message: nil)), "the session still needs you")
    }

    // MARK: - T3 Code database

    static func t3Row(
        _ id: String, status: String? = "running", requested: String? = "2026-12-06T20:00:00.000Z",
        completed: String? = nil, request: String? = nil, provider: String? = "claudeAgent"
    ) -> T3CodeThreadRow {
        T3CodeThreadRow(
            threadID: id, title: "Fix the build", providerInstanceID: provider, projectTitle: "valcast",
            cwd: "/w/valcast", runStatus: status, runRequestedAt: requested, runCompletedAt: completed,
            requestKind: request, requestCreatedAt: request == nil ? nil : "2026-12-06T20:01:00.000Z")
    }

    static func t3CodeRowsMapToThreads() {
        let now = T3CodeThreadEngine.date("2026-12-06T20:10:00.000Z")!
        let started = T3CodeThreadEngine.date("2026-12-06T20:00:00.000Z")!
        let threads = T3CodeThreadEngine.threads(
            from: [
                t3Row("work"),
                t3Row("ask", request: "user_input"),
                t3Row("approve", request: "command"),
                t3Row("done", status: "completed", completed: "2026-12-06T20:05:30.000Z"),
                t3Row("failed", status: "failed", completed: "2026-12-06T20:04:00.000Z"),
                t3Row("old", status: "completed", requested: "2026-12-06T18:00:00.000Z",
                      completed: "2026-12-06T18:30:00.000Z"),
                t3Row("stopped", status: "interrupted", completed: "2026-12-06T20:06:00.000Z"),
                t3Row("waits", status: "waiting"),
                t3Row("blank", status: nil, requested: nil)
            ],
            now: now)
        let byID = Dictionary(uniqueKeysWithValues: threads.map { ($0.threadID, $0) })
        expect(byID["work"]?.phase == .working, "a running run is working")
        expect(byID["waits"]?.phase == .working, "a waiting run has not finished")
        expect(byID["work"]?.turnStartedAt == started, "the turn starts when the run was requested")
        expect(byID["ask"]?.phase == .needsYou(.t3Code(.question)), "user_input is a question")
        expect(byID["approve"]?.phase == .needsYou(.t3Code(.approval)), "a command request is an approval")
        expect(byID["done"]?.phase == .done, "a completed run is done")
        expect(byID["done"]?.turnDuration == 330, "a done turn knows how long it ran")
        expect(byID["done"]?.turnStartedAt == nil, "a finished turn has no running start")
        expect(byID["failed"]?.phase == .failed(message: nil), "a failed run stopped on an error")
        expect(byID["old"] == nil, "a turn done longer ago than the board keeps one is left out")
        expect(byID["stopped"] == nil, "a run the user interrupted is not news")
        expect(byID["blank"] == nil, "a thread with no run says nothing")
        expect(threads.first?.threadID == "done", "newest activity first")
        expect(byID["work"]?.title == "Fix the build" && byID["work"]?.projectTitle == "valcast",
               "title and project carry through")
    }

    static func t3CodeProvidersReadAsTheirNames() {
        let names = ["claudeAgent", "codex", "antigravity", "codex_codexdeepseek", "opencode", "", nil]
            .map(T3CodeThreadEngine.providerName(instanceID:))
        expect(
            names == ["Claude", "Codex", "Antigravity", "DeepSeek", "Opencode", "T3 Code", "T3 Code"],
            "providers read as Claude, Codex, Antigravity, DeepSeek or the raw id: \(names)")
    }

    static func t3CodeThreadLinksMatchItsParser() {
        expect(
            T3CodeThreadEngine.threadLink(environmentID: "env-1", threadID: "mcp:a b")?.absoluteString
                == "t3code://threads/env-1/mcp%3Aa%20b",
            "a thread link encodes each segment as encodeURIComponent does")
        expect(T3CodeThreadEngine.threadLink(environmentID: nil, threadID: "t") == nil,
               "no environment, no link")
        expect(
            T3CodeThreadEngine.timestamp(Date(timeIntervalSince1970: 0.5)) == "1970-01-01T00:00:00.500Z",
            "the cutoff is written the way T3 Code writes its timestamps")
    }

    static func t3CodeDatabaseOwnsItsThreads() {
        var board = AgentSessionBoard()
        let now = Date(timeIntervalSince1970: 10_000)
        let hookPrompt = claude(#""hook_event_name":"UserPromptSubmit""#)!
        _ = board.apply(hookPrompt, ancestry: [], termProgram: nil, host: .t3Code(threadID: "th_1"), now: now)
        expect(board.sessions.values.first?.host.threadID == "th_1", "a hook reports the T3 Code thread")

        let working = T3CodeThread(
            threadID: "th_1", title: "Fix", providerName: "Antigravity", projectTitle: "valcast", cwd: "/w",
            phase: .working, turnStartedAt: now, lastActivityAt: now, turnDuration: nil)
        expect(board.followT3Code([working], now: now).isEmpty, "a first read announces nothing")
        let key = AgentSessionKey(t3CodeThread: "th_1")
        expect(board.sessions[key]?.phase == .working, "the database's thread is on the board")
        expect(board.sessions.count == 1, "the hook copy of the same T3 Code thread is dropped")
        expect(board.sessions[key]?.agentName == "Antigravity", "the provider names the agent")
        expect(board.sessions[key]?.projectName(home: "/Users/me") == "valcast", "the project names the row")
        expect(board.sessions[key]?.host == .t3Code(threadID: "th_1"), "the session opens in T3 Code")
        expect(
            board.apply(hookPrompt, ancestry: [], termProgram: nil, host: .t3Code(threadID: "th_2"), now: now)
                == .ignored,
            "while T3 Code is followed, its hooks are ignored")

        let done = T3CodeThread(
            threadID: "th_1", title: "Fix", providerName: "Antigravity", projectTitle: "valcast", cwd: "/w",
            phase: .done, turnStartedAt: nil, lastActivityAt: now + 60, turnDuration: 60)
        let completions = board.followT3Code([done], now: now + 61)
        expect(completions == [AgentCompletion(session: key, cwd: "/w", duration: 60)],
               "a thread that finishes between reads gets the completion banner")
        expect(board.followT3Code([done], now: now + 62).isEmpty, "a done thread is announced once")

        board.remove(key)
        _ = board.followT3Code([done], now: now + 63)
        expect(board.sessions[key] == nil, "a removed thread stays removed while nothing new happens")
        let again = T3CodeThread(
            threadID: "th_1", title: "Fix", providerName: "Antigravity", projectTitle: nil, cwd: "/w",
            phase: .working, turnStartedAt: now + 90, lastActivityAt: now + 90, turnDuration: nil)
        _ = board.followT3Code([again], now: now + 91)
        expect(board.sessions[key]?.phase == .working, "new activity brings it back")

        board.prune(now: now + AgentSessionBoard.staleLifetime * 2)
        expect(board.sessions[key] != nil, "the database, not the hook clock, decides when a thread leaves")
        _ = board.followT3Code(nil, now: now + 100)
        expect(board.sessions[key] == nil && !board.followsT3Code, "T3 Code quitting clears its threads")
        expect(
            board.apply(hookPrompt, ancestry: [], termProgram: nil, host: .t3Code(threadID: "th_2"), now: now + 100)
                == .updated,
            "and its hooks count again")
    }

    static func t3CodeDatabaseReadsAFixture() {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "valcast-t3-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cutoff = T3CodeThreadEngine.date("2026-12-06T19:00:00.000Z")!
        expect(T3CodeDatabaseReader.read(folder: folder, since: cutoff) == nil, "a missing database is unavailable")

        let schema = """
            CREATE TABLE orchestration_v2_projection_threads(thread_id TEXT PRIMARY KEY, project_id TEXT,
              title TEXT, default_provider TEXT, created_at TEXT, updated_at TEXT, archived_at TEXT,
              deleted_at TEXT, payload_json TEXT, provider_instance_id TEXT);
            CREATE TABLE orchestration_v2_projection_runs(run_id TEXT PRIMARY KEY, thread_id TEXT,
              ordinal INTEGER, provider TEXT, provider_thread_id TEXT, status TEXT, requested_at TEXT,
              completed_at TEXT, payload_json TEXT, provider_instance_id TEXT);
            CREATE TABLE orchestration_v2_projection_runtime_requests(runtime_request_id TEXT PRIMARY KEY,
              thread_id TEXT, node_id TEXT, provider_turn_id TEXT, kind TEXT, status TEXT, created_at TEXT,
              resolved_at TEXT, payload_json TEXT);
            CREATE TABLE projection_projects(project_id TEXT PRIMARY KEY, title TEXT, workspace_root TEXT);
            INSERT INTO projection_projects VALUES ('p1', 'valcast', '/w/valcast');
            INSERT INTO orchestration_v2_projection_threads VALUES
              ('t-run', 'p1', 'Running', 'claudeAgent', '', '', NULL, NULL,
               '{"worktreePath":"/w/tree","lineage":{}}', 'claudeAgent'),
              ('t-ask', 'p1', 'Asking', 'codex', '', '', NULL, NULL, '{}', 'codex_codexdeepseek'),
              ('t-done', 'p1', 'Done', 'antigravity', '', '', NULL, NULL, 'not json', 'antigravity'),
              ('t-old', 'p1', 'Old', 'codex', '', '', NULL, NULL, '{}', 'codex'),
              ('t-child', 'p1', 'Child', 'claudeAgent', '', '', NULL, NULL,
               '{"lineage":{"parentThreadId":"t-run","relationshipToParent":"subagent"}}', 'claudeAgent'),
              ('t-archived', 'p1', 'Archived', 'codex', '', '', '2026-12-06T20:00:00.000Z', NULL, '{}', 'codex');
            INSERT INTO orchestration_v2_projection_runs VALUES
              ('r1', 't-run', 1, 'claudeAgent', NULL, 'completed', '2026-12-06T18:00:00.000Z',
               '2026-12-06T18:10:00.000Z', '{}', 'claudeAgent'),
              ('r2', 't-run', 2, 'claudeAgent', NULL, 'running', '2026-12-06T20:00:00.000Z', NULL, '{}',
               'claudeAgent'),
              ('r3', 't-run', 3, 'claudeAgent', NULL, 'queued', '2026-12-06T20:01:00.000Z', NULL, '{}',
               'claudeAgent'),
              ('r4', 't-ask', 1, 'codex', NULL, 'running', '2026-12-06T20:02:00.000Z', NULL, '{}',
               'codex_codexdeepseek'),
              ('r5', 't-done', 1, 'antigravity', NULL, 'completed', '2026-12-06T20:03:00.000Z',
               '2026-12-06T20:04:00.000Z', '{}', 'antigravity'),
              ('r6', 't-old', 1, 'codex', NULL, 'completed', '2026-12-06T10:00:00.000Z',
               '2026-12-06T10:05:00.000Z', '{}', 'codex'),
              ('r7', 't-child', 1, 'claudeAgent', NULL, 'running', '2026-12-06T20:00:00.000Z', NULL, '{}',
               'claudeAgent'),
              ('r8', 't-archived', 1, 'codex', NULL, 'running', '2026-12-06T20:00:00.000Z', NULL, '{}', 'codex');
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES
              ('q1', 't-ask', 'n', NULL, 'user_input', 'pending', '2026-12-06T20:02:30.000Z', NULL, '{}'),
              ('q2', 't-run', 'n', NULL, 'command', 'resolved', '2026-12-06T20:00:30.000Z',
               '2026-12-06T20:00:40.000Z', '{}');
            """
        let database = folder.appending(path: T3CodeThreadEngine.databaseName)
        expect(sqliteExec(database, schema), "the fixture builds")
        try? Data("env-42\n".utf8).write(to: folder.appending(path: T3CodeThreadEngine.environmentIDName))

        guard let snapshot = T3CodeDatabaseReader.read(folder: folder, since: cutoff) else {
            expect(false, "the fixture reads")
            return
        }
        expect(snapshot.environmentID == "env-42", "the environment id is read and trimmed")
        let rows = Dictionary(uniqueKeysWithValues: snapshot.rows.map { ($0.threadID, $0) })
        expect(Set(rows.keys) == ["t-run", "t-ask", "t-done"],
               "only recent, listed, top-level threads: \(rows.keys.sorted())")
        expect(rows["t-run"]?.runStatus == "running", "the latest run that is not queued wins")
        expect(rows["t-run"]?.cwd == "/w/tree", "a worktree is the session's folder")
        expect(rows["t-run"]?.requestKind == nil, "a resolved request asks nothing")
        expect(rows["t-ask"]?.requestKind == "user_input", "a pending request is read")
        expect(rows["t-ask"]?.providerInstanceID == "codex_codexdeepseek", "the run's provider instance")
        expect(rows["t-done"]?.cwd == "/w/valcast", "malformed payload JSON falls back to the project")
        expect(rows["t-done"]?.projectTitle == "valcast", "the project title")

        expect(sqliteExec(database, "ALTER TABLE orchestration_v2_projection_runs RENAME COLUMN status TO state;"),
               "the fixture changes shape")
        expect(T3CodeDatabaseReader.read(folder: folder, since: cutoff) == nil,
               "a renamed column reads as unavailable, not a crash")
    }

    static func sqliteExec(_ database: URL, _ sql: String) -> Bool {
        var handle: OpaquePointer?
        guard sqlite3_open(database.path, &handle) == SQLITE_OK, let handle else { return false }
        defer { sqlite3_close(handle) }
        return sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK
    }

    // MARK: - Wire

    static func wireRoundTripsAndPrintsDocumentedOutput() {
        let envelope = AgentHookWire.Envelope(
            agent: .claude, ancestry: [42, 7], termProgram: "iTerm.app",
            payload: .object([.init(key: "session_id", value: .string("s"))]))
        let line = AgentHookWire.encode(envelope)
        expect(line.last == 0x0A && !line.dropLast().contains(0x0A), "envelope is one line")
        expect(AgentHookWire.decodeEnvelope(line.dropLast()) == envelope, "envelope round-trips")
        expect(AgentHookWire.decodeReply(AgentHookWire.encodeReply(.alwaysAllow).dropLast()) == .alwaysAllow,
            "reply round-trips")
        expect(AgentHookWire.decodeReply(AgentHookWire.encodeReply(nil).dropLast()) == nil,
            "no decision stays no decision")

        let suggestion: AgentJSON = .object([
            .init(key: "type", value: .string("addRules")),
            .init(key: "behavior", value: .string("allow"))
        ])
        func decision(_ value: AgentPermissionDecision) -> AgentJSON? {
            let text = AgentHookWire.claudePermissionOutput(value, suggestions: [suggestion])
            let root = try? AgentJSON.parse(Data(text.utf8))
            expect(root?["hookSpecificOutput"]?["hookEventName"]?.string == "PermissionRequest",
                "\(value) names its event")
            return root?["hookSpecificOutput"]?["decision"]
        }
        expect(decision(.allow)?["behavior"]?.string == "allow", "allow behaves allow")
        expect(decision(.allow)?["updatedPermissions"] == nil, "a one-time allow adds no rule")
        expect(decision(.alwaysAllow)?["updatedPermissions"]?.items == [suggestion],
            "always allow echoes the suggestion")
        expect(decision(.deny)?["behavior"]?.string == "deny", "deny behaves deny")
        expect(decision(.deny)?["message"]?.string?.isEmpty == false, "deny explains itself")
    }

    // MARK: - Installers

    static let command = AgentHookCommand.shellLine(
        executablePath: "/Applications/Valcast.app/Contents/MacOS/Valcast", agent: .claude)

    static let userSettings = """
        {
          "model": "opus",
          "hooks": {
            "PreToolUse": [
              {
                "matcher": "Bash",
                "hooks": [
                  {
                    "type": "command",
                    "command": "~/bin/guard.sh"
                  }
                ]
              }
            ]
          },
          "permissions": {
            "allow": []
          }
        }

        """

    static func claudeInstallMergesWithoutClobbering() {
        expect(!command.contains("'"), "a plain path needs no quoting")
        expect(
            AgentHookCommand.shellLine(executablePath: "/A B/it's", agent: .claude)
                .hasPrefix(#"'/A B/it'\''s' --role=agent-hook"#), "paths with spaces are quoted")

        let empty = AgentJSON.object([])
        let fresh = install(empty, command)
        expect(fresh.changedEvents == ClaudeHookSettingsEngine.hooks.map(\.event), "fresh install adds every event")
        expect(ClaudeHookSettingsEngine.status(of: fresh.updated, command: command) == .installed,
            "fresh install reads as installed")

        let root = json(userSettings)
        expect(ClaudeHookSettingsEngine.status(of: root, command: command) == .notInstalled, "starts uninstalled")
        let plan = install(root, command)
        let updated = plan.updated
        expect(updated.members?.map(\.key) == ["model", "hooks", "permissions"], "top-level order kept")
        let preToolUse = updated["hooks"]?["PreToolUse"]?.items ?? []
        expect(preToolUse.count == 2, "the user's PreToolUse group stays beside ours")
        expect(preToolUse.first?["hooks"]?.items?.first?["command"]?.string == "~/bin/guard.sh",
            "the user's hook comes first, untouched")
        expect(preToolUse.last?["matcher"]?.string == "*", "tool events match every tool")
        expect(updated["hooks"]?["Stop"]?.items?.first?["matcher"] == nil, "Stop takes no matcher")
        expect(updated["hooks"]?["Stop"]?.items?.first?["hooks"]?.items?.first?["timeout"]
            == .int(AgentHookWire.hookTimeoutSeconds), "our hook carries its timeout")
        expect(updated["permissions"] == root["permissions"], "unrelated settings untouched")

        let again = install(updated, command)
        expect(again.isNoChange, "installing twice changes nothing")

        let moved = AgentHookCommand.shellLine(executablePath: "/Other/Valcast", agent: .claude)
        expect(ClaudeHookSettingsEngine.status(of: updated, command: moved) == .outdated,
            "a moved app reads as outdated")
        let repaired = install(updated, moved)
        expect(repaired.changedEvents.count == ClaudeHookSettingsEngine.hooks.count, "repair touches every event")
        let repairedPre = repaired.updated["hooks"]?["PreToolUse"]?.items ?? []
        expect(repairedPre.count == 2, "repair replaces rather than duplicates")
        expect(ClaudeHookSettingsEngine.status(of: repaired.updated, command: moved) == .installed,
            "repair reads as installed")

        expect((try? ClaudeHookSettingsEngine.install(into: .array([]), command: command)) == nil,
            "a non-object file is refused")
        let badHooks = AgentJSON.object([.init(key: "hooks", value: .array([]))])
        expect((try? ClaudeHookSettingsEngine.install(into: badHooks, command: command)) == nil,
            "a non-object hooks value is refused")
    }

    static func claudeRemoveReversesExactly() {
        let root = json(userSettings)
        let installed = install(root, command).updated
        let removed = remove(installed)
        expect(String(data: ClaudeHookSettingsEngine.render(removed.updated), encoding: .utf8) == userSettings,
            "remove restores the file byte for byte")
        expect(removed.changedEvents.count == ClaudeHookSettingsEngine.hooks.count, "remove lists every event")

        let fresh = install(.object([]), command).updated
        expect(remove(fresh).updated == .object([]),
            "remove drops a hooks object only ours filled")
        expect(remove(root).isNoChange, "removing nothing changes nothing")

        let shared: AgentJSON = .object([
            .init(key: "hooks", value: .object([
                .init(key: "Stop", value: .array([
                    .object([
                        .init(key: "hooks", value: .array([
                            .object([.init(key: "type", value: .string("command")),
                                     .init(key: "command", value: .string("say done"))]),
                            .object([.init(key: "type", value: .string("command")),
                                     .init(key: "command", value: .string(command))])
                        ]))
                    ])
                ]))
            ]))
        ])
        let kept = remove(shared).updated
        expect(kept["hooks"]?["Stop"]?.items?.first?["hooks"]?.items?.count == 1,
            "a group shared with the user's handler keeps theirs")
    }

    static func codexNotifyInstallsAndReverses() {
        let exe = "/Applications/Valcast.app/Contents/MacOS/Valcast"
        let line = CodexNotifyConfigEngine.line(executablePath: exe)
        expect(line == #"notify = ["/Applications/Valcast.app/Contents/MacOS/Valcast", "--role=agent-hook", "--agent=codex"]"#,
            "notify line is a TOML array")
        let config = """
            model = "o4"

            [tui]
            notifications = true
            notify = ["inside-a-table"]

            """
        expect(CodexNotifyConfigEngine.status(of: config, executablePath: exe) == .notInstalled,
            "a notify key inside a table is not top-level")
        let installed = ((try? CodexNotifyConfigEngine.install(into: config, executablePath: exe)) ?? "")
        expect(installed.hasPrefix(line + "\n"), "notify goes above every table")
        expect(CodexNotifyConfigEngine.status(of: installed, executablePath: exe) == .installed, "reads installed")
        expect(((try? CodexNotifyConfigEngine.install(into: installed, executablePath: exe)) ?? "") == installed,
            "installing twice changes nothing")
        expect(CodexNotifyConfigEngine.remove(from: installed) == config, "remove restores the file exactly")
        expect(CodexNotifyConfigEngine.status(of: installed, executablePath: "/Other") == .outdated,
            "a moved app reads as outdated")
        let foreign = "notify = [\"terminal-notifier\"]\n" + config
        expect(CodexNotifyConfigEngine.status(of: foreign, executablePath: exe) == .conflict,
            "the user's own notify is a conflict")
        expect((try? CodexNotifyConfigEngine.install(into: foreign, executablePath: exe)) == nil,
            "a conflict is never overwritten")
        expect(CodexNotifyConfigEngine.remove(from: foreign) == foreign, "remove leaves the user's notify")
        expect(((try? CodexNotifyConfigEngine.install(into: "", executablePath: exe)) ?? "") == line + "\n",
            "an empty config gets just the line")
        expect(CodexNotifyConfigEngine.remove(from: line + "\n") == "", "and loses it again")
    }

    // MARK: - Board

    static func boardTracksATurn() {
        var board = AgentSessionBoard()
        let start = Date(timeIntervalSince1970: 1_000)
        let key = AgentSessionKey(agent: .claude, sessionID: "s1")
        _ = board.apply(claude(#""hook_event_name":"UserPromptSubmit""#)!, ancestry: [9], termProgram: "ghostty", now: start)
        expect(board.sessions[key]?.phase == .working, "a prompt starts work")
        expect(board.sessions[key]?.ancestry == [9], "ancestry is kept for the terminal")
        _ = board.apply(
            claude(#""hook_event_name":"PreToolUse","tool_name":"Edit","tool_input":{"file_path":"/p/app/x.swift"}"#)!,
            ancestry: [], termProgram: nil, now: start + 5)
        expect(board.sessions[key]?.currentFile == "/p/app/x.swift", "an edit names the current file")
        expect(board.sessions[key]?.ancestry == [9], "an empty ancestry keeps the last one")

        let promptID = UUID()
        let outcome = board.apply(
            claude(
                #""hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"make"},"#
                    + #""permission_suggestions":[{"type":"addRules","behavior":"allow"}]"#)!,
            ancestry: [], termProgram: nil, now: start + 10, promptID: promptID, decisionWindow: 40)
        guard case .awaitDecision(let prompt) = outcome else {
            expect(false, "a permission request waits for a decision")
            return
        }
        expect(prompt.id == promptID && prompt.deadline == start + 50, "the prompt's window is bounded")
        expect(prompt.canAlwaysAllow, "an allow suggestion enables Always Allow")
        expect(board.sessions[key]?.phase == .needsYou(.permission), "the session needs you")
        expect(board.activePrompt == prompt && board.needsYouCount == 1, "the prompt is active")
        expect(board.resolvePrompt(id: promptID, decided: true, now: start + 12) == prompt, "resolves once")
        expect(board.resolvePrompt(id: promptID, decided: true, now: start + 12) == nil, "and only once")
        expect(board.sessions[key]?.phase == .working, "an answer puts the session back to work")

        let done = board.apply(claude(#""hook_event_name":"Stop""#)!, ancestry: [], termProgram: nil, now: start + 70)
        expect(done == .finished(AgentCompletion(session: key, cwd: "/p/app", duration: 70)),
            "Stop reports the turn's duration")
        expect(board.sessions[key]?.phase == .done, "Stop marks the session done")
        expect(board.sessions[key]?.projectName(home: "/Users/me") == "app", "project is the folder name")

        _ = board.apply(claude(#""hook_event_name":"SessionEnd""#)!, ancestry: [], termProgram: nil, now: start + 80)
        expect(board.sessions.isEmpty, "SessionEnd removes the session")
    }

    static func boardReportsFailuresAndTallies() {
        let failure = claude(
            #""hook_event_name":"StopFailure","error":"rate_limit","last_assistant_message":"API Error: Rate limit""#)
        expect(failure?.kind == .stopFailure, "StopFailure decodes")
        expect(failure?.message == "API Error: Rate limit", "StopFailure keeps the error line")
        expect(claude(#""hook_event_name":"StopFailure","error":"server_error""#)?.message == "server_error",
            "a bare StopFailure falls back to its error type")
        expect(claude(#""hook_event_name":"Stop","last_assistant_message":"all done""#)?.message == nil,
            "Stop never reads Claude's reply as a message")

        var board = AgentSessionBoard()
        let start = Date(timeIntervalSince1970: 20_000)
        let key = AgentSessionKey(agent: .claude, sessionID: "s1")
        expect(board.tally(now: start) == AgentBoardTally(), "an empty board tallies nothing")
        _ = board.apply(claude(#""hook_event_name":"UserPromptSubmit""#)!, ancestry: [], termProgram: nil, now: start)
        expect(board.tally(now: start).working == 1, "a prompt counts as working")
        let outcome = board.apply(failure!, ancestry: [], termProgram: nil, now: start + 5)
        expect(outcome == .updated, "a failed turn raises no completion banner")
        expect(board.sessions[key]?.phase == .failed(message: "API Error: Rate limit"), "the session failed")
        let failed = board.tally(now: start + 10)
        expect(failed.recentlyFailed == 1 && failed.working == 0, "a fresh failure is recent")
        expect(failed.changesAt == start + 5 + AgentSessionBoard.recentFailureWindow, "it says when it lapses")
        let lapsed = board.tally(now: start + 5 + AgentSessionBoard.recentFailureWindow)
        expect(lapsed.recentlyFailed == 0 && lapsed.sessions == 1 && lapsed.changesAt == nil,
            "a lapsed failure leaves an idle session")

        _ = board.apply(claude(#""hook_event_name":"Stop""#)!, ancestry: [], termProgram: nil, now: start + 400)
        let done = board.tally(now: start + 401)
        expect(done.recentlyDone == 1 && done.recentlyFailed == 0, "a finished turn is recent news")
        expect(board.tally(now: start + 400 + AgentSessionBoard.recentDoneWindow).recentlyDone == 0,
            "and stops being news")
        expect(ClaudeHookSettingsEngine.hooks.contains { $0.event == "StopFailure" }, "StopFailure is installed")
    }

    static func boardRoutesUnanswerablePrompts() {
        var board = AgentSessionBoard()
        let now = Date(timeIntervalSince1970: 5_000)
        let key = AgentSessionKey(agent: .claude, sessionID: "s1")
        let question = board.apply(
            claude(#""hook_event_name":"PermissionRequest","tool_name":"AskUserQuestion","tool_input":{}"#)!,
            ancestry: [], termProgram: nil, now: now)
        expect(question == .updated, "a question is never held open")
        expect(board.prompts.isEmpty, "a question shows no buttons")
        expect(board.sessions[key]?.phase == .needsYou(.terminal(message: nil)), "but still needs you")

        _ = board.apply(claude(#""hook_event_name":"UserPromptSubmit""#)!, ancestry: [], termProgram: nil, now: now)
        let note = board.apply(
            claude(
                #""hook_event_name":"Notification","notification_type":"permission_prompt","#
                    + #""message":"Claude needs your permission""#)!,
            ancestry: [], termProgram: nil, now: now + 1)
        expect(note == .updated, "a permission notification marks the session")
        expect(board.sessions[key]?.phase == .needsYou(.terminal(message: "Claude needs your permission")),
            "the notification's message is kept")
        let idle = board.apply(
            claude(#""hook_event_name":"Notification","notification_type":"idle_prompt""#)!,
            ancestry: [], termProgram: nil, now: now + 2)
        expect(idle == .ignored, "idle notifications are ignored")

        let lapsedID = UUID()
        _ = board.apply(
            claude(#""hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"x"}"#)!,
            ancestry: [], termProgram: nil, now: now + 3, promptID: lapsedID)
        expect(board.activePrompt?.canAlwaysAllow == false, "no suggestion, no Always Allow")
        board.resolvePrompt(id: lapsedID, decided: false, now: now + 4)
        expect(board.sessions[key]?.phase == .needsYou(.terminal(message: nil)),
            "a lapsed prompt hands the session to the terminal")
        _ = board.apply(
            claude(#""hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"x"}"#)!,
            ancestry: [], termProgram: nil, now: now + 5)
        expect(board.sessions[key]?.phase == .working, "the next tool call clears it")
    }

    static func boardPrunesAndOrders() {
        var board = AgentSessionBoard()
        let now = Date(timeIntervalSince1970: 10_000)
        let turn = AgentHookEvent.codex(
            json(#"{"type":"agent-turn-complete","thread-id":"c1","cwd":"/w"}"#))!
        let outcome = board.apply(turn, ancestry: [], termProgram: nil, now: now)
        expect(outcome == .finished(AgentCompletion(
            session: AgentSessionKey(agent: .codex, sessionID: "c1"), cwd: "/w", duration: nil)),
            "a Codex turn finishes without a duration")
        _ = board.apply(claude(#""hook_event_name":"UserPromptSubmit""#)!, ancestry: [], termProgram: nil, now: now + 1)
        _ = board.apply(
            AgentHookEvent.claude(
                json(#"{"session_id":"s2","hook_event_name":"PermissionRequest","tool_name":"ExitPlanMode"}"#))!,
            ancestry: [], termProgram: nil, now: now)
        expect(board.orderedSessions.map(\.key.sessionID) == ["s2", "s1", "c1"],
            "sessions needing you come first, then the newest")
        expect(board.workingCount == 1 && board.needsYouCount == 1, "counts follow phases")
        board.prune(now: now + AgentSessionBoard.doneLifetime + 1)
        expect(board.sessions[AgentSessionKey(agent: .codex, sessionID: "c1")] == nil, "done sessions expire")
        expect(board.sessions.count == 2, "live sessions outlast done ones")
        board.prune(now: now + AgentSessionBoard.staleLifetime + 2)
        expect(board.sessions.isEmpty, "stale sessions expire")
        expect(AgentSession(key: AgentSessionKey(agent: .claude, sessionID: "x"), cwd: "/Users/me/", lastEventAt: now)
            .projectName(home: "/Users/me") == "~", "home reads as ~")
    }

    static func diffStatParses() {
        expect(AgentDiffStat.parse(shortstat: " 3 files changed, 12 insertions(+), 4 deletions(-)\n")
            == AgentDiffStat(insertions: 12, deletions: 4), "full shortstat parses")
        expect(AgentDiffStat.parse(shortstat: " 1 file changed, 1 insertion(+)")
            == AgentDiffStat(insertions: 1, deletions: 0), "insert-only parses")
        expect(AgentDiffStat.parse(shortstat: " 1 file changed, 2 deletions(-)")
            == AgentDiffStat(insertions: 0, deletions: 2), "delete-only parses")
        expect(AgentDiffStat.parse(shortstat: "") == AgentDiffStat(insertions: 0, deletions: 0),
            "a clean tree is zero")
        expect(AgentDiffStat.parse(shortstat: "fatal: not a git repository") == nil, "noise is nil")
        expect(AgentTerminalHint.bundleIdentifier(termProgram: "iTerm.app") == "com.googlecode.iterm2",
            "TERM_PROGRAM maps to a bundle")
    }

    static func roleArgumentMatchesProcessRole() {
        expect(ProcessRole.agentHook.argument == AgentHookCommand.roleArgument,
            "installed hooks name the relay's role")
        expect(AgentHookWire.hookTimeoutSeconds > Int(AgentHookWire.decisionWindow),
            "Claude Code's timeout outlasts the relay's own window")
    }

    // MARK: - Socket

    static func socketCarriesDecisionsAndReportsHangUps() async {
        let tempDir = URL(filePath: "/tmp")
            .appending(path: "valcast-hooks-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        let sockURL = tempDir.appending(path: "agent-hooks.sock", directoryHint: .notDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var hangUps: [UInt64] = []
        var seen: [UInt64] = []
        let server = AgentMCPSocketServer(
            socketURL: sockURL,
            connectionHandler: { line, connection in
                seen.append(connection)
                guard let envelope = AgentHookWire.decodeEnvelope(line) else { return nil }
                if envelope.payload["hold"] != nil {
                    try? await Task.sleep(for: .seconds(5))
                    return AgentHookWire.encodeReply(nil)
                }
                return AgentHookWire.encodeReply(.allow)
            },
            onDisconnect: { connection in hangUps.append(connection) })
        server.start()
        expect(server.isRunning, "hook socket starts")

        let path = sockURL.path
        let reply: AgentPermissionDecision? = await Task.detached {
            guard let fd = AgentMCPBridge.connectSocket(at: path) else { return nil }
            defer { Darwin.close(fd) }
            let envelope = AgentHookWire.Envelope(
                agent: .claude, ancestry: [1], termProgram: nil, payload: .object([]))
            guard AgentMCPBridge.writeAll(fd: fd, data: AgentHookWire.encode(envelope)) else { return nil }
            var buffer = [UInt8](repeating: 0, count: 512)
            let count = Darwin.read(fd, &buffer, buffer.count)
            guard count > 0 else { return nil }
            return AgentHookWire.decodeReply(Data(buffer[..<count]).dropLast())
        }.value
        expect(reply == .allow, "a decision travels back over the socket")

        await Task.detached {
            guard let fd = AgentMCPBridge.connectSocket(at: path) else { return }
            let envelope = AgentHookWire.Envelope(
                agent: .claude, ancestry: [], termProgram: nil,
                payload: .object([.init(key: "hold", value: .bool(true))]))
            _ = AgentMCPBridge.writeAll(fd: fd, data: AgentHookWire.encode(envelope))
            usleep(100_000)
            Darwin.close(fd)
        }.value
        for _ in 0..<50 where hangUps.count < 2 { try? await Task.sleep(for: .milliseconds(20)) }
        expect(Set(hangUps) == Set(seen) && hangUps.count == 2, "every hang-up is reported by connection")
        expect(AgentMCPBridge.connectSocket(at: tempDir.appending(path: "none.sock").path) == nil,
            "no listener means no connection, so the relay exits silently")

        server.stop()
        expect(!FileManager.default.fileExists(atPath: path), "stop unlinks the hook socket")
    }
}
