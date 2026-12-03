# Disk Usage Map

Interactive disk space analyzer combining DaisyDisk-style radial sunburst rings, GrandPerspective-style
squarified treemaps, a synchronized sidebar, and a safe Collector Tray for staged Trash cleanup.

## Invariants

- **Zero-cost opt-in.** `AppSettings.diskUsageEnabled` defaults to `false` and is excluded from
  `settings.json` and backups so imports never arm disk scanning commands. While off, all three
  launcher commands (`Disk Usage Map`, `Scan Home Folder Disk Usage`, `Scan Downloads Disk Usage`)
  stay hidden and zero background work runs.
- **Zero idle RAM when closed.** Closing the Disk Usage window cancels any in-flight scan, dismisses
  Quick Look, and drops `DiskUsageSession.tree`, layout caches, and the Collector immediately so the
  entire flat `[DiskNode]` buffer deallocates.
- **No silent permanent deletion.** Staged items always move to the system Trash through
  `FileManager.trashItem(at:resultingItemURL:)` after an explicit `DialogController` confirmation,
  never `rm -rf` and never `NSAlert`.
- **Same-device boundary and firmlink safety.** `DiskBulkScanner` opens directories with
  `O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC`, checks `st_dev` against the scan root's allowed
  device set, skips `/System/Volumes/Data`, `/Volumes`, and synthetic mounts when scanning `/`, and
  tracks visited `(dev, ino)` directory identities so firmlinks and symlinks can never double-count or
  loop.
- **Hard-link deduplication.** Multi-link files (`nlink > 1`) are tracked by `(dev, ino)` so their
  bytes are counted once; subsequent links record zero counted bytes while surfacing the saved total.
- **APFS clone deduplication.** Copies made by Finder, `cp -c` or git worktree tools share blocks, so
  `DiskCloneAccounting` counts a full clone group (`ATTR_CMNEXT_CLONEID`, refcount > 1) once and each
  later member only its `ATTR_CMNEXT_PRIVATESIZE`; the status bar reports the shared total. Without it
  a Mac full of worktrees read 1.14 TB against 770 GB used. Partial clones (refcount 1) still count in
  full, since APFS does not say whom they share with; logical size always counts every copy.
- **Honest APFS volume accounting.** Mounted volume bars show strictly free capacity
  (`volumeAvailableCapacityKey`) separately from APFS purgeable space
  (`volumeAvailableCapacityForImportantUsageKey - volumeAvailableCapacityKey`), and whole-volume scans
  surface hidden/system space and skipped permission-denied folders clearly.

## Architecture

- **`Model/`** (pure Foundation + CoreGraphics, compiled verbatim by `DiskUsageTests`):
  - `DiskUsageTypes.swift`: flat value-type `DiskNode`, `DiskSizeMetric`, `DiskVisualizationMode`,
    `DiskSortOrder`, `DiskVolumeInfo`, `DiskScanProgress`, and fast extension-based package detection.
  - `DiskScanTree.swift`: contiguous BFS-ordered `[DiskNode]` pool with on-demand path reconstruction,
    breadcrumbs, recursive subtree filtering, and immediate post-trash size subtraction.
  - `DiskSunburstLayout.swift`: multi-ring polar geometry and hit-testing, plus
    `DiskSunburstZoomMath`: the zoom transition's geometry. Zooming in sweeps the clicked wedge open
    into the full ring (its rings slide one level inward) while its siblings fade; zooming out folds
    the ring back into its wedge while the parent's other slices fade in.
  - `DiskTreemapLayout.swift`: Bruls-Huizing-van Wijk squarified treemap layout and deepest-tile
    hit-testing.
  - `DiskCollector.swift`: staging tray with ancestor/descendant deduplication so reclaimable totals
    never double-count.
  - `DiskSizeFormat.swift`: Finder-style base-10 byte formatting and `DiskHardLinkAccounting`.
- **`Service/`**:
  - `DiskBulkScanner.swift`: bounded-concurrency `@concurrent` scanner built on Darwin's
    `getattrlistbulk` reading `ATTR_CMN_NAME`, `ATTR_CMN_DEVID`, `ATTR_CMN_OBJTYPE`, `ATTR_CMN_FLAGS`,
    `ATTR_CMN_FILEID`, `ATTR_CMN_ERROR`, `ATTR_FILE_LINKCOUNT`, `ATTR_FILE_ALLOCSIZE`, and
    `ATTR_FILE_DATALENGTH` in 64 KB batches with 20 Hz throttled progress updates.
  - `DiskVolumeProvider.swift`: on-demand mounted volume inspection and quick locations (`Home`,
    `Downloads`, `Applications`, `DerivedData`/`Developer`).
  - `DiskUsageActions.swift`: `NSOpenPanel`, Finder reveal, open, copy path, and `FileManager.trashItem`.
- **`UI/` and `Settings/`**:
  - `DiskUsageCoordinator` owns an `AppWindowController`, `DiskUsageSession`, and
    `DiskUsageQuickLookController`.
  - `DiskSunburstCanvasView` drives the zoom with a `KeyframeAnimator` (0.38 s smooth spring, no
    bounce) only when `DiskUsageSession.lastZoom` says the user zoomed, so a rescan or trash that moves
    the focus jumps; Reduce Motion and the animations switch skip it. Phases and view modes cross-fade.
  - `DiskSunburstCanvasView` and `DiskTreemapCanvasView` draw in SwiftUI `Canvas` with synchronized
    sidebar hover, drag-to-Collector, keyboard shortcuts (`Space` Quick Look, `⌘⌫` Stage, `⌘R` Reveal,
    `⌘⇧R` Rescan, `⌥⌘C` Copy Path, `⌘↑` Zoom Out), and zero system popovers.
  - `DiskUsageSettingsView` exposes opt-in, defaults, Full Disk Access status, and launcher shortcuts.
