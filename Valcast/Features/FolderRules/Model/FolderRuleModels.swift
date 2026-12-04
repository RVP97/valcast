import Foundation

/// Persisted root configuration for Folder Rules, stored in Application Support.
struct FolderRulesLibrary: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int = currentVersion
    var folders: [WatchedFolder] = []
    var trashManagement = TrashManagementConfig()
    /// Permanent delete actions are refused unless the user explicitly opts in here.
    var allowPermanentDelete = false
}

struct WatchedFolder: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var path: String
    var name: String
    var isEnabled = true
    var isPaused = false
    var hygiene = FolderHygieneConfig()
    var rules: [FolderRule] = []
    /// 0 evaluates direct children only; higher values also evaluate nested files.
    var includeSubfoldersDepth = 0

    var expandedPath: String {
        (path as NSString).expandingTildeInPath
    }

    var url: URL {
        URL(filePath: expandedPath, directoryHint: .isDirectory)
    }
}

/// Effortless per-folder hygiene switches that replace dozens of manual maintenance rules.
struct FolderHygieneConfig: Codable, Equatable, Sendable {
    static let defaultKeepFolders: [String] = [
        "PDFs", "Spreadsheets", "Documents", "Images", "Video", "Audio",
        "Archives", "Presentations", "Apps", "Code"
    ]

    static let defaultInstallerExtensions: [String] = ["dmg", "pkg"]

    var pruneEmptyFolders = false
    var keepFolderNames: [String] = defaultKeepFolders
    var removeDSStore = false
    var trashInstallers = false
    var installerExtensions: [String] = defaultInstallerExtensions
    /// 0 trashes installers immediately once stable; positive values wait N days from Date Added.
    var installerDelayDays = 0
    var deduplicateFiles = false
    var deduplicateStrategy: DedupeKeepStrategy = .oldestThenShortestName
    var purgePartialDownloads = false
    var partialDownloadMaxAgeHours = 24

    var hasAnyEnabled: Bool {
        pruneEmptyFolders || removeDSStore || trashInstallers || deduplicateFiles
            || purgePartialDownloads
    }
}

enum DedupeKeepStrategy: String, Codable, CaseIterable, Sendable {
    case oldestThenShortestName
    case newest
    case shortestName

    var title: String {
        switch self {
        case .oldestThenShortestName: String(localized: "Keep Oldest (Prefer Original Name)")
        case .newest: String(localized: "Keep Newest")
        case .shortestName: String(localized: "Keep Shortest Name")
        }
    }
}

struct TrashManagementConfig: Codable, Equatable, Sendable {
    var isEnabled = false
    var deleteOlderThanDays: Int?
    var maxSizeGB: Double?
}

/// Preset wait times before a matched file triggers a rule (Hazel-style dwell delay).
enum RuleDelayPreset: TimeInterval, CaseIterable, Identifiable, Sendable {
    case immediate = 0
    case minutes5 = 300
    case minutes15 = 900
    case hour1 = 3_600
    case hours6 = 21_600
    case hours24 = 86_400
    case days7 = 604_800

    var id: TimeInterval { rawValue }

    var title: String {
        switch self {
        case .immediate: String(localized: "Immediately")
        case .minutes5: String(localized: "After 5 minutes")
        case .minutes15: String(localized: "After 15 minutes")
        case .hour1: String(localized: "After 1 hour")
        case .hours6: String(localized: "After 6 hours")
        case .hours24: String(localized: "After 24 hours")
        case .days7: String(localized: "After 7 days")
        }
    }

    var shortBadge: String {
        switch self {
        case .immediate: String(localized: "Immediate")
        case .minutes5: String(localized: "After 5m")
        case .minutes15: String(localized: "After 15m")
        case .hour1: String(localized: "After 1h")
        case .hours6: String(localized: "After 6h")
        case .hours24: String(localized: "After 24h")
        case .days7: String(localized: "After 7d")
        }
    }

    static func nearest(for seconds: TimeInterval) -> Self {
        allCases.min(by: { abs($0.rawValue - seconds) < abs($1.rawValue - seconds) }) ?? .immediate
    }

    static func formatRemaining(_ seconds: TimeInterval) -> String {
        let clamped = max(1, Int(ceil(seconds)))
        if clamped < 60 { return "\(clamped)s" }
        let minutes = clamped / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        let remMin = minutes % 60
        if hours < 24 { return remMin > 0 ? "\(hours)h \(remMin)m" : "\(hours)h" }
        let days = hours / 24
        return "\(days)d"
    }
}

struct FolderRule: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var isEnabled = true
    var conditionGroup = RuleConditionGroup()
    var actions: [RuleAction] = []
    var continueMatching = false
    /// Minimum dwell time (seconds) since a file was added/modified before automatic runs fire.
    var delaySeconds: TimeInterval = 0

    init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        conditionGroup: RuleConditionGroup = RuleConditionGroup(),
        actions: [RuleAction] = [],
        continueMatching: Bool = false,
        delaySeconds: TimeInterval = 0
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.conditionGroup = conditionGroup
        self.actions = actions
        self.continueMatching = continueMatching
        self.delaySeconds = delaySeconds
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, isEnabled, conditionGroup, actions, continueMatching, delaySeconds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        conditionGroup = try c.decodeIfPresent(RuleConditionGroup.self, forKey: .conditionGroup) ?? RuleConditionGroup()
        actions = try c.decodeIfPresent([RuleAction].self, forKey: .actions) ?? []
        continueMatching = try c.decodeIfPresent(Bool.self, forKey: .continueMatching) ?? false
        delaySeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .delaySeconds) ?? 0
    }
}

enum ConditionMatchMode: String, Codable, CaseIterable, Sendable {
    case all
    case any
    case none

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .any: String(localized: "Any")
        case .none: String(localized: "None")
        }
    }
}

struct RuleConditionGroup: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var matchMode: ConditionMatchMode = .all
    var items: [RuleConditionItem] = []
}

enum RuleConditionItem: Identifiable, Codable, Equatable, Sendable {
    case condition(RuleCondition)
    case group(RuleConditionGroup)

    var id: UUID {
        switch self {
        case .condition(let condition): condition.id
        case .group(let group): group.id
        }
    }
}

enum ConditionAttribute: String, Codable, CaseIterable, Sendable {
    case name
    case fileExtension
    case fullName
    case kind
    case dateAdded
    case dateCreated
    case dateModified
    case dateLastOpened
    case sizeBytes
    case tags
    case sourceDomain
    case contents
    case isDuplicate
    case subitemCount
    case depth

    var title: String {
        switch self {
        case .name: String(localized: "Name")
        case .fileExtension: String(localized: "Extension")
        case .fullName: String(localized: "Full Name")
        case .kind: String(localized: "Kind")
        case .dateAdded: String(localized: "Date Added")
        case .dateCreated: String(localized: "Date Created")
        case .dateModified: String(localized: "Date Modified")
        case .dateLastOpened: String(localized: "Date Last Opened")
        case .sizeBytes: String(localized: "Size")
        case .tags: String(localized: "Tags")
        case .sourceDomain: String(localized: "Source Domain")
        case .contents: String(localized: "Contents")
        case .isDuplicate: String(localized: "Is Duplicate")
        case .subitemCount: String(localized: "Subitem Count")
        case .depth: String(localized: "Subfolder Depth")
        }
    }

    var supportedOperators: [ConditionOperator] {
        switch self {
        case .name, .fileExtension, .fullName, .sourceDomain:
            [.is, .isNot, .contains, .doesNotContain, .startsWith, .endsWith, .matchesRegex]
        case .contents:
            [.contains, .doesNotContain, .matchesRegex]
        case .kind:
            [.isKind, .isNotKind]
        case .dateAdded, .dateCreated, .dateModified, .dateLastOpened:
            [.inTheLast, .notInTheLast, .isBefore, .isAfter]
        case .sizeBytes, .subitemCount, .depth:
            [.equals, .greaterThan, .lessThan]
        case .tags:
            [.hasTag, .doesNotHaveTag, .hasAnyTag, .hasNoTags]
        case .isDuplicate:
            [.isTrue, .isFalse]
        }
    }

    var defaultOperator: ConditionOperator {
        supportedOperators.first ?? .contains
    }
}

enum ConditionOperator: String, Codable, CaseIterable, Sendable {
    case `is`
    case isNot
    case contains
    case doesNotContain
    case startsWith
    case endsWith
    case matchesRegex
    case isKind
    case isNotKind
    case inTheLast
    case notInTheLast
    case isBefore
    case isAfter
    case equals
    case greaterThan
    case lessThan
    case hasTag
    case doesNotHaveTag
    case hasAnyTag
    case hasNoTags
    case isTrue
    case isFalse

    var title: String {
        switch self {
        case .is: String(localized: "is")
        case .isNot: String(localized: "is not")
        case .contains: String(localized: "contains")
        case .doesNotContain: String(localized: "does not contain")
        case .startsWith: String(localized: "starts with")
        case .endsWith: String(localized: "ends with")
        case .matchesRegex: String(localized: "matches regex")
        case .isKind: String(localized: "is")
        case .isNotKind: String(localized: "is not")
        case .inTheLast: String(localized: "is in the last")
        case .notInTheLast: String(localized: "is not in the last")
        case .isBefore: String(localized: "is before")
        case .isAfter: String(localized: "is after")
        case .equals: String(localized: "equals")
        case .greaterThan: String(localized: "is greater than")
        case .lessThan: String(localized: "is less than")
        case .hasTag: String(localized: "includes")
        case .doesNotHaveTag: String(localized: "does not include")
        case .hasAnyTag: String(localized: "has any tag")
        case .hasNoTags: String(localized: "has no tags")
        case .isTrue: String(localized: "is true")
        case .isFalse: String(localized: "is false")
        }
    }
}

enum FolderFileKind: String, Codable, CaseIterable, Sendable {
    case folder
    case application
    case image
    case movie
    case audio
    case pdf
    case archive
    case text
    case document
    case spreadsheet
    case presentation
    case sourceCode
    case diskImage
    case xml
    case other

    var title: String {
        switch self {
        case .folder: String(localized: "Folder")
        case .application: String(localized: "Application")
        case .image: String(localized: "Image")
        case .movie: String(localized: "Video")
        case .audio: String(localized: "Audio")
        case .pdf: String(localized: "PDF")
        case .archive: String(localized: "Archive")
        case .text: String(localized: "Text")
        case .document: String(localized: "Document")
        case .spreadsheet: String(localized: "Spreadsheet")
        case .presentation: String(localized: "Presentation")
        case .sourceCode: String(localized: "Source Code")
        case .diskImage: String(localized: "Disk Image")
        case .xml: String(localized: "XML")
        case .other: String(localized: "Other")
        }
    }
}

enum ByteSizeUnit: String, Codable, CaseIterable, Sendable {
    case bytes
    case kilobytes
    case megabytes
    case gigabytes

    var multiplier: Double {
        switch self {
        case .bytes: 1
        case .kilobytes: 1_024
        case .megabytes: 1_048_576
        case .gigabytes: 1_073_741_824
        }
    }

    var title: String {
        switch self {
        case .bytes: "B"
        case .kilobytes: "KB"
        case .megabytes: "MB"
        case .gigabytes: "GB"
        }
    }
}

enum RelativeDateUnit: String, Codable, CaseIterable, Sendable {
    case minutes
    case hours
    case days
    case weeks
    case months
    case years

    var title: String {
        switch self {
        case .minutes: String(localized: "Minutes")
        case .hours: String(localized: "Hours")
        case .days: String(localized: "Days")
        case .weeks: String(localized: "Weeks")
        case .months: String(localized: "Months")
        case .years: String(localized: "Years")
        }
    }
}

struct RuleCondition: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var attribute: ConditionAttribute = .fileExtension
    var `operator`: ConditionOperator = .is
    var stringValue = ""
    var kindValue: FolderFileKind = .pdf
    var numberValue: Double = 30
    var sizeUnit: ByteSizeUnit = .megabytes
    var dateUnit: RelativeDateUnit = .days
    var dateValue = Date(timeIntervalSinceReferenceDate: 0)
    var caseSensitive = false
}

enum ConflictPolicy: String, Codable, CaseIterable, Sendable {
    case renameWithCounter
    case replace
    case skip
    case throwAwayIfIdentical

    var title: String {
        switch self {
        case .renameWithCounter: String(localized: "Rename with Counter")
        case .replace: String(localized: "Replace Existing")
        case .skip: String(localized: "Skip")
        case .throwAwayIfIdentical: String(localized: "Trash Duplicate if Identical")
        }
    }
}

enum FinderColorLabel: Int, Codable, CaseIterable, Sendable {
    case none = 0
    case gray = 1
    case green = 2
    case purple = 3
    case blue = 4
    case yellow = 5
    case red = 6
    case orange = 7

    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .gray: String(localized: "Gray")
        case .green: String(localized: "Green")
        case .purple: String(localized: "Purple")
        case .blue: String(localized: "Blue")
        case .yellow: String(localized: "Yellow")
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        }
    }
}

struct CategoryMapping: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var folderName: String
    var extensions: [String]
    var kinds: [FolderFileKind]
    var isEnabled = true
}

/// Replaces 20+ manual extension rules with one customizable category organizer.
struct AutoCategorizeConfig: Codable, Equatable, Sendable {
    var useCodeLanguageSubfolders = true
    var groupByYearMonth = false
    var conflict: ConflictPolicy = .throwAwayIfIdentical
    var customMappings: [CategoryMapping] = []
    var excludedExtensions: [String] = ["dmg", "pkg"]
    var skipFolders = true
}

/// On-device Apple Intelligence categorization; previewed by default unless autoApply is opted in.
struct AISortConfig: Codable, Equatable, Sendable {
    var instructionHint = ""
    var conflict: ConflictPolicy = .renameWithCounter
    var autoApply = false
    var maxCategories = 12
}

struct RuleAction: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var kind: RuleActionKind

    var summaryTitle: String { kind.summaryTitle }
}

enum RuleActionKind: Codable, Equatable, Sendable {
    case autoCategorize(AutoCategorizeConfig)
    case sortIntoSubfolder(pattern: String, conflict: ConflictPolicy)
    case move(destination: String, conflict: ConflictPolicy)
    case copy(destination: String, conflict: ConflictPolicy)
    case rename(pattern: String, conflict: ConflictPolicy)
    case sortWithAI(AISortConfig)
    case addTags([String])
    case removeTags([String])
    case setTags([String])
    case setColorLabel(FinderColorLabel)
    case moveToTrash
    case deletePermanently
    case unarchive(trashArchiveAfter: Bool)
    case archive(trashOriginalAfter: Bool)
    case runShortcut(name: String)
    case runShellScript(script: String)
    case openFile
    case revealInFinder
    case notify(message: String)

    var summaryTitle: String {
        switch self {
        case .autoCategorize: String(localized: "Smart Auto-Categorize")
        case .sortIntoSubfolder(let pattern, _):
            String(localized: "Sort into “\(pattern)”")
        case .move(let destination, _):
            String(localized: "Move to \(destination)")
        case .copy(let destination, _):
            String(localized: "Copy to \(destination)")
        case .rename(let pattern, _):
            String(localized: "Rename to “\(pattern)”")
        case .sortWithAI: String(localized: "Sort with Apple Intelligence")
        case .addTags(let tags):
            String(localized: "Add tags: \(tags.joined(separator: ", "))")
        case .removeTags(let tags):
            String(localized: "Remove tags: \(tags.joined(separator: ", "))")
        case .setTags(let tags):
            String(localized: "Set tags: \(tags.joined(separator: ", "))")
        case .setColorLabel(let label):
            String(localized: "Set label to \(label.title)")
        case .moveToTrash: String(localized: "Move to Trash")
        case .deletePermanently: String(localized: "Delete Permanently")
        case .unarchive: String(localized: "Unarchive")
        case .archive: String(localized: "Archive as ZIP")
        case .runShortcut(let name):
            String(localized: "Run Shortcut “\(name)”")
        case .runShellScript: String(localized: "Run Shell Script")
        case .openFile: String(localized: "Open File")
        case .revealInFinder: String(localized: "Reveal in Finder")
        case .notify(let message):
            String(localized: "Notify “\(message)”")
        }
    }

    var actionTypeName: String {
        switch self {
        case .autoCategorize: String(localized: "Smart Auto-Categorize")
        case .sortIntoSubfolder: String(localized: "Sort into Subfolder")
        case .move: String(localized: "Move")
        case .copy: String(localized: "Copy")
        case .rename: String(localized: "Rename")
        case .sortWithAI: String(localized: "Sort with AI")
        case .addTags: String(localized: "Add Tags")
        case .removeTags: String(localized: "Remove Tags")
        case .setTags: String(localized: "Set Tags")
        case .setColorLabel: String(localized: "Set Color Label")
        case .moveToTrash: String(localized: "Move to Trash")
        case .deletePermanently: String(localized: "Delete Permanently")
        case .unarchive: String(localized: "Unarchive")
        case .archive: String(localized: "Archive")
        case .runShortcut: String(localized: "Run Shortcut")
        case .runShellScript: String(localized: "Run Shell Script")
        case .openFile: String(localized: "Open")
        case .revealInFinder: String(localized: "Reveal in Finder")
        case .notify: String(localized: "Show Notification")
        }
    }
}

// MARK: - Reading a rule at a glance

extension RuleCondition {
    /// One clause of the rule's sentence, built from the same titles its pickers show.
    var summary: String {
        let attribute = attribute.title
        let op = `operator`.title
        switch self.attribute {
        case .kind:
            return String(localized: "\(attribute) \(op) \(kindValue.title)")
        case .dateAdded, .dateCreated, .dateModified, .dateLastOpened:
            if `operator` == .inTheLast || `operator` == .notInTheLast {
                return String(
                    localized: "\(attribute) \(op) \(numberValue.formatted()) \(dateUnit.title)")
            }
            return String(
                localized: "\(attribute) \(op) \(dateValue.formatted(date: .abbreviated, time: .omitted))")
        case .sizeBytes:
            return String(localized: "\(attribute) \(op) \(numberValue.formatted()) \(sizeUnit.title)")
        case .subitemCount, .depth:
            return String(localized: "\(attribute) \(op) \(numberValue.formatted())")
        case .tags where `operator` == .hasAnyTag || `operator` == .hasNoTags, .isDuplicate:
            return String(localized: "\(attribute) \(op)")
        case .name, .fileExtension, .fullName, .sourceDomain, .contents, .tags:
            return String(localized: "\(attribute) \(op) “\(stringValue)”")
        }
    }
}

extension RuleConditionGroup {
    /// The whole condition tree as one line; nested groups read inside parentheses.
    var summary: String {
        let clauses = items.map { item in
            switch item {
            case .condition(let condition): condition.summary
            case .group(let group): "(\(group.summary))"
            }
        }
        guard !clauses.isEmpty else { return String(localized: "Every item") }
        switch matchMode {
        case .all: return clauses.formatted(.list(type: .and))
        case .any: return clauses.formatted(.list(type: .or))
        case .none: return String(localized: "None of: \(clauses.formatted(.list(type: .or)))")
        }
    }

    /// A copy with fresh identities, so a duplicated rule never shares row IDs with its source.
    func reidentified() -> RuleConditionGroup {
        var copy = self
        copy.id = UUID()
        copy.items = items.map { item in
            switch item {
            case .condition(var condition):
                condition.id = UUID()
                return .condition(condition)
            case .group(let group):
                return .group(group.reidentified())
            }
        }
        return copy
    }
}

extension FolderRule {
    /// Starts disabled: two enabled copies would race for the same files.
    func duplicated(name: String) -> FolderRule {
        var copy = self
        copy.id = UUID()
        copy.name = name
        copy.isEnabled = false
        copy.conditionGroup = conditionGroup.reidentified()
        copy.actions = actions.map { action in
            var fresh = action
            fresh.id = UUID()
            return fresh
        }
        return copy
    }
}

// MARK: - Validation

/// What stops a rule from doing what it reads as; the editor marks the row and blocks Save.
enum RuleIssue: Equatable, Sendable {
    case noConditions
    case noActions
    case missingValue
    case invalidRegex
    case negativeNumber
    case missingDestination
    case missingPattern
    case missingShortcut
    case missingScript
    case missingTags
    case permanentDeleteBlocked

    var message: String {
        switch self {
        case .noConditions: String(localized: "Add at least one condition.")
        case .noActions: String(localized: "Add at least one action.")
        case .missingValue: String(localized: "Enter a value.")
        case .invalidRegex: String(localized: "This regular expression isn’t valid.")
        case .negativeNumber: String(localized: "Numbers can’t be negative.")
        case .missingDestination: String(localized: "Choose a destination folder.")
        case .missingPattern: String(localized: "Enter a pattern.")
        case .missingShortcut: String(localized: "Enter a Shortcut name.")
        case .missingScript: String(localized: "Enter a script to run.")
        case .missingTags: String(localized: "Enter at least one tag.")
        case .permanentDeleteBlocked:
            String(localized: "Blocked until Permanent Delete is enabled in Folder Rules settings.")
        }
    }
}

extension RuleCondition {
    /// An empty "contains" matches every file, so only exact comparisons may stay blank.
    var issue: RuleIssue? {
        let isBlank = stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch attribute {
        case .name, .fileExtension, .fullName, .sourceDomain, .contents:
            if `operator` == .matchesRegex {
                if isBlank { return .missingValue }
                return (try? NSRegularExpression(pattern: stringValue)) == nil ? .invalidRegex : nil
            }
            return isBlank && `operator` != .is && `operator` != .isNot ? .missingValue : nil
        case .tags:
            let needsName = `operator` == .hasTag || `operator` == .doesNotHaveTag
            return needsName && isBlank ? .missingValue : nil
        case .sizeBytes, .subitemCount, .depth, .dateAdded, .dateCreated, .dateModified,
            .dateLastOpened:
            return numberValue < 0 ? .negativeNumber : nil
        case .kind, .isDuplicate:
            return nil
        }
    }
}

extension RuleConditionGroup {
    var firstIssue: RuleIssue? {
        for item in items {
            switch item {
            case .condition(let condition):
                if let issue = condition.issue { return issue }
            case .group(let group):
                if let issue = group.firstIssue { return issue }
            }
        }
        return nil
    }
}

extension RuleActionKind {
    func issue(allowPermanentDelete: Bool) -> RuleIssue? {
        func blank(_ text: String) -> Bool {
            text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        switch self {
        case .move(let destination, _), .copy(let destination, _):
            return blank(destination) ? .missingDestination : nil
        case .sortIntoSubfolder(let pattern, _), .rename(let pattern, _):
            return blank(pattern) ? .missingPattern : nil
        case .notify(let message):
            return blank(message) ? .missingValue : nil
        case .runShortcut(let name):
            return blank(name) ? .missingShortcut : nil
        case .runShellScript(let script):
            return blank(script) ? .missingScript : nil
        case .addTags(let tags), .removeTags(let tags):
            return tags.isEmpty ? .missingTags : nil
        case .deletePermanently:
            return allowPermanentDelete ? nil : .permanentDeleteBlocked
        case .autoCategorize, .sortWithAI, .setTags, .setColorLabel, .moveToTrash, .unarchive,
            .archive, .openFile, .revealInFinder:
            return nil
        }
    }
}

extension FolderRule {
    func firstIssue(allowPermanentDelete: Bool) -> RuleIssue? {
        if conditionGroup.items.isEmpty { return .noConditions }
        if let issue = conditionGroup.firstIssue { return issue }
        if actions.isEmpty { return .noActions }
        return actions.lazy.compactMap { $0.kind.issue(allowPermanentDelete: allowPermanentDelete) }
            .first
    }
}
