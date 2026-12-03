# Navigation

Commands that move you somewhere rather than changing something, behind one switch:
**Switch Windows** raises any open window of any running app, **Switch Windows Backwards** walks the
same list the other way, and **Search Menu Bar Items** presses any item in the front app's menu bar. The second has its own page,
[menu-search.md](menu-search.md), because its internals are a menu walk; this page owns the
switcher and the pane the two share.

Ships **off**. Settings › Navigation is the switch, and while it is off none of them is in the
launcher and a still-recorded shortcut for any does nothing.

## Invariants

- **The sweep is synchronous, and that is deliberate.** `WindowSwitchSweep.snapshot` visits apps and
  their windows (one level, two AX reads each), where the menu walk descends a tree. A
  `Task.detached` here would buy a "Reading windows…" state nobody would ever see, and cost a
  revision counter to keep superseded sweeps from publishing. `WindowInventory` made the same call.
- **A live `AXUIElement` never leaves the main actor, and never outlives the show.** The pure entry
  carries a `handle`; `WindowSwitchSession` holds the `handle → Element` table `@ObservationIgnored`
  and drops it in `reset()`, which `hidePalette` and every mode change call. So every open sweeps
  anew (`WindowSwitchCoordinator.load()`, through `PaletteCoordinator.onScreenOpening`), and a
  screen restored inside the Pop to Root window lists today's windows, not an empty snapshot.
- **Nothing in `Model/` knows what a window is.** `WindowSwitchEntry` takes `appRank` as a number
  someone else measured, so `WindowSwitchOrder` and `WindowSwitchQuery` stay Foundation-only and the
  harness compiles the shipped sources.
- **The order is total.** `(isMinimized, appRank, appName, handle)`, so a sweep that enumerated apps
  in a different order sorts identically, and minimized windows are always one run at the end rather
  than interleaved.
- **Accessibility is gated twice**, on open and again on activate: a grant revoked while the palette
  is open must not reach `AXUIElementPerformAction`. The open gate sits in both `show()` and
  `load()`, because a restore reaches `load()` alone.
- **Activation hides with `restoreFocus: false`.** Restoring focus reactivates the displaced app,
  which races the raise and can land on the wrong window (the same reason a Space command does it).
- **The overlay owns its own `WindowSwitchSession`.** The palette resets the shared one on every
  mode change, which would drop the element table under a held chord. The overlay's session lives on
  `WindowSwitchOverlayController` and is reset only once its panel has faded out.
- **A thumbnail is applied only to the show that asked for it.** Every show and every dismissal bumps
  a generation, and a picture lands only if the overlay is still up, its generation still current and
  the row's window number still the one it was captured for (a handle names a row within one sweep).
- **The overlay's key tap exists only while the overlay is up**, and passes through every key it does
  not map, so a chord on any key other than Tab still reaches its own hotkey.
- **`AXWindowAccess` stays the one AX window layer.** `minimize`, `unminimize` and `focus` live
  there rather than in a second AX shim, and Window Layouts brings its frontmost window forward
  through `focus`.

## How it is put together

| Piece                               | Holds                                                              |
| ----------------------------------- | ------------------------------------------------------------------ |
| `Model/WindowSwitchEntry.swift`     | one row: handle, app, title, minimized, rank, search fields        |
| `Model/WindowSwitchOrder.swift`     | the MRU sort, pure and total                                       |
| `Model/WindowSwitchPolicy.swift`    | which windows the sweep offers, pure                               |
| `Model/WindowSwitchQuery.swift`     | ranking over `SearchRelevance`, capped at 200 rows                 |
| `Service/WindowZOrder.swift`        | the one `CGWindowList` call: per-pid front rank                    |
| `Service/WindowSwitchSweep.swift`   | the AX sweep, and the live element table it hands back             |
| `Service/WindowSwitchSession.swift` | the observable state: snapshot, filtered rows, elements, exits     |
| `UI/WindowSwitchCoordinator.swift`  | show, activate, the ⌘K actions, the switch, the failure reports    |
| `UI/WindowSwitchScreen.swift`       | the `PaletteScreen` conformance, the ⌘K menu, the two empty states |
| `UI/WindowSwitchList.swift`         | the list and its row: app icon, title, app name                    |
| `Model/WindowSwitcherStyle.swift`   | overlay or palette list, the `windowSwitcherStyle` preference      |
| `Model/WindowSwitchGrid.swift`      | the overlay's columns, wrapping moves and thumbnail aspect fit     |
| `Model/WindowSwitchOverlayKey.swift`| key code → overlay command, and where a show opens its selection   |
| `Model/WindowSwitchKeyMap.swift`    | which keys type Q and W on the layout, and the chords' own keys    |
| `Model/WindowSwitchPointerGate.swift`| hover selects only after the pointer itself moves                 |
| `Service/WindowSwitchKeyTap.swift`  | the HID-level key tap that runs only while the overlay is up       |
| `Service/WindowThumbnailCapture.swift` | the `@concurrent` ScreenCaptureKit capture, streamed per window |
| `UI/WindowSwitchOverlayController.swift` | the panel, its own session, selection, thumbnails and cache   |
| `UI/WindowSwitchOverlayView.swift`  | the glass grid, its tile and the Screen Recording hint             |

## Recency without a private symbol

The MRU order comes from the window server's own front-to-back list: one
`CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`, keeping
layer 0 (the normal window band, not the menu bar, Dock or overlay panels) and recording where each
pid first appears. Only `kCGWindowName` is permission-gated, and titles come from AX instead, so the
call needs no Screen Recording grant.

The rank is therefore **per app, not per window**: mapping a `CGWindowID` onto an `AXUIElement` needs
the private `_AXUIElementGetWindow`, and the app's own `kAXWindowsAttribute` order already gives the
windows inside one app front-to-back. [Rooms](window-rooms.md#invariants) do resolve that symbol, in
`AXWindowAccess.windowID(of:)`, because a parked window's way back must outlive its element; the
switcher keeps its per-app rank, which needs nothing private. An app with nothing on screen (everything minimized, or every
window on another Space) gets no rank at all and sorts after the ranked ones by name.

The alternative was a long-lived `NSWorkspace.didActivateApplicationNotification` observer with its
own LRU and its own lifetime. This needs neither, and it is right on the first summon after launch
rather than after the user has switched apps once.

## The sweep

`WindowSwitchSweep` walks `WindowInventory.candidates()` (regular-policy, non-terminated, not us)
and takes every window `WindowSwitchPolicy` accepts: a standard-subrole one, or a minimized one that
still has a minimize button. That is looser than
`WindowInventory.eligibleFrame` in two ways that both matter here: a **minimized** window is exactly
what a switcher is for, and a window on another Space reports no frame until it is raised, so
requiring one would hide it.

**A minimized window changes subrole.** Finder and Transmission report their minimized windows as
`AXDialog`, not `AXStandardWindow`, and back to `AXStandardWindow` when restored, so a subrole test
alone drops exactly the rows a switcher exists for. A sheet cannot minimize, so the minimize button
is what still tells a minimized window from a real dialog. The policy is Foundation-only, so the
harness covers the rule rather than the attribute reads.

Each element gets a 0.2 s messaging timeout, the same as the layout inventory and the menu walk, so
one hung app cannot stall the summon.

The app icon rides on the entry as a `FileIconStamp` and its bundle URL, and the row draws it through
`EntryIconView(source: .file(stamp:))`, so `IconCache` decodes once per app however many windows it
contributes.

## Stepping with the shortcut

Pressed again while the switcher is open, its shortcut steps the selection down the list instead of
closing the palette; the first step lands on the window behind the current one. Switch Windows
Backwards opens the same list and steps up it, wrapping to the last window, so the two interleave
like ⌘Tab and ⌘⇧Tab. A step made with the chord's modifiers still held arms one `flagsChanged`
local monitor, and letting go switches to the selection, as ⌘Tab does. The first armed step's
modifiers are the ones that count, so letting go of ⇧ alone mid-walk switches nothing. A single press never arms it, so pressing once and typing still
searches; Escape hides the palette, and the next modifier change finds it gone and switches
nothing.

## The overlay

**Settings › Navigation › Switcher style** picks how a _held_ chord shows the windows:
**Window previews** (`windowSwitcherStyle = .overlay`, the default) or **Palette list** (`.palette`, the
behaviour above). The overlay needs a chord to let go of, so `show()` takes it only when one of ⌘⌥⌃⇧
is down at the press; a launcher row, a deeplink or a chord-less shortcut still opens the palette list,
which is also where typing to search lives.

- **It opens on the window behind the front one** (the last, for Switch Windows Backwards), like ⌘Tab.
  Tab and ⇧Tab step and wrap; the arrows walk the grid, wrapping by row and column; ↵ or letting go of
  every modifier the chord was pressed with raises the selection through the same `raise` the palette
  uses. Escape closes it. **W** presses the selected window's close button and drops its row; **Q**
  quits its app, whose rows leave when it exits. A click on a tile switches to it (the host accepts
  the first mouse, as the panel is never key).
- **Hovering a tile selects it**, as in AltTab, but only once the pointer itself has moved:
  `WindowSwitchPointerGate` compares `NSEvent.mouseLocation` with the last point it allowed, so a
  cursor resting under the panel as it appears, or a grid scrolled under a still cursor, never steals
  the selection. The grid scrolls only for keys and a show (`WindowSwitchOverlayModel.reveal`), never
  for hover, so revealing a tile cannot hand the next hover to the one beneath.
- **Keys go through `WindowSwitchKeyTap`**, a `.cghidEventTap` on its own thread that runs only while
  the overlay is up. At the HID level it sees Tab before the Carbon hotkey would, so a held ⌥Tab steps
  once, never twice. It consumes the keys `WindowSwitchOverlayKey` maps and passes every other key on.
  Tab, the arrows, ↵ and Escape are matched by key code; **Q and W by the letter** the ASCII-capable
  layout types there (`WindowSwitchKeyMap`, built at each show from
  `ASCIIKeyboardLayout.baseCharacters`), so AZERTY's Q quits where it prints, and a layout typing
  neither letter falls back to the US positions. The tap swallows the chord's own key too, so the
  Switch Windows (and Backwards) shortcuts' keys come from `HotKeyManager` and are matched first:
  a chord on Q, W, Escape or an arrow keeps stepping while held, and ⇧ on a chord that lacks it steps
  back. Releasing the chord is read from
  `flagsChanged`. A chord tapped and let go before the tap installed never reports a release, so once
  installed the tap checks `CGEventSource.flagsState` and switches at once if the chord is gone. A tap
  that cannot be created closes the overlay and opens the palette list instead.
- **The panel is a `HUDPanel` that takes clicks**: never key, non-activating, at `.palette`, sized from
  `WindowSwitchOverlayMetrics` and `WindowSwitchGrid` before it orders front, so it appears on the first
  frame with app icons and never resizes. The surface is the HUD recipe (`panelScrim` over
  `GlassEffectView`, clipped to `Theme.Radius.panel`). The panel orders front after a
  100 ms tap grace, so a quick tap switches with no flash. The selection ring jumps with the keys and
  the pointer, never animating (`.animation(nil, value: isSelected)`); **Show animations** off strips the thumbnail fade through `motionScope()`.
- **Thumbnails** come from ScreenCaptureKit: one `SCShareableContent` read, then
  `SCScreenshotManager.captureScreenshot` per window at the tile's pixel size, in a `@concurrent`
  function that yields each picture into an `AsyncStream` the main actor drains, selection first.
  `SCWindow` is not `Sendable`, so the captures run one after another inside that one task. Rows map to
  window numbers through `AXWindowAccess.windowID(of:)`, the private `_AXUIElementGetWindow` that
  [Rooms](window-rooms.md#invariants) already resolves; a minimized window keeps its icon. The last
  pictures stay cached by window number, so a second switch opens on them before the fresh ones land,
  and they are released with the panel 10 s after the overlay closes.
- **Without Screen Recording** the overlay never calls ScreenCaptureKit: tiles show the app icon, and a
  footer offers **Open System Settings**, which closes the overlay and goes through
  `Permissions.requestScreenRecording()` and `openScreenRecordingSettings()`. The Navigation pane shows
  the same row while the overlay is chosen and the grant is missing.

## Raising

`activate` un-minimizes if it has to, raises the window inside its app, sets `AXFrontmost`, then calls
`NSRunningApplication.activate()`. All four steps are needed and none is redundant: the raise alone
orders the window inside an app that is not frontmost, and activating alone brings the app's _own_
front window forward rather than the chosen one. Activating is also what pulls another Space forward,
so the switcher needs no Space handling of its own.

Every step is allowed to fail quietly. What is reported is only the case the user can act on: the
window's app quit between the sweep and the ↵.

## The ⌘K menu

| Row                    | Does                                                       | Palette                                |
| ---------------------- | ---------------------------------------------------------- | -------------------------------------- |
| Switch to Window (↵)   | `activate`, as above                                       | hides                                  |
| Minimize Window (⌃⇧M)  | sets `kAXMinimized`; absent on a minimized row             | stays; the row joins the minimized run |
| Hide Application (⌃⇧H) | `NSRunningApplication.hide()`, then `kAXHidden` if refused | hides                                  |
| Quit Application (⌃⇧Q) | `NSRunningApplication.terminate()`                         | stays; the app's rows leave on exit    |

- **Minimize marks the row instead of sweeping again.** `kAXMinimized` can still read false while
  the Dock animation runs, so a fresh sweep could leave the row where it was. A full-screen window cannot
  minimize and is skipped, so its row never claims to be minimized.
- **Quit removes rows on the app's exit, not on the request.** While rows are shown the session
  observes `DidTerminateApplicationMessage` and drops that pid's rows; `reset()` removes the
  observer. A quit refused by a save sheet therefore keeps its rows, and an app quit from anywhere
  else leaves the list too.
- **The chords are ⌃⇧, not ⌘M and ⌘H.** The app menu's Minimize and Hide take those before the
  palette sees them.
- **Hide closes the palette without restoring focus.** Restoring focus activates the app that was in
  front, and activating a hidden app unhides it.

## Wiring

- **`CommandID.switchWindows`** (`command:switch-windows`), `CommandID.switchWindowsBackwards`
  (`command:switch-windows-backwards`) and `CommandID.searchMenuItems` are all named by
  `SettingsTab.navigation.ownedCommands`, which is the whole of what moves them out of
  Settings › Commands: `LauncherItemsSection` filters on `settingsOwner == nil`, and `VisibilityStore`
  skips the `Enable Commands` category gate for a pane-owned command. None adds an
  `AppEntry.Kind`, a `HotKeyAction` case or a `VisibilityStore` category; they are plain `.command`
  entries.
- **`navigationEnabled`** (off) is the switch. `AppCore.observeFeatureSwitches` tracks it once and
  reprojects into both coordinators; each owns only its own commands and its own palette mode, so
  neither knows about the other. `AppIndex.isCommandEnabled` feeds `hotKeys.allowsAction`, so every
  shortcut goes dead with the switch, and each `show()` re-guards the flag anyway.
- **`windowSwitcherStyle`** (`.overlay`) picks the held-chord switcher; settings.json
  `navigation.windowSwitcherStyle`, synced with the other settings. It stays out of backups for now.
- **`menuSearchDisabledApps`** (empty) is the exclusion list. It ships with no seeded entries, unlike
  the clipboard's: a menu read only ever happens because the user asked for one.
- **`menuSearchShowsAppleMenu`** (off) lists the Apple menu's own items. Off by default because that
  menu is identical under every app, so it would pad every snapshot with the same ~50 rows;
  [menu-search.md](menu-search.md) owns how it is applied.
- **Both ride in the pane's own `Search Menu Bar Items` section, beside the command row itself.**
  `FeatureCommandsSection` takes `excluding: [.searchMenuItems]` and the section draws that one
  command through `FeatureCommandRow`, so a command added to `ownedCommands` later still appears
  under `Commands` without a second edit. A list of excluded apps in a box of its own read as
  belonging to the pane rather than to one command, which is what this section exists to fix;
  `DisabledApplicationsList` is the shared half (the rows and the picker) that Settings ›
  Clipboard still wraps in a `DisabledApplicationsSection` of its own.
- Both settings ride in backups. Neither grants a permission class of its own (Accessibility is
  already required for paste), which is the call `windowManagementEnabled` made, and the opposite of
  `snippetsEnabled`.
- **There is deliberately no "Show in launcher" switch.** The per-command checkboxes in
  `FeatureCommandsSection` already are one, and a second would be a switch over rows the pane lists.

## Testing

`Tests/WindowSwitchTests.swift` covers the pure half: the overlay grid's columns, its wrapping moves
and aspect fit, the key map and the opening selection, the handle-derived id, the untitled-window
fallback, the layout-aware Q/W map and the chord's own key, the hover gate, the name/owner split in the search fields, the MRU order and its totality under a shuffled
sweep, the minimized run at the end, which windows the sweep offers, ranking, and the 200-row cap
under both an empty and a matching query.

`WindowZOrder` and `WindowSwitchSweep` are not compiled into the harness and have no automated
coverage; the AX and `CGWindowList` paths need manual verification, particularly:

1. A minimized window is listed last and ↵ un-minimizes it rather than doing nothing, for Finder
   and Transmission too, whose minimized windows read `AXDialog`.
2. A window on another Space is listed, and ↵ pulls that Space forward.
3. An app with several windows lists them in its own front-to-back order, under one app rank.
4. An app quit between the summon and the ↵ reports rather than failing silently.
5. Minimize moves the row into the minimized run; on a full-screen window it does nothing.
6. Hide hides the frontmost app as well as a background one, and Escape does not bring it back.
7. ⌃⇧Q on an app with unsaved work keeps its rows until the save sheet lets it exit.
8. Overlay: hold ⌥ (or the bound chord), press Tab repeatedly; the ring moves at once, wraps, and
   letting go raises that window. ⇧Tab and the arrows move as described; Escape closes and raises
   nothing; a quick tap-and-release switches to the previous window.
9. Overlay thumbnails fade in over the icons, selection first; with Screen Recording revoked the grid
   shows icons only and the footer button opens the right Privacy pane.
10. W closes the selected window (its row leaves); Q quits the selected app (its rows leave on exit).
11. A shortcut bound to a non-Tab key (⌥\`, or ⌥Q) still steps while the overlay is up.
12. With AZERTY selected, the key printed Q quits and the one printed W closes.
13. The overlay opening under a still cursor keeps its selection; moving the mouse selects the tile
    under it, without animating, and a click switches to it.
14. Switcher style › Palette list restores the old behaviour exactly.
