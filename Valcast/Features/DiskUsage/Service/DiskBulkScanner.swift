import Darwin
import Foundation

/// High-throughput concurrent disk scanner built on Darwin's `getattrlistbulk` 64 KB batch API.
enum DiskBulkScanner {
    static let batchBufferSize = 65_536
    private static let deniedPathSampleLimit = 64
    private static let progressIntervalNanoseconds: UInt64 = 50_000_000

    /// Synthetic or mount-point prefixes skipped when scanning `/` to avoid APFS double-counting.
    private static let rootVolumeSkipPaths: Set<String> = [
        "/System/Volumes/Data",
        "/System/Volumes/VM",
        "/System/Volumes/Preboot",
        "/System/Volumes/Update",
        "/System/Volumes/xarts",
        "/System/Volumes/iSCPreboot",
        "/System/Volumes/Hardware",
        "/Volumes",
        "/dev",
        "/net",
        "/home"
    ]

    struct Options: Sendable {
        let maxConcurrency: Int
        let volumeSummary: DiskVolumeInfo?

        init(
            maxConcurrency: Int = max(2, min(ProcessInfo.processInfo.activeProcessorCount, 8)),
            volumeSummary: DiskVolumeInfo? = nil
        ) {
            self.maxConcurrency = max(1, maxConcurrency)
            self.volumeSummary = volumeSummary
        }
    }

    enum ScanError: Error, LocalizedError, Sendable {
        case cannotOpenRoot(path: String, errno: Int32)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .cannotOpenRoot(let path, let code):
                let detail = String(cString: strerror(code))
                return String(localized: "Unable to open \(path): \(detail)")
            case .cancelled:
                return String(localized: "Scan cancelled.")
            }
        }
    }

    private struct ScannedEntry: Sendable {
        let name: String
        let deviceID: UInt64
        let inode: UInt64
        let objectType: UInt32
        let bsdFlags: UInt32
        let linkCount: UInt32
        let allocatedSize: UInt64
        let logicalSize: UInt64
        let privateSize: UInt64?
        let cloneID: UInt64
        let cloneRefCount: UInt32
        let entryError: UInt32
    }

    private struct DirectoryBatchResult: Sendable {
        let workID: Int
        let path: String
        let entries: [ScannedEntry]
        let permissionDenied: Bool
        let openFailedErrno: Int32
    }

    /// Scans `rootPath` off-main with bounded concurrency, hard-link dedupe and same-device safety.
    @concurrent
    static func scan(
        rootPath: String,
        options: Options = Options(),
        onProgress: @Sendable @escaping (DiskScanProgress) -> Void = { _ in }
    ) async throws -> DiskScanTree {
        let cleanRoot = cleanDirectoryPath(rootPath)
        let started = ContinuousClock.now
        let startWall = Date()

        var rootStat = stat()
        guard lstat(cleanRoot, &rootStat) == 0 else {
            throw ScanError.cannotOpenRoot(path: cleanRoot, errno: errno)
        }
        guard (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            throw ScanError.cannotOpenRoot(path: cleanRoot, errno: ENOTDIR)
        }

        let rootDevice = rootStat.st_dev
        var allowedDevices: Set<dev_t> = [rootDevice]
        let scanningRootVolume = cleanRoot == "/"
        if scanningRootVolume {
            var dataStat = stat()
            if lstat("/System/Volumes/Data", &dataStat) == 0 {
                allowedDevices.insert(dataStat.st_dev)
            }
        }

        let rootName =
            cleanRoot == "/"
            ? (options.volumeSummary?.name ?? "/")
            : URL(fileURLWithPath: cleanRoot).lastPathComponent
        let rootNode = DiskRawNode(name: rootName, flags: .isDirectory)

        var visitedDirs: Set<DiskFileIdentity> = [
            DiskFileIdentity(deviceID: UInt64(UInt32(bitPattern: rootDevice)), inode: rootStat.st_ino)
        ]
        var hardLinks = DiskHardLinkAccounting()
        var clones = DiskCloneAccounting()

        var totalFiles: UInt64 = 0
        var totalDirectories: UInt64 = 1
        var bytesCounted: UInt64 = 0
        var permissionDeniedCount: UInt64 = 0
        var permissionDeniedPaths: [String] = []

        var workNodes: [Int: DiskRawNode] = [0: rootNode]
        var nextWorkID = 1
        var pending: [(id: Int, path: String)] = [(0, cleanRoot)]
        var lastEmit = ContinuousClock.now

        let allowedSnapshot = allowedDevices
        let maxWorkers = options.maxConcurrency

        try await withThrowingTaskGroup(of: DirectoryBatchResult.self) { group in
            var inFlight = 0

            func enqueueUpToLimit() {
                while inFlight < maxWorkers, let next = pending.popLast() {
                    inFlight += 1
                    let workID = next.id
                    let path = next.path
                    group.addTask {
                        try Task.checkCancellation()
                        return readDirectory(
                            workID: workID, path: path, allowedDevices: allowedSnapshot)
                    }
                }
            }

            enqueueUpToLimit()

            while let batch = try await group.next() {
                inFlight -= 1
                if Task.isCancelled {
                    group.cancelAll()
                    throw ScanError.cancelled
                }

                guard let parentNode = workNodes.removeValue(forKey: batch.workID) else {
                    enqueueUpToLimit()
                    continue
                }

                if batch.workID == 0 && batch.openFailedErrno != 0 {
                    group.cancelAll()
                    throw ScanError.cannotOpenRoot(path: cleanRoot, errno: batch.openFailedErrno)
                }

                if batch.permissionDenied || batch.openFailedErrno != 0 {
                    parentNode.flags.insert(.isPermissionDenied)
                    parentNode.deniedCount += 1
                    permissionDeniedCount += 1
                    if permissionDeniedPaths.count < deniedPathSampleLimit {
                        permissionDeniedPaths.append(batch.path)
                    }
                }
                if !batch.permissionDenied {
                    parentNode.children.reserveCapacity(batch.entries.count)
                    for entry in batch.entries {
                        if entry.entryError != 0 {
                            parentNode.deniedCount += 1
                            permissionDeniedCount += 1
                            if permissionDeniedPaths.count < deniedPathSampleLimit {
                                let errPath = entry.name.isEmpty ? batch.path : joinPath(batch.path, entry.name)
                                permissionDeniedPaths.append(errPath)
                            }
                            continue
                        }
                        if entry.name == "." || entry.name == ".." { continue }
                        let childPath = joinPath(batch.path, entry.name)
                        if scanningRootVolume && rootVolumeSkipPaths.contains(childPath) {
                            continue
                        }

                        var flags: DiskNodeFlags = []
                        if entry.name.hasPrefix(".") || (entry.bsdFlags & UInt32(UF_HIDDEN)) != 0 {
                            flags.insert(.isHidden)
                        }

                        if entry.objectType == VDIR.rawValue {
                            let childDev = dev_t(truncatingIfNeeded: entry.deviceID)
                            // Cross-device mount points are never traversed so external drives stay isolated.
                            guard allowedSnapshot.contains(childDev) else { continue }
                            let identity = DiskFileIdentity(
                                deviceID: entry.deviceID, inode: entry.inode)
                            guard entry.inode == 0 || visitedDirs.insert(identity).inserted else {
                                continue
                            }

                            flags.insert(.isDirectory)
                            if DiskPackageExtensions.isPackageName(entry.name) {
                                flags.insert(.isPackage)
                            }
                            let dirNode = DiskRawNode(name: entry.name, flags: flags)
                            parentNode.children.append(dirNode)
                            totalDirectories += 1

                            let childWorkID = nextWorkID
                            nextWorkID += 1
                            workNodes[childWorkID] = dirNode
                            pending.append((childWorkID, childPath))
                        } else {
                            if entry.objectType == VLNK.rawValue {
                                flags.insert(.isSymlink)
                            }
                            let isDup = hardLinks.recordIfDuplicate(
                                deviceID: entry.deviceID, inode: entry.inode,
                                linkCount: entry.linkCount, allocatedSize: entry.allocatedSize,
                                logicalSize: entry.logicalSize)
                            let countedAlloc: UInt64
                            let countedLogical: UInt64
                            if isDup {
                                flags.insert(.isDuplicateHardLink)
                                countedAlloc = 0
                                countedLogical = 0
                            } else {
                                countedAlloc = clones.countedSize(
                                    deviceID: entry.deviceID, cloneID: entry.cloneID,
                                    cloneRefCount: entry.cloneRefCount,
                                    allocatedSize: entry.allocatedSize, privateSize: entry.privateSize)
                                countedLogical = entry.logicalSize
                                bytesCounted &+= countedAlloc
                            }
                            let fileNode = DiskRawNode(
                                name: entry.name, allocatedSize: countedAlloc,
                                logicalSize: countedLogical, flags: flags)
                            parentNode.children.append(fileNode)
                            totalFiles += 1
                        }
                    }
                }

                let now = ContinuousClock.now
                if now - lastEmit >= .nanoseconds(Int64(progressIntervalNanoseconds)) {
                    lastEmit = now
                    let elapsed = durationSeconds(since: started, to: now)
                    onProgress(
                        DiskScanProgress(
                            filesScanned: totalFiles, directoriesScanned: totalDirectories,
                            bytesCounted: bytesCounted, permissionDeniedCount: permissionDeniedCount,
                            currentPath: batch.path, elapsedSeconds: elapsed))
                }

                enqueueUpToLimit()
            }
        }

        if Task.isCancelled { throw ScanError.cancelled }

        let totalDuration = durationSeconds(since: started, to: .now)
        onProgress(
            DiskScanProgress(
                filesScanned: totalFiles, directoriesScanned: totalDirectories,
                bytesCounted: bytesCounted, permissionDeniedCount: permissionDeniedCount,
                currentPath: cleanRoot, elapsedSeconds: totalDuration))

        return DiskScanTreeBuilder.build(
            rootPath: cleanRoot, root: rootNode, scannedAt: startWall, duration: totalDuration,
            totalFiles: totalFiles, totalDirectories: totalDirectories,
            permissionDeniedCount: permissionDeniedCount,
            permissionDeniedPaths: permissionDeniedPaths,
            hardLinkDuplicateCount: hardLinks.duplicateCount,
            hardLinkDuplicateBytesSaved: hardLinks.duplicateAllocatedBytesSaved,
            volumeSummary: options.volumeSummary, cloneSharedBytesSaved: clones.bytesSaved)
    }

    private static func readDirectory(
        workID: Int, path: String, allowedDevices: Set<dev_t>
    ) -> DirectoryBatchResult {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 {
            let code = errno
            let denied = code == EACCES || code == EPERM
            return DirectoryBatchResult(
                workID: workID, path: path, entries: [], permissionDenied: denied,
                openFailedErrno: code)
        }
        defer { close(fd) }

        var dirStat = stat()
        if fstat(fd, &dirStat) != 0 || !allowedDevices.contains(dirStat.st_dev) {
            return DirectoryBatchResult(
                workID: workID, path: path, entries: [], permissionDenied: false, openFailedErrno: 0)
        }

        var attrList = attrlist()
        attrList.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        attrList.commonattr =
            attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
            | attrgroup_t(ATTR_CMN_NAME)
            | attrgroup_t(ATTR_CMN_DEVID)
            | attrgroup_t(ATTR_CMN_OBJTYPE)
            | attrgroup_t(ATTR_CMN_FLAGS)
            | attrgroup_t(ATTR_CMN_FILEID)
            | attrgroup_t(ATTR_CMN_ERROR)
        attrList.fileattr =
            attrgroup_t(ATTR_FILE_LINKCOUNT)
            | attrgroup_t(ATTR_FILE_ALLOCSIZE)
            | attrgroup_t(ATTR_FILE_DATALENGTH)
        // Clone tracking rides in the fork group, which the extended option reinterprets.
        attrList.forkattr =
            attrgroup_t(ATTR_CMNEXT_PRIVATESIZE)
            | attrgroup_t(ATTR_CMNEXT_CLONEID)
            | attrgroup_t(ATTR_CMNEXT_CLONE_REFCNT)
        var bulkOptions = UInt64(FSOPT_ATTR_CMN_EXTENDED)

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: batchBufferSize, alignment: 8)
        defer { buffer.deallocate() }

        var entries: [ScannedEntry] = []

        while true {
            if Task.isCancelled { break }
            let count = getattrlistbulk(fd, &attrList, buffer, batchBufferSize, bulkOptions)
            if count == 0 { break }
            if count < 0 {
                let code = errno
                if code == EINTR { continue }
                if code == EINVAL, bulkOptions != 0 {
                    attrList.forkattr = 0
                    bulkOptions = 0
                    continue
                }
                if code == EACCES || code == EPERM {
                    return DirectoryBatchResult(
                        workID: workID, path: path, entries: entries, permissionDenied: true,
                        openFailedErrno: code)
                }
                return DirectoryBatchResult(
                    workID: workID, path: path, entries: entries, permissionDenied: false,
                    openFailedErrno: code)
            }

            parseBatch(
                buffer: UnsafeRawPointer(buffer), bufferSize: batchBufferSize,
                entryCount: Int(count), into: &entries)
        }

        return DirectoryBatchResult(
            workID: workID, path: path, entries: entries, permissionDenied: false, openFailedErrno: 0)
    }

    private static func parseBatch(
        buffer: UnsafeRawPointer, bufferSize: Int, entryCount: Int,
        into output: inout [ScannedEntry]
    ) {
        var offset = 0
        for _ in 0..<entryCount {
            guard offset + MemoryLayout<UInt32>.size <= bufferSize else { break }
            let entryStart = buffer.advanced(by: offset)
            let entryLength = Int(entryStart.loadUnaligned(as: UInt32.self))
            guard entryLength >= MemoryLayout<UInt32>.size + MemoryLayout<attribute_set_t>.size,
                offset + entryLength <= bufferSize
            else { break }
            defer { offset += entryLength }

            var cursor = entryStart.advanced(by: MemoryLayout<UInt32>.size)
            let entryEnd = entryStart.advanced(by: entryLength)

            let returned = cursor.loadUnaligned(as: attribute_set_t.self)
            cursor = cursor.advanced(by: MemoryLayout<attribute_set_t>.size)

            func readChecked<T>(_ type: T.Type) -> T? {
                let size = MemoryLayout<T>.size
                guard cursor.distance(to: entryEnd) >= size else { return nil }
                let value = cursor.loadUnaligned(as: type)
                cursor = cursor.advanced(by: size)
                return value
            }

            var name = ""
            var deviceID: UInt64 = 0
            var objectType: UInt32 = 0
            var bsdFlags: UInt32 = 0
            var inode: UInt64 = 0
            var entryError: UInt32 = 0
            var linkCount: UInt32 = 1
            var allocatedSize: UInt64 = 0
            var logicalSize: UInt64 = 0
            var privateSize: UInt64?
            var cloneID: UInt64 = 0
            var cloneRefCount: UInt32 = 0

            let common = returned.commonattr
            // Per getattrlistbulk(2), ATTR_CMN_ERROR always follows ATTR_CMN_RETURNED_ATTRS directly.
            if (common & attrgroup_t(ATTR_CMN_ERROR)) != 0 {
                guard let err = readChecked(UInt32.self) else { continue }
                entryError = err
            }
            if (common & attrgroup_t(ATTR_CMN_NAME)) != 0 {
                let refStart = cursor
                guard let ref = readChecked(attrreference_t.self) else { continue }
                let dataOffset = Int(ref.attr_dataoffset)
                let dataLength = Int(ref.attr_length)
                if dataOffset >= 0, dataLength > 0, dataOffset <= refStart.distance(to: entryEnd) {
                    let nameStart = refStart.advanced(by: dataOffset)
                    let available = nameStart.distance(to: entryEnd)
                    let clampedLength = min(dataLength, max(0, available))
                    if clampedLength > 0 {
                        let rawBytes = UnsafeRawBufferPointer(start: nameStart, count: clampedLength)
                        let trimmedLength = rawBytes.firstIndex(of: 0) ?? clampedLength
                        name = String(decoding: rawBytes.prefix(trimmedLength), as: UTF8.self)
                    }
                }
            }
            if (common & attrgroup_t(ATTR_CMN_DEVID)) != 0 {
                guard let dev = readChecked(dev_t.self) else { continue }
                deviceID = UInt64(UInt32(bitPattern: dev))
            }
            if (common & attrgroup_t(ATTR_CMN_OBJTYPE)) != 0 {
                guard let kind = readChecked(UInt32.self) else { continue }
                objectType = kind
            }
            if (common & attrgroup_t(ATTR_CMN_FLAGS)) != 0 {
                guard let flags = readChecked(UInt32.self) else { continue }
                bsdFlags = flags
            }
            if (common & attrgroup_t(ATTR_CMN_FILEID)) != 0 {
                guard let fileID = readChecked(UInt64.self) else { continue }
                inode = fileID
            }

            let file = returned.fileattr
            if (file & attrgroup_t(ATTR_FILE_LINKCOUNT)) != 0 {
                guard let links = readChecked(UInt32.self) else { continue }
                linkCount = links
            }
            if (file & attrgroup_t(ATTR_FILE_ALLOCSIZE)) != 0 {
                guard let raw = readChecked(off_t.self) else { continue }
                allocatedSize = raw > 0 ? UInt64(raw) : 0
            }
            if (file & attrgroup_t(ATTR_FILE_DATALENGTH)) != 0 {
                guard let raw = readChecked(off_t.self) else { continue }
                logicalSize = raw > 0 ? UInt64(raw) : 0
            }

            let extended = returned.forkattr
            if (extended & attrgroup_t(ATTR_CMNEXT_PRIVATESIZE)) != 0 {
                guard let raw = readChecked(off_t.self) else { continue }
                privateSize = raw > 0 ? UInt64(raw) : 0
            }
            if (extended & attrgroup_t(ATTR_CMNEXT_CLONEID)) != 0 {
                guard let raw = readChecked(UInt64.self) else { continue }
                cloneID = raw
            }
            if (extended & attrgroup_t(ATTR_CMNEXT_CLONE_REFCNT)) != 0 {
                guard let raw = readChecked(UInt32.self) else { continue }
                cloneRefCount = raw
            }

            guard entryError != 0 || !name.isEmpty else { continue }
            output.append(
                ScannedEntry(
                    name: name, deviceID: deviceID, inode: inode, objectType: objectType,
                    bsdFlags: bsdFlags, linkCount: linkCount, allocatedSize: allocatedSize,
                    logicalSize: logicalSize, privateSize: privateSize, cloneID: cloneID,
                    cloneRefCount: cloneRefCount, entryError: entryError))
        }
    }

    private static func cleanDirectoryPath(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.count > 1, expanded.hasSuffix("/") else { return expanded }
        return String(expanded.dropLast())
    }

    private static func joinPath(_ parent: String, _ name: String) -> String {
        if parent == "/" { return "/" + name }
        return parent + "/" + name
    }

    private static func durationSeconds(
        since start: ContinuousClock.Instant, to end: ContinuousClock.Instant
    ) -> TimeInterval {
        let elapsed = end - start
        return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    }
}
