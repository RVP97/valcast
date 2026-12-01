import Foundation

/// What lands on the pasteboard when copying or pasting a calculator answer by default.
enum CalcCopyFormat: String, CaseIterable, Identifiable, Sendable {
    case formatted
    case unformatted
    case plain
    case expressionAndAnswer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .formatted: return String(localized: "Formatted")
        case .unformatted: return String(localized: "Unformatted")
        case .plain: return String(localized: "Value with units")
        case .expressionAndAnswer: return String(localized: "Question & Answer")
        }
    }

    func apply(
        expression: String, display: String, copyText: String, format: CalcNumberFormat
    ) -> String {
        switch self {
        case .formatted:
            return format.localized(display)
        case .unformatted:
            return format.localized(CalcFormatter.unformattedAnswer(copyText))
        case .plain:
            return format.localized(copyText)
        case .expressionAndAnswer:
            return "\(format.localizedExpression(expression)) = \(format.localized(display))"
        }
    }

    func sample(for format: CalcNumberFormat) -> String {
        switch self {
        case .formatted:
            return format.localized("$1,234.56")
        case .unformatted:
            return format.localized("1234.56")
        case .plain:
            return format.localized("1234.56 USD")
        case .expressionAndAnswer:
            return "\(format.localizedExpression("1000 + 234.56")) = \(format.localized("1,234.56"))"
        }
    }
}
