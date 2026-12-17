# Screen Capture

Eight launcher commands, each bindable to a global shortcut like any built-in command:

- **Capture Screenshot to Clipboard**: captures a region or window as a PNG, copies it, and opens
  Quick Access (or saves to a folder).
- **Capture Fullscreen**: captures the display under the pointer immediately (honoring the
  self-timer).
- **Capture Previous Area**: re-captures the last selected region with one keystroke.
- **Capture Text from Screen**: reads text, QR codes, or barcodes in a region and copies them.
- **Capture Scrolling Area**: stitches vertical frames while you scroll (manually or with
  Auto-Scroll) into one tall PNG.
- **Record Screen**: records a region or window as a 60 fps H.264 MP4 (with optional system audio)
  or 15 fps animated GIF, with Pause/Resume controls.
- **Ask AI About Screen**: opens a new AI Chat with a region or window attached.
- **All-in-One Capture**: one selection, then a bar to pick Screenshot, Text, Scrolling, Video or
  GIF; the command to bind to ⌘⇧5 in place of macOS's own toolbar.

The feature is off by default and lives in `Valcast/Features/ScreenCapture/`.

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
  filter that excludes Valcast's own windows; never `CGWindowListCreateImage`.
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

`ScreenCaptureCoordinator` (on `AppCore`) owns one active capture, scroll session, or recording at a
time: it hides the palette, checks the Screen Recording grant, optionally runs the self-timer
countdown (`ScreenCaptureCountdownHUDController`) and temporarily hides Finder desktop icons when
configured, asks `ScreenCaptureOverlayController` for a `ScreenCaptureTarget` (optionally freezing
the display snapshot first), captures or records with `ScreenCaptureRunner` /
`ScreenCaptureRecorder` / `ScreenCaptureScrollService` off the main actor, then delivers to Quick
Access, the pill HUD, built-in Annotate, standalone Pinned floating windows, or
`AIChatCoordinator.askAbout(screenshot:)`. Turning the feature off hides every command and tears
down any active capture, scroll session, recording, annotate window, or pinned window. Ask AI About
Screen also needs AI on, so it is listed only while both switches are, and AppCore re-applies the
pane's commands when either moves.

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
`ScreenCaptureRunner.snapshot` once the panels are up, with a filter that excludes Valcast's own
windows so the dim is not in it. Only one display is held at a time: moving to another display drops
the old snapshot and reads the new one, and the selector closing releases it. Until a snapshot
arrives, or if it fails, the guides and the pixel readout still show and the lens does not.
`ScreenCaptureLoupe` (in `Model/`) holds the maths: which pixels to crop, clipped at a display's
edge without shifting the centre pixel, and where the loupe sits so it stays whole on screen.

### Capture on release

A region captures on mouse-up, as macOS's own tool and CleanShot X do by default. Adjusting a
selection after the drag (handles, Enter to confirm) would add a confirm step to every capture, so it
lives only in All-in-One, the opt-in command built around it.

Coordinates: the session works in AppKit global space (bottom-left origin); `end(at:)` pixel-aligns the
region on its screen's scale and flips it to the display space ScreenCaptureKit expects.

### All-in-One

All-in-One is the opt-in adjust step: `selectAllInOne` runs the same selector with an adjustable
session, so a drag (or a window picked with Space) settles instead of capturing. A settled selection
shows corner and edge handles; a press on one resizes, a press inside moves it, and a press outside
starts over. A picked window stays a window capture until a handle reshapes it into a region.
`ScreenCaptureAllInOneLayout` (in `Model/`) holds the grip, resize and bar-placement maths.

The action bar is floating glass under the selection (above it, or inside its bottom edge, when the
screen ends first), on the display holding the selection's centre. It is the overlay's one
interactive SwiftUI view: the tracking view lets clicks inside the bar's frame through to its buttons
and keeps every other event. Return runs the highlighted action, the last one used this run, and
1–5 run the bar's actions in order. Screenshot honours the self-timer; Video and GIF override the
pane's Recording Format; Scrolling takes a window as its rectangle. While a recording runs, the
command stops it, as Record Screen's does.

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
the top and bottom rails so the preview stays readable, revealing top controls (**Close**,
**Annotate**, **Copy Text**, and **Pin** to a standalone floating window) plus a bottom dock
(**Copy** and **Save**, or **Show in Finder** once saved); a double-click also opens **Annotate**.
A drag toward the screen edge, or a two-finger swipe that way, moves the card with the pointer and
dismisses it past 40 % of its width or on a flick, otherwise it springs back; a drag in any other
direction carries the PNG out as a file. Cards leave after 10 s, a timer that hovering pauses and
leaving restarts.

### Built-in Annotate & Background Studio

`AnnotateWindowController` and `AnnotateEditorView` provide a native, lightweight screenshot editor
backed by pure model types (`AnnotateDocument.swift`) and Core Graphics / Core Image rendering
(`AnnotateRenderer.swift`). Eleven tools (`Select`, `Arrow`, `Line`, `Rectangle`, `Ellipse`, `Pen`,
`Highlighter`, `Text`, `Counter`, `Redact`, `Crop`, single-key shortcuts `V/A/L/R/O/P/H/T/N/B/C`)
each persist their own independent style defaults in `UserDefaults` (`AnnotateToolDefaults`).
Redactions apply irreversible `CIPixellate`, `CIGaussianBlur`, or solid fills directly to the output
pixels. The Background Studio wraps the capture in curated gradients or solid fills with adjustable
padding, corner radius, shadow, and aspect ratios (`Auto`, `16:9`, `4:3`, `1:1`). Closing the window
releases its `CGImage` and `CIContext` so zero idle memory lingers.

### Standalone Pinned Windows

Pinning a capture from Quick Access or Annotate pops it into a `ScreenCapturePinnedWindowController`:
a borderless, always-on-top floating window movable by dragging, aspect-ratio resizable, with
scroll-wheel opacity control (`20 %–100 %`) and hover actions (**Close**, **Annotate**, **Copy**,
**Save**; double-click to Annotate).

### Scrolling Capture & Screen Recording

`ScreenCaptureScrollService` captures frames while the user scrolls (or with optional synthetic
Auto-Scroll) and stitches vertical overlaps via pure grayscale row matching
(`ScreenCaptureStitcher.swift`). Each frame is captured with Valcast's own windows filtered out, so
the Scrolling bar never lands in the image even when it sits inside the region. The matcher scores
every offset by how many content rows agree across the whole overlap, skips frames that have not
moved, and rejects a frame when several offsets fit equally (repeating table rows) unless the scroll
distance seen in wheel events (or Auto-Scroll's own ticks) picks one clearly. Strips are copied
opaque, never blended, so a seam never ghosts. `ScreenCaptureRecorder` uses ScreenCaptureKit `SCStream` with
`AVAssetWriter` for 60 fps H.264 MP4 (with optional system audio and pause/resume PTS adjustment) or
ImageIO for 15 fps animated GIFs, controlled by `ScreenCaptureRecordingHUDController`, whose bar
pauses, restarts (discard, count down again, same target), stops or cancels. System audio leaves out
Valcast's own sounds. The microphone is captured by the same `SCStream`; a device this Mac no longer
has falls back to the default input. Microphone access is asked before the countdown, and a refusal
records without it. With both sources on, the take is written as two AAC tracks to a temporary file
and `ScreenCaptureAudioMixer` then copies the video untouched and mixes the audio into one track,
since most players and chat apps play only the first; if mixing fails, the two-track file is kept.
The countdown (**Recording Countdown**, 3 s by default) runs before every recording, and the
recording shortcut pressed during it cancels it. A finished
recording is copied to the clipboard as a file. With **Save recordings to a folder** on it lands in the
screenshots folder and Finder reveals it; off, it is written to a folder of its own under Application
Support's `Recordings`, so a paste gets its real name and Clipboard History, which skips temporary
files, keeps it. Those folders are deleted a week after they were made, checked whenever another
clipboard-only recording starts. The choice is read when recording starts.

Each card's PNG sits on disk, never in memory: the saved file, or a scratch copy in its own temporary
folder so a drag or Preview gets the screenshot's real name. The scratch folder is removed when the
card goes, unless a drop or Preview took the file. Arrival slides in from behind the edge and
departure slides back out, on a 0.3 s critically damped spring; Reduce Motion makes both a fade, and
Valcast's animation switch removes them. `ScreenCaptureQuickAccessLayout` (in `Model/`) holds the
sizing, stacking, swipe resistance and dismiss decision.

### The pill

`ScreenCaptureHUDController` shows its own pill on `AppCore.pillPresenter`, leading with a small
thumbnail decoded from the PNG (never the full capture) or a checkmark; a screenshot uses it only
while Quick Access is off, and a text preview or the
folder a screenshot was saved in. When a scanned code or text reading is a standalone `http`/`https`,
`mailto:`, or `tel:` URL (`ScreenCaptureReading.actionableURL`), the payload is still copied
immediately and the pill becomes interactive with an inline **Open** button, a longer dwell
(`Theme.Duration.actionableHUD`), and hover-paused dismissal so the link can be opened on the first
click without stealing keyboard focus. Failures go through `showMessage` with a tone.

Saving names the file `Screenshot <yyyy-MM-dd> at <HH.mm.ss>.png` (localized) and never overwrites:
`ScreenCaptureFileName.unique` appends ` (2)` and up. Every save is reported to
`NotchCoordinator.noteScreenshotSaved(_:)`, which flashes it when the Notch's New Screenshots is on. The folder is the chosen one or the Desktop;
`screenCapture.folder` is `null` for the Desktop and is a per-Mac setting that iCloud Sync does not
carry.

## Settings

The Screen Capture pane: the enable switch and a Screen Recording status row, **Copy QR codes and
barcodes** (on by default), **Save screenshots to a folder** (off) with its folder row, **Show Quick
Access after a screenshot** (on) with its **Quick Access Position** (bottom left), **Self-Timer**
(`Off` / `3s` / `5s` / `10s`), **Freeze Screen During Selection** (off), **Hide Desktop Icons During
Capture** (off), **Recording Format** (`MP4` / `GIF`), **Recording Countdown** (`3s`), **Record
System Audio** (on), **Microphone** (`Off` / `System Default` / a device), **Save recordings to a
folder** (on), and all commands. `settings.json` carries `screenCapture.detectsCodes`, `.savesScreenshots`, `.folder`,
`.quickAccess`, `.quickAccessCorner`, `.timerDelay`, `.freezeScreen`, `.hideDesktopIcons`,
`.recordingFormat`, `.recordingCountdown`, `.recordingAudio`, `.microphone`, `.savesRecordings`, and
`.commands`. `.microphone` names a device, so like Dictation's it stays out of backups and iCloud sync.
