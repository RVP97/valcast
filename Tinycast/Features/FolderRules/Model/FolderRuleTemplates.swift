import Foundation

enum FolderRuleTemplateID: String, CaseIterable, Identifiable, Sendable {
    case smartDownloads
    case cleanUpInstallers
    case removeEmptyFolders
    case organizeScreenshots
    case archiveOldFiles
    case sortTaxAndReceipts

    var id: String { rawValue }
}

struct FolderRuleTemplate: Identifiable, Sendable {
    var id: FolderRuleTemplateID
    var title: String
    var subtitle: String
    var defaultFolderPath: String
    var symbol: String
    var hygiene: FolderHygieneConfig
    var rules: [FolderRule]
}

/// Ready-to-use folder rule presets that replace dozens of hand-built Hazel rules.
enum FolderRuleTemplates {
    static var all: [FolderRuleTemplate] {
        [
            smartDownloads(),
            cleanUpInstallers(),
            removeEmptyFolders(),
            organizeScreenshots(),
            archiveOldFiles(),
            sortTaxAndReceipts()
        ]
    }

    static func template(for id: FolderRuleTemplateID) -> FolderRuleTemplate {
        switch id {
        case .smartDownloads: smartDownloads()
        case .cleanUpInstallers: cleanUpInstallers()
        case .removeEmptyFolders: removeEmptyFolders()
        case .organizeScreenshots: organizeScreenshots()
        case .archiveOldFiles: archiveOldFiles()
        case .sortTaxAndReceipts: sortTaxAndReceipts()
        }
    }

    /// Creates a watched folder from a template; starts disabled so the user can preview first.
    static func makeWatchedFolder(
        from template: FolderRuleTemplate,
        path: String? = nil,
        name: String? = nil,
        startEnabled: Bool = false
    ) -> WatchedFolder {
        let resolvedPath = path ?? template.defaultFolderPath
        let resolvedName = name ?? ((resolvedPath as NSString).lastPathComponent.isEmpty
            ? template.title : (resolvedPath as NSString).lastPathComponent)
        return WatchedFolder(
            path: resolvedPath,
            name: resolvedName,
            isEnabled: startEnabled,
            hygiene: template.hygiene,
            rules: template.rules)
    }

    static func smartDownloads() -> FolderRuleTemplate {
        var hygiene = FolderHygieneConfig()
        hygiene.pruneEmptyFolders = true
        hygiene.removeDSStore = true
        hygiene.trashInstallers = true
        hygiene.installerDelayDays = 7
        hygiene.deduplicateFiles = true
        hygiene.purgePartialDownloads = true
        hygiene.partialDownloadMaxAgeHours = 24

        let categorizeRule = FolderRule(
            name: String(localized: "Smart Auto-Categorize"),
            isEnabled: true,
            conditionGroup: RuleConditionGroup(
                matchMode: .all,
                items: [
                    .condition(RuleCondition(attribute: .kind, operator: .isNotKind, kindValue: .folder))
                ]),
            actions: [
                RuleAction(kind: .autoCategorize(AutoCategorizeConfig()))
            ])

        return FolderRuleTemplate(
            id: .smartDownloads,
            title: String(localized: "Smart Downloads Organizer"),
            subtitle: String(
                localized: """
                    Auto-categorize all files into clean folders, deduplicate copies, trash old \
                    installers, and prune empty folders.
                    """),
            defaultFolderPath: "~/Downloads",
            symbol: "tray.and.arrow.down.fill",
            hygiene: hygiene,
            rules: [categorizeRule])
    }

    static func cleanUpInstallers() -> FolderRuleTemplate {
        var hygiene = FolderHygieneConfig()
        hygiene.trashInstallers = true
        hygiene.installerDelayDays = 3
        return FolderRuleTemplate(
            id: .cleanUpInstallers,
            title: String(localized: "Clean Up Installers"),
            subtitle: String(localized: "Move .dmg and .pkg installers to Trash after 3 days."),
            defaultFolderPath: "~/Downloads",
            symbol: "opticaldiscdrive.fill",
            hygiene: hygiene,
            rules: [])
    }

    static func removeEmptyFolders() -> FolderRuleTemplate {
        var hygiene = FolderHygieneConfig()
        hygiene.pruneEmptyFolders = true
        hygiene.removeDSStore = true
        return FolderRuleTemplate(
            id: .removeEmptyFolders,
            title: String(localized: "Remove Empty Folders"),
            subtitle: String(
                localized: """
                    Recursively prune nested empty folders (including .DS_Store-only folders) \
                    while keeping named category folders.
                    """),
            defaultFolderPath: "~/Downloads",
            symbol: "folder.badge.minus",
            hygiene: hygiene,
            rules: [])
    }

    static func organizeScreenshots() -> FolderRuleTemplate {
        let rule = FolderRule(
            name: String(localized: "Sort Screenshots by Month"),
            isEnabled: true,
            conditionGroup: RuleConditionGroup(
                matchMode: .all,
                items: [
                    .condition(RuleCondition(attribute: .kind, operator: .isKind, kindValue: .image)),
                    .group(
                        RuleConditionGroup(
                            matchMode: .any,
                            items: [
                                .condition(
                                    RuleCondition(
                                        attribute: .name, operator: .startsWith,
                                        stringValue: "Screenshot")),
                                .condition(
                                    RuleCondition(
                                        attribute: .name, operator: .startsWith,
                                        stringValue: "Screen Shot")),
                                .condition(
                                    RuleCondition(
                                        attribute: .name, operator: .startsWith,
                                        stringValue: "Captura de pantalla"))
                            ]))
                ]),
            actions: [
                RuleAction(
                    kind: .sortIntoSubfolder(
                        pattern: "Screenshots/{year}/{month}", conflict: .throwAwayIfIdentical))
            ])

        return FolderRuleTemplate(
            id: .organizeScreenshots,
            title: String(localized: "Organize Screenshots by Month"),
            subtitle: String(localized: "File Desktop screenshots into Screenshots/YYYY/MM."),
            defaultFolderPath: "~/Desktop",
            symbol: "camera.viewfinder",
            hygiene: FolderHygieneConfig(),
            rules: [rule])
    }

    static func archiveOldFiles() -> FolderRuleTemplate {
        let rule = FolderRule(
            name: String(localized: "Archive Files Older Than 30 Days"),
            isEnabled: true,
            conditionGroup: RuleConditionGroup(
                matchMode: .all,
                items: [
                    .condition(RuleCondition(attribute: .kind, operator: .isNotKind, kindValue: .folder)),
                    .condition(
                        RuleCondition(
                            attribute: .dateAdded, operator: .notInTheLast, numberValue: 30,
                            dateUnit: .days))
                ]),
            actions: [
                RuleAction(
                    kind: .sortIntoSubfolder(
                        pattern: "Archive/{year}/{month}", conflict: .throwAwayIfIdentical))
            ])

        return FolderRuleTemplate(
            id: .archiveOldFiles,
            title: String(localized: "Archive Old Files"),
            subtitle: String(localized: "Move files older than 30 days into Archive/YYYY/MM."),
            defaultFolderPath: "~/Downloads",
            symbol: "archivebox.fill",
            hygiene: FolderHygieneConfig(),
            rules: [rule])
    }

    static func sortTaxAndReceipts() -> FolderRuleTemplate {
        let rule = FolderRule(
            name: String(localized: "Sort CFDI Invoices & Bank Receipts"),
            isEnabled: true,
            conditionGroup: RuleConditionGroup(
                matchMode: .all,
                items: [
                    .group(
                        RuleConditionGroup(
                            matchMode: .any,
                            items: [
                                .condition(
                                    RuleCondition(
                                        attribute: .fileExtension, operator: .is, stringValue: "pdf")),
                                .condition(
                                    RuleCondition(
                                        attribute: .fileExtension, operator: .is, stringValue: "xml"))
                            ])),
                    .condition(
                        RuleCondition(
                            attribute: .contents, operator: .matchesRegex,
                            stringValue: #"(?i)(cfdi:Comprobante|Folio Fiscal|Acuse de Recibo|SAT|Comprobante de Transferencia|SPEI)"#))
                ]),
            actions: [
                RuleAction(
                    kind: .sortIntoSubfolder(
                        pattern: "Receipts/{year}/{month}", conflict: .throwAwayIfIdentical))
            ])

        return FolderRuleTemplate(
            id: .sortTaxAndReceipts,
            title: String(localized: "Sort Invoices & Tax Receipts"),
            subtitle: String(
                localized: """
                    Match PDF/XML invoices, CFDI tax documents, and bank transfer receipts by \
                    content into Receipts/YYYY/MM.
                    """),
            defaultFolderPath: "~/Downloads",
            symbol: "doc.text.fill",
            hygiene: FolderHygieneConfig(),
            rules: [rule])
    }
}
