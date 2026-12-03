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
  `Tinycast/Features/WindowGestures/Model/` imports AppKit or SwiftUI. `WindowGesturesTests`
  compiles the shipped `Model/` sources verbatim alongside `WindowPlacementEngine`.
- **Capability grant stays local.** `windowGesturesEnabled` has no `settings.json` key and is
  excluded from settings backups so an import cannot arm global input interception.

## Architecture

| Layer       | Files                                                                                                                                                              |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `Model/`    | `WindowGestureDirection`, `WindowGestureTrigger`, `WindowGestureAction`, `WindowGesturePreferences`, `WindowGestureTargetZone`, `WindowGestureRecognizer`, `WindowGesturePreviewPlan` |
| `Service/`  | `WindowGesturesTap`, `WindowGestureTargetResolver`, `WindowGestureActionRunner`, `WindowGestureHaptics`                                                            |
| `UI/`       | `WindowGesturesCoordinator`, `WindowGesturePreviewController`, `WindowGesturePreviewView`                                                                          |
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
