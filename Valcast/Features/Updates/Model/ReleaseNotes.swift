import Foundation

struct ReleaseNoteHighlight: Equatable, Hashable, Sendable, Identifiable {
    let id: String
    let symbol: String
    let title: String
    let detail: String
}

struct ReleaseNoteEntry: Equatable, Hashable, Sendable, Identifiable {
    let version: AppVersion
    let title: String
    let date: String?
    let summary: String
    let highlights: [ReleaseNoteHighlight]
    let changes: [String]

    var id: String { version.description }
}

/// Parses Markdown release notes into structured highlights for releases newer than the catalog.
enum ReleaseNotesParser {
    static func parse(
        version: AppVersion,
        markdown: String,
        publishedAt: Date? = nil
    ) -> ReleaseNoteEntry? {
        let lines = markdown.components(separatedBy: .newlines)
        var title: String?
        var summaryLines: [String] = []
        var highlights: [ReleaseNoteHighlight] = []
        var changes: [String] = []

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if trimmed.hasPrefix("#") {
                let heading = trimmed.drop(while: { $0 == "#" || $0 == " " })
                let clean = stripMarkdown(String(heading))
                if title == nil, !clean.isEmpty, !isGenericHeading(clean) {
                    title = clean
                }
                continue
            }

            if let bullet = extractBullet(from: trimmed) {
                if let pair = splitBoldLead(bullet) {
                    highlights.append(
                        ReleaseNoteHighlight(
                            id: "\(version.description)-h-\(highlights.count)",
                            symbol: symbol(for: pair.title),
                            title: pair.title,
                            detail: pair.detail
                        )
                    )
                } else {
                    changes.append(stripMarkdown(bullet))
                }
            } else if highlights.isEmpty && changes.isEmpty {
                let clean = stripMarkdown(trimmed)
                if !clean.isEmpty { summaryLines.append(clean) }
            }
        }

        guard !highlights.isEmpty || !changes.isEmpty || !summaryLines.isEmpty else { return nil }

        let dateText = publishedAt.map {
            $0.formatted(.dateTime.year().month(.abbreviated).day())
        }
        return ReleaseNoteEntry(
            version: version,
            title: title ?? "Valcast v\(version.description)",
            date: dateText,
            summary: summaryLines.joined(separator: " "),
            highlights: highlights,
            changes: changes
        )
    }

    private static func extractBullet(from line: String) -> String? {
        for prefix in ["- ", "* ", "• "] where line.hasPrefix(prefix) {
            let body = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return body.isEmpty ? nil : body
        }
        return nil
    }

    private static func splitBoldLead(_ bullet: String) -> (title: String, detail: String)? {
        guard bullet.hasPrefix("**"),
            let endRange = bullet.range(of: "**", range: bullet.index(bullet.startIndex, offsetBy: 2)..<bullet.endIndex)
        else { return nil }
        let rawTitle = String(bullet[bullet.index(bullet.startIndex, offsetBy: 2)..<endRange.lowerBound])
        var rest = String(bullet[endRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        if rest.hasPrefix(":") || rest.hasPrefix("—") || rest.hasPrefix("–") || rest.hasPrefix("-") {
            rest = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        let cleanTitle = stripMarkdown(rawTitle).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        let cleanDetail = stripMarkdown(rest)
        guard !cleanTitle.isEmpty, !cleanDetail.isEmpty else { return nil }
        return (cleanTitle, cleanDetail)
    }

    private static func stripMarkdown(_ text: String) -> String {
        var result = text
        while let open = result.range(of: "["),
            let mid = result.range(of: "](", range: open.upperBound..<result.endIndex),
            let close = result.range(of: ")", range: mid.upperBound..<result.endIndex)
        {
            let label = result[open.upperBound..<mid.lowerBound]
            result.replaceSubrange(open.lowerBound..<close.upperBound, with: label)
        }
        result = result.replacingOccurrences(of: "**", with: "")
        result = result.replacingOccurrences(of: "`", with: "")
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isGenericHeading(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower == "what's new" || lower == "whats new" || lower == "changelog" || lower == "changes"
    }

    private static func symbol(for title: String) -> String {
        let lower = title.lowercased()
        if lower.contains("icloud") || lower.contains("sync") { return "icloud.fill" }
        if lower.contains("gesture") || lower.contains("window") { return "macwindow" }
        if lower.contains("shelf") || lower.contains("finder") { return "tray.2.fill" }
        if lower.contains("ai") || lower.contains("chat") { return "sparkles" }
        if lower.contains("mcp") || lower.contains("agent") { return "network" }
        if lower.contains("notch") { return "rectangle.topthird.inset.filled" }
        if lower.contains("preview") { return "eye.fill" }
        if lower.contains("disk") { return "chart.pie.fill" }
        if lower.contains("calc") || lower.contains("scratchpad") { return "function" }
        return "star.fill"
    }
}

/// Curated offline release notes shown inside Valcast's native What's New window.
enum ReleaseNotesCatalog {
    static let bundled: [ReleaseNoteEntry] = [
        ReleaseNoteEntry(
            version: AppVersion("0.10.6")!,
            title: "Redesigned Menu Bar Manager, Window Gestures Scroll Fix & Word/Office Preview",
            date: "Dec 2026",
            summary: """
                Rebuilt Menu Bar Manager with a Bartender/Ice-style visual drag-and-drop layout \
                editor and macOS 27 fixes, fixed Window Gestures blocking scrolling on Macs with \
                a visible Dock, and added native Quick Look previews for Word, Excel, PowerPoint, \
                and iWork documents.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.10.6-menubar-layout",
                    symbol: "menubar.rectangle",
                    title: "Visual Drag-and-Drop Menu Bar Layout Editor",
                    detail: """
                        See all your live menu bar icons in Settings → Menu Bar and drag them \
                        between Always Visible, Hidden, and Always Hidden — or single-click any \
                        icon to toggle it — while fixing the macOS 27 toggle crash and hiding cap.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.6-window-gestures-scroll",
                    symbol: "hand.draw.fill",
                    title: "Fixed Window Gestures Scroll Lockup",
                    detail: """
                        Filtered out macOS's full-screen transparent Dock backdrop window so \
                        enabling Window Gestures on Macs with a permanently visible Dock never \
                        swallows scrolling, and added a 1.5s capture watchdog.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.6-office-preview",
                    symbol: "doc.richtext",
                    title: "Native Word, Excel, PowerPoint & iWork File Preview",
                    detail: """
                        Word (.docx/.doc), Excel (.xlsx/.xls), PowerPoint (.pptx/.ppt), Pages, \
                        Numbers, Keynote, and RTF files now render natively via Quick Look \
                        instead of opening as raw ZIP archives.
                        """
                )
            ],
            changes: [
                """
                Added quick Search and Arrange buttons right inside the Floating Menu Bar Panel, \
                and scoped hover reveal to the right side of the menu bar so app menus never trigger it.
                """
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.10.5")!,
            title: "Zero-Warp Smooth Notch Top Barrier",
            date: "Dec 2026",
            summary: """
                Removed cursor warping from the Notch file-drag top barrier so real trackpads \
                glide smoothly left and right along the top edge without Quartz's 250ms hardware \
                input suppression freeze, while still blocking Mission Control.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.10.5-notch-nowarp",
                    symbol: "macbook",
                    title: "Native-Feel Horizontal Trackpad Glide at the Notch",
                    detail: """
                        Rewriting drag event coordinates directly inside the HID event tap keeps \
                        the cursor below the menu bar without calling CGWarpMouseCursorPosition, \
                        eliminating real-trackpad sticking when moving horizontally at the top.
                        """
                )
            ],
            changes: []
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.10.4")!,
            title: "Butter-Smooth Notch Top Glide, Persistent Keep Awake & Safer Folder Rules",
            date: "Dec 2026",
            summary: """
                Eliminated horizontal stickiness along the Notch file-drag top barrier, made \
                Keep Awake hold both display and system assertions while surviving app restarts, \
                and protected macOS folder metadata like .localized from custom Folder Rules.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.10.4-notch-glide",
                    symbol: "macbook",
                    title: "Smooth Horizontal Glide Along the Notch Barrier",
                    detail: """
                        Disassociated and re-associated the mouse cursor around top-edge barrier \
                        warps to bypass Quartz's 250ms local-event suppression freeze, so dragging \
                        horizontally near the Notch glides effortlessly.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.4-keep-awake",
                    symbol: "cup.and.saucer.fill",
                    title: "Rock-Solid Indefinite Keep Awake",
                    detail: """
                        Display mode now holds both PreventUserIdleDisplaySleep and \
                        PreventUserIdleSystemSleep so locking your screen never lets the Mac fall \
                        asleep, and active manual sessions automatically resume across Valcast \
                        updates and relaunches.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.4-folder-rules-safety",
                    symbol: "folder.badge.gearshape",
                    title: "System Metadata Protection in Folder Rules",
                    detail: """
                        Custom Folder Rules now skip macOS folder metadata files like .localized \
                        and Icon\\r so Finder's folder styling stays intact.
                        """
                )
            ],
            changes: []
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.10.3")!,
            title: "Rock-Solid Notch File Drag & Top-Match Clipboard Search",
            date: "Dec 2026",
            summary: """
                Moved Notch file-drag tracking onto a dedicated event tap that expands the drop \
                tray early and stops the pointer below the menu bar so Mission Control never pops \
                open, and kept Clipboard History search pinned to the top result when OCR hits arrive.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.10.3-notch-drag-tap",
                    symbol: "macbook",
                    title: "Reliable Notch File Drag Without Mission Control",
                    detail: """
                        Replaced the global NSEvent monitor with a dedicated event tap so Finder \
                        drags always open the Notch as you approach and clamp the hardware cursor \
                        just below the menu bar inside the drop tray.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.3-clipboard-top-selection",
                    symbol: "list.bullet.rectangle",
                    title: "Clipboard Search Stays on the Top Match",
                    detail: """
                        Searching Clipboard History now keeps selection on the newest top result \
                        when async OCR matches arrive ahead of older text clips, instead of jumping \
                        down the list.
                        """
                )
            ],
            changes: [
                """
                Required a fresh drag pasteboard change before activating the Notch file-drag \
                barrier so normal window titlebar drags and text selections stay completely untouched.
                """
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.10.2")!,
            title: "Notch Top-Edge Drag Barrier, OCR Image Highlights & Fluid Quick Access Swipe",
            date: "Dec 2026",
            summary: """
                Stopped macOS Mission Control from popping open when dragging files into the \
                Notch, added yellow OCR match highlights directly on Clipboard image previews, \
                and eliminated Quick Access trackpad swipe stalls.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.10.2-notch-barrier",
                    symbol: "macbook",
                    title: "Notch Top-Edge File Drag Barrier",
                    detail: """
                        Active only during file drags, a lightweight top-bezel barrier keeps your \
                        pointer inside the Notch drop tray instead of touching y=0 so macOS never \
                        triggers Mission Control / Spaces while dropping files.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.2-clipboard-highlights",
                    symbol: "highlighter",
                    title: "Highlighted Text Matches on Clipboard Image Previews",
                    detail: """
                        Searching Clipboard History now highlights every matched word directly on \
                        the screenshot preview with crisp yellow Live Text-style callouts.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.2-quick-access-swipe",
                    symbol: "hand.point.left.fill",
                    title: "Butter-Smooth Quick Access Side-Swipe",
                    detail: """
                        Consolidated trackpad scroll-swipe handling at the panel level with an \
                        automatic settle watchdog so swiping a card away is just as fluid as \
                        clicking X and never gets stuck mid-swipe.
                        """
                )
            ],
            changes: [
                """
                Fixed global hotkeys (like ⌘⇧3 Screenshot) switching focus back to a previously \
                visited app when the palette was already closed.
                """,
                """
                Fixed hover tooltips on Shelf list and grid item actions (Quick Look, Reveal, \
                Remove) being clipped by the header or ScrollView bounds.
                """,
                """
                Fixed Shelf expand/collapse (< Back) and List/Grid morph animations so the glass \
                card resizes smoothly instead of snapping, and polished transitions across Quick \
                Access, 1Password detail view, and File Preview's Inspector sidebar.
                """
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.10.1")!,
            title: "Clipboard Image Search, Copy-to-Close Annotate & Earlier Notch Drop",
            date: "Dec 2026",
            summary: """
                Upgraded Clipboard History image OCR search with multi-word, accent-insensitive \
                matching and newest-first ordering, closed Annotate on Copy, and widened the \
                Notch file-drag approach zone.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.10.1-clipboard-ocr",
                    symbol: "text.viewfinder",
                    title: "Raycast-Grade Clipboard Image Text Search",
                    detail: """
                        Searching Clipboard History now matches multi-word and accent-insensitive \
                        text inside images, sorts image hits chronologically alongside text clips, \
                        and indexes fresh screenshots immediately while Clipboard History is open.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.1-annotate-copy-close",
                    symbol: "doc.on.doc",
                    title: "Copy & Close in Annotate",
                    detail: """
                        Clicking Copy or pressing ⌘C in the Annotate editor now copies the \
                        annotated screenshot to the clipboard and closes the editor immediately.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.1-notch-drag-approach",
                    symbol: "tray.and.arrow.down.fill",
                    title: "Earlier Notch Drop Tray Opening",
                    detail: """
                        Widened the Notch file-drag approach zone below the menu bar so the drop \
                        tray opens before your cursor reaches the top screen edge.
                        """
                )
            ],
            changes: []
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.10.0")!,
            title: "Native 1Password, CleanShot X Annotate Studio & Quick Access Swipe",
            date: "Dec 2026",
            summary: """
                Added a native, zero-leak 1Password integration backed by the official CLI and \
                Touch ID, rebuilt the Annotate canvas with native 120Hz direct manipulation, and \
                made Quick Access swipe-to-dismiss effortless.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.10.0-one-password",
                    symbol: "key.fill",
                    title: "Native Zero-Leak 1Password Integration",
                    detail: """
                        Search vaults, copy or paste passwords and live 2FA codes, inspect fields, \
                        and generate strong passwords directly from Valcast. Backed by the official \
                        1Password CLI + Touch ID with concealed clipboard writes, auto-clear timer, \
                        and zero secrets written to disk or Clipboard History.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.0-annotate-canvas",
                    symbol: "pencil.and.outline",
                    title: "Native AppKit Annotate Canvas & Live Handles",
                    detail: """
                        Resize corners, edges, and arrow endpoints directly with blue white-rimmed \
                        handles and live cursors, edit text in place on double-click, nudge with \
                        arrow keys, duplicate with ⌘D, and style selected items live.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.0-annotate-tools",
                    symbol: "sparkles.rectangle.stack",
                    title: "Tapered Arrows, Spotlight, Crop Mode & Background Studio",
                    detail: """
                        Added CleanShot-style tapered, curved, and double-headed arrows, Filled \
                        Rectangle, Spotlight dimming, interactive rule-of-thirds Crop with Rotate \
                        and Flip, plus Background Inset and 3×3 Alignment.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.10.0-quick-access-swipe",
                    symbol: "hand.point.left.fill",
                    title: "Effortless Quick Access Swipe-to-Dismiss",
                    detail: """
                        Two-finger trackpad swipes now work anywhere over a hovered Quick Access \
                        card (even over buttons), track peak flick velocity, and support a full \
                        right-click menu.
                        """
                )
            ],
            changes: [
                """
                Added a dynamic Notch safe zone and file-drag guard so dropping files into or \
                interacting with the Notch never triggers Window Gestures or top-edge drag-to-snap.
                """,
                "Eliminated duplicate ghost rendering while moving or resizing annotations."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.9.3")!,
            title: "CleanShot X & Dropover Parity Polish",
            date: "Dec 2026",
            summary: """
                Fixed area screenshot click-through, removed Finder restarts when hiding desktop \
                icons, and redesigned Shelf drag-over and Instant Actions to match Dropover.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.9.3-capture-fix",
                    symbol: "viewfinder",
                    title: "Reliable Area Capture & Zero-Flicker Desktop Hiding",
                    detail: """
                        Fixed unobstructed overlays passing clicks through on macOS WindowServer, \
                        excluded desktop icons directly via ScreenCaptureKit without restarting \
                        Finder, and refined outside-dimmed selection + Quick Access controls.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.9.3-dropover-shelf",
                    symbol: "bolt.circle.fill",
                    title: "Dropover-Style Shelf Drop Ring & Floating Instant Actions",
                    detail: """
                        Dragging over a shelf now shows a crisp blue focus ring and a single \
                        floating ⚡ trigger below the card that fans out into a spacious grid \
                        only when hovered, and drag-summoned shelves auto-dismiss if unused.
                        """
                )
            ],
            changes: [
                "Refined Quick Access hover layout with side-by-side Copy/Save pills and floating Annotate, Pin, and OCR bar.",
                "Simplified compact Shelf top chrome to a clean 2-button bar with centered drag grip."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.9.2")!,
            title: "Finder Space Preview, CleanShot Polish, Dropover Shelf & Fluid Notch",
            date: "Dec 2026",
            summary: """
                Universal File Preview from Finder Spacebar, precision crosshair and ⌘-hold zoom \
                loupe, instant Shift-or-shake Shelf summoning, and silky Notch enter/exit motion.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.9.2-finder-space",
                    symbol: "eye.fill",
                    title: "Finder Spacebar Universal Preview",
                    detail: """
                        Opt in from Settings → File Preview to open code, Markdown, JSON, CSV, \
                        archives, PDFs, and media directly in Valcast when pressing Space in Finder.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.9.2-capture",
                    symbol: "viewfinder",
                    title: "CleanShot-Style Crosshair, ⌘ Zoom & Audio Cues",
                    detail: """
                        Hold ⌘ during area capture for the pixel zoom loupe, hear distinct macOS \
                        audio cues for screenshots, OCR, and recordings, and pick Pixelate, Blur, \
                        or Solid redaction directly in the Annotate toolbar.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.9.2-shelf",
                    symbol: "tray.and.arrow.down.fill",
                    title: "Dropover-Grade Shelf Summoning & Card Polish",
                    detail: """
                        Press Shift (or your trigger key) while dragging to summon a shelf right \
                        away, or shake the cursor anytime, with a cleaner frosted drop well.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.9.2-notch",
                    symbol: "rectangle.topthird.inset.filled",
                    title: "Buttery Notch Enter & Exit Choreography",
                    detail: """
                        Kept expanded content smoothly fading out on collapse, timed closed wings \
                        re-entry, dropped offscreen blur overhead, and deferred monitor refreshes \
                        past the spring.
                        """
                )
            ],
            changes: [
                "Fixed Annotate editor top toolbar buttons being obscured by the window titlebar.",
                "Repositioned an existing empty unpinned shelf near the cursor instead of opening duplicates."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.9.1")!,
            title: "Fluid Notch Open Animation",
            date: "Dec 2026",
            summary: "Eliminated frame-0 stalls and conflicting hover springs when opening the Notch.",
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.9.1-notch-motion",
                    symbol: "rectangle.topthird.inset.filled",
                    title: "Single-Spring Notch Expansion",
                    detail: """
                        Hover transitions no longer override the Dynamic Island open spring, \
                        and closed wings cross-fade smoothly as expanded content blooms in.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.9.1-notch-frame",
                    symbol: "bolt.fill",
                    title: "Zero-Stall First Frame",
                    detail: """
                        Deferred battery, calendar, and media monitor refreshes past the \
                        initial spring frame and aligned floating-pill vertical anchoring.
                        """
                )
            ],
            changes: [
                "Removed the 1-frame hover recoil when opening the Notch on click or hover delay."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.9.0")!,
            title: "In-App What’s New, Finder Services & Swish-Grade Gestures",
            date: "Dec 2026",
            summary: """
                Native release notes inside Valcast, Finder right-click Services, \
                refined Window Gestures HUD and haptics, and a Notch stability fix.
                """,
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.9.0-whats-new",
                    symbol: "sparkles",
                    title: "Built-In What’s New",
                    detail: """
                        Browse current and past release highlights directly inside Valcast \
                        from the update pill, palette menu, or Settings → About.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.9.0-services",
                    symbol: "tray.2.fill",
                    title: "Finder Right-Click Services & File Actions",
                    detail: """
                        Right-click files, folders, images, or text to add to Shelf, preview, \
                        remove backgrounds, inspect disk usage, or ask Quick AI.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.9.0-gestures",
                    symbol: "hand.draw.fill",
                    title: "Polished Window Gestures HUD & Haptics",
                    detail: """
                        Liquid Glass frame morphs from the window itself, live radial progress \
                        rings, tighter deadzones, and instant tactile release haptics.
                        """
                )
            ],
            changes: [
                "Fixed a crash when clicking the Settings gear inside the expanded Notch.",
                "Added Add to Shelf, Preview, Disk Usage, and Quick AI to File Search’s ⌘K action menu."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.8.0")!,
            title: "Full-Setup iCloud Sync",
            date: "Dec 2026",
            summary: "Sign in on a new Mac and your entire Valcast setup arrives ready to go.",
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.8.0-sync",
                    symbol: "icloud.fill",
                    title: "Complete Configuration Sync",
                    detail: """
                        Feature switches, preferences, AI providers, custom commands, \
                        folder rules, and scratchpad sheets sync via iCloud.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.8.0-portable",
                    symbol: "folder.badge.gearshape",
                    title: "Portable Paths Across Macs",
                    detail: """
                        Search scopes, watched folders, script directories, and rules \
                        rewrite home paths automatically on another Mac.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.8.0-order",
                    symbol: "arrow.triangle.2.circlepath",
                    title: "Deterministic First-Mac Restore",
                    detail: """
                        Incoming sync applies feature switches first, followed by \
                        settings and content, so everything turns on cleanly.
                        """
                )
            ],
            changes: [
                "Expanded iCloud Sync categories, all enabled by default on new setups.",
                "Preserved local-only security boundaries for API keys, snippets listening, and permissions."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.7.1")!,
            title: "Quick AI Reliability Fix",
            date: "Dec 2026",
            summary: "Switching models or presets in Quick AI clears stale availability notices immediately.",
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.7.1-ai",
                    symbol: "sparkles",
                    title: "Instant Model & Preset Switching",
                    detail: """
                        Selecting a configured cloud or local model dismisses any prior \
                        Apple Intelligence warning right away.
                        """
                )
            ],
            changes: [
                "Added regression tests for switching models and presets across Quick AI and Chat windows."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.7.0")!,
            title: "Local Agent MCP Server & Valcast Identity",
            date: "Dec 2026",
            summary: "Let AI coding agents read and control Valcast locally over a private UNIX socket.",
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.7.0-mcp",
                    symbol: "network",
                    title: "Built-In Local MCP Server",
                    detail: """
                        Exposes 20 tools and 4 resources over ~/.config/valcast/mcp.sock \
                        with one-click setup for Claude, Cursor, and T3 Code.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.7.0-brand",
                    symbol: "app.badge.checkmark.fill",
                    title: "Complete Valcast Identity",
                    detail: "Unified bundle identifiers, URL schemes, icon, and helper roles cleanly under Valcast."
                )
            ],
            changes: [
                "Added optional localhost HTTP MCP transport with bearer token authentication.",
                "Added headless --role=mcp stdio bridge for seamless agent auto-launch."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.6.0")!,
            title: "Scratchpad Calc, Folder Rules & Toolbox",
            date: "Nov 2026",
            summary: "A major wave of built-in macOS utilities designed to replace single-purpose menu-bar apps.",
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.6.0-calc",
                    symbol: "function",
                    title: "Scratchpad Calc",
                    detail: """
                        Natural-language math, unit and currency conversions, variables, \
                        and live inline answers across multiple sheets.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.6.0-rules",
                    symbol: "folder.badge.gearshape",
                    title: "Automated Folder Rules",
                    detail: """
                        Watch Downloads or any folder with automatic sorting, renaming, \
                        archiving, duplicate detection, and one-click undo.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.6.0-toolbox",
                    symbol: "wrench.and.screwdriver.fill",
                    title: "Native Developer Toolbox",
                    detail: "Offline JSON/JWT/Base64/Regex/Hash/Color/Cron utilities without leaving Valcast."
                )
            ],
            changes: [
                "Added Universal File Previewer for code, Markdown, JSON, CSV, SQLite, archives, fonts, and media.",
                "Added Disk Usage Map with interactive sunburst and treemap visualizations and APFS clone accounting."
            ]
        ),
        ReleaseNoteEntry(
            version: AppVersion("0.5.0")!,
            title: "Notch Island, Floating Shelf & Window Gestures",
            date: "Nov 2026",
            summary: "Fluid trackpad window gestures, a Dynamic Island-inspired Notch hub, and floating Shelves.",
            highlights: [
                ReleaseNoteHighlight(
                    id: "0.5.0-notch",
                    symbol: "rectangle.topthird.inset.filled",
                    title: "Notch Island",
                    detail: """
                        Live Now Playing, Calendar glance, timers, battery status, \
                        and a drop tray right in your MacBook notch.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.5.0-shelf",
                    symbol: "tray.2.fill",
                    title: "Floating Shelf",
                    detail: """
                        Shake-to-summon drop shelves with instant actions for AirDrop, \
                        ZIP, OCR, PDF merge, and background removal.
                        """
                ),
                ReleaseNoteHighlight(
                    id: "0.5.0-gestures",
                    symbol: "hand.draw.fill",
                    title: "Window Gestures & Drag-to-Snap",
                    detail: "Two-finger titlebar swipes, pinches, Dock gestures, and edge drag snapping."
                )
            ],
            changes: [
                "Upgraded Screen Capture with pinned captures, annotation editor, scrolling capture, and Quick Access.",
                "Hardened update verification with hybrid Ed25519 + ML-DSA-65 post-quantum signatures."
            ]
        )
    ]

    static func entries(including liveReleases: [AvailableRelease] = []) -> [ReleaseNoteEntry] {
        var byVersion: [AppVersion: ReleaseNoteEntry] = [:]
        for entry in bundled {
            byVersion[entry.version] = entry
        }
        for release in liveReleases {
            guard byVersion[release.version] == nil,
                let markdown = release.releaseNotes,
                let parsed = ReleaseNotesParser.parse(
                    version: release.version,
                    markdown: markdown,
                    publishedAt: release.publishedAt
                )
            else { continue }
            byVersion[release.version] = parsed
        }
        return byVersion.values.sorted { $0.version > $1.version }
    }

    static func preferredSelection(
        requested: AppVersion?,
        running: AppVersion?,
        in entries: [ReleaseNoteEntry]
    ) -> ReleaseNoteEntry? {
        if let requested, let exact = entries.first(where: { $0.version == requested }) {
            return exact
        }
        if let running, let exact = entries.first(where: { $0.version == running }) {
            return exact
        }
        return entries.first
    }
}
