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
