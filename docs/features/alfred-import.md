# Alfred import

Valcast reads an `Alfred.alfredpreferences` bundle directly: snippets, custom web searches (as
Quicklinks) and hotkeys that open one app. Alfred has no export file and no passphrase, so there is
nothing to decode; the import is a parser over the bundle's own JSON and property lists. It is offered
in Settings → Backup and, when Alfred or its preferences are found, as the onboarding import step.

## Invariants

- **`AlfredImport` stays Foundation-only** and reads through an injected `FileSource`, so
  `AlfredImportTests` runs it against an in-memory disk. Never commit a real preferences bundle as a
  fixture; the harness builds its own.
- **Only what maps one-to-one imports.** A hotkey imports when it is the trigger of exactly one
  "Launch Apps / Files" action holding exactly one `.app`, has at least ⌘, ⌥ or ⌃, and fires on press.
  Anything that runs a script, passes text along, or opens several things stays behind rather than
  becoming something that behaves differently.
- **Disabled things stay disabled by not importing them**: a disabled workflow or web search is skipped.
- **Imports merge, never replace.** Snippets dedupe on name and body, Quicklinks land as new entries, and
  an app hotkey whose chord another binding already owns is skipped by `SettingsBackup.applyHotkeys`'s
  usual conflict check.
- **Nothing here asks for Full Disk Access.** Alfred keeps its preferences under Application Support or
  a sync folder the user chose, neither of which is TCC-protected.

## Locating the bundle

`AlfredImport.preferencesBundle(home:source:)` follows Alfred's own lookup:

1. `~/Library/Application Support/Alfred/prefs.json`, key `current`: the bundle in use.
2. The same file's `syncfolders` (and the older single `syncfolder`), with `Alfred.alfredpreferences`
   appended.
3. `~/Library/Application Support/Alfred/Alfred.alfredpreferences`, the unsynced default.

`~` is expanded against the injected home. A folder counts as a bundle when it has the
`.alfredpreferences` extension and is not empty. The user can always pick one by hand.

## Mapping

| Alfred                                                     | Valcast                                                                                    |
| ---------------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| `snippets/<collection>/*.json` (`alfredsnippet`)           | `Snippet`; the collection's `snippetkeywordprefix`/`suffix` wrap the keyword               |
| a snippet marked "don't auto-expand"                       | `Snippet` with no keyword, so it stays searchable but never expands                        |
| `{clipboard}`, `{clipboard:N}`                             | `{clipboard}`, `{clipboard offset=N}`                                                      |
| `{date}`/`{time}`/`{datetime}` with `short…full`           | the plain token                                                                            |
| `{date:<pattern>}`                                         | `{date format="<pattern>"}`                                                                |
| `preferences/features/websearch/prefs.plist` `customSites` | `Quicklink`; `{query}` becomes `{argument}` through `RaycastQuicklinkImport.rewrittenLink` |
| a web search title like `Search Jira for '{query}'`        | `Search Jira`; an untitled one is named after its keyword                                  |
| `workflows/*/info.plist` hotkey → one launched `.app`      | an app hotkey, keyed by the app's bundle identifier                                        |

Other placeholders (`{cursor}`, `{snippet:…}`, `{random:…}`) pass through unchanged. A hotkey's
`hotmod` is Cocoa modifier flags, masked to ⌘⌥⌃⇧ and converted with `KeyShortcut.carbonModifiers`.
An app that is no longer installed has no bundle identifier to bind, so it is counted and reported.

## Layout

`Backup/Model/AlfredImport.swift` is the pure parser: `AlfredImportOptions`, `Result` and
`selecting(_:)`. `Backup/Service/AlfredImportReader.swift` supplies the real disk, resolves app paths to
bundle identifiers and builds the `SettingsBackup.HotkeyBackup`. `BackupActions.importAlfred` reads off
the main actor, then lands snippets and Quicklinks through the same helpers the Raycast import uses.
The Settings pane reaches it over `SettingsWire`'s `BackupSettingsCall.importAlfred`, so the main app
is the one that writes. `Backup/Settings/AlfredImportSection.swift` is the pane's section; onboarding
drives the same `BackupActions` call from `OnboardingModel`.
