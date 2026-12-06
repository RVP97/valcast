# AI Agents

Claude Code and Codex sessions in the notch (`Features/AIAgents/`): Claude Code permission prompts
answered from the island, a banner when a turn finishes, and an Agents page listing every session.
T3 Code's threads (Claude, Codex, Antigravity, DeepSeek or any other provider) join them with no hooks,
read from T3 Code's own database.

## Invariants

- **Valcast never allows anything on its own.** Only an Allow, Always Allow or Deny click produces a
  decision. A prompt nobody answers within `AgentHookWire.decisionWindow` (40 s), a relay that hangs
  up, the Terminal button and turning the feature off all reply `{}`, so Claude Code falls back to
  its own prompt.
- **Off by default, nothing listening while off.** `notchAIAgentsEnabled` defaults to `false`; the
  socket is bound only while it and `notchEnabled` are both on. The relay exits silently, with no
  output, when the socket is absent, so installed hooks cost one short process per event.
- **The relay is a role and stays Foundation-only.** `--role=agent-hook` (`AgentHookRelay`) reads
  one payload, writes one frame and waits for a reply only for `PermissionRequest`. Valcast's own
  code is the only thing it runs.
- **Hook config edits are exact and reversible.** Install appends one group per event to
  `~/.claude/settings.json` and one top-level `notify` line to `~/.codex/config.toml`; Remove strips
  only handlers whose command carries `--role=agent-hook`, and drops containers it left empty. Key
  order, number spelling and every other hook survive (`AgentJSON`). Every write is previewed first.
  A file Valcast cannot parse, or a Codex `notify` it does not own, is never touched.
- **The switch stays out of backups and sync.** `notchAIAgentsEnabled` opens a socket, so it is in
  `SettingsBackupCoverage.deliberatelyExcluded` and has no sync scope. It is in `settings.json`.
- **Never steals focus.** The prompt card opens the notch, which cannot become key; Open Terminal is
  the only action that activates another app, and only on a click.
- **T3 Code sessions are followed, never answered.** T3 Code shows its own approval and question
  cards, so a T3 Code thread is only ever Needs approval or Has a question, never a notch prompt, and
  the relay never waits on a permission request whose hook inherited `T3CODE_THREAD_ID`. Clicking a
  thread opens it in T3 Code.
- **T3 Code's database is read, never written.** It is internal and undocumented, so it is opened
  `SQLITE_OPEN_READONLY` with a 250 ms busy timeout, one statement per open, and every column the
  query names is checked with `pragma_table_info` first. Anything missing, busy or renamed reads as
  unavailable: no sessions, no log line, and the hooks carry on as before.
- **Nothing watches T3 Code unless it runs.** `T3CodeMonitor` exists only while the socket does, and
  arms its file watchers only while an app with T3 Code's bundle ID runs; it learns of launches and
  quits by observing `NSWorkspace.runningApplications` (launch notifications miss a T3 Code that was
  already running while our own launch was still filling that list in), and of writes from the database's and WAL's vnode events.
  No timer polls.
- **The database owns T3 Code's threads.** While a read succeeds, hook events carrying a
  `T3CODE_THREAD_ID` are ignored and any session they made is dropped, so a thread never shows twice.
  A thread removed from the list stays away until it has new activity.
- **`Model/` stays Foundation-only** and is compiled by `Tests/AIAgentsTests.swift`.

## Hook contract

Source: the Claude Code hooks reference (`code.claude.com/docs/en/hooks`) and Codex's
`config.toml` reference. Claude Code runs `<Valcast> --role=agent-hook --agent=claude` for
`SessionStart`, `UserPromptSubmit`, `PreToolUse` (matcher `*`), `PermissionRequest` (matcher `*`),
`Notification`, `Stop`, `StopFailure` and `SessionEnd`, each with `timeout: 60`, and passes the event
JSON on stdin. `StopFailure` replaces `Stop` when an API error ends the turn; the session shows as
Stopped on an error, with the error line Claude Code showed, and no completion banner.

A `PermissionRequest` decision prints
`{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}`;
Always Allow adds `updatedPermissions` with the `addRules` suggestion Claude Code offered, and Deny
uses `"behavior":"deny"` with a `message`. No decision prints nothing and exits 0.
`AskUserQuestion` and `ExitPlanMode` cannot be answered by a hook, so they show as "Needs you" with
Open Terminal.

Codex runs `notify = ["<Valcast>", "--role=agent-hook", "--agent=codex"]` and appends the
`agent-turn-complete` JSON as the last argument; it only marks a turn done.

## T3 Code

`T3CodeMonitor` reads `~/.t3/userdata/statev2.sqlite` (WAL mode) through `T3CodeDatabaseReader`,
at most once per 250 ms window however fast T3 Code writes, off-main, and applies the result only
while still watching. The query, built for T3 Code's own indexes (milliseconds on a multi-gigabyte database), takes
each listed, unarchived, top-level thread that has a run in `preparing`, `starting`, `running` or
`waiting`, a `pending` runtime request, or a run completed within `AgentSessionBoard.doneLifetime`:

- `orchestration_v2_projection_threads`: title, `provider_instance_id`, and `payload_json`'s
  `worktreePath` and `lineage.parentThreadId` (a subagent's parent; those threads are left out).
- `orchestration_v2_projection_runs`: the highest `ordinal` that is not `queued` or `rolled_back`.
- `orchestration_v2_projection_runtime_requests`: the newest `pending` one; `user_input` is a
  question, every other kind an approval.
- `projection_projects`: the project's title, and its `workspace_root` when there is no worktree.

The status literals come from T3 Code's schema (`OrchestrationV2RunStatus`, and the runtime request's
`pending | resolved | expired | cancelled`) and match its own partial indexes. `T3CodeThreadEngine`
maps a row to working, Needs approval, Has a question, done or stopped on an error; a provider
instance reads as Claude, Codex, Antigravity or DeepSeek (`codex_codexdeepseek` is DeepSeek), or its
own ID capitalised. A thread that turns done between two reads gets the completion banner.

T3 Code's desktop app opens `t3code://threads/<environment>/<thread>` (`promptLinkAppPath` in its
bundle), with each segment encoded as `encodeURIComponent` does and the environment ID read from
`~/.t3/userdata/environment-id`. Without that file, the click only brings T3 Code forward.

## IPC

The relay connects to `~/.config/valcast[-dev]/agent-hooks.sock` (`AppPaths.agentHookSocket`),
served by the shared `AgentMCPSocketServer`, and writes one line:
`{"v":1,"agent":…,"ancestry":[pids],"term":TERM_PROGRAM,"payload":{…}}`, plus `"host":"t3code"` and
`"thread"` for a T3 Code session. The main app replies
`{"decision":"allow|deny|alwaysAllow"}` or `{}` to a permission frame and nothing to the rest. The
ancestry (parent PIDs via `sysctl`) and `TERM_PROGRAM` are how Open Terminal finds the window's app.

## Architecture

- **`Model/`**: `AgentHost` (terminal or T3 Code), `AgentJSON` (order-preserving JSON), `AgentHookEvent` and `AgentToolSummary`
  (payload decoding), `AgentHookWire` (frames and Claude output), `AgentHookInstallEngine`
  (settings.json and config.toml edits), `AgentSessionBoard` (sessions, prompts, completion, and
  the `AgentBoardTally` the notch's agent face reads),
  `AgentDiffStat`, `AgentTerminalHint`, `T3CodeDatabaseReader` (the read-only SQLite query) and
  `T3CodeThreadEngine` (rows to threads, provider names, thread links).
- **`Service/`**: `AgentHookRelay` (the role), `AIAgentsCoordinator` (owned by `AppCore`; socket,
  prompt waiters with deadlines, the `git diff HEAD --shortstat` run off-main with a 1.5 s bound),
  `T3CodeMonitor` (T3 Code's launches, quits and database writes) and `AgentHookConfigService`
  (file IO, run from the Settings process).
- **`UI/`**: `NotchAgentsView`, the Agents notch page. The closed wings (`.agents` live activity,
  `.agentFinished` HUD) live in `NotchClosedWingsView`, and the optional face in
  `NotchAgentFaceView`; see [notch.md](notch.md).
- **`Settings/`**: `AIAgentsSettingsSection` under Settings › Notch. Its T3 Code row runs one read of
  its own in the Settings process to say Not running, Following N threads, or that it couldn't read.
