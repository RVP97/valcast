# Valcast documentation

Start with [`AGENTS.md`](../AGENTS.md) at the repo root. It is the short version, and it links here for
anything that needs more than a line.

Each document below has one job and one trigger: the change that obliges you to edit it. A document that
contradicts the code is a defect, so fix it in the commit that made it wrong.

| Document                           | Covers                                                                                                  | Edit it when                                    |
| ---------------------------------- | ------------------------------------------------------------------------------------------------------- | ----------------------------------------------- |
| [architecture.md](architecture.md) | How the app is wired: the layers, who owns what, the windows, the Observation model, the folder tree    | a layer boundary, an owner, or the tree changes |
| [standards.md](standards.md)       | How code here is written: posture, naming, style, concurrency, performance budgets, comments            | a convention changes, or a check is added       |
| [testing.md](testing.md)           | How to verify a change: the definition of done, the harnesses, purity checks, budgets, the manual sweep | a harness moves, or a budget changes            |
| [development.md](development.md)   | The local loop: setup, build, dev channel, editor, format/lint, generated data                          | the local toolchain changes                     |
| [release.md](release.md)           | How a build reaches a user: packaging, PR review, releases, the Homebrew casks                          | the pipeline changes                            |
| [signing.md](signing.md)           | The local self-signed identity, the release Developer ID and notary secrets                             | the signing setup changes                       |
| [ui.md](ui.md)                     | The design system: tokens, panel chrome, row grammar, glass, dialogs and HUDs                           | a token or a presentation rule changes          |
| [native-extensions-rfc.md](native-extensions-rfc.md) | Architectural RFC for Native Valcast Extensions (manifest, IPC runtime, capabilities, first-party specs) | the native extension architecture evolves       |

## Features

One document per feature, covering its invariants and internals. A few span more than one source
folder: `palette.md` covers `Valcast/Palette/`, `backup.md` covers two. Every one of them **must**
open with an `## Invariants` section; read it before changing anything in that area.

[palette](features/palette.md) ·
[launcher](features/launcher.md) ·
[AI providers and chat](features/ai.md) ·
[AI agents](features/ai-agents.md) ·
[local Agent MCP](features/agent-mcp.md) ·
[MCP servers](features/mcp.md) ·
[quick actions](features/quick-actions.md) ·
[dictation](features/dictation.md) ·
[clipboard](features/clipboard.md) ·
[calculator](features/calculator.md) ·
[calendar](features/calendar.md) ·
[camera](features/camera.md) ·
[emoji](features/emoji.md) ·
[dictionary](features/dictionary.md) ·
[file search](features/file-search.md) ·
[screen capture](features/screen-capture.md) ·
[menu bar](features/menu-bar.md) ·
[menu search](features/menu-search.md) ·
[browser](features/browser.md) ·
[notes](features/notes.md) ·
[snippets](features/snippets.md) ·
[quicklinks](features/quicklinks.md) ·
[Apple Shortcuts](features/apple-shortcuts.md) ·
[script commands](features/script-commands.md) ·
[hotkeys](features/hotkeys.md) ·
[deeplinks](features/deeplinks.md) ·
[navigation](features/navigation.md) ·
[window management](features/window-management.md) ·
[window layouts](features/window-layouts.md) ·
[rooms](features/window-rooms.md) ·
[custom commands](features/custom-commands.md) ·
[keep awake](features/keep-awake.md) ·
[timers](features/timers.md) ·
[processes and ports](features/processes.md) ·
[contacts](features/contacts.md) ·
[1Password](features/one-password.md) ·
[notch](features/notch.md) ·
[shelf](features/shelf.md) ·
[folder rules](features/folder-rules.md) ·
[mouse scroll](features/mouse-scroll.md) ·
[disk usage](features/disk-usage.md) ·
[bluetooth](features/bluetooth.md) ·
[system stats](features/system-stats.md) ·
[audio](features/audio.md) ·
[keystroke overlay](features/keystroke-overlay.md) ·
[idle apps](features/idle-apps.md) ·
[default apps](features/default-apps.md) ·
[keyboard clean](features/keyboard-clean.md) ·
[window gestures](features/window-gestures.md) ·
[scratchpad calc](features/scratchpad-calc.md) ·
[file preview](features/file-preview.md) ·
[uninstall](features/uninstall.md) ·
[backup](features/backup.md) ·
[settings file](features/settings-file.md) ·
[iCloud sync](features/icloud-sync.md) ·
[Raycast import](features/raycast-import.md) ·
[Alfred import](features/alfred-import.md) ·
[Raycast extensions](features/extensions.md) ·
[updates](features/updates.md) ·
[support](features/support.md) ·
[performance](features/performance.md)

## Contributing

[`CONTRIBUTING.md`](../CONTRIBUTING.md) covers the workflow: what to open, what to test, what a PR needs.
[`SECURITY.md`](../SECURITY.md) covers vulnerability reports.
