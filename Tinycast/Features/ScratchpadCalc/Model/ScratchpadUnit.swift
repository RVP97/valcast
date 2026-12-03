import Foundation

enum ScratchpadUnitCategory: String, Hashable, Sendable {
    case length
    case area
    case volume
    case mass
    case temperature
    case time
    case speed
    case data
    case dataRate
    case css
    case angle
    case energy
    case power
    case pressure
    case frequency
    case currency
}

struct ScratchpadUnit: Hashable, Sendable {
    let id: String
    let symbol: String
    let category: ScratchpadUnitCategory
    /// Factor to the category's canonical base unit (ignored for temperature, currency, and CSS).
    let toBase: Double
    /// Currency ISO code when `category == .currency`.
    let currencyCode: String?
    /// Prefix symbol for money (`$`, `€`, `£`, `¥`, etc.) when formatting.
    let prefixSymbol: String?

    init(
        id: String,
        symbol: String,
        category: ScratchpadUnitCategory,
        toBase: Double = 1,
        currencyCode: String? = nil,
        prefixSymbol: String? = nil
    ) {
        self.id = id
        self.symbol = symbol
        self.category = category
        self.toBase = toBase
        self.currencyCode = currencyCode
        self.prefixSymbol = prefixSymbol
    }

    var isCurrency: Bool { category == .currency }
    var isTemperature: Bool { category == .temperature }
    var isCSS: Bool { category == .css }
}

struct ScratchpadCSSContext: Equatable, Sendable {
    var baseFontSizePx: Double
    var screenPPI: Double
}

enum ScratchpadUnitCatalog {
    static let allUnits: [ScratchpadUnit] =
        lengthUnits + areaUnits + volumeUnits + massUnits + temperatureUnits + timeUnits
        + speedUnits + dataUnits + dataRateUnits + cssUnits + angleUnits + energyUnits
        + powerUnits + pressureUnits + frequencyUnits + currencyUnits

    // MARK: - Length (base: meter)
    static let lengthUnits: [ScratchpadUnit] = [
        .init(id: "um", symbol: "µm", category: .length, toBase: 1e-6),
        .init(id: "mm", symbol: "mm", category: .length, toBase: 0.001),
        .init(id: "cm", symbol: "cm", category: .length, toBase: 0.01),
        .init(id: "dm", symbol: "dm", category: .length, toBase: 0.1),
        .init(id: "m", symbol: "m", category: .length, toBase: 1),
        .init(id: "km", symbol: "km", category: .length, toBase: 1_000),
        .init(id: "in", symbol: "in", category: .length, toBase: 0.0254),
        .init(id: "ft", symbol: "ft", category: .length, toBase: 0.3048),
        .init(id: "yd", symbol: "yd", category: .length, toBase: 0.9144),
        .init(id: "mi", symbol: "mi", category: .length, toBase: 1_609.344),
        .init(id: "nmi", symbol: "nmi", category: .length, toBase: 1_852),
        .init(id: "au", symbol: "AU", category: .length, toBase: 149_597_870_700),
        .init(id: "ly", symbol: "ly", category: .length, toBase: 9_460_730_472_580_800)
    ]

    // MARK: - Area (base: square meter)
    static let areaUnits: [ScratchpadUnit] = [
        .init(id: "mm2", symbol: "mm²", category: .area, toBase: 1e-6),
        .init(id: "cm2", symbol: "cm²", category: .area, toBase: 1e-4),
        .init(id: "m2", symbol: "m²", category: .area, toBase: 1),
        .init(id: "km2", symbol: "km²", category: .area, toBase: 1_000_000),
        .init(id: "ha", symbol: "ha", category: .area, toBase: 10_000),
        .init(id: "acre", symbol: "acre", category: .area, toBase: 4_046.8564224),
        .init(id: "sqin", symbol: "in²", category: .area, toBase: 0.00064516),
        .init(id: "sqft", symbol: "ft²", category: .area, toBase: 0.09290304),
        .init(id: "sqyd", symbol: "yd²", category: .area, toBase: 0.83612736),
        .init(id: "sqmi", symbol: "mi²", category: .area, toBase: 2_589_988.110336)
    ]

    // MARK: - Volume (base: liter)
    static let volumeUnits: [ScratchpadUnit] = [
        .init(id: "ml", symbol: "mL", category: .volume, toBase: 0.001),
        .init(id: "cl", symbol: "cL", category: .volume, toBase: 0.01),
        .init(id: "dl", symbol: "dL", category: .volume, toBase: 0.1),
        .init(id: "l", symbol: "L", category: .volume, toBase: 1),
        .init(id: "m3", symbol: "m³", category: .volume, toBase: 1_000),
        .init(id: "tsp", symbol: "tsp", category: .volume, toBase: 0.00492892159375),
        .init(id: "tbsp", symbol: "tbsp", category: .volume, toBase: 0.01478676478125),
        .init(id: "floz", symbol: "fl oz", category: .volume, toBase: 0.0295735295625),
        .init(id: "cup", symbol: "cup", category: .volume, toBase: 0.2365882365),
        .init(id: "pt_vol", symbol: "pt", category: .volume, toBase: 0.473176473),
        .init(id: "qt", symbol: "qt", category: .volume, toBase: 0.946352946),
        .init(id: "gal", symbol: "gal", category: .volume, toBase: 3.785411784),
        .init(id: "cuft", symbol: "ft³", category: .volume, toBase: 28.316846592),
        .init(id: "cuin", symbol: "in³", category: .volume, toBase: 0.016387064)
    ]

    // MARK: - Mass (base: kilogram)
    static let massUnits: [ScratchpadUnit] = [
        .init(id: "ug", symbol: "µg", category: .mass, toBase: 1e-9),
        .init(id: "mg", symbol: "mg", category: .mass, toBase: 1e-6),
        .init(id: "g", symbol: "g", category: .mass, toBase: 0.001),
        .init(id: "kg", symbol: "kg", category: .mass, toBase: 1),
        .init(id: "t", symbol: "t", category: .mass, toBase: 1_000),
        .init(id: "oz", symbol: "oz", category: .mass, toBase: 0.028349523125),
        .init(id: "lb", symbol: "lb", category: .mass, toBase: 0.45359237),
        .init(id: "st", symbol: "st", category: .mass, toBase: 6.35029318),
        .init(id: "ton", symbol: "ton", category: .mass, toBase: 907.18474)
    ]

    // MARK: - Temperature
    static let temperatureUnits: [ScratchpadUnit] = [
        .init(id: "celsius", symbol: "°C", category: .temperature, toBase: 1),
        .init(id: "fahrenheit", symbol: "°F", category: .temperature, toBase: 1),
        .init(id: "kelvin", symbol: "K", category: .temperature, toBase: 1)
    ]

    // MARK: - Time (base: second)
    static let timeUnits: [ScratchpadUnit] = [
        .init(id: "ns", symbol: "ns", category: .time, toBase: 1e-9),
        .init(id: "us", symbol: "µs", category: .time, toBase: 1e-6),
        .init(id: "ms", symbol: "ms", category: .time, toBase: 0.001),
        .init(id: "s", symbol: "s", category: .time, toBase: 1),
        .init(id: "min", symbol: "min", category: .time, toBase: 60),
        .init(id: "h", symbol: "h", category: .time, toBase: 3_600),
        .init(id: "d", symbol: "d", category: .time, toBase: 86_400),
        .init(id: "wk", symbol: "wk", category: .time, toBase: 604_800),
        .init(id: "mo", symbol: "mo", category: .time, toBase: 365.0 * 86_400.0 / 12.0),
        .init(id: "yr", symbol: "yr", category: .time, toBase: 365.0 * 86_400.0)
    ]

    // MARK: - Speed (base: m/s)
    static let speedUnits: [ScratchpadUnit] = [
        .init(id: "m/s", symbol: "m/s", category: .speed, toBase: 1),
        .init(id: "km/h", symbol: "km/h", category: .speed, toBase: 1_000.0 / 3_600.0),
        .init(id: "mph", symbol: "mph", category: .speed, toBase: 1_609.344 / 3_600.0),
        .init(id: "ft/s", symbol: "ft/s", category: .speed, toBase: 0.3048),
        .init(id: "kn", symbol: "kn", category: .speed, toBase: 1_852.0 / 3_600.0)
    ]

    // MARK: - Data (base: byte)
    static let dataUnits: [ScratchpadUnit] = [
        .init(id: "bit", symbol: "b", category: .data, toBase: 0.125),
        .init(id: "byte", symbol: "B", category: .data, toBase: 1),
        .init(id: "Kb", symbol: "Kb", category: .data, toBase: 125),
        .init(id: "Mb", symbol: "Mb", category: .data, toBase: 125_000),
        .init(id: "Gb", symbol: "Gb", category: .data, toBase: 125_000_000),
        .init(id: "Tb", symbol: "Tb", category: .data, toBase: 125_000_000_000),
        .init(id: "KB", symbol: "KB", category: .data, toBase: 1_000),
        .init(id: "MB", symbol: "MB", category: .data, toBase: 1_000_000),
        .init(id: "GB", symbol: "GB", category: .data, toBase: 1_000_000_000),
        .init(id: "TB", symbol: "TB", category: .data, toBase: 1_000_000_000_000),
        .init(id: "PB", symbol: "PB", category: .data, toBase: 1_000_000_000_000_000),
        .init(id: "KiB", symbol: "KiB", category: .data, toBase: 1_024),
        .init(id: "MiB", symbol: "MiB", category: .data, toBase: 1_048_576),
        .init(id: "GiB", symbol: "GiB", category: .data, toBase: 1_073_741_824),
        .init(id: "TiB", symbol: "TiB", category: .data, toBase: 1_099_511_627_776),
        .init(id: "PiB", symbol: "PiB", category: .data, toBase: 1_125_899_906_842_624)
    ]

    // MARK: - Data Rate (base: bytes/sec)
    static let dataRateUnits: [ScratchpadUnit] = [
        .init(id: "bps", symbol: "bps", category: .dataRate, toBase: 0.125),
        .init(id: "Kbps", symbol: "Kbps", category: .dataRate, toBase: 125),
        .init(id: "Mbps", symbol: "Mbps", category: .dataRate, toBase: 125_000),
        .init(id: "Gbps", symbol: "Gbps", category: .dataRate, toBase: 125_000_000),
        .init(id: "Tbps", symbol: "Tbps", category: .dataRate, toBase: 125_000_000_000),
        .init(id: "B/s", symbol: "B/s", category: .dataRate, toBase: 1),
        .init(id: "KB/s", symbol: "KB/s", category: .dataRate, toBase: 1_000),
        .init(id: "MB/s", symbol: "MB/s", category: .dataRate, toBase: 1_000_000),
        .init(id: "GB/s", symbol: "GB/s", category: .dataRate, toBase: 1_000_000_000)
    ]

    // MARK: - CSS / Typography (interoperable with length via PPI)
    static let cssUnits: [ScratchpadUnit] = [
        .init(id: "px", symbol: "px", category: .css, toBase: 1),
        .init(id: "pt", symbol: "pt", category: .css, toBase: 1),
        .init(id: "em", symbol: "em", category: .css, toBase: 1),
        .init(id: "rem", symbol: "rem", category: .css, toBase: 1),
        .init(id: "pc", symbol: "pc", category: .css, toBase: 1)
    ]

    // MARK: - Angles (base: radian)
    static let angleUnits: [ScratchpadUnit] = [
        .init(id: "deg", symbol: "°", category: .angle, toBase: .pi / 180.0),
        .init(id: "rad", symbol: "rad", category: .angle, toBase: 1),
        .init(id: "grad", symbol: "grad", category: .angle, toBase: .pi / 200.0),
        .init(id: "turn", symbol: "turn", category: .angle, toBase: 2 * .pi)
    ]

    // MARK: - Energy (base: joule)
    static let energyUnits: [ScratchpadUnit] = [
        .init(id: "J", symbol: "J", category: .energy, toBase: 1),
        .init(id: "kJ", symbol: "kJ", category: .energy, toBase: 1_000),
        .init(id: "MJ", symbol: "MJ", category: .energy, toBase: 1_000_000),
        .init(id: "cal", symbol: "cal", category: .energy, toBase: 4.184),
        .init(id: "kcal", symbol: "kcal", category: .energy, toBase: 4_184),
        .init(id: "Wh", symbol: "Wh", category: .energy, toBase: 3_600),
        .init(id: "kWh", symbol: "kWh", category: .energy, toBase: 3_600_000),
        .init(id: "MWh", symbol: "MWh", category: .energy, toBase: 3_600_000_000),
        .init(id: "BTU", symbol: "BTU", category: .energy, toBase: 1_055.05585262),
        .init(id: "eV", symbol: "eV", category: .energy, toBase: 1.602176634e-19)
    ]

    // MARK: - Power (base: watt)
    static let powerUnits: [ScratchpadUnit] = [
        .init(id: "mW", symbol: "mW", category: .power, toBase: 0.001),
        .init(id: "W", symbol: "W", category: .power, toBase: 1),
        .init(id: "kW", symbol: "kW", category: .power, toBase: 1_000),
        .init(id: "MW", symbol: "MW", category: .power, toBase: 1_000_000),
        .init(id: "GW", symbol: "GW", category: .power, toBase: 1_000_000_000),
        .init(id: "hp", symbol: "hp", category: .power, toBase: 745.6998715822702)
    ]

    // MARK: - Pressure (base: pascal)
    static let pressureUnits: [ScratchpadUnit] = [
        .init(id: "Pa", symbol: "Pa", category: .pressure, toBase: 1),
        .init(id: "hPa", symbol: "hPa", category: .pressure, toBase: 100),
        .init(id: "kPa", symbol: "kPa", category: .pressure, toBase: 1_000),
        .init(id: "MPa", symbol: "MPa", category: .pressure, toBase: 1_000_000),
        .init(id: "mbar", symbol: "mbar", category: .pressure, toBase: 100),
        .init(id: "bar", symbol: "bar", category: .pressure, toBase: 100_000),
        .init(id: "psi", symbol: "psi", category: .pressure, toBase: 6_894.757293168),
        .init(id: "atm", symbol: "atm", category: .pressure, toBase: 101_325),
        .init(id: "mmHg", symbol: "mmHg", category: .pressure, toBase: 133.322387415)
    ]

    // MARK: - Frequency (base: hertz)
    static let frequencyUnits: [ScratchpadUnit] = [
        .init(id: "Hz", symbol: "Hz", category: .frequency, toBase: 1),
        .init(id: "kHz", symbol: "kHz", category: .frequency, toBase: 1_000),
        .init(id: "MHz", symbol: "MHz", category: .frequency, toBase: 1_000_000),
        .init(id: "GHz", symbol: "GHz", category: .frequency, toBase: 1_000_000_000),
        .init(id: "THz", symbol: "THz", category: .frequency, toBase: 1_000_000_000_000),
        .init(id: "rpm", symbol: "rpm", category: .frequency, toBase: 1.0 / 60.0)
    ]

    // MARK: - Currencies
    static let currencyUnits: [ScratchpadUnit] = [
        currency("USD", prefix: "$"),
        currency("MXN", prefix: "MX$"),
        currency("EUR", prefix: "€"),
        currency("GBP", prefix: "£"),
        currency("JPY", prefix: "¥"),
        currency("CAD", prefix: "CA$"),
        currency("CHF", prefix: nil),
        currency("AUD", prefix: "AU$"),
        currency("NZD", prefix: "NZ$"),
        currency("CNY", prefix: "¥"),
        currency("HKD", prefix: "HK$"),
        currency("SGD", prefix: "S$"),
        currency("KRW", prefix: "₩"),
        currency("INR", prefix: "₹"),
        currency("BRL", prefix: "R$"),
        currency("COP", prefix: nil),
        currency("ARS", prefix: nil),
        currency("CLP", prefix: nil),
        currency("PEN", prefix: nil),
        currency("UYU", prefix: nil),
        currency("SEK", prefix: nil),
        currency("NOK", prefix: nil),
        currency("DKK", prefix: nil),
        currency("PLN", prefix: nil),
        currency("CZK", prefix: nil),
        currency("HUF", prefix: nil),
        currency("TRY", prefix: "₺"),
        currency("RUB", prefix: "₽"),
        currency("ZAR", prefix: nil),
        currency("ILS", prefix: "₪"),
        currency("AED", prefix: nil),
        currency("SAR", prefix: nil),
        currency("THB", prefix: "฿"),
        currency("TWD", prefix: "NT$"),
        currency("VND", prefix: "₫"),
        currency("PHP", prefix: "₱"),
        currency("IDR", prefix: nil),
        currency("MYR", prefix: nil),
        currency("UAH", prefix: "₴"),
        currency("BTC", prefix: "₿"),
        currency("ETH", prefix: nil),
        currency("SOL", prefix: nil),
        currency("USDC", prefix: nil),
        currency("USDT", prefix: nil),
        currency("LTC", prefix: nil),
        currency("DOGE", prefix: nil),
        currency("XRP", prefix: nil),
        currency("ADA", prefix: nil),
        currency("BNB", prefix: nil),
        currency("DOT", prefix: nil),
        currency("SAT", prefix: nil)
    ]

    static func currency(_ code: String, prefix: String? = nil) -> ScratchpadUnit {
        let upper = code.uppercased()
        return ScratchpadUnit(
            id: "cur:\(upper)", symbol: upper, category: .currency, toBase: 1,
            currencyCode: upper, prefixSymbol: prefix)
    }

    static let byID: [String: ScratchpadUnit] = Dictionary(
        uniqueKeysWithValues: allUnits.map { ($0.id, $0) })

    private static let exactAliases: [String: String] = [
        // Case-sensitive distinctions first
        "b": "bit", "B": "byte",
        "Kb": "Kb", "Mb": "Mb", "Gb": "Gb", "Tb": "Tb",
        "KB": "KB", "kB": "KB", "MB": "MB", "GB": "GB", "TB": "TB", "PB": "PB",
        "KiB": "KiB", "MiB": "MiB", "GiB": "GiB", "TiB": "TiB", "PiB": "PiB",
        "bps": "bps", "Kbps": "Kbps", "Mbps": "Mbps", "Gbps": "Gbps", "Tbps": "Tbps",
        "B/s": "B/s", "KB/s": "KB/s", "kB/s": "KB/s", "MB/s": "MB/s", "GB/s": "GB/s",
        "m": "m", "mW": "mW", "MW": "MW", "W": "W", "kW": "kW", "GW": "GW",
        "J": "J", "kJ": "kJ", "MJ": "MJ", "Cal": "kcal", "cal": "cal", "kcal": "kcal",
        "Wh": "Wh", "kWh": "kWh", "MWh": "MWh",
        "Pa": "Pa", "hPa": "hPa", "kPa": "kPa", "MPa": "MPa",
        "Hz": "Hz", "kHz": "kHz", "MHz": "MHz", "GHz": "GHz", "THz": "THz",
        "C": "celsius", "°C": "celsius", "F": "fahrenheit", "°F": "fahrenheit", "K": "kelvin",
        "L": "l", "mL": "ml", "cL": "cl", "dL": "dl",
        "t": "t"
    ]

    private static let lowerAliases: [String: String] = [
        // Length
        "um": "um", "µm": "um", "micrometer": "um", "micrometers": "um", "micron": "um", "microns": "um",
        "mm": "mm", "millimeter": "mm", "millimeters": "mm", "millimetre": "mm", "millimetres": "mm",
        "cm": "cm", "centimeter": "cm", "centimeters": "cm", "centimetre": "cm", "centimetres": "cm",
        "dm": "dm", "decimeter": "dm", "decimeters": "dm",
        "m": "m", "meter": "m", "meters": "m", "metre": "m", "metres": "m",
        "km": "km", "kilometer": "km", "kilometers": "km", "kilometre": "km", "kilometres": "km",
        "inch": "in", "inches": "in", "in": "in",
        "ft": "ft", "foot": "ft", "feet": "ft",
        "yd": "yd", "yard": "yd", "yards": "yd",
        "mi": "mi", "mile": "mi", "miles": "mi",
        "nmi": "nmi", "nautical mile": "nmi", "nautical miles": "nmi",
        "ly": "ly", "lightyear": "ly", "lightyears": "ly", "light year": "ly", "light years": "ly",
        "au": "au", "astronomical unit": "au", "astronomical units": "au",
        // Area
        "mm2": "mm2", "mm²": "mm2", "sq mm": "mm2", "sqmm": "mm2",
        "cm2": "cm2", "cm²": "cm2", "sq cm": "cm2", "sqcm": "cm2",
        "m2": "m2", "m²": "m2", "sqm": "m2", "sq m": "m2", "square meter": "m2", "square meters": "m2",
        "km2": "km2", "km²": "km2", "sq km": "km2", "sqkm": "km2",
        "ha": "ha", "hectare": "ha", "hectares": "ha",
        "acre": "acre", "acres": "acre", "ac": "acre",
        "sqin": "sqin", "in2": "sqin", "in²": "sqin", "sq in": "sqin",
        "sqft": "sqft", "ft2": "sqft", "ft²": "sqft", "sq ft": "sqft", "square foot": "sqft", "square feet": "sqft",
        "sqyd": "sqyd", "yd2": "sqyd", "yd²": "sqyd", "sq yd": "sqyd",
        "sqmi": "sqmi", "mi2": "sqmi", "mi²": "sqmi", "sq mi": "sqmi",
        // Volume
        "ml": "ml", "milliliter": "ml", "milliliters": "ml", "millilitre": "ml", "millilitres": "ml", "cc": "ml", "cm3": "ml", "cm³": "ml",
        "cl": "cl", "centiliter": "cl", "centiliters": "cl",
        "dl": "dl", "deciliter": "dl", "deciliters": "dl",
        "l": "l", "liter": "l", "liters": "l", "litre": "l", "litres": "l",
        "m3": "m3", "m³": "m3", "cbm": "m3", "cu m": "m3",
        "tsp": "tsp", "teaspoon": "tsp", "teaspoons": "tsp",
        "tbsp": "tbsp", "tablespoon": "tbsp", "tablespoons": "tbsp",
        "fl oz": "floz", "floz": "floz", "fluid ounce": "floz", "fluid ounces": "floz",
        "cup": "cup", "cups": "cup",
        "pint": "pt_vol", "pints": "pt_vol",
        "qt": "qt", "quart": "qt", "quarts": "qt",
        "gal": "gal", "gallon": "gal", "gallons": "gal",
        "cuft": "cuft", "ft3": "cuft", "ft³": "cuft",
        "cuin": "cuin", "in3": "cuin", "in³": "cuin",
        // Mass
        "ug": "ug", "µg": "ug", "mcg": "ug", "microgram": "ug", "micrograms": "ug",
        "mg": "mg", "milligram": "mg", "milligrams": "mg",
        "g": "g", "gram": "g", "grams": "g",
        "kg": "kg", "kilo": "kg", "kilos": "kg", "kilogram": "kg", "kilograms": "kg",
        "tonne": "t", "tonnes": "t", "metric ton": "t", "metric tons": "t",
        "oz": "oz", "ounce": "oz", "ounces": "oz",
        "lb": "lb", "lbs": "lb", "pound": "lb", "pounds": "lb",
        "st": "st", "stone": "st", "stones": "st",
        "ton": "ton", "tons": "ton",
        // Temperature
        "c": "celsius", "°c": "celsius", "celsius": "celsius", "centigrade": "celsius",
        "f": "fahrenheit", "°f": "fahrenheit", "fahrenheit": "fahrenheit",
        "kelvin": "kelvin",
        // Time
        "ns": "ns", "nanosecond": "ns", "nanoseconds": "ns",
        "us": "us", "µs": "us", "microsecond": "us", "microseconds": "us",
        "ms": "ms", "millisecond": "ms", "milliseconds": "ms",
        "s": "s", "sec": "s", "secs": "s", "second": "s", "seconds": "s",
        "min": "min", "mins": "min", "minute": "min", "minutes": "min",
        "h": "h", "hr": "h", "hrs": "h", "hour": "h", "hours": "h",
        "d": "d", "day": "d", "days": "d",
        "wk": "wk", "wks": "wk", "week": "wk", "weeks": "wk",
        "mo": "mo", "mos": "mo", "month": "mo", "months": "mo",
        "yr": "yr", "yrs": "yr", "year": "yr", "years": "yr",
        // Speed
        "m/s": "m/s", "mps": "m/s",
        "km/h": "km/h", "kmh": "km/h", "kph": "km/h",
        "mph": "mph",
        "ft/s": "ft/s", "fps": "ft/s",
        "kn": "kn", "kt": "kn", "knot": "kn", "knots": "kn",
        // Data
        "bit": "bit", "bits": "bit",
        "byte": "byte", "bytes": "byte",
        "kbit": "Kb", "mbit": "Mb", "gbit": "Gb", "tbit": "Tb",
        "kb": "KB", "kilobyte": "KB", "kilobytes": "KB",
        "mb": "MB", "megabyte": "MB", "megabytes": "MB",
        "gb": "GB", "gigabyte": "GB", "gigabytes": "GB",
        "tb": "TB", "terabyte": "TB", "terabytes": "TB",
        "pb": "PB", "petabyte": "PB", "petabytes": "PB",
        "kib": "KiB", "kibibyte": "KiB", "kibibytes": "KiB",
        "mib": "MiB", "mebibyte": "MiB", "mebibytes": "MiB",
        "gib": "GiB", "gibibyte": "GiB", "gibibytes": "GiB",
        "tib": "TiB", "tebibyte": "TiB", "tebibytes": "TiB",
        "pib": "PiB", "pebibyte": "PiB", "pebibytes": "PiB",
        // Data Rate
        "kbps": "Kbps", "mbps": "Mbps", "gbps": "Gbps", "tbps": "Tbps",
        "b/s": "B/s", "kb/s": "KB/s", "mb/s": "MB/s", "gb/s": "GB/s",
        // CSS
        "px": "px", "pixel": "px", "pixels": "px",
        "pt": "pt", "point": "pt", "points": "pt",
        "em": "em", "ems": "em",
        "rem": "rem", "rems": "rem",
        "pc": "pc", "pica": "pc", "picas": "pc",
        // Angles
        "deg": "deg", "°": "deg", "degree": "deg", "degrees": "deg",
        "rad": "rad", "radian": "rad", "radians": "rad",
        "grad": "grad", "gradian": "grad", "gradians": "grad",
        "turn": "turn", "turns": "turn",
        // Energy
        "j": "J", "joule": "J", "joules": "J",
        "kj": "kJ", "kilojoule": "kJ", "kilojoules": "kJ",
        "mj": "MJ", "megajoule": "MJ",
        "calorie": "cal", "calories": "cal",
        "kilocalorie": "kcal", "kilocalories": "kcal",
        "wh": "Wh", "watt-hour": "Wh", "kwh": "kWh", "kilowatt-hour": "kWh", "mwh": "MWh",
        "btu": "BTU", "ev": "eV",
        // Power
        "w": "W", "watt": "W", "watts": "W",
        "mw": "mW", "kw": "kW", "kilowatt": "kW", "kilowatts": "kW",
        "gw": "GW", "hp": "hp", "horsepower": "hp",
        // Pressure
        "pa": "Pa", "pascal": "Pa", "pascals": "Pa",
        "hpa": "hPa", "kpa": "kPa", "mpa": "MPa",
        "mbar": "mbar", "bar": "bar", "bars": "bar",
        "psi": "psi", "atm": "atm", "atmosphere": "atm", "atmospheres": "atm",
        "mmhg": "mmHg", "torr": "mmHg",
        // Frequency
        "hz": "Hz", "hertz": "Hz",
        "khz": "kHz", "kilohertz": "kHz",
        "mhz": "MHz", "megahertz": "MHz",
        "ghz": "GHz", "gigahertz": "GHz",
        "thz": "THz", "terahertz": "THz",
        "rpm": "rpm",
        // Currency words
        "dollar": "cur:USD", "dollars": "cur:USD",
        "euro": "cur:EUR", "euros": "cur:EUR",
        "peso": "cur:MXN", "pesos": "cur:MXN",
        "yen": "cur:JPY", "yuan": "cur:CNY", "rmb": "cur:CNY",
        "bitcoin": "cur:BTC", "bitcoins": "cur:BTC",
        "ether": "cur:ETH", "ethereum": "cur:ETH",
        "satoshi": "cur:SAT", "satoshis": "cur:SAT", "sats": "cur:SAT"
    ]

    static func resolve(
        _ token: String,
        defaultCurrency: String = "USD",
        rates: ScratchpadRateTable = .empty,
        preferVolumePint: Bool = false
    ) -> ScratchpadUnit? {
        if token == "$" {
            let code = defaultCurrency.uppercased()
            return byID["cur:\(code)"] ?? currency(code, prefix: "$")
        }
        if let mapped = currencySymbolMap[token] {
            return byID["cur:\(mapped)"] ?? currency(mapped)
        }
        if preferVolumePint, token.lowercased() == "pt" {
            return byID["pt_vol"]
        }
        if let id = exactAliases[token], let unit = byID[id] {
            return unit
        }
        let lower = token.lowercased()
        if let id = lowerAliases[lower], let unit = byID[id] {
            return unit
        }
        let upper = token.uppercased()
        if let unit = byID["cur:\(upper)"] {
            return unit
        }
        if upper.count == 3, upper.allSatisfy({ $0.isASCII && $0.isLetter }),
            rates.rate(for: upper) != nil
        {
            return currency(upper)
        }
        return nil
    }

    static let currencySymbolMap: [String: String] = [
        "€": "EUR", "£": "GBP", "¥": "JPY", "₹": "INR", "₽": "RUB",
        "₩": "KRW", "₺": "TRY", "₴": "UAH", "₱": "PHP", "฿": "THB",
        "₫": "VND", "₪": "ILS", "₿": "BTC",
        "R$": "BRL", "MX$": "MXN", "CA$": "CAD", "AU$": "AUD",
        "NZ$": "NZD", "HK$": "HKD", "S$": "SGD", "US$": "USD", "NT$": "TWD"
    ]

    static func convert(
        _ value: Double,
        from: ScratchpadUnit,
        to: ScratchpadUnit,
        css: ScratchpadCSSContext,
        rates: ScratchpadRateTable
    ) -> Double? {
        if from.id == to.id { return value }

        if from.category == .currency && to.category == .currency {
            guard let fromCode = from.currencyCode, let toCode = to.currencyCode else { return nil }
            return rates.convert(value, from: fromCode, to: toCode)
        }

        if from.category == .temperature && to.category == .temperature {
            let celsius: Double = switch from.id {
            case "celsius": value
            case "fahrenheit": (value - 32.0) * 5.0 / 9.0
            case "kelvin": value - 273.15
            default: value
            }
            return switch to.id {
            case "celsius": celsius
            case "fahrenheit": celsius * 9.0 / 5.0 + 32.0
            case "kelvin": celsius + 273.15
            default: nil
            }
        }

        if isLengthOrCSS(from) && isLengthOrCSS(to) {
            guard let meters = toMeters(value, unit: from, css: css) else { return nil }
            return fromMeters(meters, unit: to, css: css)
        }

        // `pt` resolves to CSS points by default, so allow volume conversions to reinterpret it as pint.
        if from.category == .volume && to.id == "pt" {
            if let pint = byID["pt_vol"] {
                return value * from.toBase / pint.toBase
            }
        }
        if from.id == "pt" && to.category == .volume {
            if let pint = byID["pt_vol"] {
                return value * pint.toBase / to.toBase
            }
        }

        guard from.category == to.category else { return nil }
        let result = value * from.toBase / to.toBase
        return result.isFinite ? result : nil
    }

    static func areCompatible(_ lhs: ScratchpadUnit, _ rhs: ScratchpadUnit) -> Bool {
        if lhs.category == rhs.category { return true }
        if isLengthOrCSS(lhs) && isLengthOrCSS(rhs) { return true }
        return false
    }

    /// Combines units across multiplication or division for common physical & data formulas.
    static func combineMultiply(
        _ lv: Double, _ lu: ScratchpadUnit, _ rv: Double, _ ru: ScratchpadUnit
    ) -> (Double, ScratchpadUnit)? {
        // speed * time -> length
        if lu.category == .speed && ru.category == .time {
            let meters = (lv * lu.toBase) * (rv * ru.toBase)
            let target = preferredLength(forSpeed: lu)
            return (meters / target.toBase, target)
        }
        if lu.category == .time && ru.category == .speed {
            return combineMultiply(rv, ru, lv, lu)
        }
        // length * length -> area
        if lu.category == .length && ru.category == .length {
            let sqm = (lv * lu.toBase) * (rv * ru.toBase)
            let target = preferredArea(forLength: lu)
            return (sqm / target.toBase, target)
        }
        // dataRate * time -> data
        if lu.category == .dataRate && ru.category == .time {
            let bytes = (lv * lu.toBase) * (rv * ru.toBase)
            let target = preferredData(forBytes: bytes)
            return (bytes / target.toBase, target)
        }
        if lu.category == .time && ru.category == .dataRate {
            return combineMultiply(rv, ru, lv, lu)
        }
        // power * time -> energy
        if lu.category == .power && ru.category == .time {
            let joules = (lv * lu.toBase) * (rv * ru.toBase)
            let target = joules >= 3_600_000 ? byID["kWh"]! : byID["Wh"]!
            return (joules / target.toBase, target)
        }
        if lu.category == .time && ru.category == .power {
            return combineMultiply(rv, ru, lv, lu)
        }
        return nil
    }

    static func combineDivide(
        _ lv: Double, _ lu: ScratchpadUnit, _ rv: Double, _ ru: ScratchpadUnit,
        css: ScratchpadCSSContext, rates: ScratchpadRateTable
    ) -> (Double, ScratchpadUnit?)? {
        guard rv != 0 else { return nil }
        // Same category cancels to a dimensionless ratio.
        if areCompatible(lu, ru) && !lu.isTemperature && !ru.isTemperature {
            if let converted = convert(rv, from: ru, to: lu, css: css, rates: rates), converted != 0 {
                return (lv / converted, nil)
            }
        }
        // length / time -> speed
        if lu.category == .length && ru.category == .time {
            let mps = (lv * lu.toBase) / (rv * ru.toBase)
            let target: ScratchpadUnit = switch lu.id {
            case "km": byID["km/h"]!
            case "mi": byID["mph"]!
            case "nmi": byID["kn"]!
            case "ft": byID["ft/s"]!
            default: byID["m/s"]!
            }
            return (mps / target.toBase, target)
        }
        // length / speed -> time
        if lu.category == .length && ru.category == .speed {
            let seconds = (lv * lu.toBase) / (rv * ru.toBase)
            let target: ScratchpadUnit = seconds >= 3_600 ? byID["h"]! : (seconds >= 60 ? byID["min"]! : byID["s"]!)
            return (seconds / target.toBase, target)
        }
        // area / length -> length
        if lu.category == .area && ru.category == .length {
            let meters = (lv * lu.toBase) / (rv * ru.toBase)
            return (meters / ru.toBase, ru)
        }
        // data / time -> dataRate
        if lu.category == .data && ru.category == .time {
            let bps = (lv * lu.toBase) / (rv * ru.toBase)
            let target: ScratchpadUnit = switch bps {
            case 1_000_000_000...: byID["GB/s"]!
            case 1_000_000...: byID["MB/s"]!
            case 1_000...: byID["KB/s"]!
            default: byID["B/s"]!
            }
            return (bps / target.toBase, target)
        }
        // data / dataRate -> time
        if lu.category == .data && ru.category == .dataRate {
            let seconds = (lv * lu.toBase) / (rv * ru.toBase)
            let target: ScratchpadUnit = seconds >= 3_600 ? byID["h"]! : (seconds >= 60 ? byID["min"]! : byID["s"]!)
            return (seconds / target.toBase, target)
        }
        // energy / time -> power
        if lu.category == .energy && ru.category == .time {
            let watts = (lv * lu.toBase) / (rv * ru.toBase)
            let target = abs(watts) >= 1_000 ? byID["kW"]! : byID["W"]!
            return (watts / target.toBase, target)
        }
        return nil
    }

    private static func isLengthOrCSS(_ unit: ScratchpadUnit) -> Bool {
        unit.category == .length || unit.category == .css
    }

    private static func toMeters(_ value: Double, unit: ScratchpadUnit, css: ScratchpadCSSContext) -> Double? {
        if unit.category == .length { return value * unit.toBase }
        guard unit.category == .css else { return nil }
        let ppi = max(1, css.screenPPI)
        let emPx = max(1, css.baseFontSizePx)
        let px: Double
        switch unit.id {
        case "px": px = value
        case "pt": px = value * ppi / 72.0
        case "pc": px = value * ppi / 6.0
        case "em", "rem": px = value * emPx
        default: return nil
        }
        return (px / ppi) * 0.0254
    }

    private static func fromMeters(_ meters: Double, unit: ScratchpadUnit, css: ScratchpadCSSContext) -> Double? {
        if unit.category == .length { return meters / unit.toBase }
        guard unit.category == .css else { return nil }
        let ppi = max(1, css.screenPPI)
        let emPx = max(1, css.baseFontSizePx)
        let px = (meters / 0.0254) * ppi
        return switch unit.id {
        case "px": px
        case "pt": px * 72.0 / ppi
        case "pc": px * 6.0 / ppi
        case "em", "rem": px / emPx
        default: nil
        }
    }

    private static func preferredLength(forSpeed speed: ScratchpadUnit) -> ScratchpadUnit {
        switch speed.id {
        case "km/h": byID["km"]!
        case "mph": byID["mi"]!
        case "kn": byID["nmi"]!
        case "ft/s": byID["ft"]!
        default: byID["m"]!
        }
    }

    private static func preferredArea(forLength length: ScratchpadUnit) -> ScratchpadUnit {
        switch length.id {
        case "mm": byID["mm2"]!
        case "cm": byID["cm2"]!
        case "km": byID["km2"]!
        case "in": byID["sqin"]!
        case "ft": byID["sqft"]!
        case "yd": byID["sqyd"]!
        case "mi": byID["sqmi"]!
        default: byID["m2"]!
        }
    }

    private static func preferredData(forBytes bytes: Double) -> ScratchpadUnit {
        switch abs(bytes) {
        case 1_000_000_000_000...: byID["TB"]!
        case 1_000_000_000...: byID["GB"]!
        case 1_000_000...: byID["MB"]!
        case 1_000...: byID["KB"]!
        default: byID["byte"]!
        }
    }
}
