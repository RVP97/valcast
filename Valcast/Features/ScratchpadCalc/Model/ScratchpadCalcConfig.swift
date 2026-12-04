import Foundation

struct ScratchpadRateTable: Equatable, Sendable {
    let base: String
    let rates: [String: Double]
    let fetchedAt: Date?

    static let empty = ScratchpadRateTable(base: "USD", rates: [:], fetchedAt: nil)

    func rate(for code: String) -> Double? {
        let upper = code.uppercased()
        if upper == "SAT" || upper == "SATS" {
            return rate(for: "BTC").map { $0 * 100_000_000 }
        }
        if let value = rates[upper], value > 0, value.isFinite { return value }
        return upper == base.uppercased() ? 1 : nil
    }

    func convert(_ amount: Double, from: String, to: String) -> Double? {
        let src = from.uppercased()
        let dst = to.uppercased()
        if src == dst { return amount }
        guard let srcRate = rate(for: src), let dstRate = rate(for: dst) else { return nil }
        let result = amount / srcRate * dstRate
        return result.isFinite ? result : nil
    }
}

struct ScratchpadCalcConfig: Equatable, Sendable {
    var defaultCurrency: String
    var baseFontSizePx: Double
    var screenPPI: Double
    var precision: Int
    var groupThousands: Bool
    var rates: ScratchpadRateTable
    var now: Date
    var timeZone: TimeZone
    var calendar: Calendar

    init(
        defaultCurrency: String = "USD",
        baseFontSizePx: Double = 16,
        screenPPI: Double = 96,
        precision: Int = 4,
        groupThousands: Bool = true,
        rates: ScratchpadRateTable = .empty,
        now: Date = Date(),
        timeZone: TimeZone = .current,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) {
        self.defaultCurrency = defaultCurrency.isEmpty ? "USD" : defaultCurrency.uppercased()
        self.baseFontSizePx = max(1, baseFontSizePx)
        self.screenPPI = max(1, screenPPI)
        self.precision = min(max(0, precision), 10)
        self.groupThousands = groupThousands
        self.rates = rates
        self.now = now
        self.timeZone = timeZone
        var cal = calendar
        cal.timeZone = timeZone
        self.calendar = cal
    }

    static let commonCurrencies: [(code: String, label: String)] = [
        ("USD", "USD ($)"),
        ("MXN", "MXN (MX$)"),
        ("EUR", "EUR (€)"),
        ("GBP", "GBP (£)"),
        ("CAD", "CAD (CA$)"),
        ("JPY", "JPY (¥)"),
        ("CHF", "CHF"),
        ("AUD", "AUD (AU$)"),
        ("CNY", "CNY (¥)"),
        ("BRL", "BRL (R$)"),
        ("INR", "INR (₹)"),
        ("KRW", "KRW (₩)")
    ]

    static let commonPPIPresets: [Double] = [72, 96, 144, 192, 326]
}
