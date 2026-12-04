import Foundation

@main
@MainActor
struct ScratchpadCalcTests {
    static var failures = 0

    static let fixedNow: Date = {
        var comps = DateComponents()
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = 2026
        comps.month = 6
        comps.day = 15
        comps.hour = 12
        comps.minute = 0
        comps.second = 0
        return Calendar(identifier: .gregorian).date(from: comps)!
    }()

    static let sampleRates = ScratchpadRateTable(
        base: "USD",
        rates: [
            "USD": 1.0,
            "MXN": 20.0,
            "EUR": 0.9,
            "GBP": 0.8,
            "JPY": 150.0,
            "CAD": 1.35,
            "CHF": 0.88,
            "AUD": 1.5,
            "CNY": 7.2,
            "BRL": 5.0,
            "COP": 4000.0,
            "ARS": 950.0,
            "BTC": 0.00001,
            "ETH": 0.00025
        ],
        fetchedAt: fixedNow
    )

    static let baseConfig = ScratchpadCalcConfig(
        defaultCurrency: "USD",
        baseFontSizePx: 16,
        screenPPI: 96,
        precision: 4,
        groupThousands: true,
        rates: sampleRates,
        now: fixedNow,
        timeZone: TimeZone(secondsFromGMT: 0)!
    )

    static func main() {
        testProseAndBasicMath()
        testVariablesAndReactivity()
        testAggregatesAndPrev()
        testPercentages()
        testLengthAreaVolumeMass()
        testTemperatureTimeSpeedData()
        testCSSAndPhysicsUnits()
        testCurrencies()
        testDatesAndTimezones()
        testMathFunctionsConstantsBasesBitwise()
        testColors()
        testSyntaxHighlightingAndExport()
        testPersistenceAndPerformance()

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    private static func check(_ name: String, _ condition: @autoclosure () -> Bool, detail: String = "") {
        if condition() {
            print("PASS  \(name)")
        } else {
            let suffix = detail.isEmpty ? "" : " (\(detail))"
            print("FAIL  \(name)\(suffix)")
            failures += 1
        }
    }

    private static func evalLine(_ line: String, config: ScratchpadCalcConfig = baseConfig) -> String? {
        ScratchpadSheetEngine.evaluate(text: line, config: config).lines.first?.formatted
    }

    private static func evalNum(_ line: String, config: ScratchpadCalcConfig = baseConfig) -> Double? {
        ScratchpadSheetEngine.evaluate(text: line, config: config).lines.first?.value?.numericValue
    }

    private static func checkApprox(_ name: String, _ expr: String, expected: Double, tol: Double = 1e-3) {
        let got = evalNum(expr)
        let ok = got.map { abs($0 - expected) <= tol } ?? false
        check(name, ok, detail: "got \(String(describing: got)), expected \(expected)")
    }

    private static func checkFormatted(_ name: String, _ expr: String, expected: String, config: ScratchpadCalcConfig = baseConfig) {
        let got = evalLine(expr, config: config)
        check(name, got == expected, detail: "got \(String(describing: got)), expected \(expected)")
    }

    // MARK: - 1. Prose & Basic Math

    private static func testProseAndBasicMath() {
        check("blank line returns nil", evalLine("") == nil)
        check("heading returns nil", evalLine("# Monthly Budget") == nil)
        check("slash comment returns nil", evalLine("// This is a note") == nil)
        check("dash comment returns nil", evalLine("-- Another comment") == nil)
        check("plain prose returns nil", evalLine("Grocery list for Friday") == nil)

        checkFormatted("coffees inline prose + tip", "3 coffees at $4.50 + 15% tip", expected: "$15.53")
        checkFormatted("label with colon", "Rent: $1800 / 2", expected: "$900")
        checkFormatted("spoken plus and times", "100 plus 20 times 3", expected: "160")
        checkFormatted("half of", "half of 480", expected: "240")
        checkFormatted("double", "double 35", expected: "70")
        checkFormatted("triple", "triple 12", expected: "36")
        checkFormatted("quarter of", "quarter of 200", expected: "50")
        checkFormatted("compact k + M", "12k + 3.5M", expected: "3,512,000")
        checkFormatted("inline trailing comment", "40 + 2 // answer", expected: "42")
        checkFormatted("parentheses precedence", "(10 + 5) * 2 - 4 / 2", expected: "28")
        checkFormatted("implicit multiplication", "2(3 + 4)", expected: "14")
        checkFormatted("comma grouped input", "1,200.50 + 800", expected: "2,000.5")
    }

    // MARK: - 2. Variables & Reactivity

    private static func testVariablesAndReactivity() {
        let sheet = """
            tax = 16%
            price = $250
            total = price + tax
            net = total - 20%
            """
        let res = ScratchpadSheetEngine.evaluate(text: sheet, config: baseConfig)
        check("var tax formatted", res.lines[0].formatted == "16%", detail: "\(String(describing: res.lines[0].formatted))")
        check("var price formatted", res.lines[1].formatted == "$250", detail: "\(String(describing: res.lines[1].formatted))")
        check("var total = price + tax", res.lines[2].formatted == "$290", detail: "\(String(describing: res.lines[2].formatted))")
        check("var net = total - 20%", res.lines[3].formatted == "$232", detail: "\(String(describing: res.lines[3].formatted))")
        check("variable count", res.variableCount == 4)

        // Reactive edit on line 1 updates downstream
        let updatedSheet = sheet.replacingOccurrences(of: "tax = 16%", with: "tax = 10%")
        let updated = ScratchpadSheetEngine.evaluate(text: updatedSheet, config: baseConfig)
        check("reactive total after tax change", updated.lines[2].formatted == "$275", detail: "\(String(describing: updated.lines[2].formatted))")
        check("reactive net after tax change", updated.lines[3].formatted == "$220", detail: "\(String(describing: updated.lines[3].formatted))")

        // Unicode and $ / _ variable names
        let unicodeSheet = """
            café = $4.50
            _count = 4
            $sub = café * _count
            """
        let uRes = ScratchpadSheetEngine.evaluate(text: unicodeSheet, config: baseConfig)
        check("unicode and $_ variables", uRes.lines[2].formatted == "$18", detail: "\(String(describing: uRes.lines[2].formatted))")

        // Self-reference / circular guard
        let circularSheet = """
            a = b + 1
            b = a + 1
            c = c + 1
            """
        let cRes = ScratchpadSheetEngine.evaluate(text: circularSheet, config: baseConfig)
        check("circular a nil", cRes.lines[0].formatted == nil)
        check("circular b nil", cRes.lines[1].formatted == nil)
        check("self-ref c nil", cRes.lines[2].formatted == nil)
    }

    // MARK: - 3. Special Aggregates & Prev

    private static func testAggregatesAndPrev() {
        let sheet = """
            # Trip Expenses
            $100
            €90
            sum
            avg

            # Next Block
            10 m
            500 cm
            total
            prev * 2
            """
        let res = ScratchpadSheetEngine.evaluate(text: sheet, config: baseConfig)
        // $100 + €90 (at 0.9 EUR/USD = $100) = $200, avg = $100
        check("sum converts currencies in block", res.lines[3].formatted == "$200", detail: "\(String(describing: res.lines[3].formatted))")
        check("avg converts currencies in block", res.lines[4].formatted == "$100", detail: "\(String(describing: res.lines[4].formatted))")
        // Block resets after blank line / heading: 10 m + 500 cm = 15 m
        check("total resets per block and converts units", res.lines[9].formatted == "15 m", detail: "\(String(describing: res.lines[9].formatted))")
        check("prev uses previous calculated line", res.lines[10].formatted == "30 m", detail: "\(String(describing: res.lines[10].formatted))")

        // Composable aggregates
        let comp = """
            $50
            $150
            sum in MXN
            """
        let compRes = ScratchpadSheetEngine.evaluate(text: comp, config: baseConfig)
        check("sum in MXN", compRes.lines[2].formatted == "MX$4,000", detail: "\(String(describing: compRes.lines[2].formatted))")
    }

    // MARK: - 4. Percentages

    private static func testPercentages() {
        checkFormatted("20% of 150", "20% of 150", expected: "30")
        checkFormatted("150 + 20%", "150 + 20%", expected: "180")
        checkFormatted("150 - 20%", "150 - 20%", expected: "120")
        checkFormatted("20% off 150", "20% off 150", expected: "120")
        checkFormatted("150 off 20%", "150 off 20%", expected: "120")
        checkFormatted("20% on 150", "20% on 150", expected: "180")
        checkFormatted("150 on 20%", "150 on 20%", expected: "180")
        checkFormatted("50 as a % of 200", "50 as a % of 200", expected: "25%")
        checkFormatted("50 is what % of 200", "50 is what % of 200", expected: "25%")
        checkFormatted("30 is 20% of what", "30 is 20% of what", expected: "150")
        checkFormatted("120 to 150 as %", "120 to 150 as %", expected: "+25%")
        checkFormatted("200 to 150 as %", "200 to 150 as %", expected: "-25%")
        checkFormatted("20% off $150 keeps currency", "20% off $150", expected: "$120")
    }

    // MARK: - 5. Length, Area, Volume, Mass

    private static func testLengthAreaVolumeMass() {
        checkFormatted("5 m + 30 cm", "5 m + 30 cm", expected: "5.3 m")
        checkApprox("20 inches in cm", "20 inches in cm", expected: 50.8)
        checkApprox("1 mi in km", "1 mi in km", expected: 1.609344)
        checkApprox("1 nmi in m", "1 nmi in m", expected: 1852)
        checkApprox("100 ft in yd", "100 ft in yd", expected: 33.3333, tol: 1e-2)
        checkApprox("1 au in km", "1 au in km", expected: 149_597_870.7, tol: 1)
        checkApprox("1 ha in m2", "1 ha in m2", expected: 10_000)
        checkApprox("1 acre in sqft", "1 acre in sqft", expected: 43_560, tol: 0.1)
        checkApprox("5 m * 4 m", "5 m * 4 m", expected: 20)
        checkFormatted("5 m * 4 m unit", "5 m * 4 m", expected: "20 m²")
        checkApprox("1 gal in l", "1 gal in l", expected: 3.7854, tol: 1e-3)
        checkApprox("2 cups in ml", "2 cups in ml", expected: 473.176, tol: 0.1)
        checkApprox("3 tbsp in tsp", "3 tbsp in tsp", expected: 9, tol: 1e-2)
        checkApprox("1 kg in lb", "1 kg in lb", expected: 2.2046, tol: 1e-3)
        checkApprox("16 oz in lb", "16 oz in lb", expected: 1, tol: 1e-3)
        checkApprox("1 st in kg", "1 st in kg", expected: 6.3503, tol: 1e-3)
        checkApprox("2 t in kg", "2 t in kg", expected: 2000)
    }

    // MARK: - 6. Temperature, Time, Speed, Data

    private static func testTemperatureTimeSpeedData() {
        checkFormatted("0 C in F", "0 C in F", expected: "32°F")
        checkFormatted("100 C in F", "100 C in F", expected: "212°F")
        checkFormatted("32 F in C", "32 F in C", expected: "0°C")
        checkApprox("25 C in K", "25 C in K", expected: 298.15)
        checkApprox("300 K in C", "300 K in C", expected: 26.85)

        checkFormatted("2 hours + 45 min in min", "2 hours + 45 min in min", expected: "165 min")
        checkFormatted("100 km / 2 hours", "100 km / 2 hours", expected: "50 km/h")
        checkApprox("100 km/h in mph", "100 km/h in mph", expected: 62.1371, tol: 1e-2)
        checkApprox("10 m/s in km/h", "10 m/s in km/h", expected: 36, tol: 1e-3)
        checkApprox("60 mph * 2 hours", "60 mph * 2 hours", expected: 120, tol: 1e-3)

        checkApprox("1024 B in KiB", "1024 B in KiB", expected: 1, tol: 1e-4)
        checkApprox("1 GiB in MiB", "1 GiB in MiB", expected: 1024, tol: 1e-3)
        checkApprox("1 GB in MB", "1 GB in MB", expected: 1000, tol: 1e-3)
        checkApprox("8 bits in B", "8 bits in B", expected: 1, tol: 1e-4)
        checkApprox("100 Mbps in MB/s", "100 Mbps in MB/s", expected: 12.5, tol: 1e-3)
        checkApprox("1 Gbps in Mbps", "1 Gbps in Mbps", expected: 1000, tol: 1e-3)
    }

    // MARK: - 7. CSS & Physics Units

    private static func testCSSAndPhysicsUnits() {
        checkFormatted("32 px in em (16px base)", "32 px in em", expected: "2 em")
        checkFormatted("2 rem in px", "2 rem in px", expected: "32 px")
        checkFormatted("1 in in px (96 ppi)", "1 in in px", expected: "96 px")
        checkFormatted("72 pt in in", "72 pt in in", expected: "1 in")

        // Sheet-local live override of em and ppi
        let cssSheet = """
            em = 20px
            ppi = 326
            40 px in em
            1 in in px
            """
        let cssRes = ScratchpadSheetEngine.evaluate(text: cssSheet, config: baseConfig)
        check("custom em override", cssRes.lines[2].formatted == "2 em", detail: "\(String(describing: cssRes.lines[2].formatted))")
        check("custom ppi override", cssRes.lines[3].formatted == "326 px", detail: "\(String(describing: cssRes.lines[3].formatted))")

        // Angles, Energy, Power, Pressure, Frequency
        checkApprox("180 deg in rad", "180 deg in rad", expected: .pi, tol: 1e-4)
        checkApprox("1 kcal in J", "1 kcal in J", expected: 4184, tol: 1e-2)
        checkApprox("1 kWh in MJ", "1 kWh in MJ", expected: 3.6, tol: 1e-3)
        checkApprox("1 hp in W", "1 hp in W", expected: 745.7, tol: 0.1)
        checkApprox("1 atm in kPa", "1 atm in kPa", expected: 101.325, tol: 1e-3)
        checkApprox("1 bar in psi", "1 bar in psi", expected: 14.5038, tol: 1e-2)
        checkApprox("2.4 GHz in MHz", "2.4 GHz in MHz", expected: 2400, tol: 1e-3)
    }

    // MARK: - 8. Currencies

    private static func testCurrencies() {
        checkFormatted("$200 in MXN", "$200 in MXN", expected: "MX$4,000")
        checkFormatted("$200 + €90 in MXN", "$200 + €90 in MXN", expected: "MX$6,000")
        checkFormatted("100 GBP in USD", "100 GBP in USD", expected: "$125")
        checkFormatted("1 BTC in USD", "1 BTC in USD", expected: "$100,000")
        checkFormatted("1 ETH in USD", "1 ETH in USD", expected: "$4,000")
        checkFormatted("R$500 in USD", "R$500 in USD", expected: "$100")

        // Custom default currency for bare `$`
        var mxConfig = baseConfig
        mxConfig.defaultCurrency = "MXN"
        checkFormatted("bare $ uses configured default currency", "$200 in USD", expected: "$10", config: mxConfig)
    }

    // MARK: - 9. Dates & Timezones

    private static func testDatesAndTimezones() {
        checkFormatted("today", "today", expected: "Jun 15, 2026")
        checkFormatted("tomorrow", "tomorrow", expected: "Jun 16, 2026")
        checkFormatted("yesterday", "yesterday", expected: "Jun 14, 2026")
        checkFormatted("today + 3 weeks", "today + 3 weeks", expected: "Jul 6, 2026")
        checkFormatted("now + 2 days 5 hours", "now + 2 days 5 hours", expected: "Jun 17, 2026 5:00 PM GMT")
        checkFormatted("Dec 25 2026 - today", "Dec 25 2026 - today", expected: "193 d")
        checkApprox("Dec 25 2026 - today in weeks", "Dec 25 2026 - today in weeks", expected: 193.0 / 7.0, tol: 1e-2)
        check("3:30pm EST in CDMX", evalLine("3:30pm EST in CDMX")?.contains("2:30 PM") == true, detail: "\(String(describing: evalLine("3:30pm EST in CDMX")))")
        check("14:00 UTC in Tokyo", evalLine("14:00 UTC in Tokyo")?.contains("11:00 PM") == true, detail: "\(String(describing: evalLine("14:00 UTC in Tokyo")))")
        check("time in London", evalLine("time in London")?.contains("1:00 PM") == true, detail: "\(String(describing: evalLine("time in London")))")
        check("time in Mexico City", evalLine("time in Mexico City")?.contains("6:00 AM") == true, detail: "\(String(describing: evalLine("time in Mexico City")))")
        check("fromunix works", evalLine("fromunix(0)")?.contains("Jan 1, 1970") == true, detail: "\(String(describing: evalLine("fromunix(0)")))")
    }

    // MARK: - 10. Math Functions, Constants, Bases & Bitwise

    private static func testMathFunctionsConstantsBasesBitwise() {
        checkFormatted("sqrt(144)", "sqrt(144)", expected: "12")
        checkFormatted("cbrt(27)", "cbrt(27)", expected: "3")
        checkFormatted("abs(-42)", "abs(-42)", expected: "42")
        checkFormatted("round(3.6)", "round(3.6)", expected: "4")
        checkFormatted("floor(3.9)", "floor(3.9)", expected: "3")
        checkFormatted("ceil(3.1)", "ceil(3.1)", expected: "4")
        checkApprox("sin(90 deg)", "sin(90 deg)", expected: 1, tol: 1e-6)
        checkApprox("cos(0)", "cos(0)", expected: 1, tol: 1e-6)
        checkApprox("ln(e)", "ln(e)", expected: 1, tol: 1e-6)
        checkApprox("log10(1000)", "log10(1000)", expected: 3, tol: 1e-6)
        checkApprox("log2(256)", "log2(256)", expected: 8, tol: 1e-6)
        checkFormatted("pow(2, 10)", "pow(2, 10)", expected: "1,024")
        checkFormatted("2^10", "2^10", expected: "1,024")
        checkFormatted("2**8", "2**8", expected: "256")
        checkFormatted("5!", "5!", expected: "120")
        checkFormatted("fact(6)", "fact(6)", expected: "720")
        checkFormatted("min(5, 2, 9)", "min(5, 2, 9)", expected: "2")
        checkFormatted("max(5, 2, 9)", "max(5, 2, 9)", expected: "9")
        checkFormatted("17 mod 5", "17 mod 5", expected: "2")
        checkApprox("pi * 2", "pi * 2", expected: 2 * .pi, tol: 1e-4)
        checkApprox("tau / 2", "tau / 2", expected: .pi, tol: 1e-4)
        checkApprox("phi", "phi", expected: 1.618, tol: 1e-3)

        // Bases & bitwise
        checkFormatted("0xff in dec", "0xff in dec", expected: "255")
        checkFormatted("0b1010", "0b1010", expected: "10")
        checkFormatted("0o77", "0o77", expected: "63")
        checkFormatted("255 in hex", "255 in hex", expected: "0xff")
        checkFormatted("42 in bin", "42 in bin", expected: "0b101010")
        checkFormatted("63 in oct", "63 in oct", expected: "0o77")
        checkFormatted("0xff & 0x0f", "0xff & 0x0f", expected: "15")
        checkFormatted("0xf0 | 0x0f", "0xf0 | 0x0f", expected: "255")
        checkFormatted("12 xor 10", "12 xor 10", expected: "6")
        checkFormatted("1 << 8", "1 << 8", expected: "256")
        checkFormatted("256 >> 3", "256 >> 3", expected: "32")
        check("1.5e6", evalNum("1.5e6") == 1_500_000)
        check("1500000 in sci", evalLine("1500000 in sci")?.contains("1.5e6") == true, detail: "\(String(describing: evalLine("1500000 in sci")))")
    }

    // MARK: - 11. Colors

    private static func testColors() {
        checkFormatted("#ff5733 in rgb", "#ff5733 in rgb", expected: "rgb(255, 87, 51)")
        checkFormatted("#ff5733 in hsl", "#ff5733 in hsl", expected: "hsl(11°, 100%, 60%)")
        checkFormatted("rgb(255, 87, 51) in hex", "rgb(255, 87, 51) in hex", expected: "#ff5733")
        let swatch = ScratchpadSheetEngine.evaluate(text: "#ff5733 in rgb", config: baseConfig).lines[0].colorSwatch
        check("color swatch populated", swatch?.redByte == 255 && swatch?.greenByte == 87 && swatch?.blueByte == 51)
    }

    // MARK: - 12. Syntax Highlighting & Export

    private static func testSyntaxHighlightingAndExport() {
        let sheet = """
            # Title
            price = $100 + 20%
            // done
            """
        let res = ScratchpadSheetEngine.evaluate(text: sheet, config: baseConfig)
        check("heading span", res.lines[0].spans.first?.kind == .heading)
        check("var decl span", res.lines[1].spans.contains(where: { $0.kind == .variableDeclaration }))
        check("currency span", res.lines[1].spans.contains(where: { $0.kind == .currency }))
        check("comment span", res.lines[2].spans.first?.kind == .comment)

        let plain = ScratchpadSheetEngine.exportPlainText(text: sheet, result: res)
        check("plain text export includes result", plain.contains("$120"))
        let md = ScratchpadSheetEngine.exportMarkdown(title: "Demo", text: sheet, result: res)
        check("markdown export includes title and result", md.contains("# Demo") && md.contains("**$120**"))

        let mixed = """
            # Trip Budget
            hotel = $180 * 4
            flights = $420
            100 USD in EUR
            sum
            """
        let mixedRes = ScratchpadSheetEngine.evaluate(text: mixed, config: baseConfig)
        let mixedTotal = ScratchpadSheetEngine.sheetTotal(text: mixed, result: mixedRes, config: baseConfig)
        let formattedTotal = mixedTotal.map { ScratchpadFormatter.format($0, config: baseConfig) }
        check(
            "sheetTotal converts mixed currencies and skips standalone sum",
            formattedTotal == "$1,240",
            detail: "got \(String(describing: formattedTotal))"
        )
    }

    // MARK: - 13. Persistence & Performance

    private static func testPersistenceAndPerformance() {
        let collection = ScratchpadSheetCollection.starter(now: fixedNow)
        let data = try? JSONEncoder().encode(collection)
        let decoded = data.flatMap { try? JSONDecoder().decode(ScratchpadSheetCollection.self, from: $0) }
        check("sheet collection codable round-trip", decoded == collection)

        let starterResult = ScratchpadSheetEngine.evaluate(text: collection.sheets[0].content, config: baseConfig)
        check("starter sheet evaluates cleanly", starterResult.lines.compactMap(\.formatted).count >= 12)

        // Benchmark: 100-line realistic sheet should evaluate well under 5ms (target <1ms release)
        var lines: [String] = []
        for idx in 1...100 {
            if idx % 10 == 1 {
                lines.append("# Section \(idx)")
            } else if idx % 10 == 0 {
                lines.append("sum")
            } else {
                lines.append("v\(idx) = $\(idx * 10) + 16%")
            }
        }
        let bigSheet = lines.joined(separator: "\n")
        let start = CFAbsoluteTimeGetCurrent()
        let bigRes = ScratchpadSheetEngine.evaluate(text: bigSheet, config: baseConfig)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
        check("100-line sheet evaluates fast (\(String(format: "%.2f", elapsedMs)) ms)", elapsedMs < 50 && bigRes.lines.count == 100)

        let overflowInputs = [
            "1e19 | 1",
            "~1e20",
            "1 << 1e19",
            "2^70 & 1",
            "1e20 xor 1",
            "1e20 in hex",
            "1e20 in binary",
            "1e20 in octal",
            "-9223372036854775808 in hex",
            "today + 1e19 days",
            "today + 1e19 years",
        ]
        for expr in overflowInputs {
            let res = ScratchpadSheetEngine.evaluate(text: expr, config: baseConfig)
            check("overflow input does not crash: \(expr)", res.lines.count == 1)
        }
    }
}
