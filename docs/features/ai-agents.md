# AI Agents

Claude Code and Codex sessions in the notch (`Features/AIAgents/`): Claude Code permission prompts
answered from the island, a banner when a turn finishes, and an Agents page listing every session.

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
- **T3 Code sessions are followed, never answered.** T3 Code runs Claude Code and Codex with the
  user's own hooks, and its agents inherit `T3CODE_THREAD_ID`, so `AgentHost.detect` marks them. T3
  Code shows its own approval card, so the relay does not wait on a permission request from one and
  the notch shows the session as Needs you instead of a prompt. Clicking it opens T3 Code, which has
  no link to a single thread.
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
  `AgentDiffStat` and `AgentTerminalHint`.
- **`Service/`**: `AgentHookRelay` (the role), `AIAgentsCoordinator` (owned by `AppCore`; socket,
  prompt waiters with deadlines, the `git diff HEAD --shortstat` run off-main with a 1.5 s bound) and
  `AgentHookConfigService` (file IO, run from the Settings process).
- **`UI/`**: `NotchAgentsView`, the Agents notch page. The closed wings (`.agents` live activity,
  `.agentFinished` HUD) live in `NotchClosedWingsView`, and the optional face in
  `NotchAgentFaceView`; see [notch.md](notch.md).
- **`Settings/`**: `AIAgentsSettingsSection` under Settings › Notch.
