import CoreGraphics
import Darwin
import Foundation

@main
@MainActor
struct DiskUsageTests {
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

    static func main() async {
        testSizeFormattingAndVolumeMath()
        testHardLinkAccounting()
        testTreeBuilderPathsBreadcrumbsAndRemoval()
        testSunburstLayoutAndPolarHitTesting()
        testTreemapLayoutAndRectHitTesting()
        testCollectorDeduplication()
        await testRealTempDirectoryBulkScan()
        print("DiskUsageTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func testSizeFormattingAndVolumeMath() {
        expect(DiskSizeFormat.bytes(0) == "0 B", "zero bytes formats cleanly")
        expect(DiskSizeFormat.bytes(999) == "999 B", "sub-KB formats in bytes")
        expect(DiskSizeFormat.bytes(1_500) == "1.50 KB", "decimal KB formatting")
        expect(DiskSizeFormat.bytes(25_400_000) == "25.4 MB", "decimal MB formatting")
        expect(DiskSizeFormat.bytes(125_000_000_000) == "125 GB", "decimal GB formatting")
        expect(DiskSizeFormat.percentage(0) == "0%", "zero percent")
        expect(DiskSizeFormat.percentage(0.0005) == "<0.1%", "tiny percent floor")
        expect(DiskSizeFormat.percentage(0.043) == "4.3%", "single-digit percent")
        expect(DiskSizeFormat.percentage(0.427) == "43%", "double-digit percent")

        let volume = DiskVolumeInfo(
            id: "/", name: "Macintosh HD", mountPath: "/",
            totalBytes: 500_000_000_000,
            availableBytes: 100_000_000_000,
            importantAvailableBytes: 140_000_000_000,
            isInternal: true, isRemovable: false, isRootVolume: true)
        expect(volume.usedBytes == 400_000_000_000, "used bytes = total - strictly available")
        expect(volume.purgeableBytes == 40_000_000_000, "purgeable bytes = important - available")
        expect(volume.nonPurgeableUsedBytes == 360_000_000_000, "non-purgeable used excludes purgeable")
        expect(volume.hiddenSpaceBytes(scannedBytes: 350_000_000_000) == 50_000_000_000, "hidden space delta")
        expect(volume.hiddenSpaceBytes(scannedBytes: 450_000_000_000) == 0, "hidden space never underflows")
        let fractionSum = volume.usedFraction + volume.purgeableFraction + volume.freeFraction
        expect(abs(fractionSum - 1.0) < 0.0001, "volume fractions sum to 1.0")
    }

    static func testHardLinkAccounting() {
        var table = DiskHardLinkAccounting()
        expect(
            !table.recordIfDuplicate(
                deviceID: 1, inode: 42, linkCount: 1, allocatedSize: 4096, logicalSize: 100),
            "single-link file is never a duplicate")
        expect(
            !table.recordIfDuplicate(
                deviceID: 1, inode: 99, linkCount: 2, allocatedSize: 8192, logicalSize: 5000),
            "first sight of multi-link inode counts")
        expect(
            table.recordIfDuplicate(
                deviceID: 1, inode: 99, linkCount: 2, allocatedSize: 8192, logicalSize: 5000),
            "second sight of same (dev, ino) is deduplicated")
        expect(
            !table.recordIfDuplicate(
                deviceID: 2, inode: 99, linkCount: 2, allocatedSize: 8192, logicalSize: 5000),
            "same inode on different device is distinct")
        expect(table.duplicateCount == 1, "exactly one duplicate recorded")
        expect(table.duplicateAllocatedBytesSaved == 8192, "saved allocated bytes tracked")
    }

    static func makeFixtureTree() -> DiskScanTree {
        let root = DiskRawNode(name: "Root", flags: .isDirectory)
        let alpha = DiskRawNode(name: "Alpha", flags: .isDirectory)
        alpha.children = [
            DiskRawNode(name: "big.bin", allocatedSize: 600, logicalSize: 550),
            DiskRawNode(name: "small.txt", allocatedSize: 100, logicalSize: 80)
        ]
        let beta = DiskRawNode(name: "Beta.app", flags: [.isDirectory, .isPackage])
        beta.children = [
            DiskRawNode(name: "Contents", flags: .isDirectory, children: [
                DiskRawNode(name: "Binary", allocatedSize: 200, logicalSize: 190)
            ])
        ]
        let loose = DiskRawNode(name: "loose.dat", allocatedSize: 100, logicalSize: 95)
        root.children = [loose, beta, alpha]

        return DiskScanTreeBuilder.build(
            rootPath: "/tmp/Root", root: root, scannedAt: Date(timeIntervalSince1970: 1000),
            duration: 0.25, totalFiles: 4, totalDirectories: 4, permissionDeniedCount: 0,
            permissionDeniedPaths: [], hardLinkDuplicateCount: 0, hardLinkDuplicateBytesSaved: 0,
            volumeSummary: nil)
    }

    static func testTreeBuilderPathsBreadcrumbsAndRemoval() {
        var tree = makeFixtureTree()
        expect(tree.size(of: 0, metric: .allocated) == 1000, "root allocated total rolls up to 1000")
        expect(tree.size(of: 0, metric: .logical) == 915, "root logical total rolls up to 915")

        let topChildren = tree.directChildren(of: 0, metric: .allocated, sort: .sizeDescending)
        expect(topChildren.count == 3, "root has 3 direct children")
        expect(tree.nodes[topChildren[0]].name == "Alpha", "largest child first")
        expect(tree.nodes[topChildren[1]].name == "Beta.app", "second largest child second")
        expect(tree.nodes[topChildren[2]].name == "loose.dat", "third child last")
        expect(tree.nodes[topChildren[1]].isPackage, "package flag preserved")
        expect(tree.nodes[topChildren[2]].colorIndex == DiskNode.fileColorIndex, "file gets neutral color")
        expect(
            tree.nodes[topChildren[0]].colorIndex != tree.nodes[topChildren[1]].colorIndex,
            "sibling branches get distinct colors")

        let alphaIndex = topChildren[0]
        let alphaChildren = tree.directChildren(of: alphaIndex, metric: .allocated, sort: .sizeDescending)
        let bigIndex = alphaChildren[0]
        expect(tree.path(of: bigIndex) == "/tmp/Root/Alpha/big.bin", "path reconstructed from parent chain")
        expect(tree.relativePath(of: bigIndex, from: 0) == "Alpha/big.bin", "relative path from root")
        expect(tree.breadcrumbs(for: bigIndex) == [0, alphaIndex, bigIndex], "breadcrumbs chain")
        expect(tree.isAncestor(alphaIndex, of: bigIndex), "ancestor check true")
        expect(!tree.isAncestor(bigIndex, of: alphaIndex), "ancestor check false in reverse")

        let searchHits = tree.visibleItems(
            under: 0, metric: .allocated, sort: .sizeDescending, query: "binary",
            treatPackagesAsFiles: false)
        expect(searchHits.count == 1 && tree.nodes[searchHits[0]].name == "Binary", "recursive search finds inside package")

        let hiddenPackageHits = tree.visibleItems(
            under: 0, metric: .allocated, sort: .sizeDescending, query: "binary",
            treatPackagesAsFiles: true)
        expect(hiddenPackageHits.isEmpty, "treatPackagesAsFiles hides package internals from search")

        tree.markRemoved(indices: [bigIndex])
        expect(tree.nodes[bigIndex].isRemoved, "removed node flagged")
        expect(tree.size(of: alphaIndex, metric: .allocated) == 100, "parent size reduced after removal")
        expect(tree.size(of: 0, metric: .allocated) == 400, "root size reduced after removal")
    }

    static func testSunburstLayoutAndPolarHitTesting() {
        let tree = makeFixtureTree()
        let slices = DiskSunburstLayout.compute(
            tree: tree, rootIndex: 0, metric: .allocated, treatPackagesAsFiles: false)
        expect(!slices.isEmpty, "sunburst computes slices")

        let depth1 = slices.filter { $0.depth == 1 }
        expect(depth1.count == 3, "three depth-1 slices")
        let totalSweep = depth1.reduce(0.0) { $0 + $1.sweepAngle }
        expect(abs(totalSweep - Double.pi * 2.0) < 0.001, "depth-1 sweeps sum to full 2π circle")

        let center = CGPoint(x: 200, y: 200)
        let radius: CGFloat = 150
        let centerHit = DiskSunburstLayout.hitTest(
            point: CGPoint(x: 205, y: 198), center: center, radius: radius, slices: slices)
        expect(centerHit == .center, "point inside hub hits center")

        let outsideHit = DiskSunburstLayout.hitTest(
            point: CGPoint(x: 400, y: 200), center: center, radius: radius, slices: slices)
        expect(outsideHit == .outside, "point outside radius hits outside")

        let firstSlice = depth1[0]
        let midR = (firstSlice.innerRadius + firstSlice.outerRadius) * 0.5 * Double(radius)
        let samplePoint = CGPoint(
            x: center.x + CGFloat(cos(firstSlice.midAngle) * midR),
            y: center.y + CGFloat(sin(firstSlice.midAngle) * midR))
        let sliceHit = DiskSunburstLayout.hitTest(
            point: samplePoint, center: center, radius: radius, slices: slices)
        expect(sliceHit == .slice(firstSlice), "polar hit-test resolves exact slice under point")

        let opaqueSlices = DiskSunburstLayout.compute(
            tree: tree, rootIndex: 0, metric: .allocated, treatPackagesAsFiles: true)
        let betaDepth2 = opaqueSlices.filter { slice in
            slice.depth >= 2 && tree.path(of: slice.nodeIndex).contains("Beta.app/")
        }
        expect(betaDepth2.isEmpty, "treatPackagesAsFiles suppresses child arcs inside packages")
    }

    static func testTreemapLayoutAndRectHitTesting() {
        let tree = makeFixtureTree()
        let bounds = CGRect(x: 0, y: 0, width: 600, height: 400)
        let tiles = DiskTreemapLayout.compute(
            tree: tree, rootIndex: 0, metric: .allocated, bounds: bounds)
        expect(!tiles.isEmpty, "treemap produces tiles")

        let topTiles = tiles.filter { $0.depth == 1 }
        expect(topTiles.count == 3, "three depth-1 treemap tiles")
        for tile in topTiles {
            expect(bounds.contains(tile.rect), "every depth-1 tile stays inside bounds")
        }

        let alphaTile = topTiles.first { tree.nodes[$0.nodeIndex].name == "Alpha" }
        let looseTile = topTiles.first { tree.nodes[$0.nodeIndex].name == "loose.dat" }
        if let alphaTile, let looseTile {
            let alphaArea = alphaTile.rect.width * alphaTile.rect.height
            let looseArea = looseTile.rect.width * looseTile.rect.height
            expect(alphaArea > looseArea * 4.5, "tile area reflects relative size (700 vs 100)")
        } else {
            expect(false, "expected Alpha and loose.dat tiles")
        }

        let deepest = tiles.first { $0.depth == 2 }
        if let deepest {
            let mid = CGPoint(x: deepest.rect.midX, y: deepest.rect.midY)
            let hit = DiskTreemapLayout.hitTest(point: mid, tiles: tiles)
            expect(hit?.nodeIndex == deepest.nodeIndex, "hit-test prefers deepest nested tile")
        } else {
            expect(false, "expected depth-2 nested tile")
        }
        expect(
            DiskTreemapLayout.hitTest(point: CGPoint(x: -10, y: -10), tiles: tiles) == nil,
            "outside point returns nil")
    }

    static func testCollectorDeduplication() {
        var collector = DiskCollector()
        let child = DiskCollectorEntry(
            nodeIndex: 5, name: "movie.mkv", path: "/tmp/Root/Movies/movie.mkv",
            allocatedSize: 500, logicalSize: 500, isDirectory: false)
        let parent = DiskCollectorEntry(
            nodeIndex: 2, name: "Movies", path: "/tmp/Root/Movies",
            allocatedSize: 800, logicalSize: 800, isDirectory: true)
        let sibling = DiskCollectorEntry(
            nodeIndex: 6, name: "archive.zip", path: "/tmp/Root/archive.zip",
            allocatedSize: 200, logicalSize: 200, isDirectory: false)

        expect(collector.stage(child), "stages child file")
        expect(collector.stage(sibling), "stages sibling file")
        expect(collector.totalBytes(metric: .allocated) == 700, "totals child + sibling")

        expect(collector.stage(parent), "staging parent succeeds and replaces child")
        expect(collector.count == 2, "redundant child removed when parent staged")
        expect(collector.totalBytes(metric: .allocated) == 1000, "parent + sibling without double-count")

        expect(!collector.stage(child), "re-staging covered child is rejected")
        expect(collector.isCovered(path: "/tmp/Root/Movies/nested/deep.mov"), "deep descendant marked covered")

        collector.remove(path: "/tmp/Root/Movies")
        expect(collector.count == 1 && collector.totalBytes(metric: .allocated) == 200, "remove updates total")
        collector.clear()
        expect(collector.isEmpty, "clear empties tray")
    }

    static func testRealTempDirectoryBulkScan() async {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent(
            "TinycastDiskUsageTest-\(UUID().uuidString)", isDirectory: true)
        let restrictedDir = tempRoot.appendingPathComponent("Restricted", isDirectory: true)

        defer {
            _ = chmod(restrictedDir.path, 0o755)
            try? fm.removeItem(at: tempRoot)
        }

        do {
            let subDir = tempRoot.appendingPathComponent("FolderA", isDirectory: true)
            let pkgDir = tempRoot.appendingPathComponent("Sample.app", isDirectory: true)
            try fm.createDirectory(at: subDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: pkgDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: restrictedDir, withIntermediateDirectories: true)

            let file1 = subDir.appendingPathComponent("data.bin")
            let file2 = subDir.appendingPathComponent("hardlink.bin")
            let pkgFile = pkgDir.appendingPathComponent("payload.bin")
            let payload = Data(repeating: 0xAB, count: 16_384)
            try payload.write(to: file1)
            try fm.linkItem(at: file1, to: file2)
            try Data(repeating: 0xCD, count: 8_192).write(to: pkgFile)

            let symlink = tempRoot.appendingPathComponent("loop-link")
            try fm.createSymbolicLink(at: symlink, withDestinationURL: tempRoot)

            // Make `Restricted` unreadable unless running as root (uid 0 bypasses 0000).
            _ = chmod(restrictedDir.path, 0o000)

            let tree = try await DiskBulkScanner.scan(rootPath: tempRoot.path)
            expect(!tree.isEmpty, "real temp scan returns non-empty tree")
            expect(tree.hardLinkDuplicateCount == 1, "hard link deduplicated in real getattrlistbulk scan")
            expect(
                tree.size(of: 0, metric: .logical) >= 24_576 && tree.size(of: 0, metric: .logical) < 32_768,
                "logical size counts hardlink once (expected ~24576, got \(tree.size(of: 0, metric: .logical)))")
            expect(tree.size(of: 0, metric: .allocated) > 0, "allocated size read from getattrlistbulk")

            let topChildren = tree.directChildren(of: 0, metric: .logical, sort: .sizeDescending)
            let pkgNode = topChildren.first { tree.nodes[$0].name == "Sample.app" }.map { tree.nodes[$0] }
            expect(pkgNode?.isPackage == true, "real package directory flagged as package")

            let symlinkNode = topChildren.first { tree.nodes[$0].name == "loop-link" }.map { tree.nodes[$0] }
            expect(symlinkNode?.isSymlink == true, "symlink flagged and not followed into infinite loop")

            if geteuid() != 0 {
                expect(tree.permissionDeniedCount == 1, "unreadable directory counted as permission denied")
            }

            // Verify cancellation stops cleanly without crashing.
            let cancelledTask = Task {
                try await DiskBulkScanner.scan(rootPath: tempRoot.path)
            }
            cancelledTask.cancel()
            _ = try? await cancelledTask.value
            expect(true, "cancelled scan completes safely")
        } catch {
            expect(false, "real temp scan threw unexpected error: \(error)")
        }
    }
}
