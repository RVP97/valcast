<h1 align="center">
  <a href="https://valcast.vallepinto.com"><img src="docs/brand-assets/valcast-icon.svg" alt="Valcast app icon" width="128" height="128"></a><br>
  Valcast
</h1>

<p align="center">
  A native SwiftUI &amp; AppKit macOS launcher with Liquid Glass, Raycast-grade File Search, native <code>⌘Y</code> Quick Look, a system Color Picker, and private Apple iCloud Sync.
</p>

<p align="center">
  <a href="https://valcast.vallepinto.com"><strong>Website</strong></a> ·
  <a href="#install"><strong>Download</strong></a> ·
  <a href="#what-valcast-adds"><strong>Features</strong></a> ·
  <a href="#build-from-source"><strong>Build from Source</strong></a> ·
  <a href="#license--attribution"><strong>AGPL-3.0 License</strong></a>
</p>

<p align="center">
  <img src="docs/brand-assets/screenshot-file-search.png" alt="Valcast File Search with selectable preview and metadata" width="760">
</p>

Built with **Swift 6**, **SwiftUI**, and **AppKit** — zero third-party dependencies, zero Electron, zero subscriptions, and zero telemetry. About 35 MB of memory when idle after launch ([measured](#performance-measured)), with native JavaScriptCore support for Raycast extensions.

## Free Forever

Valcast is free, and the AI in it stays free when it runs on your own keys or on your Mac:

- **Your own AI keys**, for any supported provider, are free forever. You pay your provider directly; Valcast adds nothing on top.
- **On-device Apple Intelligence** is free forever, and never leaves your Mac.
- **No account, no telemetry, no credits, no subscription.** Nothing to sign up for and nothing counted.

## Performance, Measured

Measured on an Apple M5 Pro (64 GB, macOS 27.0.1) on 1 December 2026, from a Release build of this repository:

| Metric                                         | Valcast                                |
| ---------------------------------------------- | -------------------------------------- |
| Memory footprint, freshly launched and idle    | 35.2 MB                                |
| Memory footprint after 11 hours of real use    | 102 MB (v0.1.2)                        |
| Launch to idle (median of 5)                   | 968 ms                                 |
| Palette open to first frame, last 20 opens     | p50 23.9 ms · p95 35.6 ms              |
| App bundle                                     | 27.4 MB                                |

Raycast and Alfred weren't installed on the test Mac, so they aren't in the table. Measure them yourself with `./Scripts/bench-launchers.sh --launch` (see [docs/development.md](docs/development.md#benchmarking-launchers)). Type **Show Performance** in Valcast to see its live memory, CPU, uptime and palette-open latencies on your own Mac.

Valcast is an open-source fork of [Tinycast](https://github.com/abue-ammar/tinycast) (Copyright © 2026 Abue Ammar), published under the same [GNU Affero General Public License v3.0](LICENSE).

## What Valcast Adds

- **Refined File Search:** Instant local `FSEvents` filename index merged asynchronously with Spotlight content matches (`Matches in Content`) and highlighted excerpts, `⇥` tab-into-folder scoping, `⇧↑`/`⇧↓` & `⌘`-click multi-file batch actions (Open, Copy, Compress `.zip`, Share, Move to Trash), live Finder selection actions, Open in Terminal, Copy Relative Path, selectable & copyable side previews, and `Space` `Space` instant launch from the palette.
- **Built-in macOS `⌘Y` Quick Look:** Native `QLPreviewPanel.shared()` with macOS toolbar, Live Text, Markup, Share, spring zoom, and live `↑`/`↓` result stepping across both File Search and Clipboard History.
- **Native Color Picker & History:** System-wide `NSColorSampler` screen eyedropper (`Pick Color`), two-column `Color Picker History` (`Hex`, `RGBA`, `HSL`, `Oklch`, `SwiftUI`), and a dedicated **Settings ▸ Color Picker** toggle and format selector.
- **Smarter Clipboard History:** Native `⌘Y` Quick Look on images and files, `⌘P` filtering by source app, and inline text transforms (Trim, Format/Minify JSON, `UPPERCASE`, `lowercase`, `Title Case`).
- **Zero-Friction Keyboard Ergonomics:** `⌘1`–`⌘9` quick-open on any result list, `↑` query history recall on an empty search bar, and Smart Paste for file paths, formatted JSON cards, and live color swatches.
- **Apple Liquid Glass Identity:** Multi-layer `.icon` bundle following Apple's Liquid Glass HIG (Default, Dark, Clear, and Tinted appearances).

<p align="center">
  <img src="docs/brand-assets/valcast-liquid-glass-icons.png" alt="Valcast Liquid Glass icon renditions: Default, Dark, Clear, Tinted" width="680">
</p>

## Install

Requires **Apple Silicon** and **macOS 26 (Tahoe) or later**.

### Direct Download

Download the latest signed and notarized `.dmg` from **[valcast.vallepinto.com/download](https://valcast.vallepinto.com/download)** (or from [GitHub Releases](https://github.com/RVP97/valcast/releases/latest)), open it, and drag **Valcast** to Applications.

### Homebrew

```sh
brew install --cask rvp97/valcast/valcast
```

Once installed, Valcast checks GitHub Releases and updates itself automatically.

## Build from Source

Requires **macOS 26 or later** (macOS 27 strongly recommended), **Xcode**, and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
git clone https://github.com/RVP97/valcast.git
cd valcast
xcodegen generate
open Tinycast.xcodeproj
```

1. Select the **Release** configuration for optimized performance and memory usage.
2. To enable private **Apple iCloud Sync**, create `Config/Local.xcconfig` (gitignored) with your own Apple Developer team, bundle identifier, CloudKit container, and provisioning profile (see [docs/signing.md](docs/signing.md)).

### Website (`valcast.vallepinto.com`)

The static landing page lives in [website/](website/) and is built with **Astro** (`output: 'static'`) for Cloudflare Workers Static Assets:

```sh
cd website
bun install
bun run dev:3000   # or: bun run dev (via portless)
bun run build
```

## License & Attribution

Valcast is free and open-source software licensed under the [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE).

- **Upstream project:** [abue-ammar/tinycast](https://github.com/abue-ammar/tinycast) — Copyright © 2026 Abue Ammar.
- **Valcast repository:** [RVP97/valcast](https://github.com/RVP97/valcast) — Homepage: [https://valcast.vallepinto.com](https://valcast.vallepinto.com).
