import Foundation

@main
@MainActor
struct FolderRulesTests {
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

    static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utcCalendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    static func sampleFile(
        name: String = "Invoice",
        ext: String = "pdf",
        relativePath: String? = nil,
        parent: String = "Downloads",
        isDirectory: Bool = false,
        isPackage: Bool = false,
        kind: FolderFileKind = .pdf,
        sizeBytes: Int64 = 12_345,
        dateAdded: Date = date(2026, 5, 10),
        dateCreated: Date = date(2026, 5, 1),
        dateModified: Date = date(2026, 5, 10),
        dateLastOpened: Date? = date(2026, 5, 11),
        tags: [String] = [],
        sourceDomains: [String] = [],
        subitemCount: Int = 0,
        depth: Int = 0
    ) -> FolderFileSnapshot {
        let fullName = ext.isEmpty ? name : "\(name).\(ext)"
        let rel = relativePath ?? fullName
        return FolderFileSnapshot(
            url: URL(filePath: "/tmp/watched/\(rel)"),
            relativePath: rel,
            name: name,
            fileExtension: ext,
            fullName: fullName,
            parentFolderName: parent,
            isDirectory: isDirectory,
            isPackage: isPackage,
            kind: kind,
            sizeBytes: sizeBytes,
            dateAdded: dateAdded,
            dateCreated: dateCreated,
            dateModified: dateModified,
            dateLastOpened: dateLastOpened,
            tags: tags,
            sourceDomains: sourceDomains,
            subitemCount: subitemCount,
            depth: depth)
    }

    static func main() {
        testConditionsAndNestedGroups()
        testContentRegexCapturesAndTokenExpansion()
        testConflictResolution()
        testSmartCategorizer()
        testBottomUpRecursiveEmptyFolderPruning()
        testDeduplication()
        testHygieneInstallersAndPartialDownloads()
        testTrashCleanupPolicy()
        testActivityLogBoundsAndFiltering()
        testAISortPromptAndSanitization()
        testSafetyPolicyAndSerialization()
        testTemplates()
        testExplainSummaryValidationAndDuplicate()

        print("FolderRulesTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    // MARK: - 1. Conditions & nested groups

    static func testConditionsAndNestedGroups() {
        let now = date(2026, 5, 20)
        let pdf = sampleFile(
            name: "Comprobante_Mifel_2026",
            ext: "pdf",
            kind: .pdf,
            sizeBytes: 2_500_000,
            dateAdded: date(2026, 5, 15),
            tags: ["Finance", "Tax"],
            sourceDomains: ["banca.mifel.com.mx"],
            depth: 1)

        let context = FolderEvaluationContext(
            now: now,
            calendar: utcCalendar,
            contentProvider: { _ in "Comprobante SPEI RFC: ABC123456XY9 Total: $1,250.00" },
            duplicateChecker: { _ in true })

        // Nested group: All(kind == pdf, Any(name starts with Comprobante, domain contains mifel), None(tag == Archived))
        let group = RuleConditionGroup(
            matchMode: .all,
            items: [
                .condition(RuleCondition(attribute: .kind, operator: .isKind, kindValue: .pdf)),
                .group(
                    RuleConditionGroup(
                        matchMode: .any,
                        items: [
                            .condition(
                                RuleCondition(
                                    attribute: .name, operator: .startsWith,
                                    stringValue: "comprobante")),
                            .condition(
                                RuleCondition(
                                    attribute: .sourceDomain, operator: .contains,
                                    stringValue: "santander"))
                        ])),
                .group(
                    RuleConditionGroup(
                        matchMode: .none,
                        items: [
                            .condition(
                                RuleCondition(
                                    attribute: .tags, operator: .hasTag, stringValue: "Archived"))
                        ]))
            ])

        expect(FolderRuleEngine.evaluate(group: group, file: pdf, context: context).matched, "nested all/any/none matches")

        // Date conditions: added May 15 vs now May 20 -> in last 7 days, not older than 30 days
        let inLast7 = RuleCondition(attribute: .dateAdded, operator: .inTheLast, numberValue: 7, dateUnit: .days)
        let notInLast3 = RuleCondition(attribute: .dateAdded, operator: .notInTheLast, numberValue: 3, dateUnit: .days)
        let beforeJune = RuleCondition(attribute: .dateAdded, operator: .isBefore, dateValue: date(2026, 6, 1))
        expect(FolderRuleEngine.evaluate(condition: inLast7, file: pdf, context: context).matched, "dateAdded in last 7 days")
        expect(FolderRuleEngine.evaluate(condition: notInLast3, file: pdf, context: context).matched, "dateAdded not in last 3 days")
        expect(FolderRuleEngine.evaluate(condition: beforeJune, file: pdf, context: context).matched, "dateAdded before June")

        // Size, tags, domain, duplicate, depth, subitemCount
        let over2MB = RuleCondition(attribute: .sizeBytes, operator: .greaterThan, numberValue: 2, sizeUnit: .megabytes)
        let domainMifel = RuleCondition(attribute: .sourceDomain, operator: .endsWith, stringValue: "mifel.com.mx")
        let hasFinance = RuleCondition(attribute: .tags, operator: .hasTag, stringValue: "finance")
        let isDup = RuleCondition(attribute: .isDuplicate, operator: .isTrue)
        let depth1 = RuleCondition(attribute: .depth, operator: .equals, numberValue: 1)
        expect(FolderRuleEngine.evaluate(condition: over2MB, file: pdf, context: context).matched, "size > 2 MB")
        expect(FolderRuleEngine.evaluate(condition: domainMifel, file: pdf, context: context).matched, "sourceDomain endsWith")
        expect(FolderRuleEngine.evaluate(condition: hasFinance, file: pdf, context: context).matched, "case-insensitive tag match")
        expect(FolderRuleEngine.evaluate(condition: isDup, file: pdf, context: context).matched, "isDuplicate true")
        expect(FolderRuleEngine.evaluate(condition: depth1, file: pdf, context: context).matched, "depth == 1")

        let emptyFolder = sampleFile(name: "Empty", ext: "", isDirectory: true, kind: .folder, subitemCount: 0)
        let subZero = RuleCondition(attribute: .subitemCount, operator: .equals, numberValue: 0)
        expect(FolderRuleEngine.evaluate(condition: subZero, file: emptyFolder, context: context).matched, "subitemCount == 0")
        expect(!FolderRuleEngine.evaluate(condition: subZero, file: pdf, context: context).matched, "subitemCount ignores non-folder")

        // Lazy evaluation: contents provider must NOT be called when no contents condition exists
        var contentReads = 0
        let countingContext = FolderEvaluationContext(
            now: now, calendar: utcCalendar,
            contentProvider: { _ in
                contentReads += 1
                return "hello"
            })
        _ = FolderRuleEngine.evaluate(group: group, file: pdf, context: countingContext)
        expect(contentReads == 0, "contentProvider is never invoked when rule has no contents condition")
    }

    // MARK: - 2. Content regex captures & pattern expansion

    static func testContentRegexCapturesAndTokenExpansion() {
        let cfdi = sampleFile(
            name: "factura_raw",
            ext: "pdf",
            parent: "Downloads",
            kind: .pdf,
            dateAdded: date(2026, 3, 7),
            dateCreated: date(2026, 3, 5),
            dateModified: date(2026, 3, 6))

        let context = FolderEvaluationContext(
            now: date(2026, 3, 10),
            calendar: utcCalendar,
            contentProvider: { _ in "CFDI Emisor RFC: XAXX010101000 Total: 4599.50 Fecha: 2026-03-05" })

        let regexCond = RuleCondition(
            attribute: .contents,
            operator: .matchesRegex,
            stringValue: #"RFC:\s*([A-Z0-9]{12,13}).*Total:\s*([0-9.]+)"#)

        let result = FolderRuleEngine.evaluate(condition: regexCond, file: cfdi, context: context)
        expect(result.matched, "CFDI regex matched")
        expect(result.captures == ["XAXX010101000", "4599.50"], "captured RFC and Total groups")

        let renamed = PatternTokenExpander.expandFileName(
            pattern: "{dateAdded:yyyy-MM-dd}_{match:1}_{match:2}",
            file: cfdi,
            captures: result.captures,
            calendar: utcCalendar)
        expect(renamed == "2026-03-07_XAXX010101000_4599.50.pdf", "rename preserves extension and expands captures")

        let subpath = PatternTokenExpander.expandSubfolder(
            pattern: "Taxes/{year}/{month}/{match:1}",
            file: cfdi,
            captures: result.captures,
            calendar: utcCalendar)
        expect(subpath == "Taxes/2026/03/XAXX010101000", "subfolder pattern expands tokens cleanly")

        // Path traversal sanitization
        let unsafeSubpath = PatternTokenExpander.expandSubfolder(
            pattern: "../../etc/{match:1}/../passwd",
            file: cfdi,
            captures: ["../evil:name"],
            calendar: utcCalendar)
        expect(!unsafeSubpath.contains(".."), "traversal segments stripped")
        expect(!unsafeSubpath.contains(":"), "colon sanitized")

        let counterExpanded = PatternTokenExpander.expand(
            pattern: "{name}-{counter:3}.{extension}",
            file: cfdi,
            counter: 7,
            calendar: utcCalendar)
        expect(counterExpanded == "factura_raw-007.pdf", "zero-padded counter expands")
    }

    // MARK: - 3. Conflict resolution

    static func testConflictResolution() {
        let dir = URL(filePath: "/tmp/out")
        let desired = dir.appending(path: "Receipt.pdf")
        let existing: Set<String> = ["Receipt.pdf", "Receipt (2).pdf"]

        let renamed = ConflictResolver.resolve(
            desiredURL: desired, existingNamesInDirectory: existing, policy: .renameWithCounter)
        expect(renamed == .write(dir.appending(path: "Receipt (3).pdf")), "counter skips occupied slots")

        let skipped = ConflictResolver.resolve(
            desiredURL: desired, existingNamesInDirectory: existing, policy: .skip)
        expect(skipped == .skip, "skip policy skips")

        let replaced = ConflictResolver.resolve(
            desiredURL: desired, existingNamesInDirectory: existing, policy: .replace)
        expect(replaced == .replace(desired), "replace policy replaces")

        let identical = ConflictResolver.resolve(
            desiredURL: desired, existingNamesInDirectory: existing, policy: .throwAwayIfIdentical,
            isIdentical: { true })
        expect(identical == .trashSourceAsDuplicate, "identical conflict trashes source")

        let different = ConflictResolver.resolve(
            desiredURL: desired, existingNamesInDirectory: existing, policy: .throwAwayIfIdentical,
            isIdentical: { false })
        expect(different == .write(dir.appending(path: "Receipt (3).pdf")), "non-identical renames with counter")
    }

    // MARK: - 4. Smart Auto-Categorize

    static func testSmartCategorizer() {
        var config = AutoCategorizeConfig()
        config.useCodeLanguageSubfolders = true
        config.groupByYearMonth = false

        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "voucher", ext: "pdf", kind: .pdf), config: config, calendar: utcCalendar) == "PDFs",
            "PDF maps to PDFs")
        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "bank", ext: "csv", kind: .spreadsheet), config: config, calendar: utcCalendar) == "Spreadsheets",
            "CSV maps to Spreadsheets")
        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "budget", ext: "xlsx", kind: .spreadsheet), config: config, calendar: utcCalendar) == "Spreadsheets",
            "XLSX maps to Spreadsheets")
        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "script", ext: "py", kind: .sourceCode), config: config, calendar: utcCalendar) == "Code/Python",
            "Python maps to Code/Python")
        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "cfdi", ext: "xml", kind: .xml), config: config, calendar: utcCalendar) == "Code/XML",
            "XML maps to Code/XML")
        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "query", ext: "sql", kind: .sourceCode), config: config, calendar: utcCalendar) == "Code/SQL",
            "SQL maps to Code/SQL")
        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "installer", ext: "dmg", kind: .diskImage), config: config, calendar: utcCalendar) == nil,
            "excluded .dmg is skipped by auto-categorize")
        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "PDFs", ext: "", isDirectory: true, kind: .folder), config: config, calendar: utcCalendar) == nil,
            "plain folders are skipped so category roots never nest")

        config.useCodeLanguageSubfolders = false
        config.groupByYearMonth = true
        expect(
            SmartCategorizer.resolveSubfolder(
                for: sampleFile(name: "app", ext: "swift", kind: .sourceCode, dateAdded: date(2026, 9, 2)),
                config: config, calendar: utcCalendar) == "Code/2026/09",
            "flat Code + year/month grouping")

        // Custom mapping takes precedence over built-in XML/Code
        config.groupByYearMonth = false
        config.customMappings = [
            CategoryMapping(folderName: "Taxes/CFDI", extensions: ["xml"], kinds: [], isEnabled: true)
        ]
        expect(
            SmartCategorizer.resolveSubfolder(for: sampleFile(name: "cfdi", ext: "xml", kind: .xml), config: config, calendar: utcCalendar) == "Taxes/CFDI",
            "custom mapping overrides built-in category")
    }

    // MARK: - 5. Bottom-up recursive empty folder pruning (nested + .DS_Store-only!)

    static func testBottomUpRecursiveEmptyFolderPruning() {
        // Tree layout:
        //   EmptyRoot/
        //     .DS_Store
        //     SubA/
        //       SubB/
        //         .DS_Store
        //   PartiallyFull/
        //     EmptyBranch/
        //       DeepEmpty/
        //     KeepMe/
        //       file.txt
        //   PDFs/                 <-- in keepFolderNames allowlist!
        //     .DS_Store
        //   MyApp.app/            <-- macOS package, never pruned!
        let base = URL(filePath: "/tmp/downloads")
        let nodes: [FolderNode] = [
            FolderNode(
                url: base.appending(path: "EmptyRoot"), relativePath: "EmptyRoot", name: "EmptyRoot",
                depth: 0, isPackage: false, directFiles: [".DS_Store"],
                directSubfolderPaths: ["EmptyRoot/SubA"]),
            FolderNode(
                url: base.appending(path: "EmptyRoot/SubA"), relativePath: "EmptyRoot/SubA", name: "SubA",
                depth: 1, isPackage: false, directFiles: [],
                directSubfolderPaths: ["EmptyRoot/SubA/SubB"]),
            FolderNode(
                url: base.appending(path: "EmptyRoot/SubA/SubB"), relativePath: "EmptyRoot/SubA/SubB", name: "SubB",
                depth: 2, isPackage: false, directFiles: [".DS_Store"],
                directSubfolderPaths: []),

            FolderNode(
                url: base.appending(path: "PartiallyFull"), relativePath: "PartiallyFull", name: "PartiallyFull",
                depth: 0, isPackage: false, directFiles: [],
                directSubfolderPaths: ["PartiallyFull/EmptyBranch", "PartiallyFull/KeepMe"]),
            FolderNode(
                url: base.appending(path: "PartiallyFull/EmptyBranch"), relativePath: "PartiallyFull/EmptyBranch", name: "EmptyBranch",
                depth: 1, isPackage: false, directFiles: [],
                directSubfolderPaths: ["PartiallyFull/EmptyBranch/DeepEmpty"]),
            FolderNode(
                url: base.appending(path: "PartiallyFull/EmptyBranch/DeepEmpty"), relativePath: "PartiallyFull/EmptyBranch/DeepEmpty", name: "DeepEmpty",
                depth: 2, isPackage: false, directFiles: [],
                directSubfolderPaths: []),
            FolderNode(
                url: base.appending(path: "PartiallyFull/KeepMe"), relativePath: "PartiallyFull/KeepMe", name: "KeepMe",
                depth: 1, isPackage: false, directFiles: ["file.txt"],
                directSubfolderPaths: []),

            FolderNode(
                url: base.appending(path: "PDFs"), relativePath: "PDFs", name: "PDFs",
                depth: 0, isPackage: false, directFiles: [".DS_Store"],
                directSubfolderPaths: []),

            FolderNode(
                url: base.appending(path: "MyApp.app"), relativePath: "MyApp.app", name: "MyApp.app",
                depth: 0, isPackage: true, directFiles: [],
                directSubfolderPaths: [])
        ]

        let plan = FolderHygienePlanner.planEmptyFolderPrune(
            nodes: nodes, keepFolderNames: ["PDFs", "Images"], treatDSStoreAsEmpty: true)

        let removed = plan.foldersToRemove.map(\.relativePath)
        expect(removed.contains("EmptyRoot/SubA/SubB"), "deepest .DS_Store-only folder pruned")
        expect(removed.contains("EmptyRoot/SubA"), "middle newly-emptied folder pruned")
        expect(removed.contains("EmptyRoot"), "top-level newly-emptied folder with .DS_Store pruned")
        expect(removed.contains("PartiallyFull/EmptyBranch/DeepEmpty"), "empty branch leaf pruned")
        expect(removed.contains("PartiallyFull/EmptyBranch"), "empty branch parent pruned")
        expect(!removed.contains("PartiallyFull"), "non-empty ancestor preserved")
        expect(!removed.contains("PartiallyFull/KeepMe"), "folder with file preserved")
        expect(!removed.contains("PDFs"), "allowlisted category folder preserved")
        expect(!removed.contains("MyApp.app"), "macOS package preserved")

        // Verify deepest-first deletion order!
        if let idxSubB = removed.firstIndex(of: "EmptyRoot/SubA/SubB"),
            let idxSubA = removed.firstIndex(of: "EmptyRoot/SubA"),
            let idxRoot = removed.firstIndex(of: "EmptyRoot")
        {
            expect(idxSubB < idxSubA && idxSubA < idxRoot, "pruning order is strictly bottom-up")
        } else {
            expect(false, "expected all three EmptyRoot nodes in plan")
        }
        expect(plan.dsStoreFilesToRemove.count == 2, "collects .DS_Store inside pruned folders only")
    }

    // MARK: - 6. Deduplication

    static func testDeduplication() {
        let orig = DedupeCandidate(
            url: URL(filePath: "/tmp/d/Voucher.pdf"), fullName: "Voucher.pdf", sizeBytes: 50_000,
            dateAdded: date(2026, 4, 2), dateCreated: date(2026, 4, 2), dateModified: date(2026, 4, 2))
        let copy1 = DedupeCandidate(
            url: URL(filePath: "/tmp/d/Voucher (1).pdf"), fullName: "Voucher (1).pdf", sizeBytes: 50_000,
            dateAdded: date(2026, 4, 1), dateCreated: date(2026, 4, 1), dateModified: date(2026, 4, 1))
        let uniqueSize = DedupeCandidate(
            url: URL(filePath: "/tmp/d/Other.pdf"), fullName: "Other.pdf", sizeBytes: 99_999,
            dateAdded: date(2026, 4, 1), dateCreated: date(2026, 4, 1), dateModified: date(2026, 4, 1))
        let emptyFile1 = DedupeCandidate(
            url: URL(filePath: "/tmp/d/a.txt"), fullName: "a.txt", sizeBytes: 0,
            dateAdded: date(2026, 4, 1), dateCreated: date(2026, 4, 1), dateModified: date(2026, 4, 1))
        let emptyFile2 = DedupeCandidate(
            url: URL(filePath: "/tmp/d/b.txt"), fullName: "b.txt", sizeBytes: 0,
            dateAdded: date(2026, 4, 1), dateCreated: date(2026, 4, 1), dateModified: date(2026, 4, 1))

        var hashedURLs: [URL] = []
        let groups = FolderHygienePlanner.planDeduplication(
            candidates: [copy1, orig, uniqueSize, emptyFile1, emptyFile2],
            strategy: .oldestThenShortestName
        ) { url in
            hashedURLs.append(url)
            return "sha256-same"
        }

        expect(hashedURLs.count == 2, "unique-size and 0-byte files are never hashed")
        expect(groups.count == 1, "one duplicate group found")
        expect(groups.first?.keeper.fullName == "Voucher.pdf", "non-copy filename beats ' (1)' copy")
        expect(groups.first?.duplicates.map(\.fullName) == ["Voucher (1).pdf"], "trashes ' (1)' copy")
        expect(groups.first?.reclaimableBytes == 50_000, "reclaimable bytes calculated")
    }

    // MARK: - 7. Hygiene installers & partial downloads

    static func testHygieneInstallersAndPartialDownloads() {
        let now = date(2026, 5, 20, hour: 12)
        let oldDMG = sampleFile(name: "App", ext: "dmg", kind: .diskImage, dateAdded: date(2026, 5, 10))
        let freshDMG = sampleFile(name: "NewApp", ext: "dmg", kind: .diskImage, dateAdded: date(2026, 5, 19))
        let stalePart = sampleFile(name: "movie.mp4", ext: "crdownload", dateModified: date(2026, 5, 18, hour: 10))
        let activePart = sampleFile(name: "live.zip", ext: "part", dateModified: date(2026, 5, 20, hour: 11))

        var hygiene = FolderHygieneConfig()
        hygiene.trashInstallers = true
        hygiene.installerDelayDays = 5
        hygiene.purgePartialDownloads = true
        hygiene.partialDownloadMaxAgeHours = 24

        let installers = FolderHygienePlanner.installersToTrash(
            files: [oldDMG, freshDMG], config: hygiene, now: now, calendar: utcCalendar)
        expect(installers.map(\.fullName) == ["App.dmg"], "only installers older than delay are trashed")

        let partials = FolderHygienePlanner.stalePartialDownloads(
            files: [stalePart, activePart], config: hygiene, now: now)
        expect(partials.map(\.fullName) == ["movie.mp4.crdownload"], "only stale partial downloads purged")
        expect(DownloadStabilityPolicy.isPartialDownload(fullName: "foo.download"), ".download detected")
        expect(!DownloadStabilityPolicy.isPartialDownload(fullName: "foo.pdf"), ".pdf not partial")
    }

    // MARK: - 8. Trash management

    static func testTrashCleanupPolicy() {
        let now = date(2026, 5, 30)
        let gig: Int64 = 1_073_741_824
        let items = [
            TrashItem(url: URL(filePath: "/tmp/t/ancient.zip"), name: "ancient.zip", sizeBytes: 1 * gig, dateTrashed: date(2026, 4, 1)),
            TrashItem(url: URL(filePath: "/tmp/t/mid.mov"), name: "mid.mov", sizeBytes: 3 * gig, dateTrashed: date(2026, 5, 20)),
            TrashItem(url: URL(filePath: "/tmp/t/recent.mov"), name: "recent.mov", sizeBytes: 3 * gig, dateTrashed: date(2026, 5, 28))
        ]

        let disabled = FolderHygienePlanner.planTrashCleanup(
            items: items, config: TrashManagementConfig(isEnabled: false, deleteOlderThanDays: 7, maxSizeGB: 1),
            now: now, calendar: utcCalendar)
        expect(disabled.itemsToDelete.isEmpty, "disabled Trash config deletes nothing")

        let active = FolderHygienePlanner.planTrashCleanup(
            items: items, config: TrashManagementConfig(isEnabled: true, deleteOlderThanDays: 30, maxSizeGB: 4),
            now: now, calendar: utcCalendar)
        let names = active.itemsToDelete.map(\.name)
        expect(names == ["ancient.zip", "mid.mov"], "deletes expired item and oldest item exceeding 4 GB cap")
    }

    // MARK: - 9. Activity log

    static func testActivityLogBoundsAndFiltering() {
        var log = FolderRuleActivityLog()
        for i in 0..<(FolderRuleActivityLog.maxEntries + 25) {
            log.append(
                FolderRuleActivityEntry(
                    folderName: "Downloads", ruleName: "Auto", fileName: "file-\(i).pdf",
                    actionSummary: "Moved", sourcePath: "/tmp/a/\(i)", destinationPath: "/tmp/b/\(i)",
                    undoKind: .moveBack))
        }
        expect(log.entries.count == FolderRuleActivityLog.maxEntries, "activity log stays bounded at maxEntries")
        let newest = log.entries.first!
        expect(newest.canUndo, "moveBack entry is undoable")
        log.markUndone(id: newest.id)
        expect(!log.entries.first!.canUndo && log.entries.first!.isUndone, "markUndone disables repeat undo")
        expect(log.filtered(query: "file-524").count == 1, "activity filter matches filename")
    }

    // MARK: - 10. AI Sort prompt & sanitization

    static func testAISortPromptAndSanitization() {
        let prompt = AISortPrompt.userPrompt(
            fileName: "sat_acuse.pdf", fileExtension: "pdf", kindTitle: "PDF",
            existingSubfolders: ["Taxes", "Bank Statements"],
            textExcerpt: String(repeating: "A", count: 5_000), hint: "Spanish financial docs")
        expect(prompt.count < 2_500, "AI prompt stays bounded within on-device context budget")

        expect(
            AISortPrompt.sanitizeResponse("\"taxes\"\nBecause it's a tax form", existingSubfolders: ["Taxes"]) == "Taxes",
            "strips quotes/explanation and matches existing folder casing")
        expect(
            AISortPrompt.sanitizeResponse("Folder: Finance/Bank Statements/Extra/Deep") == "Finance/Bank Statements",
            "caps depth at 2 segments and strips prefix")
        expect(AISortPrompt.sanitizeResponse("../../..") == nil, "rejects path traversal response")
    }

    // MARK: - 11. Safety & Codable round-trip

    static func testSafetyPolicyAndSerialization() {
        let home = "/Users/tester"
        expect(!FolderSafetyPolicy.isSafeWatchedFolder(path: "/", homePath: home), "refuses /")
        expect(!FolderSafetyPolicy.isSafeWatchedFolder(path: "/System", homePath: home), "refuses /System")
        expect(!FolderSafetyPolicy.isSafeWatchedFolder(path: home, homePath: home), "refuses raw home")
        expect(!FolderSafetyPolicy.isSafeWatchedFolder(path: "~/Library", homePath: home), "refuses ~/Library")
        expect(FolderSafetyPolicy.isSafeWatchedFolder(path: "~/Downloads", homePath: home), "allows ~/Downloads")
        expect(FolderSafetyPolicy.isSystemMetadataFile(".localized"), "protects .localized metadata")
        expect(FolderSafetyPolicy.isSystemMetadataFile(".DS_Store"), "protects .DS_Store from custom rules")
        expect(!FolderSafetyPolicy.isSystemMetadataFile("report.pdf"), "allows normal files")

        let folder = FolderRuleTemplates.makeWatchedFolder(from: FolderRuleTemplates.smartDownloads())
        let library = FolderRulesLibrary(folders: [folder])
        let encoded = try? JSONEncoder().encode(library)
        let decoded = encoded.flatMap { try? JSONDecoder().decode(FolderRulesLibrary.self, from: $0) }
        expect(decoded == library, "FolderRulesLibrary round-trips through JSON")
        expect(library.allowPermanentDelete == false, "permanent delete defaults to false")
    }

    // MARK: - 12. Templates

    static func testTemplates() {
        let all = FolderRuleTemplates.all
        expect(all.count == 6, "ships 6 templates")
        let downloads = FolderRuleTemplates.makeWatchedFolder(from: FolderRuleTemplates.smartDownloads())
        expect(!downloads.isEnabled, "templates start disabled for safe preview")
        expect(downloads.hygiene.pruneEmptyFolders, "smart downloads enables recursive empty folder pruning")
        expect(downloads.hygiene.deduplicateFiles, "smart downloads enables deduplication")
        expect(downloads.rules.count == 1, "smart downloads replaces 20+ manual rules with 1 Auto-Categorize rule")
    }

    // MARK: - 13. Editor: per-condition verdicts, summaries, validation, duplication

    static func testExplainSummaryValidationAndDuplicate() {
        let file = sampleFile(name: "Invoice", ext: "pdf", sizeBytes: 5_000_000)
        let byExtension = RuleCondition(attribute: .fileExtension, operator: .is, stringValue: "pdf")
        let byName = RuleCondition(attribute: .name, operator: .contains, stringValue: "Receipt")
        let bySize = RuleCondition(
            attribute: .sizeBytes, operator: .greaterThan, numberValue: 1, sizeUnit: .megabytes)
        let nested = RuleConditionGroup(
            matchMode: .any, items: [.condition(byName), .condition(bySize)])
        let root = RuleConditionGroup(
            matchMode: .all, items: [.condition(byExtension), .group(nested)])

        let verdicts = FolderRuleEngine.explain(group: root, file: file, context: FolderEvaluationContext())
        expect(verdicts[byExtension.id] == true, "explain marks a passing condition")
        expect(verdicts[byName.id] == false, "explain evaluates past a failing any-clause")
        expect(verdicts[bySize.id] == true, "explain records every condition, not just the first hit")
        expect(verdicts[nested.id] == true, "explain records a nested group's own verdict")
        expect(verdicts[root.id] == true, "explain's root verdict agrees with evaluate")
        let matched = FolderRuleEngine.evaluate(group: root, file: file, context: FolderEvaluationContext())
        expect(matched.matched == verdicts[root.id], "explain and evaluate never disagree")
        let noneGroup = RuleConditionGroup(matchMode: .none, items: [.condition(byExtension)])
        let noneVerdicts = FolderRuleEngine.explain(
            group: noneGroup, file: file, context: FolderEvaluationContext())
        expect(noneVerdicts[noneGroup.id] == false, "a none-group fails when a clause passes")

        let summary = root.summary
        expect(summary.contains("“pdf”"), "summary quotes text values")
        expect(summary.contains("("), "summary parenthesises nested groups")
        expect(RuleConditionGroup().summary.isEmpty == false, "an empty group still reads as a sentence")

        expect(byExtension.issue == nil, "a filled condition has no issue")
        var blankContains = byName
        blankContains.stringValue = "  "
        expect(blankContains.issue == .missingValue, "a blank contains would match every file")
        var blankIs = byExtension
        blankIs.stringValue = ""
        expect(blankIs.issue == nil, "a blank exact match is a deliberate no-extension test")
        let badRegex = RuleCondition(attribute: .name, operator: .matchesRegex, stringValue: "([a-z")
        expect(badRegex.issue == .invalidRegex, "an uncompilable regex is flagged")
        let negative = RuleCondition(attribute: .sizeBytes, operator: .greaterThan, numberValue: -1)
        expect(negative.issue == .negativeNumber, "a negative size is flagged")

        var rule = FolderRule(name: "Bills", conditionGroup: root, actions: [])
        expect(rule.firstIssue(allowPermanentDelete: false) == .noActions, "a rule without actions")
        rule.actions = [RuleAction(kind: .move(destination: " ", conflict: .skip))]
        expect(
            rule.firstIssue(allowPermanentDelete: false) == .missingDestination,
            "a move needs a destination")
        rule.actions = [RuleAction(kind: .deletePermanently)]
        expect(
            rule.firstIssue(allowPermanentDelete: false) == .permanentDeleteBlocked,
            "permanent delete is flagged while the library forbids it")
        expect(rule.firstIssue(allowPermanentDelete: true) == nil, "a complete rule has no issue")
        let empty = FolderRule(name: "All", conditionGroup: RuleConditionGroup(), actions: rule.actions)
        expect(
            empty.firstIssue(allowPermanentDelete: true) == .noConditions,
            "a rule with no conditions would act on every file")

        let copy = rule.duplicated(name: "Bills Copy")
        expect(copy.id != rule.id, "a duplicate gets its own identity")
        expect(!copy.isEnabled, "a duplicate starts disabled")
        expect(copy.conditionGroup.id != rule.conditionGroup.id, "duplicate re-identifies the tree")
        expect(
            Set(copy.conditionGroup.items.map(\.id)).isDisjoint(with: rule.conditionGroup.items.map(\.id)),
            "duplicate shares no condition IDs")
        expect(copy.actions.first?.id != rule.actions.first?.id, "duplicate re-identifies actions")
        expect(
            copy.conditionGroup.summary == rule.conditionGroup.summary,
            "duplicate keeps the same logic")
    }
}
