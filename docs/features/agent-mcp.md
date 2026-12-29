# Local Agent MCP Server

Valcast ships a built-in local [Model Context Protocol](https://modelcontextprotocol.io) server
(`Features/AgentMCP/`) so local AI agents (Claude Code, Codex, Cursor, T3 Code, OpenCode, Windsurf)
can read, enable, disable, configure, create, edit, delete, and run everything in the app.

## Invariants

- **The main app is the hub.** Only the main app opens live stores, mutates `AppCore`, registers
  hotkeys, and starts or stops engines. The `--role=mcp` process (`AgentMCPBridge`) is a stateless
  Foundation-only stdio relay over the per-channel UNIX domain socket (`~/.config/valcast/mcp.sock`,
  `0600` user-only).
- **Per-channel isolation.** Debug builds bind `~/.config/valcast-dev/mcp.sock` and default HTTP
  port `4964`; release builds bind `~/.config/valcast/mcp.sock` and default HTTP port `4963`.
- **No secrets leave the app.** API keys and outgoing MCP credentials are accepted on write and
  stored in Keychain (`KeychainSecretStore`), never returned in list or status responses.
- **Loopback HTTP is opt-in and authenticated.** Disabled by default (`agentMCPHTTPEnabled`); when
  enabled, binds `127.0.0.1` only, rejects any request carrying an `Origin` header, and requires
  `Authorization: Bearer <token>` from `~/.config/valcast/mcp-token` (`0600`).
- **Local capability switches stay out of backups.** `agentMCPEnabled`, `agentMCPHTTPEnabled`, and
  `agentMCPHTTPPort` are excluded from backups so an imported archive never enables remote control
  or opens a port.
- **`Model/` stays Foundation-only.** `AgentMCPTests` compiles the shipped models and exercises a
  live UNIX socket round-trip.
- **The socket server is shared.** `AgentMCPSocketServer` also serves AI Agents' hook socket
  through its `connectionHandler` initializer; a change to its framing reaches both
  ([ai-agents.md](ai-agents.md)).

## Connecting an Agent

Open **Settings → General → Agent MCP Server** for one-click copyable setup snippets, or configure
manually:

### Stdio (`--role=mcp`, recommended)

```bash
claude mcp add valcast -- '/Applications/Valcast.app/Contents/MacOS/Valcast' --role=mcp --launch
```

`mcpServers` JSON (Cursor, Claude Desktop, T3 Code, Windsurf):

```json
{
  "mcpServers": {
    "valcast": {
      "command": "/Applications/Valcast.app/Contents/MacOS/Valcast",
      "args": ["--role=mcp", "--launch"]
    }
  }
}
```

Pass `--launch` to automatically start Valcast in the background if it isn't running yet.

### CLI Companion (`--role=ctl` / `valcast ctl`)

The same local UNIX socket powers a one-shot JSON CLI (`AgentCTLBridge`) for shell scripts and
terminals:

```bash
alias valcast='/Applications/Valcast.app/Contents/MacOS/Valcast'
valcast ctl search "safari" --limit 5
valcast ctl run "safari"
valcast ctl run --command command:weather
valcast ctl status --launch
valcast ctl commands
```

### Streamable HTTP (optional)

Enable **HTTP Endpoint** in **Settings → General → Agent MCP Server**, then send JSON-RPC 2.0
`POST` requests to `http://127.0.0.1:4963/mcp` with `Authorization: Bearer <token>`.

## Tools & Resources

### Resources

- `valcast://status` — live status, permissions, counts, and engine states
- `valcast://features` — all toggleable features and enabled states
- `valcast://settings` — complete settings snapshot (`settings.json` + extra `AppSettings` keys)
- `valcast://commands` — all built-in commands, system actions, window commands, and Settings tabs

### Tools (20)

| Tool | Controls |
| --- | --- |
| `valcast_get_status` | Live status, permissions, endpoints, counts, running engines |
| `valcast_list_features` | Every toggleable feature key, state, Settings tab, and required permission |
| `valcast_set_features` | Batch enable/disable any feature (including capability/consent switches) |
| `valcast_get_settings` | Read all 294 `settings.json` keys + extra `AppSettings` keys |
| `valcast_set_settings` | Atomic flat or nested updates across all settings + conflict-free hotkey commit |
| `valcast_settings_file` | Start, stop, reload, or inspect `~/.config/valcast/settings.json` |
| `valcast_launcher_items` | Search/configure items (shortcut/alias/visible/favorite), hotkeys, HyperKey, fallbacks, ranking |
| `valcast_run_command` | Execute any `CommandID`, `SystemAction`, app, deep link, Settings tab, or launcher entry |
| `valcast_quicklinks` | Full CRUD + duplicate/open/pin/enable |
| `valcast_snippets` | Full CRUD + paste/expand |
| `valcast_custom_commands` | Full CRUD + run with arguments |
| `valcast_notes` | Full CRUD + rename/trash/select/show/hide |
| `valcast_window_management` | Window commands, custom sizes, layouts, and rooms |
| `valcast_folder_rules` | Watched folders, rules, manual runs, and activity log / undo |
| `valcast_quick_actions` | Custom AI quick actions CRUD and target language |
| `valcast_ai_and_mcp` | AI connections (Keychain API keys), default model, chat presets, chats, CLI refresh, outgoing MCP servers |
| `valcast_extensions` | Raycast extension list, install (folder/GitHub), update, uninstall, preferences, appearance, run |
| `valcast_clipboard` | List, search, get, add text, copy, pin, delete, clear |
| `valcast_utilities` | Timers, Keep Awake, File Search, Calendar, Dictation models, Audio, Bluetooth, Keystroke Overlay, Idle Apps, Menu Bar, Keyboard Clean, Scratchpad Calc, Disk Usage, Palette, Settings, Updates, HUD |
| `valcast_backup_sync` | Backup export/import, Raycast/Alfred import, and iCloud Sync controls |
