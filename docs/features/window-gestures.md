# Window Gestures

Trackpad and Magic Mouse window management gestures — two-finger swipes, four-corner diagonal snaps,
pinch-to-close/fullscreen, two-finger double-tap, Liquid Glass target-frame preview overlays, and
tactile haptics across titlebars, the menu bar, the Dock, and Supercharge modifier holds. Zero
private frameworks and zero third-party dependencies.

## Invariants

- **Off by default with zero idle overhead.** `AppSettings.windowGesturesEnabled` defaults to
  `false`. While off, `WindowGesturesCoordinator` installs no `CGEventTap`, attaches no `NSEvent`
  gesture monitors, creates no preview panels, adds no workspace or display observers, runs zero AX
  queries, and hides its launcher commands. Toggling off or quitting tears down every resource
  immediately.
- **Zero AX IPC on normal mouse movement or body scrolling.** The event tap does not subscribe to
  mouse movement or keyboard events. Non-continuous mouse wheel ticks pass through immediately. On a
  continuous scroll `.began`, target classification runs in memory against cached display bounds and
  `CGWindowListCopyWindowInfo` (`< 1 ms`, zero AX IPC). Accessibility (`AXUIElement`) is queried
  only once, on `@MainActor`, after a gesture has actually matched a titlebar, menu bar, Dock, or
  Supercharge zone.
- **Public APIs only.** Never links or opens `MultitouchSupport.framework` or any private SPI. Uses
  `CGEventTap` (`.cgSessionEventTap`) for continuous `scrollWheel` gesture phases and trailing
  momentum suppression, `NSEvent` global/local monitors for `.magnify` and `.smartMagnify`,
  `NSHapticFeedbackManager` for tactile clicks, and public Accessibility APIs + `WindowMover` /
  `WindowPlacementEngine` / `SpaceSwitcher` from `WindowManagement`.
- **Clean momentum suppression and cancellation.** Intercepted two-finger swipes consume `.began`,
  `.changed`, `.ended`, and trailing inertial momentum until momentum finishes so underlying views
  never scroll. Dragging back into the deadzone before lifting fingers cancels cleanly with zero
  action.
- **Tap resilience.** On `.tapDisabledByTimeout` or `.tapDisabledByUserInput`, `WindowGesturesTap`
  re-enables its port immediately and cancels any in-flight gesture state.
- **Destructive safety.** Strong pinch-in defaults to `.none` (`windowGesturesMappings` leaves
  `.strongPinchIn` unbound until explicitly opted into) so an accidental deep pinch never quits an
  app unexpectedly.
- **`Model/` is pure Foundation + CoreGraphics.** No file under
  `Valcast/Features/WindowGestures/Model/` imports AppKit or SwiftUI. `WindowGesturesTests`
  compiles the shipped `Model/` sources verbatim alongside `WindowPlacementEngine`.
- **Drag snapping has its own monitor and costs nothing while off.** `WindowDragSnapController`
  installs one `NSEvent` global monitor (left mouse down, dragged, up) only while both
  `windowGesturesEnabled` and `windowGesturesDragSnapEnabled` are on, and removes it with either.
  Mouse moves cost a pure `WindowSnapZone.zone` call; the window list and AX are read once per drag.
- **macOS's own tiling wins.** While Desktop & Dock › "Drag windows to screen edges to tile" is on
  (`com.apple.WindowManager` `EnableTilingByEdgeDrag`, on when unset), a drag is never snapped, and
  with "Hold ⌥ key while dragging windows to tile" on, an ⌥-drag is left to macOS too. A window is
  never snapped twice.
- **Capability grant stays local.** `windowGesturesEnabled` has no `settings.json` key and is
  excluded from settings backups so an import cannot arm global input interception.

## Architecture

| Layer       | Files                                                                                                                                                              |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `Model/`    | `WindowGestureDirection`, `WindowGestureTrigger`, `WindowGestureAction`, `WindowGesturePreferences`, `WindowGestureTargetZone`, `WindowGestureRecognizer`, `WindowGesturePreviewPlan`, `WindowSnapZone`, `WindowSnapMemory` |
| `Service/`  | `WindowGesturesTap`, `WindowGestureTargetResolver`, `WindowGestureActionRunner`, `WindowGestureHaptics`, `SystemWindowTiling`                                      |
| `UI/`       | `WindowGesturesCoordinator`, `WindowGesturePreviewController`, `WindowGesturePreviewView`, `WindowDragSnapController`                                              |
| `Settings/` | `WindowGesturesSettingsView`                                                                                                                                       |

## Gestures and targeting

- **Target zones.** Menu bar gestures target the frontmost window; Dock gestures resolve the
  hovered `AXDockItem` to show/unhide, minimize, hide, or quit that app; titlebar gestures match the
  top 46 pt band of the topmost non-excluded window (working across AppKit, SwiftUI, browsers, and
  Electron apps); holding the configurable Supercharge modifier targets any window anywhere under
  the cursor.
- **8-direction swipe recognizer with hysteresis.** Accumulates physical finger deltas (adapting to
  macOS Natural Scrolling), applies sensitivity-tuned deadzone and cancel-return ratios, and uses
  angular hysteresis so cardinal and diagonal sectors never jitter. Long flicks cross a strong-swipe
  threshold for secondary actions (e.g. Left Half → Left Third, Minimize → Hide App).
- **Reuse of `WindowManagement`.** Geometry previews call `WindowPlacementEngine.placement(for:)`,
  window placement and fullscreen toggles delegate to `WindowMover` (sharing `WindowActionMemory`
  so Swipe Down restores prior frames accurately), and Space switches delegate to `SpaceSwitcher`.
- **Preview motion & haptics.** Geometry previews morph directly from the window's current frame
  into the destination tile on `WindowGesturePreviewView.glide` (`0.21 s` spring) with a live
  radial progress ring and subtle directional finger-coupling; non-geometry badges respond to swipe
  direction and pinch scale. Tactile haptics fire immediately on release before AX writes, on every
  action/tier transition (both into and out of strong thresholds), and softly on deadzone cancel.
  Panels linger for 2 s after hiding so a run of swipes skips rebuilding a screen-sized glass host.
  Reduce Motion or animations off drops every animation.

## Drag to screen edges

**Settings › Window Gestures › Drag to screen edges to snap** (`windowGesturesDragSnapEnabled`, off;
settings.json `windowGestures.dragSnapEnabled`). Dragging a window by its title bar until the cursor
meets a screen edge previews a half (left, right) or Maximize (top); within 56 pt of a corner along
either edge, a quarter. Releasing there places the window through `WindowMover.perform` with the
matching `WindowCommand`, so the gap setting and Restore memory apply as they do to a shortcut; the
cycle is off, so a second snap lands where the first did. The bottom edge between its corners belongs
to the Dock and snaps nothing.

- **Zones are pure geometry** (`Model/WindowSnapZone.swift`, AX space). An edge snaps only where no
  other display sits beyond it at the cursor, so crossing between displays never flashes a preview.
  Entering takes 6 pt from the edge; once in, the zone holds until the cursor is 24 pt away, so a
  wobble at the edge does not flicker it.
- **Only a title bar drag counts.** After 6 pt of movement the controller reads the on-screen window
  list once, takes the topmost window under the cursor, and requires the cursor in its title-bar band
  (`WindowGestureTargetClassifier.isInTitlebarBand`), an app that is not excluded and not ours, and a
  window that is not full screen. The first time the cursor reaches a zone it reads the window's AX
  frame once: a window that has not moved means the drag was inside the toolbar (a search field, a
  tab), and the drag is ignored from then on.
- **The preview is the gestures' own.** `WindowGesturePreviewController.show(_:animation:)` takes
  `WindowGesturePreviewView.snap`, a 0.24 s spring with no bounce, so the ghost grows in and then
  glides between zones; Reduce Motion or **Show animations** off drops the motion. The **Preview
  overlay** and **Tactile haptic feedback** switches apply here as they do to swipes.
- **Dragging a snapped window out restores its size**, as macOS and Rectangle do. A snap records the
  window's pre-snap frame in `WindowSnapMemory` (`Model/`), keyed by pid and window number
  (`AXWindowAccess.windowID`). A later title-bar drag of that window, while it still sits on its
  snapped frame (±2 pt), restores the old size the moment the window actually moves, through
  `WindowSnapMemory.restoredFrame`: the cursor keeps its fraction across the title bar and its depth
  into it. The write is plain AX size then position with `AXEnhancedUserInterface` suppressed, so it
  never animates. An entry goes when it is used, when the window was resized since, when its app
  exits, when a snap finds its window number gone, past 32 entries (oldest first), and with the
  monitor.
- **Precedence with macOS.** Read at every press through `SystemWindowTiling`, so a change in System
  Settings applies to the next drag. The pane shows an **Open Desktop & Dock…** row while snapping is
  on and macOS is still tiling at edges.

Manual checks (AX and the monitor are not in the harness; `WindowGesturesTests` covers the zones and the restore table and geometry):

1. With macOS's edge tiling off, drag a Safari window to the left edge, then the top-left corner,
   then the top edge; the ghost springs between half, quarter and full, and release lands there.
2. Drag across the edge shared by two displays: no preview appears.
3. Click-drag inside a toolbar search field to the edge: nothing snaps.
4. With macOS's edge tiling on, the same drag is tiled by macOS alone, and the pane says why.
5. Turn the switch off; no monitor runs (no snapping, no preview).
6. Snap a window to the left half, then drag it away by its title bar: it takes back its old size at
   once, with the cursor at the same place along its title bar. Resize a snapped window first, then
   drag it: it keeps its size.

