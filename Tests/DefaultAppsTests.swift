import Foundation

@main
struct DefaultAppsTests {
    static func main() {
        var failures = 0

        func check(_ description: String, _ condition: @autoclosure () -> Bool) {
            if condition() {
                print("PASS  \(description)")
            } else {
                print("FAIL  \(description)")
                failures += 1
            }
        }

        // MARK: - Catalog integrity

        check("all 9 quick roles exist", DefaultAppsCatalog.roles.count == 9)
        check(
            "every role has at least one target",
            DefaultAppsCatalog.roles.allSatisfy { !$0.targets.isEmpty })

        let allIDs = DefaultAppsCatalog.allTargets.map(\.id)
        check(
            "curated target IDs are unique",
            Set(allIDs).count == allIDs.count)

        let browserIDs = DefaultAppsCatalog.webBrowserRole.targets.map(\.id)
        check(
            "web browser role synchronizes http, https and html",
            browserIDs == ["scheme:http", "scheme:https", "ext:html"])

        let codeRole = DefaultAppsCatalog.roles.first { $0.id == .codeEditor }
        check(
            "code editor role bundles all 13 text and source types",
            codeRole?.targets.count == 13)
        check(
            "code editor includes .txt, .md, .json, .yaml, .toml, .swift, .ts, .py, .sh, .css, .html",
            Set(codeRole?.targets.compactMap(\.fileExtension) ?? []).isSuperset(
                of: ["txt", "md", "json", "yaml", "toml", "xml", "swift", "ts", "js", "py", "sh", "css", "html"]))

        // MARK: - Normalization & custom parsing

        check("normalizeExtension strips leading dots and lowercases", DefaultAppsCatalog.normalizeExtension("..JSON") == "json")
        check("normalizeExtension allows + - _", DefaultAppsCatalog.normalizeExtension(".c++") == "c++")
        check("normalizeExtension rejects spaces and slashes", DefaultAppsCatalog.normalizeExtension("a/b") == nil)
        check("normalizeExtension rejects empty", DefaultAppsCatalog.normalizeExtension("...") == nil)

        check("normalizeURLScheme strips :// and lowercases", DefaultAppsCatalog.normalizeURLScheme("HTTPS://") == "https")
        check("normalizeURLScheme strips trailing :", DefaultAppsCatalog.normalizeURLScheme("mailto:") == "mailto")
        check("normalizeURLScheme rejects path after scheme", DefaultAppsCatalog.normalizeURLScheme("http://example.com") == nil)
        check("normalizeURLScheme rejects leading digit", DefaultAppsCatalog.normalizeURLScheme("123app") == nil)

        check("normalizeUTTypeIdentifier accepts reverse-DNS", DefaultAppsCatalog.normalizeUTTypeIdentifier("public.plain-text") == "public.plain-text")
        check("normalizeUTTypeIdentifier rejects bare word", DefaultAppsCatalog.normalizeUTTypeIdentifier("plaintext") == nil)
        check("normalizeUTTypeIdentifier rejects leading dot", DefaultAppsCatalog.normalizeUTTypeIdentifier(".json") == nil)

        check("probeURLString uses email address for mailto", DefaultAppsCatalog.probeURLString(forScheme: "mailto") == "mailto:user@example.com")
        check("probeURLString uses phone number for tel", DefaultAppsCatalog.probeURLString(forScheme: "tel").hasPrefix("tel:"))
        check("probeURLString uses authority for http", DefaultAppsCatalog.probeURLString(forScheme: "http") == "http://example")

        let customExt = DefaultAppsCatalog.parseCustomTarget(from: ".zig")
        check("parseCustomTarget resolves unknown .zig as custom extension", customExt?.id == "ext:zig" && customExt?.isCustom == true)

        let knownExt = DefaultAppsCatalog.parseCustomTarget(from: ".json")
        check("parseCustomTarget returns curated target for .json", knownExt?.id == "ext:json" && knownExt?.isCustom == false)

        let customScheme = DefaultAppsCatalog.parseCustomTarget(from: "figma://")
        check("parseCustomTarget resolves figma:// as custom scheme", customScheme?.id == "scheme:figma" && customScheme?.isCustom == true)

        let customUTI = DefaultAppsCatalog.parseCustomTarget(from: "com.apple.rtfd")
        check("parseCustomTarget resolves unknown UTI", customUTI?.id == "uti:com.apple.rtfd" && customUTI?.isCustom == true)

        let knownUTI = DefaultAppsCatalog.parseCustomTarget(from: "com.adobe.pdf")
        check("parseCustomTarget returns curated PDF for com.adobe.pdf", knownUTI?.id == "ext:pdf" && knownUTI?.isCustom == false)

        // MARK: - Candidate deduplication & disambiguation

        let safari = DefaultAppDescriptor(bundlePath: "/Applications/Safari.app", bundleID: "com.apple.Safari", name: "Safari", version: "19.0")
        let arc = DefaultAppDescriptor(bundlePath: "/Applications/Arc.app", bundleID: "company.thebrowser.Browser", name: "Arc", version: "1.80")
        let chrome = DefaultAppDescriptor(bundlePath: "/Applications/Google Chrome.app", bundleID: "com.google.Chrome", name: "Google Chrome", version: "135.0")
        let chromeDup = DefaultAppDescriptor(bundlePath: "/Applications//Google Chrome.app", bundleID: "com.google.Chrome", name: "Google Chrome", version: nil)
        let chromeBeta = DefaultAppDescriptor(bundlePath: "/Applications/Beta/Google Chrome.app", bundleID: "com.google.Chrome", name: "Google Chrome", version: "136.0")

        let deduped = DefaultAppCandidateDeduplicator.deduplicate([chromeDup, safari, chrome, arc], current: chrome)
        check("deduplication merges canonical duplicate paths", deduped.count == 3)
        check("deduplication places current default first", deduped.first?.bundlePath == chrome.bundlePath)
        check("deduplication sorts remaining candidates alphabetically", deduped.dropFirst().map(\.name) == ["Arc", "Safari"])
        check("deduplication preserves non-nil version from duplicate", deduped.first?.version == "135.0")

        let allWithBeta = [chrome, chromeBeta, safari]
        check("disambiguatedName keeps unique names plain", safari.disambiguatedName(within: allWithBeta) == "Safari")
        check("disambiguatedName uses version when versions differ", chromeBeta.disambiguatedName(within: allWithBeta) == "Google Chrome (136.0)")

        let sameVerBeta = DefaultAppDescriptor(bundlePath: "/Applications/Staging/Google Chrome.app", bundleID: "com.google.Chrome", name: "Google Chrome", version: "135.0")
        check(
            "disambiguatedName falls back to parent folder when versions match",
            sameVerBeta.disambiguatedName(within: [chrome, sameVerBeta]) == "Google Chrome (Staging)")

        // MARK: - Role summaries & change counts

        let httpTarget = DefaultAppsCatalog.targetsByID["scheme:http"]!
        let httpsTarget = DefaultAppsCatalog.targetsByID["scheme:https"]!
        let htmlTarget = DefaultAppsCatalog.targetsByID["ext:html"]!

        let assocMap: [String: DefaultAppAssociation] = [
            "scheme:http": DefaultAppAssociation(target: httpTarget, resolvedUTTypeID: nil, resolvedDescription: nil, currentApp: arc, candidates: [arc, safari, chrome]),
            "scheme:https": DefaultAppAssociation(target: httpsTarget, resolvedUTTypeID: nil, resolvedDescription: nil, currentApp: arc, candidates: [arc, safari, chrome]),
            "ext:html": DefaultAppAssociation(target: htmlTarget, resolvedUTTypeID: "public.html", resolvedDescription: "HTML", currentApp: safari, candidates: [safari, arc, chrome])
        ]

        let browserSummary = DefaultAppRoleSummary.build(
            role: DefaultAppsCatalog.webBrowserRole,
            associationsByID: assocMap)
        check("role summary identifies majority primary app", browserSummary.primaryApp == arc)
        check("role summary detects mixed handlers across targets", browserSummary.isMixed == true)
        check("role summary counts exact changes to unify onto Arc", browserSummary.changeCount(to: arc) == 1)
        check("role summary counts all 3 changes when switching to Chrome", browserSummary.changeCount(to: chrome) == 3)
        check("role summary changingTargets returns only differing target", browserSummary.changingTargets(to: arc) == [htmlTarget])

        let unifiedMap: [String: DefaultAppAssociation] = [
            "scheme:http": DefaultAppAssociation(target: httpTarget, resolvedUTTypeID: nil, resolvedDescription: nil, currentApp: arc, candidates: [arc, safari]),
            "scheme:https": DefaultAppAssociation(target: httpsTarget, resolvedUTTypeID: nil, resolvedDescription: nil, currentApp: arc, candidates: [arc, safari]),
            "ext:html": DefaultAppAssociation(target: htmlTarget, resolvedUTTypeID: "public.html", resolvedDescription: "HTML", currentApp: arc, candidates: [arc, safari])
        ]
        let unifiedSummary = DefaultAppRoleSummary.build(role: DefaultAppsCatalog.webBrowserRole, associationsByID: unifiedMap)
        check("unified role summary is not mixed", unifiedSummary.isMixed == false)
        check("unified role summary has 0 changes for current app", unifiedSummary.changeCount(to: arc) == 0)

        // MARK: - Inspected file & App-centric summary

        let inspected = InspectedFileAssociation(
            filePath: "/tmp/notes.md",
            fileName: "notes.md",
            fileExtension: "md",
            utTypeIdentifier: "net.daringfireball.markdown",
            utTypeDescription: "Markdown",
            supertypeIdentifiers: ["public.plain-text", "public.text"],
            fileSpecificApp: arc,
            contentTypeDefaultApp: safari,
            candidates: [arc, safari])
        check("inspected file detects per-file override", inspected.hasPerFileOverride == true)
        check("inspected file maps back to curated .md target", inspected.contentTypeTarget?.id == "ext:md")

        let appSummaries = AppCentricSummary.buildAll(from: Array(assocMap.values))
        check("app-centric buildAll ranks app handling most targets first", appSummaries.first?.app == arc)
        let arcSummary = appSummaries.first { $0.app == arc }
        check("app-centric separates handled vs supportedOther", arcSummary?.handledTargets.count == 2 && arcSummary?.supportedOtherTargets.count == 1)
        check("app-centric filterApps matches bundle ID", DefaultAppsSearch.filterApps(appSummaries, query: "thebrowser").count == 1)

        // MARK: - Search ranking

        let jsonTarget = DefaultAppsCatalog.targetsByID["ext:json"]!
        let jsTarget = DefaultAppsCatalog.targetsByID["ext:js"]!
        let jsonAssoc = DefaultAppAssociation(target: jsonTarget, resolvedUTTypeID: "public.json", resolvedDescription: "JSON", currentApp: chrome, candidates: [chrome])
        let jsAssoc = DefaultAppAssociation(target: jsTarget, resolvedUTTypeID: "com.netscape.javascript-source", resolvedDescription: "JavaScript", currentApp: chrome, candidates: [chrome])

        let fileResults = DefaultAppsSearch.filterFileTypes([jsAssoc, jsonAssoc], category: nil, query: ".json")
        check("filterFileTypes ranks exact .json match first", fileResults.first?.id == "ext:json")

        let codeOnly = DefaultAppsSearch.filterFileTypes([jsAssoc, jsonAssoc], category: .code, query: "")
        check("filterFileTypes respects category filter", codeOnly.map(\.id) == ["ext:js"])

        let paletteCustom = DefaultAppsSearch.paletteRows(roles: [browserSummary], associations: [jsonAssoc], query: ".zig")
        check(
            "paletteRows offers custom lookup at top for unknown .zig",
            paletteCustom.first == .customLookup(DefaultAppsCatalog.customExtensionTarget("zig")))

        let paletteBare = DefaultAppsSearch.paletteRows(roles: [browserSummary], associations: [jsonAssoc], query: "foobar")
        check(
            "paletteRows offers extension & scheme lookup when no curated row matches",
            paletteBare.count == 2)

        let candRows = DefaultAppsSearch.candidateRows(candidates: [arc, safari, chrome], currentApp: arc, query: "")
        check("candidateRows includes Choose Other App when query is empty", candRows.last == .chooseOtherApp)
        let candFiltered = DefaultAppsSearch.candidateRows(candidates: [arc, safari, chrome], currentApp: arc, query: "saf")
        check("candidateRows filters by name and omits Choose Other App while searching", candFiltered.count == 1)

        // MARK: - Batch diff & Undo stack

        let planned = DefaultAppUndoStack.planChanges(
            targets: [httpTarget, httpsTarget, htmlTarget, htmlTarget],
            associationsByID: assocMap,
            newApp: arc)
        check("planChanges skips no-ops and deduplicates targets", planned.count == 1 && planned.first?.target == htmlTarget)

        var stack = DefaultAppUndoStack()
        let batch1 = DefaultAppChangeBatch(
            title: "Web Browser -> Chrome",
            timestamp: Date(timeIntervalSince1970: 1000),
            items: [
                DefaultAppChangeItem(target: httpTarget, previousApp: arc, newApp: chrome, errorDescription: nil),
                DefaultAppChangeItem(target: htmlTarget, previousApp: safari, newApp: chrome, errorDescription: "Protected type")
            ])
        stack.push(batch1)
        check("undo stack accepts batch with at least one undoable succeeded item", stack.canUndo)
        check("batch restoreSteps excludes failed items", batch1.restoreSteps.count == 1 && batch1.restoreSteps.first?.newApp == arc)

        let unundoable = DefaultAppChangeBatch(
            title: "No previous handler",
            timestamp: Date(timeIntervalSince1970: 1001),
            items: [
                DefaultAppChangeItem(target: jsonTarget, previousApp: nil, newApp: chrome, errorDescription: nil)
            ])
        stack.push(unundoable)
        check("undo stack ignores batch with no previous handlers", stack.batches.count == 1)

        let popped = stack.popLatestUndoable()
        check("popLatestUndoable returns pushed batch and empties stack", popped?.id == batch1.id && !stack.canUndo)

        for i in 0..<(DefaultAppUndoStack.maxEntries + 5) {
            stack.push(
                DefaultAppChangeBatch(
                    title: "Batch \(i)",
                    timestamp: Date(timeIntervalSince1970: Double(i)),
                    items: [DefaultAppChangeItem(target: httpTarget, previousApp: arc, newApp: chrome, errorDescription: nil)]))
        }
        check("undo stack caps history at maxEntries", stack.batches.count == DefaultAppUndoStack.maxEntries)

        if failures > 0 {
            print("\n\(failures) failure(s)")
            exit(1)
        }
        print("\nAll DefaultAppsTests passed")
    }
}
