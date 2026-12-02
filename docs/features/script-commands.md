# Script Commands

Folders of [Raycast-format script commands](https://github.com/raycast/script-commands) become
launcher commands. Every executable file in a listed folder whose header carries `@raycast.`
metadata is one row, in any language its `#!` line names. The folder stays the source of truth:
Valcast watches it and re-reads it as scripts are added, edited or deleted, and stores nothing about
a script except what every launcher entry keys by its ID.

The feature ships **off**. **Settings → Script Commands** carries the switch, the folder list, the
scripts that loaded, the ones that did not and why, and the **Create Script Command** button.

## Invariants

- **The script's path is its identity.** The entry ID is `script-command:` plus the absolute path, so
  an alias, favorite, visibility flag, ranking and global shortcut follow the file, not its title.
- **`ScriptCommandCoordinator.run(entryID:values:)` is the single funnel** for a launcher row, a
  global shortcut and a deeplink, so the feature switch and `needsConfirmation` can't be bypassed.
  Confirmation lives in the coordinator, never in the runner.
- **Arguments are data, never syntax.** The command text is the script's quoted path plus `"$@"`;
  values reach the script as `$1…$3` through `ShellCommandRunner`'s positional list.
- **Only a clean read frees anything.** A script missing from a folder that listed cleanly, or from
  a folder removed from the list, loses its references. An unreadable (unmounted) folder frees
  nothing, and a script whose header is half-saved counts as present.
- **Only the main app frees references.** Settings' own process reads the same folders for its pane
  but never prunes, since the main app owns the stores those references live in.
- **A remote icon is never fetched.** A launcher row must not reach the network to draw itself, so an
  `http(s)` icon keeps the default tile.
- **`Model/` stays Foundation-only and pure** for `ScriptCommandTests`; the parser is shared with
  the one-shot [Raycast import](custom-commands.md#importing-raycast-scripts).

## Discovery

`ScriptCommandScanner.scan` runs off the main actor (`@concurrent`), one level deep, skipping hidden
files and any `.template.` file (Raycast's own rule: it still has values to fill in). Symlinks are
followed. Only the first 8 KiB of a file is read. A file with no `@raycast.` line is a helper script
and is skipped silently; one that has metadata but is invalid, or is not executable, is listed under
**Not Loaded** with its reason. Scripts sort by title.

`FileSystemWatcher` (FSEvents, one-second latency) watches every listed folder that exists, and each
burst triggers one rescan. A rescan overtaken by a newer one, or by the switch going off, is dropped.

## Header

The header is the comment block at the top of the file (`#`, `//` or `--` lines; blank lines are
fine). It ends at the first line of code, so `@raycast.` text further down is the script's own. When a
key repeats, the last one wins.

| Directive                       | Meaning                                                                         |
| ------------------------------- | ------------------------------------------------------------------------------- |
| `@raycast.schemaVersion`        | required, must be `1`                                                           |
| `@raycast.title`                | required; the row's name                                                        |
| `@raycast.mode`                 | required: `fullOutput`, `compact`, `silent` or `inline`                         |
| `@raycast.packageName`          | the row's owner label; defaults to the folder name                              |
| `@raycast.icon` / `iconDark`    | an emoji, or a file path relative to the script or `~`; a URL is not fetched    |
| `@raycast.currentDirectoryPath` | where it runs; defaults to the script's folder                                  |
| `@raycast.needsConfirmation`    | `true` asks through Valcast's dialog first                                      |
| `@raycast.argument1…3`          | JSON: `type` (`text`, `password`, `dropdown`), `placeholder`, `optional`, …     |
| `@raycast.refreshTime`          | `inline` only: `10s`, `1m`, `12h`, `1d`; floored at ten seconds                 |
| `@raycast.author`, `description` | read, not shown in the launcher                                                |

An argument also takes `percentEncoded` (the value is URL-encoded before the script sees it) and, for
a dropdown, `data: [{ "title", "value" }]`; the field shows the title and the script receives the
value. The deprecated `secure: true` reads as `password`. A gap (`argument2` without `argument1`) or
an unreadable argument rejects the whole script rather than shifting `$n`.

## Running

| Mode         | Behaviour                                                                           |
| ------------ | ----------------------------------------------------------------------------------- |
| `fullOutput` | streams into the Custom Commands output window; Rerun runs the script again         |
| `compact`    | the last line of output in a HUD, or "Ran …" when it printed nothing                |
| `silent`     | nothing on success                                                                  |
| `inline`     | the first line of output becomes the row's subtitle, refreshed while it's visible   |

Any non-zero exit shows an error HUD with the last line of stderr (else stdout), or the exit status.
Terminal colour and OSC escapes are stripped. The palette hides first, restoring focus for every mode
except `fullOutput`, since a script usually acts on whatever app the user was in.

Inline scripts run when due on each launcher open, then on their own `refreshTime` while it stays up,
only the first ten (Raycast's limit), and only those whose arguments are all optional and that don't
ask for confirmation. An inline script without a `refreshTime` runs as `compact`, as in Raycast.

## Creating

**Create Script Command** (a launcher command, and a button in the pane) writes a bash template into
the first listed folder as `new-script-command.sh` (`-2`, `-3`, … when taken), marks it executable and
reveals it in Finder. It never opens the file, since opening an executable script could run it. With
no folder listed it says so and opens the pane.

## Settings and sync

`scriptCommands.commands` (aliases and shortcuts) lives in the [settings file](settings-file.md).
The switch is a capability grant, so it has no key there. The folder list is local: it names paths
on this Mac. Neither the switch nor the folders ride a backup, so neither a settings file nor an
import can make Valcast run scripts.
