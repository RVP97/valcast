# Universal File Preview

Native multi-format file previewer replacing Quick Look extensions such as Glance across developer,
document, data, archive, notebook, image, PDF, audio/video, font, SQLite, and binary files.

## Invariants

- **Zero-cost opt-in.** `filePreviewEnabled` defaults to `false`. While disabled, zero background
  watchers, timers, or windows exist, and launcher commands stay hidden. Toggling off immediately
  closes the preview window, cancels all in-flight tasks, and releases all parsed state.
- **Immediate memory release on close.** `FilePreviewWindowController` tears down its hosting
  controller on `windowWillClose`, and `FilePreviewCoordinator` cancels all tasks and calls
  `FilePreviewSession.releaseAllMemory()`. `PDFView.document`, `AVPlayer` items, decoded `NSImage`
  bitmaps, offline `WKWebView` SVG content, and process-local `CTFont` instances are explicitly
  cleared on disappear and window close.
- **Bounded off-main I/O.** No giant file is read wholesale into RAM. Text/code/structured reads cap
  at 2 MB (`FilePreviewLimits.maxTextBytes`) with an explicit banner, CSV/TSV caps at 5,000 rows,
  Hex inspection pages 256 KB slices on demand via `FileHandle.seek`, ZIP inspection seeks directly
  to the tail Central Directory without extracting bytes, and `tar -tvf` runs through
  `Process.runObservingExit()` with bounded output.
- **Read-only database & offline SVG safety.** SQLite databases always open with
  `SQLITE_OPEN_READONLY`. SVG rendering disables JavaScript, uses `.nonPersistent()` storage, sets a
  strict CSP, and cancels any external navigation.
- **Pure `Model/` layer.** Nothing under `Valcast/Features/Preview/Model/` imports AppKit, SwiftUI,
  or Cocoa. `FilePreviewTests` compiles the shipped `Model/` sources verbatim.
- **Opt-in toggle stays local.** `filePreviewEnabled` has no `settings.json` key and is excluded
  from settings backups so an import cannot enable the feature silently.

## Architecture

| Layer       | Files                                                                                                                                                                                                                                                                  |
| ----------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Model/`    | `FilePreviewPreferences`, `PreviewFileKind`, `CodeSyntaxHighlighter`, `MarkdownDocument`, `StructuredDataTree`, `DelimitedTableDocument`, `JupyterNotebookDocument`, `ArchiveInspectorModel`, `HexDumpModel`, `SQLitePreviewModel`                                     |
| `Service/`  | `FilePreviewLoader`, `FilePreviewFinderReader`, `FilePreviewFontLoader`                                                                                                                                                                                                |
| `UI/`       | `FilePreviewSession`, `FilePreviewWindowController`, `FilePreviewCoordinator`, `FilePreviewRootView`, `FilePreviewInspectorView`, `CodePreviewView`, `MarkdownPreviewView`, `StructuredDataPreviewView`, `DelimitedTablePreviewView`, `ArchivePreviewView`, `JupyterNotebookPreviewView`, `ImagePreviewView`, `PDFPreviewView`, `MediaPreviewView`, `FontPreviewView`, `SQLitePreviewView`, `HexPreviewView` |
| `Settings/` | `FilePreviewSettingsView`                                                                                                                                                                                                                                              |

## Window

A titled window with a unified toolbar: the file's name and its kind and size are the window's
title and subtitle, and every control is a native toolbar item, which macOS 26 draws as Liquid Glass.
The toolbar comes from SwiftUI's `.toolbar` through `NSHostingController.sceneBridgingOptions`, so
there is no header row of our own. A segmented control switches Preview and Source where a file has
both; the raw-bytes view is **Show Raw Bytes** in the More menu, never a primary mode, because most
files are previewed by people who want the document, not its bytes.

## Supported Formats

- **Source Code (35+ languages):** Swift, TypeScript/JavaScript/JSX/TSX, Python, Rust, Go,
  C/C++/Objective-C, Java, Kotlin, Ruby, PHP, HTML, CSS/SCSS, SQL, Shell/Bash/Zsh, Dockerfile,
  Makefile, INI/Env, GraphQL, Protobuf, Zig, Lua, Dart, R, Terraform/HCL, Diff/Patch, and Log files
  with line numbers, word wrap toggle, `⌘F` find-in-file, and one-click copy.
- **Markdown (`.md`, `.mdx`, `.markdown`):** Rendered headings, frontmatter badges, syntax-highlighted
  fenced code blocks, blockquotes, bullet/numbered/task lists, tables, and clickable links, with
  instant toggle to Raw Source.
- **Structured Data (JSON, JSON5/JSONC, YAML, TOML, XML, binary & XML `.plist`):** Collapsible tree
  inspector with search/filter, type badges, copy JSON path, copy value, and pretty-printed source.
- **Spreadsheets (`.csv`, `.tsv`):** RFC 4180 parser with delimiter auto-detection, sticky header,
  column sorting, filtering, and double-click or context-menu copy cell/row.
- **Archives (`.zip`, `.jar`, `.ipa`, `.epub`, `.tar`, `.tar.gz`, `.bz2`, `.xz`, `.7z`):**
  Non-extracting searchable hierarchical tree with uncompressed/compressed sizes and savings ratio.
- **Jupyter Notebooks (`.ipynb`):** Kernel badge, Markdown cells, syntax-highlighted code cells with
  execution counts, stdout/stderr, decoded base64 PNG outputs, and ANSI-stripped error tracebacks.
- **Images & SVG:** Zoom/pan canvas (Fit / 100% / Zoom +/-), Checkerboard/Dark/Light backdrop,
  animated GIF playback, offline SVG rendering, and EXIF/camera/color-profile metadata inspector.
- **PDF, Audio & Video, Fonts, SQLite, and Hex:** Native `PDFView` with search and page navigation,
  `AVPlayerView` with modern async `AVAsset` codec/bitrate/channel metadata, `CTFont` specimen
  waterfall and glyph grid, read-only SQLite table/schema/row browser, and 16-byte paged Hex/ASCII
  inspector with file magic and on-demand SHA-256.

## Commands and Integrations

- **Launcher commands** (visible only when enabled):
  - `Preview Selected File` (`command:preview-selected-file`) — previews the frontmost Finder
    selection (or clipboard file URLs if Finder has no selection); bindable to a global hotkey.
  - `Preview File…` (`command:preview-file`) — opens a file picker for one or more files.
- **File Search, Shelf & Finder Space:** Optional switches (`Use Universal Preview for ⌘Y in File
  Search`, `Use Universal Preview in Shelf`, and `Use Universal Preview on Space in Finder`) route
  `⌘Y` in File Search, Quick Look in Shelf, and unmodified `Space` on a selected file in Finder into
  Universal File Preview, supporting `←`/`→` stepping across results and `Esc`/`Space` to close.
  The Finder Space monitor runs only when both File Preview and the Finder Space toggle are enabled,
  checks Accessibility focus to skip text fields, renaming, and dialogs, and passes through whenever
  Finder is not frontmost or nothing is selected.
