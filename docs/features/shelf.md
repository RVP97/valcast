# Shelf

Floating drag-and-drop shelves for temporarily holding, organizing and transforming files, folders,
images, text snippets and links across spaces and windows.

## Invariants

- **Off by default with zero disabled overhead.** `shelfEnabled` defaults to `false`. While off, no
  global or local `NSEvent` monitors are installed, no `NSStatusItem` is created, `shelves.json` is
  not read, all five Shelf commands stay hidden from the launcher (and their hotkeys are refused),
  and toggling the feature off cancels all running operations, closes every shelf panel, dismisses
  Quick Look, removes monitors and the menu bar item, purges the thumbnail cache and unloads
  transient state while leaving pinned shelves persisted on disk.
- **Vision stays out of the main app.** Both OCR (`Copy Text from Image`) and foreground subject
  isolation (`Remove Background`) run in `ClipboardTextHelper` (`ShelfBackgroundRemover`), so Vision
  is never linked into the main binary and its model allocations leave when the helper exits.
- **Staging files are managed; user files are never deleted implicitly.** Dropped browser image
  bytes, promised files and text/RTF snippets are materialized under
  `Application Support/<bundleID>/Shelf/Staging/` with `isManagedFile = true`. Removing or clearing
  items cleans up only unreferenced managed files; user files on disk are touched only by explicit
  actions (`Move to…`, `Rename`, `Move to Trash`).
- **Pinned shelves survive renames and relaunches.** File items store standard macOS bookmark data
  alongside their URLs and resolve stale bookmarks on load.
- **Pure policy stays Foundation-only.** `Features/Shelf/Model/` imports only `Foundation` and is
  compiled directly by `Tests/ShelfTests.swift`.
- **The card animates, the window does not.** `ShelfPanel` has `animationBehavior = .none`. A
  shelf pops in from the cursor and fades out through `ShelfWindowState.isPresented`; a resize grows
  the panel once to the union of the old and new frames, springs `cardInsets` inside it, then settles
  the panel to the card. Never animate the frame with `animator()`: it steps at 50–75 ms.
- **Cross-feature handoff goes through `ShelfCoordinator`.** Other features (such as Notch) hand
  items to Shelf through `ShelfCoordinator.newShelf(with:at:)`, `newShelf(withURLs:at:)`,
  `addToFrontmostShelf(_:)` and `addToFrontmostShelf(urls:)`.

## Behaviour

### Summoning

- **Shake or trigger key while dragging:** `ShelfShakeMonitor` observes global `leftMouseDown`,
  `leftMouseDragged`, `leftMouseUp` and `flagsChanged` events only when
  `shelfEnabled && shelfShakeToSummon`. A drag is confirmed when `NSPasteboard(name: .drag).changeCount`
  advances past the pre-drag baseline and carries types. Pressing the configured trigger key
  (`shelfShakeModifier`, e.g. Shift) after `mouseDown` summons a shelf immediately; shaking the
  cursor (`ShelfShakeDetector`, tuned by `shelfShakeSensitivity`) summons one anytime during a drag
  and enforces a cooldown.
- **Commands & hotkeys:** `New Shelf`, `New Shelf from Clipboard`, `New Shelf from Finder Selection`
  (reading all selected Finder items via Apple Events off-main), `Shelves` (the `.shelves` palette
  screen for focusing, reopening and closing shelves), and `Close All Shelves`.
- **Optional menu bar item (`shelfShowsInMenuBar`):** left-click summons a new shelf near the
  cursor, dropping items onto the icon creates a shelf holding them, and right-click (or ⌃/⌥-click)
  opens a menu listing open shelves, recently closed shelves and Shelf Settings.

### Floating panel & drag-and-drop

- Each shelf is a borderless, non-activating `ShelfPanel` at `.floating` that joins all spaces and
  full-screen auxiliaries, styled with Valcast's `panelScrim` over `GlassEffectView()`.
- Dragging the header or empty body moves the panel and snaps it to visible screen edges via
  `ShelfEdgeSnap`.
- Drops accept files, folders, `NSFilePromiseReceiver` promises, browser image data, web URLs, rich
  text (RTF) and plain text. Multiple shelves can stay open simultaneously.
- A populated shelf opens as a compact fan of aspect-fit page thumbnails (icons stay unframed) over
  a title pill; hovering spreads the fan and reveals the drag grip, close button and options menu.
  Drag-summoned empty shelves dismiss automatically if the drag ends without a drop.
  Clicking the stack or pill expands it to a scrollable List or Grid view (back button, title and
  total size in the header; grid cells show the page, name and size) with `QuickLookThumbnailing`
  previews (bounded by `ShelfThumbnailCache` in two shared tiers, 96 px and 224 px),
  single/multi-selection (`⌘`-click, `⇧`-click, `⌘A`) and native multi-item drag-out.
- Closing a non-pinned shelf that still holds items never dragged out confirms via Valcast's
  `DialogController` and records the shelf in `Recently Closed` so it can be reopened or undone (`⌘Z`).
- With **Auto-Close When Emptied** enabled (`shelfAutoCloseWhenEmpty`), an unpinned shelf closes
  automatically once all of its items have been dragged out.

### Actions & Instant Actions

- **Item actions** (context menu, expanded bottom bar, keyboard shortcuts): Quick Look (`Space`),
  Open (`↵`), Open With, Reveal in Finder, Copy (`⌘C`), Copy Path, Share (`NSSharingServicePicker`),
  AirDrop (`NSSharingService.Name.sendViaAirDrop`), Copy to… / Move to… folder (`NSOpenPanel` or
  recent folders), Copy to iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs/Valcast Shelf`,
  shown only when iCloud Drive exists), Save As…, Rename, Duplicate, Compress to ZIP
  (`/usr/bin/ditto`), Extract Archive (`/usr/bin/ditto` or `/usr/bin/tar`), Resize Images (presets +
  custom dimensions via `ImageIO`), Convert Images (PNG, JPEG, HEIC, TIFF via `ImageIO`), Remove
  Background (out-of-process Vision foreground instance mask), Copy Text from Image (out-of-process
  Vision OCR), Combine into PDF (`PDFKit`), Remove from Shelf (`⌫`) and Move to Trash (`⌘⌫`).
- **Instant Actions:** dragging over an open shelf shows a solid accent drop ring and a floating
  lightning trigger below the card (`shelfInstantActions`, default: AirDrop, ZIP, Copy to Folder,
  Resize). Hovering the trigger fans out a spacious floating grid of targets; dropping on any target
  runs that action directly on the dropped items with in-shelf progress and cancellation.

## Files

| File                                 | Role                                                                 |
| ------------------------------------ | -------------------------------------------------------------------- |
| `Model/ShelfItem.swift`              | Item model, file/media/archive classification, serialization         |
| `Model/ShelfRecord.swift`            | Shelf state, snapshot serialization, close and auto-close policies   |
| `Model/ShelfShakeDetector.swift`     | Pure horizontal-reversal shake state machine and sensitivity presets |
| `Model/ShelfFileNaming.swift`        | Filename sanitization, collision naming and screen-edge snapping     |
| `Model/ShelfInstantAction.swift`     | Instant action catalog, image format specs and resize dimension math |
| `Helper/ShelfBackgroundRemover.swift`| Vision foreground mask subcommand compiled into `ClipboardTextHelper`|
| `Service/ShelfStore.swift`           | Observable store, bookmark resolution, persistence, undo, cleanup    |
| `Service/ShelfShakeMonitor.swift`    | Global/local drag-shake event monitor                                |
| `Service/ShelfDropIngestor.swift`    | Pasteboard/promise ingestion and native multi-item drag-out builder  |
| `Service/ShelfItemActions.swift`     | Off-main ZIP/tar, ImageIO, PDFKit, Vision and file operations        |
| `Service/ShelfFinderReader.swift`    | Apple Events reader for all selected Finder items                    |
| `Service/ShelfThumbnailCache.swift`  | Bounded `QuickLookThumbnailing` preview cache                        |
| `UI/ShelfPanel.swift`                | Non-activating floating panel, keyboard shortcuts, Quick Look hooks  |
| `UI/ShelfDropContainerView.swift`    | AppKit drag-in/drag-out bridge and edge-snapped window dragging      |
| `UI/ShelfWindowController.swift`     | Per-shelf window controller and compact/expanded sizing              |
| `UI/ShelfPanelView.swift`            | Root SwiftUI shelf surface, menus, action bar and progress overlay   |
| `UI/ShelfItemViews.swift`            | Stack preview, list/grid items, Instant Actions strip, inline modals |
| `UI/ShelfQuickLookController.swift`  | Multi-item `QLPreviewPanel` data source and delegate                 |
| `UI/ShelfMenuBarController.swift`    | Optional menu bar icon with drop support and shelf menu              |
| `UI/ShelvesScreen.swift`             | `.shelves` palette screen to focus, reopen or close shelves          |
| `UI/ShelfCoordinator.swift`          | Feature coordinator, public cross-feature API and full teardown      |
| `Settings/ShelfSettingsView.swift`   | Settings › Shelf pane                                                |
