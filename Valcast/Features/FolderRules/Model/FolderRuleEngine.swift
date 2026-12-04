import Foundation

/// Immutable metadata snapshot of one filesystem entry, supplied by the effect layer.
struct FolderFileSnapshot: Equatable, Sendable {
    var url: URL
    var relativePath: String
    var name: String
    var fileExtension: String
    var fullName: String
    var parentFolderName: String
    var isDirectory: Bool
    var isPackage: Bool
    var kind: FolderFileKind
    var sizeBytes: Int64
    var dateAdded: Date
    var dateCreated: Date
    var dateModified: Date
    var dateLastOpened: Date?
    var tags: [String]
    var sourceDomains: [String]
    var subitemCount: Int
    var depth: Int
}

struct FolderEvaluationContext {
    var now: Date
    var calendar: Calendar
    /// Lazily reads bounded file text only when a `.contents` condition is evaluated.
    var contentProvider: (URL) -> String?
    /// Lazily computes content-hash duplicate status only when `.isDuplicate` is evaluated.
    var duplicateChecker: (FolderFileSnapshot) -> Bool

    init(
        now: Date = .now,
        calendar: Calendar = .current,
        contentProvider: @escaping (URL) -> String? = { _ in nil },
        duplicateChecker: @escaping (FolderFileSnapshot) -> Bool = { _ in false }
    ) {
        self.now = now
        self.calendar = calendar
        self.contentProvider = contentProvider
        self.duplicateChecker = duplicateChecker
    }
}

struct RuleMatchResult: Equatable, Sendable {
    var matched: Bool
    /// 1-indexed capture groups collected from matched regex conditions in evaluation order.
    var captures: [String]

    static let noMatch = RuleMatchResult(matched: false, captures: [])
}

/// Pure evaluator for nested condition groups and regex capture extraction.
enum FolderRuleEngine {
    static func evaluate(
        group: RuleConditionGroup,
        file: FolderFileSnapshot,
        context: FolderEvaluationContext
    ) -> RuleMatchResult {
        guard !group.items.isEmpty else {
            return RuleMatchResult(matched: group.matchMode != .any, captures: [])
        }

        var collectedCaptures: [String] = []
        switch group.matchMode {
        case .all:
            for item in group.items {
                let result = evaluate(item: item, file: file, context: context)
                guard result.matched else { return .noMatch }
                collectedCaptures.append(contentsOf: result.captures)
            }
            return RuleMatchResult(matched: true, captures: collectedCaptures)

        case .any:
            for item in group.items {
                let result = evaluate(item: item, file: file, context: context)
                if result.matched {
                    return RuleMatchResult(matched: true, captures: result.captures)
                }
            }
            return .noMatch

        case .none:
            for item in group.items {
                let result = evaluate(item: item, file: file, context: context)
                if result.matched { return .noMatch }
            }
            return RuleMatchResult(matched: true, captures: [])
        }
    }

    static func evaluate(
        item: RuleConditionItem,
        file: FolderFileSnapshot,
        context: FolderEvaluationContext
    ) -> RuleMatchResult {
        switch item {
        case .condition(let condition):
            evaluate(condition: condition, file: file, context: context)
        case .group(let group):
            evaluate(group: group, file: file, context: context)
        }
    }

    static func evaluate(
        condition: RuleCondition,
        file: FolderFileSnapshot,
        context: FolderEvaluationContext
    ) -> RuleMatchResult {
        switch condition.attribute {
        case .name:
            return evaluateString(file.name, condition: condition)
        case .fileExtension:
            return evaluateString(file.fileExtension, condition: condition)
        case .fullName:
            return evaluateString(file.fullName, condition: condition)
        case .sourceDomain:
            return evaluateSourceDomains(file.sourceDomains, condition: condition)
        case .contents:
            guard !file.isDirectory || file.isPackage,
                let content = context.contentProvider(file.url)
            else {
                return RuleMatchResult(
                    matched: condition.operator == .doesNotContain, captures: [])
            }
            return evaluateString(content, condition: condition)
        case .kind:
            let matched = file.kind == condition.kindValue
            let result = condition.operator == .isNotKind ? !matched : matched
            return RuleMatchResult(matched: result, captures: [])
        case .dateAdded:
            return RuleMatchResult(
                matched: evaluateDate(file.dateAdded, condition: condition, context: context),
                captures: [])
        case .dateCreated:
            return RuleMatchResult(
                matched: evaluateDate(file.dateCreated, condition: condition, context: context),
                captures: [])
        case .dateModified:
            return RuleMatchResult(
                matched: evaluateDate(file.dateModified, condition: condition, context: context),
                captures: [])
        case .dateLastOpened:
            // Unopened files fall back to dateAdded so newly arrived downloads aren't treated as ancient.
            let opened = file.dateLastOpened ?? file.dateAdded
            return RuleMatchResult(
                matched: evaluateDate(opened, condition: condition, context: context),
                captures: [])
        case .sizeBytes:
            let targetBytes = condition.numberValue * condition.sizeUnit.multiplier
            return RuleMatchResult(
                matched: evaluateNumber(Double(file.sizeBytes), target: targetBytes, op: condition.operator),
                captures: [])
        case .subitemCount:
            guard file.isDirectory else { return .noMatch }
            return RuleMatchResult(
                matched: evaluateNumber(
                    Double(file.subitemCount), target: condition.numberValue, op: condition.operator),
                captures: [])
        case .depth:
            return RuleMatchResult(
                matched: evaluateNumber(
                    Double(file.depth), target: condition.numberValue, op: condition.operator),
                captures: [])
        case .tags:
            return RuleMatchResult(matched: evaluateTags(file.tags, condition: condition), captures: [])
        case .isDuplicate:
            let isDup = context.duplicateChecker(file)
            let matched = condition.operator == .isFalse ? !isDup : isDup
            return RuleMatchResult(matched: matched, captures: [])
        }
    }

    /// Every condition's and group's own verdict, never short-circuited, keyed by item ID.
    static func explain(
        group: RuleConditionGroup,
        file: FolderFileSnapshot,
        context: FolderEvaluationContext
    ) -> [UUID: Bool] {
        var verdicts: [UUID: Bool] = [:]
        explain(group: group, file: file, context: context, into: &verdicts)
        return verdicts
    }

    @discardableResult
    private static func explain(
        group: RuleConditionGroup,
        file: FolderFileSnapshot,
        context: FolderEvaluationContext,
        into verdicts: inout [UUID: Bool]
    ) -> Bool {
        let results = group.items.map { item in
            switch item {
            case .condition(let condition):
                let matched = evaluate(condition: condition, file: file, context: context).matched
                verdicts[condition.id] = matched
                return matched
            case .group(let nested):
                return explain(group: nested, file: file, context: context, into: &verdicts)
            }
        }
        let matched = switch group.matchMode {
        case .all: results.allSatisfy(\.self)
        case .any: results.contains(true)
        case .none: !results.contains(true)
        }
        verdicts[group.id] = matched
        return matched
    }

    /// True if any condition in the group requires reading file contents.
    static func needsFileContents(_ group: RuleConditionGroup) -> Bool {
        group.items.contains { item in
            switch item {
            case .condition(let condition): condition.attribute == .contents
            case .group(let nested): needsFileContents(nested)
            }
        }
    }

    /// True if any condition in the group requires content-hash duplicate detection.

    /// Remaining dwell seconds before `rule` may automatically act on `file`, or nil when ready.
    static func remainingDelay(
        for file: FolderFileSnapshot,
        rule: FolderRule,
        now: Date
    ) -> TimeInterval? {
        guard rule.delaySeconds > 0 else { return nil }
        let reference = max(file.dateAdded, file.dateModified)
        let elapsed = now.timeIntervalSince(reference)
        let remaining = rule.delaySeconds - elapsed
        return remaining > 0 ? remaining : nil
    }

    static func needsDuplicateCheck(_ group: RuleConditionGroup) -> Bool {
        group.items.contains { item in
            switch item {
            case .condition(let condition): condition.attribute == .isDuplicate
            case .group(let nested): needsDuplicateCheck(nested)
            }
        }
    }

    private static func evaluateSourceDomains(
        _ domains: [String], condition: RuleCondition
    ) -> RuleMatchResult {
        switch condition.operator {
        case .isNot, .doesNotContain:
            guard !domains.isEmpty else { return RuleMatchResult(matched: true, captures: []) }
            let anyPositive = domains.contains { domain in
                var inverted = condition
                inverted.operator = condition.operator == .isNot ? .is : .contains
                return evaluateString(domain, condition: inverted).matched
            }
            return RuleMatchResult(matched: !anyPositive, captures: [])
        default:
            for domain in domains {
                let result = evaluateString(domain, condition: condition)
                if result.matched { return result }
            }
            return .noMatch
        }
    }

    private static func evaluateString(
        _ value: String, condition: RuleCondition
    ) -> RuleMatchResult {
        let needle = condition.stringValue
        let options: String.CompareOptions = condition.caseSensitive ? [] : [.caseInsensitive]

        switch condition.operator {
        case .is:
            let matched = value.compare(needle, options: options) == .orderedSame
            return RuleMatchResult(matched: matched, captures: [])
        case .isNot:
            let matched = value.compare(needle, options: options) != .orderedSame
            return RuleMatchResult(matched: matched, captures: [])
        case .contains:
            guard !needle.isEmpty else { return .noMatch }
            let matched = value.range(of: needle, options: options) != nil
            return RuleMatchResult(matched: matched, captures: [])
        case .doesNotContain:
            guard !needle.isEmpty else { return RuleMatchResult(matched: true, captures: []) }
            let matched = value.range(of: needle, options: options) == nil
            return RuleMatchResult(matched: matched, captures: [])
        case .startsWith:
            guard !needle.isEmpty else { return .noMatch }
            let matched = value.range(of: needle, options: options.union(.anchored)) != nil
            return RuleMatchResult(matched: matched, captures: [])
        case .endsWith:
            guard !needle.isEmpty else { return .noMatch }
            let matched = value.range(
                of: needle, options: options.union([.anchored, .backwards])) != nil
            return RuleMatchResult(matched: matched, captures: [])
        case .matchesRegex:
            return evaluateRegex(value, pattern: needle, caseSensitive: condition.caseSensitive)
        default:
            return .noMatch
        }
    }

    private static func evaluateRegex(
        _ value: String, pattern: String, caseSensitive: Bool
    ) -> RuleMatchResult {
        guard !pattern.isEmpty else { return .noMatch }
        let regexOptions: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
        guard let regex = try? NSRegularExpression(pattern: pattern, options: regexOptions) else {
            return .noMatch
        }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = regex.firstMatch(in: value, options: [], range: range) else {
            return .noMatch
        }
        var captures: [String] = []
        if match.numberOfRanges > 1 {
            for index in 1..<match.numberOfRanges {
                let captureRange = match.range(at: index)
                if captureRange.location != NSNotFound,
                    let swiftRange = Range(captureRange, in: value)
                {
                    captures.append(String(value[swiftRange]))
                } else {
                    captures.append("")
                }
            }
        }
        return RuleMatchResult(matched: true, captures: captures)
    }

    private static func evaluateDate(
        _ date: Date, condition: RuleCondition, context: FolderEvaluationContext
    ) -> Bool {
        switch condition.operator {
        case .inTheLast, .notInTheLast:
            let amount = max(0, Int(condition.numberValue.rounded()))
            guard let threshold = subtract(amount, unit: condition.dateUnit, from: context.now, calendar: context.calendar) else {
                return false
            }
            let isWithin = date >= threshold && date <= context.now.addingTimeInterval(60)
            return condition.operator == .inTheLast ? isWithin : !isWithin
        case .isBefore:
            return date < condition.dateValue
        case .isAfter:
            return date > condition.dateValue
        default:
            return false
        }
    }

    private static func subtract(
        _ amount: Int, unit: RelativeDateUnit, from date: Date, calendar: Calendar
    ) -> Date? {
        var components = DateComponents()
        switch unit {
        case .minutes: components.minute = -amount
        case .hours: components.hour = -amount
        case .days: components.day = -amount
        case .weeks: components.day = -(amount * 7)
        case .months: components.month = -amount
        case .years: components.year = -amount
        }
        return calendar.date(byAdding: components, to: date)
    }

    private static func evaluateNumber(_ actual: Double, target: Double, op: ConditionOperator) -> Bool {
        switch op {
        case .equals: abs(actual - target) < 0.0001
        case .greaterThan: actual > target
        case .lessThan: actual < target
        default: false
        }
    }

    private static func evaluateTags(_ tags: [String], condition: RuleCondition) -> Bool {
        let needle = condition.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch condition.operator {
        case .hasTag:
            guard !needle.isEmpty else { return false }
            return tags.contains {
                $0.compare(needle, options: condition.caseSensitive ? [] : [.caseInsensitive]) == .orderedSame
            }
        case .doesNotHaveTag:
            guard !needle.isEmpty else { return true }
            return !tags.contains {
                $0.compare(needle, options: condition.caseSensitive ? [] : [.caseInsensitive]) == .orderedSame
            }
        case .hasAnyTag:
            return !tags.isEmpty
        case .hasNoTags:
            return tags.isEmpty
        default:
            return false
        }
    }
}

/// Identifies in-flight browser downloads and unstable growing files so rules never touch them.
enum DownloadStabilityPolicy {
    static let partialDownloadExtensions: Set<String> = [
        "download", "crdownload", "part", "opdownload", "partial", "filepart"
    ]

    static func isPartialDownload(fullName: String) -> Bool {
        let ext = (fullName as NSString).pathExtension.lowercased()
        return partialDownloadExtensions.contains(ext)
    }

    /// Requires size and modification time to match a prior observation, or age past `minIdleAge`.
    static func isFileStable(
        previousSize: Int64?,
        previousModified: Date?,
        currentSize: Int64,
        currentModified: Date,
        now: Date,
        minIdleAge: TimeInterval = 3.0
    ) -> Bool {
        if let previousSize, let previousModified {
            return previousSize == currentSize && previousModified == currentModified
        }
        return now.timeIntervalSince(currentModified) >= minIdleAge
    }
}
