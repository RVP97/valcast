# Default Apps

Native macOS default application manager replacing SwiftDefaultApps: inspect and change default
handlers for Web Browser, Email Client, Code & Text Editor, Video/Audio/Image/PDF/Archive/SSH
quick roles, curated and custom file extensions, Uniform Type Identifiers (UTTypes), URL schemes,
any file dropped on the File Inspector, and an app-centric "By Application" view — built on 100%
modern public `NSWorkspace` and `UniformTypeIdentifiers` APIs.

## Invariants

- **Off by default with zero idle cost.** `AppSettings.defaultAppsEnabled` defaults to `false`.
  While disabled, `DefaultAppsCoordinator` registers zero watchers, starts zero timers, performs
  zero LaunchServices scans, and hides both Default Apps launcher commands (`Default Apps` and
  `Switch Default Browser`). Even when enabled, zero background watchers or timers exist: queries
  run off-main strictly on demand while Settings › Default Apps or the Palette screen is open, and
  cached snapshots are released as soon as the view disappears or the palette hides.
- **100% modern public `NSWorkspace` + `UTType` APIs.** No deprecated LaunchServices C functions
  (`LSSetDefaultRoleHandlerForContentType`, `LSCopyAllRoleHandlersForContentType`,
  `LSSetDefaultHandlerForURLScheme`) are used anywhere. All reads and writes go through
  `NSWorkspace.shared.urlForApplication(toOpen:)`, `urlsForApplications(toOpen:)`,
  `setDefaultApplication(at:toOpen:)`, `setDefaultApplication(at:toOpenURLsWithScheme:)`,
  `setDefaultApplication(at:toOpenFileAt:)`, and `setDefaultApplication(at:toOpenContentTypeOfFileAt:)`.
- **`Model/` is pure Foundation.** No file under `Tinycast/Features/DefaultApps/Model/` imports
  AppKit, SwiftUI, or UniformTypeIdentifiers. `DefaultAppsTests` compiles the shipped `Model/`
  files verbatim to enforce the boundary.
- **Batch changes confirm and remain undoable.** Multi-target updates (such as Code & Text Editor
  across 13 extensions or "Make Default for All Supported" in By Application) preview the exact
  count and affected targets before applying and push every succeeded change with a previous
  handler onto a bounded session `DefaultAppUndoStack` for one-click restoration. Web Browser
  synchronizes `http`, `https`, and `public.html` together in a single action and is also undoable.
- **Protected system types fail gracefully.** When macOS refuses to reassign a protected UTType or
  scheme, `DefaultAppsService` preserves the per-target `NSError.localizedDescription`, succeeds
  for the remaining targets in a batch, and reports the failure clearly without losing undo state
  for the targets that succeeded.
- **Opt-in stays local.** `defaultAppsEnabled` has no `settings.json` key and is excluded from
  settings backups (`SettingsBackupCoverage.deliberatelyExcluded`).

## Architecture

| Layer       | Files                                                                                                                                                  |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `Model/`    | `DefaultAppDescriptor`, `DefaultAppTarget`, `DefaultAppRole`, `DefaultAppsCatalog`, `DefaultAppAssociation`, `DefaultAppsSearch`, `DefaultAppChangeHistory` |
| `Service/`  | `DefaultAppsService`, `DefaultAppsSession`                                                                                                             |
| `UI/`       | `DefaultAppsCoordinator`, `DefaultAppsScreen`, `DefaultAppPickerScreen`                                                                                |
| `Settings/` | `DefaultAppsSettingsView`, `DefaultAppPickerMenu`, `DefaultAppsFileInspectorView`, `DefaultAppsByAppSectionView`                                       |

## Surfaces & Commands

- **Settings › Default Apps:**
  - **Quick Roles:** 1-click switchers for Web Browser (`http` + `https` + `.html`), Email Client,
    Code & Text Editor (13 extensions with change-count preview and batch confirmation), Video
    Player, Audio Player, Image Viewer, PDF Viewer, Archive Utility, and Terminal & SSH.
  - **File Inspector:** Drop or pick any file to inspect its exact `UTType`, extension, supertypes,
    per-file handler vs content-type handler, and all registered candidates, with separate pickers
    for "All files of this type" and "Only this file".
  - **File Extensions & UTTypes:** Searchable, category-filtered browser (Code, Documents, Images,
    Video, Audio, Archives, Data) plus custom extension/UTI lookup and "Choose Other App…".
  - **URL Schemes:** Searchable list of common schemes plus custom scheme lookup.
  - **By Application:** Pick any installed app to see every type & scheme it currently handles vs
    can also handle, with selective one-click assignment or "Make Default for All Supported".
  - **Session Undo:** Banner displaying the latest action, any macOS refusal details, and one-click
    Undo.
- **Launcher & Palette (`PaletteMode.defaultApps`, `PaletteMode.defaultAppPicker`):**
  - `Default Apps`: Search any role, extension (`.json`, `.mkv`), UTType, URL scheme (`mailto`,
    `http`), or custom token and switch its default app inline with `↵` or `⌘K`.
  - `Switch Default Browser`: Opens the inline browser switcher directly to update `http`, `https`,
    and `.html` in one keystroke.
