import CoreGraphics
import Foundation

@main
@MainActor
struct ScreenCaptureTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() {
        geometry()
        windowPicking()
        reading()
        cleaning()
        fileNames()
        quickAccess()
        loupe()
        annotateDocument()
        stitcher()
        recordingConfig()
        allInOne()
        print("ScreenCaptureTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func geometry() {
        let dragged = ScreenCaptureGeometry.rect(from: CGPoint(x: 50, y: 80), to: CGPoint(x: 10, y: 20))
        expect(dragged == CGRect(x: 10, y: 20, width: 40, height: 60), "a drag in any direction normalizes")
        let square = ScreenCaptureGeometry.rect(
            from: CGPoint(x: 50, y: 80), to: CGPoint(x: 10, y: 60), shape: .init(square: true))
        expect(square == CGRect(x: 10, y: 40, width: 40, height: 40),
            "Shift squares on the longer side, away from the anchor")
        let centred = ScreenCaptureGeometry.rect(
            from: CGPoint(x: 100, y: 100), to: CGPoint(x: 130, y: 90), shape: .init(fromCenter: true))
        expect(centred == CGRect(x: 70, y: 90, width: 60, height: 20), "Option grows from the centre")
        let both = ScreenCaptureGeometry.rect(
            from: CGPoint(x: 100, y: 100), to: CGPoint(x: 110, y: 130),
            shape: .init(square: true, fromCenter: true))
        expect(both == CGRect(x: 70, y: 70, width: 60, height: 60), "Shift and Option combine")
        expect(!ScreenCaptureGeometry.isCapturable(CGRect(x: 0, y: 0, width: 3, height: 100)),
            "a sliver is a stray click")
        expect(ScreenCaptureGeometry.isCapturable(CGRect(x: 0, y: 0, width: 4, height: 4)),
            "the minimum side is capturable")
        expect(!ScreenCaptureGeometry.isCapturable(.null), "nothing is not capturable")

        let appKit = CGRect(x: 100, y: 700, width: 200, height: 100)
        let display = ScreenCaptureGeometry.flipped(appKit, primaryHeight: 1000)
        expect(display == CGRect(x: 100, y: 200, width: 200, height: 100),
            "AppKit's y-up rect lands top-left in display space")
        expect(ScreenCaptureGeometry.flipped(display, primaryHeight: 1000) == appKit,
            "the flip is its own inverse")
        let above = CGRect(x: 0, y: 1000, width: 1920, height: 1080)
        expect(ScreenCaptureGeometry.flipped(above, primaryHeight: 1000).minY == -1080,
            "a display above the primary has negative display-space y")

        let aligned = ScreenCaptureGeometry.pixelAligned(
            CGRect(x: 10.3, y: 20.6, width: 5.1, height: 5.1), scale: 2)
        expect(aligned == CGRect(x: 10, y: 20.5, width: 5.5, height: 5.5),
            "alignment rounds outward to half points on a Retina display")
        expect(ScreenCaptureGeometry.pixelAligned(CGRect(x: 1.2, y: 1.2, width: 1, height: 1), scale: 1)
            == CGRect(x: 1, y: 1, width: 2, height: 2), "alignment covers every touched pixel at 1x")
        let size = ScreenCaptureGeometry.pixelSize(of: CGRect(x: 0, y: 0, width: 120.5, height: 40), scale: 2)
        expect(size.width == 241 && size.height == 80, "the readout counts device pixels")

        let desktop = CGRect(x: -1440, y: 0, width: 3360, height: 1080)
        expect(ScreenCaptureGeometry.clamped(CGRect(x: 1800, y: 900, width: 400, height: 400), to: desktop)
            == CGRect(x: 1800, y: 900, width: 120, height: 180), "a drag past the edge stops there")
        expect(ScreenCaptureGeometry.clamped(CGRect(x: 5000, y: 0, width: 10, height: 10), to: desktop) == .zero,
            "a rect off every display is empty")

        let screen = CGRect(x: 1920, y: 0, width: 1440, height: 900)
        let local = ScreenCaptureGeometry.local(CGRect(x: 2000, y: 800, width: 100, height: 50), in: screen)
        expect(local == CGRect(x: 80, y: 50, width: 100, height: 50),
            "a global rect draws top-left within its own screen")

        let screens: [(frame: CGRect, scale: CGFloat)] = [
            (CGRect(x: 0, y: 0, width: 1920, height: 1080), 1),
            (CGRect(x: 1920, y: 0, width: 1512, height: 982), 2)
        ]
        expect(ScreenCaptureGeometry.scale(for: CGRect(x: 1800, y: 0, width: 400, height: 100), screens: screens) == 2,
            "a rect across two displays takes the scale of the one holding most of it")
        expect(ScreenCaptureGeometry.scale(for: CGRect(x: 9000, y: 0, width: 4, height: 4), screens: screens) == 1,
            "a rect on no display falls back to 1x")
    }

    static func windowPicking() {
        let front = ScreenCaptureWindow(id: 1, frame: CGRect(x: 100, y: 100, width: 200, height: 200))
        let back = ScreenCaptureWindow(id: 2, frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        expect(ScreenCaptureGeometry.window(at: CGPoint(x: 150, y: 150), in: [front, back]) == front,
            "the frontmost window under the pointer wins")
        expect(ScreenCaptureGeometry.window(at: CGPoint(x: 500, y: 500), in: [front, back]) == back,
            "a point outside the front window falls through")
        expect(ScreenCaptureGeometry.window(at: CGPoint(x: 5000, y: 5000), in: [front, back]) == nil,
            "the desktop picks no window")
    }

    static func reading() {
        for reading in [ScreenCaptureReading.text("Hello\nWorld"), .code("https://example.com"), .text("")] {
            expect(ScreenCaptureReading(decoding: reading.encoded) == reading,
                "\(reading) survives the pipe")
        }
        expect(ScreenCaptureReading(decoding: "text\nline one\nline two") == .text("line one\nline two"),
            "only the first line break separates the tag")
        expect(ScreenCaptureReading(decoding: "pdf\nwhatever") == nil, "an unknown tag is refused")
        expect(ScreenCaptureReading(decoding: "") == nil, "an empty answer is refused")

        let long = String(repeating: "é", count: 20_000)
        let encoded = ScreenCaptureReading.text(long).encoded
        expect(encoded.utf8.count <= ScreenCaptureReading.maximumBytes, "the encoding fits the worker's cap")
        if case .text(let payload)? = ScreenCaptureReading(decoding: encoded) {
            expect(payload.allSatisfy { $0 == "é" }, "truncation never splits a character")
        } else {
            expect(false, "a truncated reading still decodes")
        }
    }

    static func cleaning() {
        expect(ScreenCaptureReading.cleaned("one  \ntwo\t\n\n\n\nthree\n\n") == "one\ntwo\n\nthree",
            "trailing spaces go and blank runs collapse to one")
        expect(ScreenCaptureReading.cleaned("\n\n  indented\r\nnext") == "  indented\nnext",
            "leading blanks go, indentation and line breaks stay")
        expect(ScreenCaptureReading.cleaned("   \n\t\n") == "", "whitespace alone is no text")
        expect(ScreenCaptureReading.preview(of: "  First line  \nsecond", limit: 40) == "First line",
            "the preview is the first line")
        expect(ScreenCaptureReading.preview(of: "abcdefghij", limit: 5) == "abcd…", "a long preview is cut")

        expect(ScreenCaptureReading.actionableURL(in: "https://example.com/path?q=1")?.host == "example.com",
            "https URLs are openable")
        expect(ScreenCaptureReading.actionableURL(in: "  HTTP://localhost:3000/test\n")?.scheme?.lowercased() == "http",
            "http URLs with surrounding whitespace are openable")
        expect(ScreenCaptureReading.actionableURL(in: "https://example.com/café") != nil,
            "Unicode URLs in QR codes are percent-encoded and openable")
        expect(ScreenCaptureReading.actionableURL(in: "mailto:hello@example.com")?.scheme?.lowercased() == "mailto",
            "mailto links are openable")
        expect(ScreenCaptureReading.actionableURL(in: "tel:+1-555-0100")?.scheme?.lowercased() == "tel",
            "tel links with digits are openable")
        expect(ScreenCaptureReading.actionableURL(in: "https://") == nil, "a bare scheme without host is refused")
        expect(ScreenCaptureReading.actionableURL(in: "Check https://example.com") == nil,
            "prose containing a URL is not treated as a standalone link")
        expect(ScreenCaptureReading.actionableURL(in: "https://example.com/a\nsecond") == nil,
            "multiline payloads are not treated as a standalone link")
        expect(ScreenCaptureReading.actionableURL(in: "file:///etc/passwd") == nil, "file URLs are refused")
        expect(ScreenCaptureReading.actionableURL(in: "javascript:alert(1)") == nil, "javascript URLs are refused")
        expect(ScreenCaptureReading.actionableURL(in: "ssh://user@host") == nil, "non-allowlisted schemes are refused")
        expect(ScreenCaptureReading.actionableURL(in: "WIFI:T:WPA;S:Net;P:Pass;;") == nil,
            "Wi-Fi QR payloads are not openable URLs")
        expect(ScreenCaptureReading.actionableURL(in: "012345678905") == nil, "plain barcodes are not URLs")
        expect(ScreenCaptureReading.actionableURL(in: "mailto:@example.com") == nil,
            "malformed mailto links are refused")
        expect(ScreenCaptureReading.actionableURL(in: "tel:abc") == nil, "tel links without digits are refused")

        expect(
            ScreenCaptureReading.linkPreview(for: URL(string: "https://example.com/")!, limit: 28) == "example.com",
            "https and a bare trailing slash are omitted from the link preview")
        expect(
            ScreenCaptureReading.linkPreview(for: URL(string: "https://example.com/docs/guide")!, limit: 28)
                == "example.com/docs/guide",
            "https link preview keeps host and path")
        expect(
            ScreenCaptureReading.linkPreview(for: URL(string: "http://example.com/login")!, limit: 28)
                == "http://example.com/login",
            "plain http scheme stays visible in the link preview")
        expect(
            ScreenCaptureReading.linkPreview(for: URL(string: "mailto:hello@example.com")!, limit: 28)
                == "hello@example.com",
            "mailto prefix is omitted from the link preview")
        expect(
            ScreenCaptureReading.linkPreview(for: URL(string: "tel:+15550100")!, limit: 28) == "+15550100",
            "tel prefix is omitted from the link preview")
    }

    static func fileNames() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = Date(timeIntervalSince1970: 1_764_597_802)
        let stamp = ScreenCaptureFileName.stamp(for: date, calendar: calendar)
        expect(stamp.day == "2025-12-01" && stamp.time == "14.03.22", "the stamp is macOS's shape")

        expect(ScreenCaptureFileName.unique("Shot", existing: []) == "Shot.png", "a free name is kept")
        expect(ScreenCaptureFileName.unique("Shot", existing: ["Shot.png", "Shot (2).png"]) == "Shot (3).png",
            "a taken name counts upward")
        expect(ScreenCaptureFileName.unique("a/b:c", existing: []) == "a-b-c.png", "path separators are replaced")
        expect(ScreenCaptureFileName.unique("  ", existing: []) == "Screenshot.png", "an empty base still names a file")
    }

    static func quickAccess() {
        typealias Layout = ScreenCaptureQuickAccessLayout
        let wide = Layout.cardSize(
            for: CGSize(width: 4000, height: 200), width: 200, minimumHeight: 100, maximumHeight: 180)
        expect(wide == CGSize(width: 200, height: 100), "a wide capture keeps the card's floor")
        let tall = Layout.cardSize(
            for: CGSize(width: 100, height: 2000), width: 200, minimumHeight: 100, maximumHeight: 180)
        expect(tall.height == 180, "a tall capture stops at the ceiling")
        let even = Layout.cardSize(
            for: CGSize(width: 1600, height: 1000), width: 200, minimumHeight: 100, maximumHeight: 180)
        expect(even.height == 125, "a regular capture keeps its aspect")

        expect(Layout.stackHeight([100, 120], spacing: 10) == 230, "the stack counts the gaps between")
        expect(Layout.stackHeight([], spacing: 10) == 0, "an empty stack has no height")
        expect(Layout.fittingCount([100, 100, 100], spacing: 10, available: 215) == 2,
            "the oldest card leaves when the stack outgrows the screen")
        expect(Layout.fittingCount([500], spacing: 10, available: 200) == 1, "the newest card always stays")

        let visible = CGRect(x: 0, y: 40, width: 1000, height: 800)
        let left = Layout.panelFrame(
            stackHeight: 100, cardWidth: 200, margin: 16, corner: .bottomLeft, in: visible)
        expect(left == CGRect(x: 0, y: 40, width: 232, height: 132), "a left stack sits flush at the bottom")
        let right = Layout.panelFrame(
            stackHeight: 100, cardWidth: 200, margin: 16, corner: .topRight, in: visible)
        expect(right == CGRect(x: 768, y: 708, width: 232, height: 132), "a right stack hangs from the top")
        let capped = Layout.panelFrame(
            stackHeight: 5000, cardWidth: 200, margin: 16, corner: .bottomLeft, in: visible)
        expect(capped.height == 800, "the panel never outgrows the screen")

        expect(Layout.isSwipe(CGSize(width: -20, height: 5), corner: .bottomLeft), "left toward a left edge swipes")
        expect(!Layout.isSwipe(CGSize(width: 20, height: 5), corner: .bottomLeft), "away from the edge drags out")
        expect(!Layout.isSwipe(CGSize(width: -5, height: 20), corner: .bottomLeft), "an upward drag drags out")
        expect(Layout.isSwipe(CGSize(width: 20, height: -5), corner: .topRight), "right toward a right edge swipes")

        expect(Layout.swipeOffset(for: -50, corner: .bottomLeft) == -50, "toward the edge tracks 1:1")
        let pulled = Layout.swipeOffset(for: 500, corner: .bottomLeft)
        expect(pulled > 0 && pulled < Layout.resistanceLimit, "away from the edge resists")

        expect(Layout.dismisses(offset: -90, velocity: 0, cardWidth: 200, corner: .bottomLeft),
            "a drag most of the way out dismisses")
        expect(!Layout.dismisses(offset: -40, velocity: -100, cardWidth: 200, corner: .bottomLeft),
            "a short, slow drag springs back")
        expect(Layout.dismisses(offset: -10, velocity: -900, cardWidth: 200, corner: .bottomLeft),
            "a flick toward the edge dismisses")
        expect(!Layout.dismisses(offset: 10, velocity: 900, cardWidth: 200, corner: .bottomLeft),
            "a flick away from the edge does not")
    }

    static func loupe() {
        let screen = CGRect(x: 1920, y: 0, width: 1440, height: 900)
        expect(ScreenCaptureGeometry.local(CGPoint(x: 2000, y: 800), in: screen) == CGPoint(x: 80, y: 100),
            "a global point lands in the screen's top-left space")
        let middle = ScreenCaptureLoupe.sample(
            at: CGPoint(x: 50, y: 50), scale: 2, imageWidth: 400, imageHeight: 400, across: 15)
        expect(middle?.source == CGRect(x: 93, y: 93, width: 15, height: 15), "the pointer's pixel is centred")
        expect(middle?.destination == CGRect(x: 0, y: 0, width: 1, height: 1), "an inner sample fills the loupe")
        expect(middle?.pixelX == 100 && middle?.pixelY == 100, "points become snapshot pixels")

        let corner = ScreenCaptureLoupe.sample(
            at: .zero, scale: 1, imageWidth: 100, imageHeight: 100, across: 15)
        expect(corner?.source == CGRect(x: 0, y: 0, width: 8, height: 8), "a corner sample is clipped")
        expect(corner?.destination == CGRect(x: 7.0 / 15, y: 7.0 / 15, width: 8.0 / 15, height: 8.0 / 15),
            "a clipped sample keeps its pixels where they belong")
        let past = ScreenCaptureLoupe.sample(
            at: CGPoint(x: 500, y: 500), scale: 1, imageWidth: 100, imageHeight: 100, across: 15)
        expect(past?.pixelX == 99, "a pointer past the edge reads the last pixel")
        expect(ScreenCaptureLoupe.sample(at: .zero, scale: 0, imageWidth: 10, imageHeight: 10) == nil,
            "no scale samples nothing")

        let size = CGSize(width: 100, height: 120)
        let bounds = CGSize(width: 1000, height: 800)
        expect(ScreenCaptureLoupe.origin(beside: CGPoint(x: 100, y: 100), size: size, gap: 20, in: bounds)
            == CGPoint(x: 120, y: 120), "the loupe sits below and right of the pointer")
        expect(ScreenCaptureLoupe.origin(beside: CGPoint(x: 950, y: 750), size: size, gap: 20, in: bounds)
            == CGPoint(x: 830, y: 610), "near the far corner it flips to stay whole")
    }

    static func annotateDocument() {
        var defaults = AnnotateToolDefaults()
        expect(defaults[.arrow].color == .coral, "arrow starts coral")
        expect(defaults[.highlighter].color == .yellow, "highlighter starts yellow")
        defaults[.arrow].color = .blue
        expect(defaults[.highlighter].color == .yellow, "styling arrow never clobbers highlighter")

        let arrow = AnnotateItem(kind: .arrow(
            start: CGPoint(x: 10, y: 10), end: CGPoint(x: 110, y: 10), strokeWidth: 4, color: .coral))
        expect(arrow.hitTest(point: CGPoint(x: 60, y: 12)), "arrow hit-tests near segment")
        expect(!arrow.hitTest(point: CGPoint(x: 60, y: 50)), "arrow misses distant points")
        let moved = arrow.translated(by: CGSize(width: 20, height: 30))
        expect(moved.hitTest(point: CGPoint(x: 80, y: 40)), "translated arrow moves hit area")

        let snapped = AnnotateItem.snappedEnd(from: .zero, to: CGPoint(x: 100, y: 12))
        expect(abs(snapped.y) < 0.01 && snapped.x > 95, "shift snap flattens near-horizontal lines")

        var bg = AnnotateBackgroundStyle(preset: .ocean, padding: 40, cornerRadius: 12, shadowRadius: 20, aspectRatio: .ratio16x9)
        let framed = bg.layout(for: CGSize(width: 400, height: 400))
        expect(abs(framed.canvas.width / framed.canvas.height - 16.0 / 9.0) < 0.02, "aspect ratio frames canvas")
        expect(framed.imageRect.size == CGSize(width: 400, height: 400), "image keeps original pixel size")
        bg.preset = .none
        expect(bg.layout(for: CGSize(width: 400, height: 300)).canvas == CGSize(width: 400, height: 300),
            "no background returns original size")

        var history = AnnotateHistory()
        expect(!history.canUndo && !history.canRedo, "fresh history has empty stacks")
        history.commit { $0.items.append(arrow); $0.nextCounter = 2 }
        expect(history.canUndo && history.current.items.count == 1, "commit records undo state")
        expect(history.undo() && history.current.items.isEmpty && history.canRedo, "undo reverts cleanly")
        expect(history.redo() && history.current.items.count == 1, "redo reapplies cleanly")
    }

    static func stitcher() {
        let width = 80
        let height = 200
        let fullHeight = 320
        var page = [UInt8](repeating: 0, count: width * fullHeight)
        for y in 0..<fullHeight {
            for x in 0..<width {
                page[y * width + x] = UInt8((y * 13 + x * 7 + (y / 11) * 41) & 0xFF)
            }
        }
        let frame1 = Array(page[0..<(width * height)])
        let shift = 52
        let frame2 = Array(page[(shift * width)..<((shift + height) * width)])

        let detected = ScreenCaptureStitcher.matchVerticalShift(
            previous: frame1, current: frame2, width: width, height: height)
        expect(detected == .shifted(shift), "stitcher recovers exact vertical scroll shift (got \(detected))")

        let stationary = ScreenCaptureStitcher.matchVerticalShift(
            previous: frame1, current: frame1, width: width, height: height)
        expect(stationary == .unchanged, "identical frames are reported unchanged (got \(stationary))")

        let unrelated = ScreenCaptureStitcher.matchVerticalShift(
            previous: frame1, current: frame1.map { 255 - $0 }, width: width, height: height)
        expect(unrelated == .unmatched, "unrelated frames do not match (got \(unrelated))")

        stitcherRepeatingRows()
    }

    /// A table whose rows repeat every 24 px, except for an ID cell when `uniqueIDs` is set.
    private static func tablePage(width: Int, height: Int, uniqueIDs: Bool) -> [UInt8] {
        var page = [UInt8](repeating: 245, count: width * height)
        for y in 0..<height {
            let row = y / 24
            let line = y % 24
            for x in 0..<width {
                var value: UInt8 = 245
                if line < 2 {
                    value = 120
                } else if (6..<18).contains(line) {
                    if (10..<50).contains(x), (x / 3 + line) % 4 == 0 { value = 40 }
                    if (60..<100).contains(x) {
                        let seed = uniqueIDs ? row * 7919 : 0
                        if (x * 31 + line * 17 + seed) % 5 == 0 { value = 30 }
                    }
                }
                page[y * width + x] = value
            }
        }
        return page
    }

    static func stitcherRepeatingRows() {
        let width = 120
        let height = 200
        let shift = 70
        func frames(_ page: [UInt8]) -> ([UInt8], [UInt8]) {
            (Array(page[0..<(width * height)]), Array(page[(shift * width)..<((shift + height) * width)]))
        }

        let (nearOld, nearNew) = frames(tablePage(width: width, height: 400, uniqueIDs: true))
        let near = ScreenCaptureStitcher.matchVerticalShift(
            previous: nearOld, current: nearNew, width: width, height: height)
        expect(near == .shifted(shift), "near-identical rows align on the true shift, not a row alias (got \(near))")
        let stillRows = ScreenCaptureStitcher.matchVerticalShift(
            previous: nearOld, current: nearOld, width: width, height: height, expectedShift: 48)
        expect(stillRows == .unchanged, "unmoved repeating rows are unchanged despite a scroll hint (got \(stillRows))")

        let (sameOld, sameNew) = frames(tablePage(width: width, height: 400, uniqueIDs: false))
        let unhinted = ScreenCaptureStitcher.matchVerticalShift(
            previous: sameOld, current: sameNew, width: width, height: height)
        expect(unhinted == .ambiguous, "identical rows with no scroll hint are rejected (got \(unhinted))")
        let hinted = ScreenCaptureStitcher.matchVerticalShift(
            previous: sameOld, current: sameNew, width: width, height: height, expectedShift: 74)
        expect(hinted == .shifted(shift), "a scroll hint picks the alias nearest the real travel (got \(hinted))")
        let halfway = ScreenCaptureStitcher.matchVerticalShift(
            previous: sameOld, current: sameNew, width: width, height: height, expectedShift: 82)
        expect(halfway == .ambiguous, "a hint midway between two aliases is rejected (got \(halfway))")

        var stickyNew = nearNew
        stickyNew.replaceSubrange(0..<(10 * width), with: nearOld[0..<(10 * width)])
        let sticky = ScreenCaptureStitcher.matchVerticalShift(
            previous: nearOld, current: stickyNew, width: width, height: height)
        expect(sticky == .shifted(shift), "a pinned header does not pull the match off (got \(sticky))")
    }

    static func recordingConfig() {
        expect(ScreenCaptureRecordingFormatters.elapsed(0) == "00:00", "zero elapsed formats 00:00")
        expect(ScreenCaptureRecordingFormatters.elapsed(75.9) == "01:15", "75s formats 01:15")
        let unique = ScreenCaptureRecordingFormatters.uniqueFilename(
            base: "Recording", ext: "mp4", existing: ["Recording.mp4", "Recording (2).mp4"])
        expect(unique == "Recording (3).mp4", "unique filename increments cleanly")
        for microphone in [ScreenCaptureMicrophone.off, .systemDefault, .device("BuiltInMicrophoneDevice")] {
            expect(
                ScreenCaptureMicrophone(rawValue: microphone.rawValue) == microphone,
                "microphone \(microphone.rawValue) round-trips")
        }
        expect(ScreenCaptureMicrophone(rawValue: "") == .off, "an unset microphone is off")
        let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let fresh = URL(filePath: "/r/fresh"), stale = URL(filePath: "/r/stale")
        let expired = ScreenCaptureUnsavedRecordings.expired(
            [(url: fresh, created: now.addingTimeInterval(-86_400)),
             (url: stale, created: now.addingTimeInterval(-8 * 86_400))],
            now: now)
        expect(expired == [stale], "only a recording over a week old is deleted")
    }

    static func allInOne() {
        typealias Layout = ScreenCaptureAllInOneLayout
        let rect = CGRect(x: 100, y: 100, width: 200, height: 100)
        expect(Layout.grip(at: CGPoint(x: 200, y: 150), in: rect) == .move, "the body moves")
        expect(Layout.grip(at: CGPoint(x: 50, y: 150), in: rect) == nil, "outside starts a new one")
        expect(Layout.grip(at: CGPoint(x: 96, y: 203), in: rect) == .init(left: true, top: true),
            "just outside a corner still grabs both edges")
        expect(Layout.grip(at: CGPoint(x: 300, y: 150), in: rect) == .init(right: true),
            "the right edge resizes alone")

        let desktop = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let grown = Layout.adjusted(rect, grip: .init(right: true), by: CGVector(dx: 50, dy: 30), within: desktop)
        expect(grown == CGRect(x: 100, y: 100, width: 250, height: 100), "an edge ignores the other axis")
        let flippedOver = Layout.adjusted(
            rect, grip: .init(left: true), by: CGVector(dx: 260, dy: 0), within: desktop)
        expect(flippedOver == CGRect(x: 300, y: 100, width: 60, height: 100), "dragging past the far edge flips")
        let moved = Layout.adjusted(rect, grip: .move, by: CGVector(dx: -500, dy: 900), within: desktop)
        expect(moved == CGRect(x: 0, y: 700, width: 200, height: 100), "a move stops at the desktop's edge")

        let screen = CGSize(width: 1440, height: 900)
        let bar = Layout.barSize
        let below = Layout.barFrame(for: CGRect(x: 600, y: 100, width: 240, height: 200), screenSize: screen)
        expect(below.minY == 300 + Layout.barGap && below.midX == 720, "the bar centres under the selection")
        let above = Layout.barFrame(for: CGRect(x: 600, y: 600, width: 240, height: 280), screenSize: screen)
        expect(above.maxY == 600 - Layout.barGap, "no room below puts it above")
        let inside = Layout.barFrame(for: CGRect(x: 0, y: 0, width: 1440, height: 900), screenSize: screen)
        expect(inside.maxY == 900 - Layout.barGap && inside.width == bar.width,
            "a full-screen selection keeps the bar inside its bottom edge")
        let edge = Layout.barFrame(for: CGRect(x: 0, y: 100, width: 40, height: 40), screenSize: screen)
        expect(edge.minX == Layout.screenMargin, "the bar stays on screen")

        expect(ScreenCaptureAllInOneAction(digit: "1") == .screenshot, "1 is Screenshot")
        expect(ScreenCaptureAllInOneAction(digit: "5") == .recordGIF, "5 is GIF")
        expect(ScreenCaptureAllInOneAction(digit: "6") == nil && ScreenCaptureAllInOneAction(digit: "a") == nil,
            "other keys do nothing")
        expect(ScreenCaptureAllInOneAction.allCases.map(\.digit) == ["1", "2", "3", "4", "5"],
            "digits follow the bar's order")
    }
}
