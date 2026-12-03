# Folder Rules

Native folder automation in Tinycast: Smart Hygiene switches, Smart Auto-Categorize, a nested
condition/action rule engine, live dry-run previews, one-click deduplication, optional on-device
Apple Intelligence sorting, Trash management, and a bounded activity log with one-click Undo.

## Invariants

- **Off by default with zero idle overhead.** `AppSettings.folderRulesEnabled` defaults to `false`.
  While disabled, `FolderRulesCoordinator` registers no `FSEventStream`, starts no periodic timer or
  wake observer, keeps the activity log unloaded in memory, and hides its four launcher commands.
  Toggling off tears down every watcher, task, notification token, and cache immediately.
- **`Model/` is pure Foundation.** No file under `Tinycast/Features/FolderRules/Model/` imports
  AppKit, SwiftUI, PDFKit, or CryptoKit. `FolderRulesTests` compiles the shipped `Model/` files
  verbatim to enforce the boundary.
- **Safe by default, undoable by default.**
  - Templates start disabled so the user can run a read-only preview first.
  - Permanent delete actions are blocked unless `FolderRulesLibrary.allowPermanentDelete` is
    explicitly turned on via a confirmation alert.
  - `Sort with AI` never moves files silently unless `autoApply` is enabled per rule.
  - `FolderSafetyPolicy` refuses system roots (`/`, `/System`, `/Applications`, `/Library`,
    `~/Library`, raw `~`).
  - Every move, rename, trash, and tag mutation records Undo metadata (including the Trash URL
    returned by `FileManager.trashItem(at:resultingItemURL:)`) in a ring-capped log (500 entries).
- **Never touch in-flight downloads.** Files with partial download extensions (`.download`,
  `.crdownload`, `.part`, `.opdownload`, `.partial`, `.filepart`) or changing size/modification time
  are skipped by rules until stable.
- **Bottom-up recursive empty-folder pruning.** `FolderHygienePlanner.planEmptyFolderPrune` walks
  deepest directories first and treats `.DS_Store`-only folders as empty, pruning nested trees and
  newly emptied top-level folders in one pass while respecting the user's keep-folder allowlist and
  never pruning macOS packages (`.app`, `.pages`, `.key`, `.numbers`, `.rtfd`).
- **Streamed hashing and lazy content inspection.** Duplicate detection buckets by byte size first
  (unique sizes are never hashed) and streams SHA-256 in 64 KB chunks inside `autoreleasepool`.
  Plain-text/XML/PDF extraction is bounded and runs only when a rule evaluates a `contents`
  condition or `Sort with AI`.
- **A rule that reads as incomplete never saves.** `FolderRule.firstIssue(allowPermanentDelete:)`
  (pure, in `FolderRuleModels`) flags an empty root group (it would match every file), a blank
  `contains`/`starts with`/`ends with` value, an uncompilable regex, a negative number, an empty
  destination/pattern/Shortcut/script/tag list, and Delete Permanently while it is disallowed. The
  editor marks the offending row and disables Save; the pane's rule row shows the same warning.
- **The editor's Test a File is read-only.** `FolderRulesRunner.explainRule` snapshots one chosen
  item and `FolderRuleEngine.explain` returns every condition's and group's verdict without
  short-circuiting, so each row shows its own ✓/✗ (Hazel's Preview). It never runs an action and
  agrees with `evaluate` by construction; `FolderRulesTests` pins both.
- **Destructive pane actions confirm.** Removing a folder, deleting a rule and clearing the activity
  log each ask through a `confirmationDialog`; a duplicated rule starts disabled so two enabled
  copies never race for the same files.
- **Capability grants stay local.** `folderRulesEnabled` and `folderRulesPaused` have no
  `settings.json` keys and are excluded from settings backups. Only `folderRules.commands`
  participates in settings-file and iCloud shortcut sync.

## Architecture

| Layer    | Files                                                                                                            |
| -------- | ---------------------------------------------------------------------------------------------------------------- |
| `Model/` | `FolderRuleModels`, `SmartCategorizer`, `FolderRuleEngine`, `PatternTokenExpander`, `FolderHygienePlanner`, `FolderRuleActivity`, `FolderRuleTemplates`, `AISortPrompt`, `FolderSafetyPolicy` |
| `Service/` | `FolderRulesStore`, `FileContentInspector`, `FolderAISortService`, `FolderRulesRunner`, `FolderRulesMonitor`   |
| `UI/`    | `FolderRulesCoordinator`, `FolderRulesActivityScreen`, `FolderRulesDedupeScreen`                                 |
| `Settings/` | `FolderRulesSettingsView`, `FolderRuleEditorSheet`, `FolderPreviewSheet`                                      |

## Process boundary

Rules (`folder-rules.json`) and activity (`folder-rules-activity.json`) live in
`AppPaths.applicationSupport()` and stay in sync between the main app and Settings' own process via
`SharedDomain.folderRules` and `SharedDomain.folderRulesActivity`. Read-only dry-run previews run
directly inside Settings; mutating operations (`runFolderRulesAll`, `runFolderRules`,
`undoFolderRuleActivity`, `clearFolderRuleActivity`, `trashFolderDuplicates`) dispatch over
`SettingsAction` so the main app remains the sole engine.

## Editor & pane UX

- **Reading a rule at a glance.** Each rule row shows its name, a one-line condition sentence
  (`RuleConditionGroup.summary`: `all` joins with "and", `any` with "or", nested groups in
  parentheses) and its actions joined by "→". Double-click or **Edit…** opens the editor; the ⋯ menu
  and the context menu hold Duplicate, Move Up/Down and Delete.
- **Condition rows follow Hazel.** "If [all/any/none] of the following conditions are met", then
  attribute → operator → value rows, each with its own − and +. Option-click (or right-click) on + adds
  a nested group, up to three levels deep. A new row starts as `Name contains ""` so it asks for a
  value instead of silently matching. Removing a nested group's last row removes the group.
- **Missing folders.** A watched folder whose path no longer exists shows **Folder Not Found** with a
  **Locate…** button that re-points it, and both previews say so instead of "nothing matches".
- **First run.** With no folders, the Folders section offers the first three templates inline.
  Adding a folder or template whose path is already watched selects the existing one instead.
- **Motion.** `FolderRulesMotion` (in `FolderRuleEditorSheet.swift`) is the feature's only motion
  source: list reflow uses `.smooth(0.26, extraBounce: 0)` and becomes a cut under Reduce Motion;
  rows enter and leave by opacity alone; the ± glyph buttons (`FolderRulesIconButtonStyle`) lift on
  hover and press to 0.95 with `spring(response: 0.16, dampingFraction: 0.9)`. Both sheets apply
  `motionScope()` because a sheet is its own hosting root.

