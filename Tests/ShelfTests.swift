import Foundation

@main
@MainActor
struct ShelfTests {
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
        testShakeDetector()
        testItemAndRecordSerialization()
        testClosePolicies()
        testFileNamingAndCollisions()
        testEdgeSnappingAndPlacement()
        testInstantActionsAndResizePresets()
        print("ShelfTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func testShakeDetector() {
        var detector = ShelfShakeDetector()
        var triggered = false
        let points: [(Double, Double, TimeInterval)] = [
            (100, 200, 1.00),
            (150, 202, 1.05),
            (95, 204, 1.11),
            (155, 201, 1.18),
            (90, 203, 1.24),
            (150, 202, 1.30)
        ]
        for (x, y, t) in points {
            if detector.record(x: x, y: y, timestamp: t, dragChangeCount: 7, sensitivity: .medium) {
                triggered = true
                break
            }
        }
        expect(triggered, "medium sensitivity triggers on 4 brisk horizontal reversals")

        let cooldownHit = detector.record(
            x: 80, y: 200, timestamp: 1.40, dragChangeCount: 7, sensitivity: .high)
        expect(!cooldownHit, "cooldown suppresses immediate re-trigger")

        var verticalDetector = ShelfShakeDetector()
        var verticalTriggered = false
        let verticalPoints: [(Double, Double, TimeInterval)] = [
            (100, 100, 5.00),
            (135, 220, 5.06),
            (95, 340, 5.12),
            (135, 460, 5.18),
            (95, 580, 5.24),
            (135, 700, 5.30)
        ]
        for (x, y, t) in verticalPoints {
            if verticalDetector.record(x: x, y: y, timestamp: t, dragChangeCount: 2, sensitivity: .high) {
                verticalTriggered = true
            }
        }
        expect(!verticalTriggered, "mostly vertical movement does not trigger shake")

        var slowDetector = ShelfShakeDetector()
        var slowTriggered = false
        let slowPoints: [(Double, Double, TimeInterval)] = [
            (100, 100, 10.0),
            (160, 100, 10.4),
            (100, 100, 10.8),
            (160, 100, 11.2),
            (100, 100, 11.6)
        ]
        for (x, y, t) in slowPoints {
            if slowDetector.record(x: x, y: y, timestamp: t, dragChangeCount: 3, sensitivity: .high) {
                slowTriggered = true
            }
        }
        expect(!slowTriggered, "slow gaps above idle threshold do not accumulate reversals")

        var changeCountDetector = ShelfShakeDetector()
        _ = changeCountDetector.record(x: 100, y: 100, timestamp: 20.0, dragChangeCount: 1, sensitivity: .high)
        _ = changeCountDetector.record(x: 150, y: 100, timestamp: 20.04, dragChangeCount: 1, sensitivity: .high)
        _ = changeCountDetector.record(x: 100, y: 100, timestamp: 20.08, dragChangeCount: 1, sensitivity: .high)
        _ = changeCountDetector.record(x: 150, y: 100, timestamp: 20.12, dragChangeCount: 1, sensitivity: .high)
        let afterNewDrag = changeCountDetector.record(
            x: 100, y: 100, timestamp: 20.16, dragChangeCount: 2, sensitivity: .high)
        expect(!afterNewDrag, "new drag pasteboard changeCount resets in-progress shake")

        var highDetector = ShelfShakeDetector()
        var lowDetector = ShelfShakeDetector()
        let threeReversals: [(Double, Double, TimeInterval)] = [
            (100, 100, 30.00),
            (130, 100, 30.05),
            (100, 100, 30.10),
            (130, 100, 30.15),
            (100, 100, 30.20)
        ]
        var highHit = false
        var lowHit = false
        for (x, y, t) in threeReversals {
            if highDetector.record(x: x, y: y, timestamp: t, dragChangeCount: 9, sensitivity: .high) {
                highHit = true
            }
            if lowDetector.record(x: x, y: y, timestamp: t, dragChangeCount: 9, sensitivity: .low) {
                lowHit = true
            }
        }
        expect(highHit && !lowHit, "high sensitivity triggers on shorter strokes where low does not")
    }

    static func testItemAndRecordSerialization() {
        let imageURL = URL(fileURLWithPath: "/tmp/sample.heic")
        let pdfURL = URL(fileURLWithPath: "/tmp/report.pdf")
        let zipURL = URL(fileURLWithPath: "/tmp/bundle.tar.gz")
        let webURL = URL(string: "https://dropoverapp.com/docs")!

        let imageItem = ShelfItem(
            kind: .image, title: "sample.heic", url: imageURL,
            bookmarkData: Data([1, 2, 3]), isManagedFile: false, fileSize: 4096)
        let pdfItem = ShelfItem(kind: .file, title: "report.pdf", url: pdfURL, fileSize: 1024)
        let archiveItem = ShelfItem(kind: .file, title: "bundle.tar.gz", url: zipURL)
        let urlItem = ShelfItem(kind: .url, title: "Dropover Docs", url: webURL, textContent: webURL.absoluteString)
        let textItem = ShelfItem(kind: .text, title: "Hello", textContent: "Hello world")

        expect(imageItem.isImageFile && imageItem.canOCR && imageItem.canRemoveBackground && imageItem.canCombineToPDF,
               "HEIC image supports OCR, background removal and PDF combine")
        expect(pdfItem.isPDFFile && pdfItem.canOCR && pdfItem.canCombineToPDF && !pdfItem.canRemoveBackground,
               "PDF supports OCR and PDF combine but not background removal")
        expect(archiveItem.isArchiveFile, "compound .tar.gz recognized as archive")
        expect(!urlItem.isFileBacked && !urlItem.canQuickLook && urlItem.subtitle == "dropoverapp.com",
               "web URL is not file-backed and uses host as subtitle")
        expect(textItem.isTextBased && !textItem.isFileBacked, "plain text classified properly")

        let record = ShelfRecord(
            title: "Design Assets",
            items: [imageItem, pdfItem, urlItem],
            isPinned: true,
            isExpanded: true,
            layoutMode: .grid,
            colorTag: .blue,
            origin: ShelfPoint(x: 120, y: 340)
        )
        let snapshot = ShelfStoreSnapshot(
            pinnedShelves: [record],
            recentClosed: [],
            recentFolders: ["/Users/test/Desktop"]
        )

        do {
            let data = try JSONEncoder().encode(snapshot)
            let decoded = try JSONDecoder().decode(ShelfStoreSnapshot.self, from: data)
            expect(decoded == snapshot, "ShelfStoreSnapshot round-trips cleanly through JSON")
            expect(decoded.pinnedShelves.first?.items.first?.bookmarkData == Data([1, 2, 3]),
                   "bookmark data survives serialization")
            expect(decoded.pinnedShelves.first?.totalFileSize == 5120, "total file size sums file items")
        } catch {
            expect(false, "JSON round-trip threw: \(error)")
        }
    }

    static func testClosePolicies() {
        let undragged = ShelfItem(kind: .file, title: "a.txt", url: URL(fileURLWithPath: "/tmp/a.txt"), wasDraggedOut: false)
        let dragged = ShelfItem(kind: .file, title: "b.txt", url: URL(fileURLWithPath: "/tmp/b.txt"), wasDraggedOut: true)

        let emptyShelf = ShelfRecord(items: [], isPinned: false)
        let undraggedShelf = ShelfRecord(items: [undragged], isPinned: false)
        let draggedShelf = ShelfRecord(items: [dragged], isPinned: false)
        let pinnedShelf = ShelfRecord(items: [undragged], isPinned: true)

        expect(!ShelfClosePolicy.needsConfirmation(for: emptyShelf), "empty shelf closes without prompt")
        expect(ShelfClosePolicy.needsConfirmation(for: undraggedShelf), "undragged items prompt before closing")
        expect(!ShelfClosePolicy.needsConfirmation(for: draggedShelf), "already dragged items close without prompt")
        expect(!ShelfClosePolicy.needsConfirmation(for: pinnedShelf), "pinned shelf does not prompt")

        expect(ShelfClosePolicy.shouldAutoCloseAfterDragOut(shelf: emptyShelf, autoCloseEnabled: true),
               "empty unpinned shelf auto-closes when enabled")
        expect(!ShelfClosePolicy.shouldAutoCloseAfterDragOut(shelf: emptyShelf, autoCloseEnabled: false),
               "auto-close respects setting")
        let emptyPinned = ShelfRecord(items: [], isPinned: true)
        expect(!ShelfClosePolicy.shouldAutoCloseAfterDragOut(shelf: emptyPinned, autoCloseEnabled: true),
               "pinned shelf never auto-closes")
    }

    static func testFileNamingAndCollisions() {
        let dir = URL(fileURLWithPath: "/tmp/shelf-test", isDirectory: true)
        let existing: Set<String> = [
            "/tmp/shelf-test/photo.png",
            "/tmp/shelf-test/photo 2.png"
        ]
        let unique = ShelfFileNaming.uniqueURL(
            in: dir, baseName: "photo", extension: "png",
            exists: { existing.contains($0.path) })
        expect(unique.lastPathComponent == "photo 3.png", "collision appends incrementing number")

        let sanitized = ShelfFileNaming.sanitizedFilename("  ../bad:name/here\n  ", fallback: "Item")
        expect(!sanitized.contains("/") && !sanitized.contains(":") && !sanitized.hasPrefix("."),
               "illegal path characters and leading dots are stripped: \(sanitized)")

        let emptyFallback = ShelfFileNaming.sanitizedFilename("...", fallback: "Fallback")
        expect(emptyFallback == "Fallback", "all-dot name uses fallback")

        let tarStem = ShelfFileNaming.extractedFolderStem(for: URL(fileURLWithPath: "/tmp/release.tar.gz"))
        expect(tarStem == "release", "compound .tar.gz strips both extensions")

        let singleArchive = ShelfFileNaming.archiveStem(for: [
            ShelfItem(kind: .file, title: "deck.key", url: URL(fileURLWithPath: "/tmp/deck.key"))
        ])
        let multiArchive = ShelfFileNaming.archiveStem(for: [
            ShelfItem(kind: .file, title: "a.png", url: URL(fileURLWithPath: "/tmp/a.png")),
            ShelfItem(kind: .file, title: "b.png", url: URL(fileURLWithPath: "/tmp/b.png"))
        ])
        expect(singleArchive == "deck" && multiArchive == "Archive", "archive naming handles single vs multiple")
    }

    static func testEdgeSnappingAndPlacement() {
        let screen = ShelfRect(x: 0, y: 0, width: 1440, height: 900)
        let size = (width: 240.0, height: 220.0)

        let snappedLeft = ShelfEdgeSnap.snappedOrigin(
            for: ShelfPoint(x: 18, y: 400), size: size, visibleFrame: screen)
        expect(snappedLeft.x == 10 && snappedLeft.y == 400, "snaps to left edge inset within threshold")

        let snappedRightTop = ShelfEdgeSnap.snappedOrigin(
            for: ShelfPoint(x: 1185, y: 665), size: size, visibleFrame: screen)
        expect(snappedRightTop.x == 1190 && snappedRightTop.y == 670,
               "snaps to right and top edges within threshold: \(snappedRightTop)")

        let clamped = ShelfEdgeSnap.snappedOrigin(
            for: ShelfPoint(x: -50, y: 950), size: size, visibleFrame: screen)
        expect(clamped.x == 10 && clamped.y == 670, "clamps outside coordinates inside visible frame")

        let first = ShelfEdgeSnap.placementNearCursor(
            cursor: ShelfPoint(x: 700, y: 500), size: size, visibleFrame: screen, existingOrigins: [])
        let second = ShelfEdgeSnap.placementNearCursor(
            cursor: ShelfPoint(x: 700, y: 500), size: size, visibleFrame: screen, existingOrigins: [first])
        expect(first != second, "second shelf cascades away from existing shelf at same cursor")
    }

    static func testInstantActionsAndResizePresets() {
        let sanitized = ShelfInstantActionID.sanitize(["airDrop", "invalid", "compressZip", "airDrop"])
        expect(sanitized == [.airDrop, .compressZip], "instant action sanitization drops unknowns and duplicates")
        expect(ShelfInstantActionID.decode(from: nil) == ShelfInstantActionID.defaults,
               "nil stored instant actions falls back to defaults")

        let small = ShelfImageResizePreset.width640.targetSize(fromWidth: 1600, height: 800)
        expect(small.width == 640 && small.height == 320, "640px preset scales longest edge proportionally")

        let noUpscale = ShelfImageResizePreset.width1920.targetSize(fromWidth: 800, height: 600)
        expect(noUpscale.width == 800 && noUpscale.height == 600, "edge preset does not upscale smaller image")

        let half = ShelfImageResizePreset.scale50.targetSize(fromWidth: 1000, height: 500)
        expect(half.width == 500 && half.height == 250, "50% preset halves both dimensions")

        let customKeep = ShelfImageResizePreset.customTargetSize(
            fromWidth: 1000, height: 500, requestedWidth: 400, requestedHeight: nil, preserveAspectRatio: true)
        expect(customKeep.width == 400 && customKeep.height == 200, "width-only custom resize computes height")

        let customStretch = ShelfImageResizePreset.customTargetSize(
            fromWidth: 1000, height: 500, requestedWidth: 300, requestedHeight: 300, preserveAspectRatio: false)
        expect(customStretch.width == 300 && customStretch.height == 300,
               "non-aspect-preserving custom resize uses exact dimensions")
    }
}
