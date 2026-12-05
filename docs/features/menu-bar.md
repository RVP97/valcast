# Menu Bar Manager

Hide, organize, and search macOS menu bar status icons with native dividers, a floating panel for
notched displays, and optional spacing controls. Code lives in `Valcast/Features/MenuBar/`.

## Invariants

- **Off by default, zero overhead when disabled.** `menuBarEnabled` defaults to `false` and is a
  capability grant excluded from `settings.json` and backups. While off, Valcast installs zero
  status items, zero `NSEvent` monitors, zero timers, and performs zero `CGWindowList`,
  `AXUIElement`, or `ScreenCaptureKit` calls. Disabling the feature tears down every status item
  (restoring normal divider lengths first so no icon stays pushed off-screen), closes the floating
  panel, releases captured `CGImage`s, cancels every task, and removes all monitors.
- **Public APIs only.** Hiding relies solely on `NSStatusItem.length` (sized below half-screen width
  via `MenuBarDividerLengths.collapsedLength(forScreenWidth:)` so macOS 27 `MenuBarAgent` never
  evicts the divider, `20` expanded) with `autosaveName` persistence and safe `CGWindowID(exactly:)`
  conversion for 64-bit macOS 27 virtual status window numbers. Item discovery combines
  `CGWindowListCopyWindowInfo` and `kAXExtrasMenuBarAttribute` (Accessibility) so it works across
  macOS 26 and 27. Floating panel previews use `SCScreenshotManager` (`ScreenCaptureKit`), and
  click/reordering uses `CGEvent` (`Accessibility`). Spacing writes `NSStatusItemSpacing` and
  `NSStatusItemSelectionPadding` via `CFPreferences` in the current-host global domain.
- **The toggle can never be hidden.** `MenuBarVisibilityMachine.dividerLengths(for:)` checks divider
  x-coordinates before collapsing and refuses to set a divider to `10_000` if the user ⌘-dragged it
  to the right of the toggle item.
- **Auto-rehide never interrupts active interaction.** `MenuBarRehidePolicy` holds whenever the
  pointer is in the menu bar or floating panel, a popup menu or status popover is open, click
  forwarding is in flight, or the user is ⌘-dragging.
- **Graceful Screen Recording fallback.** If Menu Bar Panel is selected without Screen Recording
  access, revealing falls back to expanding in place and notifies the user once per enable cycle.
- **Pure `Model/` layer.** `MenuBarSection`, `MenuBarVisibilityMachine`, `MenuBarRehidePolicy`,
  `MenuBarItemParser`, `MenuBarPanelPlacement`, and `MenuBarSpacing` import only `Foundation` and
  `CoreGraphics`; `Tests/MenuBarTests.swift` compiles them verbatim.

## Status items & arrangement

`MenuBarStatusItemsController` creates up to three Valcast-owned `NSStatusItem`s in right-to-left
order on first run (`Valcast.MenuBar.Toggle`, `Valcast.MenuBar.HiddenDivider`, and optionally
`Valcast.MenuBar.AlwaysHiddenDivider`). Users ⌘-drag icons left of the Hidden divider to hide them
or left of the Always-Hidden divider to keep them hidden until Option-click or **Show Always-Hidden
Items**. Right-clicking the toggle opens a context menu with toggle, always-hidden, search, and
Settings shortcuts. **Reset Positions** in Settings (`SettingsAction.resetMenuBarDividers`) clears
the stored `NSStatusItem Preferred Position` defaults and rebuilds the dividers in canonical order.

## Triggers, auto-rehide & event monitoring

`MenuBarEventMonitor` installs only the global/local `NSEvent` masks required by active triggers
(`menuBarShowOnHover`, `menuBarShowOnClick`, `menuBarShowOnScroll`) or an active reveal. When
collapsed with all triggers off, zero monitors are installed. Mouse movement and scroll callbacks
are throttled (`80 ms`) before reaching `MenuBarCoordinator`.

## Floating Menu Bar Panel (notched displays)

When `menuBarDisplayMode == .panel` and Screen Recording is granted, `MenuBarCoordinator` briefly
expands the target divider(s), scans live item frames, captures the visible strip in one off-main
`SCScreenshotManager.captureScreenshot(rect:)` call via `MenuBarItemCapturer` (with per-window
fallback for independent layer-25 windows), re-collapses the real dividers, and displays
`MenuBarPanelController` directly below the menu bar. Clicking an item hides the panel, expands the
real section if needed, re-reads the item's live frame, and posts a left- or right-click `CGEvent`
via `MenuBarClickForwarder`. Closing the panel drops all captured `CGImage` bitmaps once its
fade-out (`Theme.Duration.exit`) ends; it ignores the mouse and reports `isVisible`/`frame` as gone
from the moment the hide starts, so the rehide policy never sees the pointer in a fading panel.
The panel fades in; its items rise into place, staggered from the toggle side (≤ 0.12 s total), and
press with a 0.95 scale. Reduce Motion keeps the fades and drops the rise.

## Search Menu Bar Icons

`CommandID.searchMenuBarIcons` (**Search Menu Bar Icons**, kept distinct from Navigation's **Search
Menu Bar Items** which searches the frontmost app's menus) opens `PaletteMode.menuBarItems`
(`MenuBarSearchScreen`). It scans items on screen open, clears `MenuBarSearchSession` when leaving,
and forwards a left-click (`↵`) or right-click (`⌘↵`) through the same click-forwarding path.

## Spacing

`MenuBarSpacingStore` reads, writes, and resets `NSStatusItemSpacing` and
`NSStatusItemSelectionPadding` in `kCFPreferencesAnyApplication` / `kCFPreferencesCurrentUser` /
`kCFPreferencesCurrentHost`. macOS reads these keys when status items initialize, so menu bar apps
and Control Center must relaunch (or the user logs out and back in) for spacing changes to apply.

## Settings & persistence

The **Menu Bar** tab (`SettingsTab.menuBar`) holds the master switch, an interactive visual **Menu
Bar Layout** board (drag-and-drop or one-click Hide/Show backed by `SettingsAction.moveMenuBarItem`
and `MainAppStatus.MenuBar`), display/panel controls (defaulting to the floating **Menu Bar Panel**),
triggers, auto-rehide delay, spacing sliders, and the three commands (`Toggle Hidden Menu Bar Items`,
`Show Always-Hidden Items`, `Search Menu Bar Icons`).
All preferences except `menuBarEnabled` travel in `settings.json` (`menuBar.*`), backups, and iCloud
Sync; `menuBarEnabled` stays local to this Mac.
