# Screen Capture

Three launcher commands, each bindable to a global shortcut like any built-in command: **Capture Text
from Screen** reads the text (or a QR code or barcode) in a region and copies it, **Capture
Screenshot to Clipboard** copies a region or window as a PNG and can also save it to a folder, and
**Ask AI About Screen** opens a new AI Chat with a region or window attached. All three start from
the same full-screen selector. The feature is off by default and lives in
`Tinycast/Features/ScreenCapture/`.

## Invariants

- **Off by default, and only the pane turns it on.** `screenCaptureEnabled` is a capability grant: it
  has no `settings.json` key and is excluded from backups, so neither a file nor an import can switch
  screen reading on. `SettingsFileTests` and `SettingsBackupCoverage` hold that line.
- **The screen is read only when the user asks.** Nothing captures without a command run, and no
  second run starts while a selector is up. The loupe's snapshot belongs to that run: one display at
  a time, dropped the moment the selector closes. Without the Screen Recording grant the command explains it
  through `DialogController` (`core.confirm`) and opens System Settings; never `NSAlert`.
- **ScreenCaptureKit only.** A region goes through `SCScreenshotManager.captureScreenshot(rect:)`, a
  window through `SCContentFilter(desktopIndependentWindow:)`, the loupe's snapshot through a display
  filter that excludes Tinycast's own windows; never `CGWindowListCreateImage`.
- **Vision never runs in the app.** Recognition is the clipboard's `ClipboardTextHelper` in its
  `screen` mode, reached through `ClipboardTextWorker.run`, so OCR shares one implementation and its
  memory leaves with the helper. The capture reaches it as a scratch PNG that is removed either way.
- **The overlay is never in the capture.** The panels order out, then the capture waits
  `overlayClearance` (60 ms) for the window server to composite a frame without them.
- **A screenshot enters Clipboard History like any copy.** The PNG goes on the pasteboard unmarked;
  recognized text is copied only if the pasteboard has not changed since the run began. Quick
  Access's Copy writes the same unmarked PNG.
- **Quick Access never takes focus.** Its panel is never key or main; buttons take the first click
  through `acceptsFirstMouse`, so the app in front keeps the keyboard.
- **Model is pure.** `Model/` imports Foundation and CoreGraphics only and takes the clock, calendar,
  screens and windows as parameters; `ScreenCaptureTests` compiles it directly.

## Flow

`ScreenCaptureCoordinator` (on `AppCore`) owns one run at a time: it hides the palette, checks the
grant, asks `ScreenCaptureOverlayController` for a `ScreenCaptureTarget`, captures with
`ScreenCaptureRunner` off the main actor, then recognizes, delivers or hands the PNG to
`AIChatCoordinator.askAbout(screenshot:)`. Turning the feature off hides every command and cancels a
run in flight. Ask AI About Screen also needs AI on, so it is listed only while both switches are,
and AppCore re-applies the pane's commands when either moves.

Ask AI About Screen never touches the pasteboard or a folder: the capture goes straight into a new
chat in the AI Chat window as a staged picture, through the same path a pasted image takes, so it
is bounded by `AIAttachmentBudget` and sends nothing until the reader writes a question and sends
it. A chat whose route takes no images opens empty and says so, as pasting a picture would.

## The selector

One borderless `ScreenCaptureOverlayPanel` per display at `WindowLevel.screenCaptureOverlay`, all
sharing one `@Observable` `ScreenCaptureSelectionSession`. The panel under the pointer becomes key so
Esc (and right-click) cancels; the outside is dimmed with `Theme.Colors.screenCaptureDim`, and the
selection shows its size in pixels. In the screenshot command Space toggles window-pick mode, which
highlights the frontmost normal-layer window under the pointer (read once with
`CGWindowListCopyWindowInfo`, which needs no grant). A drag shorter than
`ScreenCaptureGeometry.minimumSide` is a stray click and selects nothing.

The drag reads the modifiers macOS's own screenshot tool does: Shift squares the selection on its
longer side, Option grows it from the anchor as its centre (`ScreenCaptureGeometry.DragShape`), and
Space held mid-drag moves the whole selection with the pointer. A modifier pressed without moving the
mouse reshapes at once, through `flagsChanged`. Space before a drag still toggles window-pick mode.

Motion stays out of the region drag, which tracks the pointer with no animation at all. In window
mode the highlight and the dim's cut-out (an animatable `ScreenCaptureCutout` shape) glide between
windows on a critically damped 0.22 s spring keyed on the window's ID; arriving from nothing it fades
rather than growing out of a corner. The key hint is its own view, the only one that reads the
pointer, so a mouse move re-renders the hint rather than the whole overlay; it fades out as a drag
begins and crossfades its text when Space switches mode. Reduce Motion drops the glide, and the
hosting root applies `motionScope()`.

### Loupe and crosshair

Region mode draws full-screen crosshair guides through the pointer until a drag starts, and a
magnifier beside it the whole time: `ScreenCaptureLoupe.pixelsAcross` (15) snapshot pixels square,
nearest-neighbour, with a faint pixel grid, the centre pixel outlined, and the pointer's position in
display pixels underneath. Window mode shows neither. `ScreenCaptureLoupeView` is plain Core
Animation added over each display's SwiftUI overlay, updated straight from the tracking view's events
inside a transaction with actions disabled, so it never lags the pointer and never animates.

The pixels come from a snapshot of the display under the pointer, taken by
`ScreenCaptureRunner.snapshot` once the panels are up, with a filter that excludes Tinycast's own
windows so the dim is not in it. Only one display is held at a time: moving to another display drops
the old snapshot and reads the new one, and the selector closing releases it. Until a snapshot
arrives, or if it fails, the guides and the pixel readout still show and the lens does not.
`ScreenCaptureLoupe` (in `Model/`) holds the maths: which pixels to crop, clipped at a display's
edge without shifting the centre pixel, and where the loupe sits so it stays whole on screen.

### Capture on release

A region captures on mouse-up, as macOS's own tool and CleanShot X do by default. Adjusting a
selection after the drag (handles, Enter to confirm) was left out on purpose: it would add a confirm
step to every capture, and is better added later as an opt-in than as a change to the default.

Coordinates: the session works in AppKit global space (bottom-left origin); `end(at:)` pixel-aligns the
region on its screen's scale and flips it to the display space ScreenCaptureKit expects.

## Recognition

The helper's `screen <path> <codes|text>` mode answers with `ScreenCaptureReading.encoded`: a tag line
(`code` or `text`) and the payload, truncated on a character boundary to fit the worker's 32 KB pipe
cap. With **Copy QR codes and barcodes** on, `DetectBarcodesRequest` runs first and its first payload
wins; otherwise, or with no code found, the text extractor runs with automatic language detection.
Text keeps its line breaks; `ScreenCaptureReading.cleaned` trims trailing spaces and collapses blank
runs.

## Delivery

### Quick Access

With **Show Quick Access after a screenshot** on (the default), a screenshot is delivered as a
floating card rather than the pill. `ScreenCaptureQuickAccessController` owns one borderless,
non-activating `ScreenCaptureQuickAccessPanel` at `WindowLevel.screenCaptureQuickAccess`, joining
every Space, flush with the side of the screen that held the pointer, in the chosen corner. Cards
stack with the newest nearest the corner, up to five and never taller than the screen; the oldest
leaves first. The panel grows at once when a card arrives and shrinks only after a leaving card's
spring has settled, so nothing inside it is clipped and the window itself never animates.

A card is the capture aspect-fit at a fixed width (`Theme.Size.screenCaptureCard*`). Hovering shades
the top and bottom rails so the preview stays readable, revealing top controls (**Close**, **Copy
Text**, **Open in Preview**, and **Pin** / **Unpin**) plus a bottom dock (**Copy** and **Save**, or
**Show in Finder** once saved); a double-click also opens it in Preview. Pinning keeps the card
floating on screen without auto-dismissing and leaves a small pin badge at rest. A drag toward the
screen edge, or a two-finger swipe that way, moves the card with the pointer and dismisses it past
40 % of its width or on a flick, otherwise it springs back; a drag in any other direction carries
the PNG out as a file. Unpinned cards leave after 10 s, a timer that hovering pauses and leaving
restarts.

Each card's PNG sits on disk, never in memory: the saved file, or a scratch copy in its own temporary
folder so a drag or Preview gets the screenshot's real name. The scratch folder is removed when the
card goes, unless a drop or Preview took the file. Arrival slides in from behind the edge and
departure slides back out, on a 0.3 s critically damped spring; Reduce Motion makes both a fade, and
Tinycast's animation switch removes them. `ScreenCaptureQuickAccessLayout` (in `Model/`) holds the
sizing, stacking, swipe resistance and dismiss decision.

### The pill

`ScreenCaptureHUDController` shows its own pill on `AppCore.pillPresenter`, leading with a small
thumbnail decoded from the PNG (never the full capture) or a checkmark; a screenshot uses it only
while Quick Access is off, and a text preview or the
folder a screenshot was saved in. Failures go through `showMessage` with a tone.

Saving names the file `Screenshot <yyyy-MM-dd> at <HH.mm.ss>.png` (localized) and never overwrites:
`ScreenCaptureFileName.unique` appends ` (2)` and up. The folder is the chosen one or the Desktop;
`screenCapture.folder` is `null` for the Desktop and is a per-Mac setting that iCloud Sync does not
carry.

## Settings

The Screen Capture pane: the enable switch and a Screen Recording status row, **Copy QR codes and
barcodes** (on by default), **Save screenshots to a folder** (off) with its folder row, **Show Quick
Access after a screenshot** (on) with its **Quick Access Position** (bottom left), and the two
commands. `settings.json` carries `screenCapture.detectsCodes`, `.savesScreenshots`, `.folder`,
`.quickAccess`, `.quickAccessCorner` and `.commands`.
