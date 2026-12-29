import Foundation

enum WeatherUnit: String, CaseIterable, Codable, Sendable {
    case celsius
    case fahrenheit

    static func systemDefault(locale: Locale = .current) -> Self {
        locale.measurementSystem == .us ? .fahrenheit : .celsius
    }

    var toggled: Self { self == .celsius ? .fahrenheit : .celsius }

    var symbol: String { self == .celsius ? "°C" : "°F" }

    var toggleLabel: String {
        self == .celsius
            ? String(localized: "Switch to Fahrenheit (°F)")
            : String(localized: "Switch to Celsius (°C)")
    }

    func convertTemperature(_ celsius: Double) -> Double {
        self == .celsius ? celsius : (celsius * 9 / 5) + 32
    }

    func formatTemperature(_ celsius: Double, includeUnit: Bool = false) -> String {
        let value = Int(convertTemperature(celsius).rounded())
        return includeUnit ? "\(value)\(symbol)" : "\(value)°"
    }

    func formatWind(_ kmh: Double) -> String {
        if self == .fahrenheit {
            let mph = Int((kmh * 0.621_371).rounded())
            return "\(mph) mph"
        }
        return "\(Int(kmh.rounded())) km/h"
    }
}

struct WeatherLocation: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let region: String?
    let country: String?
    let latitude: Double
    let longitude: Double
    let timezone: String?

    var subtitle: String {
        [region, country].compactMap { part in
            guard let part, !part.isEmpty, part != name else { return nil }
            return part
        }.joined(separator: ", ")
    }
}

struct WeatherCondition: Equatable, Sendable {
    let code: Int
    let isDay: Bool

    var summary: String {
        switch code {
        case 0: return String(localized: "Clear")
        case 1: return String(localized: "Mostly Clear")
        case 2: return String(localized: "Partly Cloudy")
        case 3: return String(localized: "Overcast")
        case 45, 48: return String(localized: "Fog")
        case 51, 53, 55: return String(localized: "Drizzle")
        case 56, 57: return String(localized: "Freezing Drizzle")
        case 61, 63, 65: return String(localized: "Rain")
        case 66, 67: return String(localized: "Freezing Rain")
        case 71, 73, 75, 77: return String(localized: "Snow")
        case 80, 81, 82: return String(localized: "Rain Showers")
        case 85, 86: return String(localized: "Snow Showers")
        case 95: return String(localized: "Thunderstorm")
        case 96, 99: return String(localized: "Thunderstorm with Hail")
        default: return String(localized: "Cloudy")
        }
    }

    var systemImage: String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 80, 81: return "cloud.rain.fill"
        case 65, 66, 67, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "snowflake"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

struct WeatherCurrent: Codable, Equatable, Sendable {
    let temperatureCelsius: Double
    let apparentCelsius: Double
    let humidity: Int
    let windKmh: Double
    let weatherCode: Int
    let isDay: Bool
}

struct WeatherHourlyPoint: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let hourLabel: String
    let temperatureCelsius: Double
    let precipitationProbability: Int
    let weatherCode: Int
    let isDay: Bool
}

struct WeatherDailyPoint: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let dayLabel: String
    let minCelsius: Double
    let maxCelsius: Double
    let precipitationProbability: Int
    let weatherCode: Int
}

struct WeatherForecast: Codable, Equatable, Sendable {
    let location: WeatherLocation
    let fetchedAt: Date
    let current: WeatherCurrent
    let hourly: [WeatherHourlyPoint]
    let daily: [WeatherDailyPoint]

    func summaryLine(unit: WeatherUnit) -> String {
        let condition = WeatherCondition(code: current.weatherCode, isDay: current.isDay).summary
        let temp = unit.formatTemperature(current.temperatureCelsius, includeUnit: true)
        if let today = daily.first {
            let high = unit.formatTemperature(today.maxCelsius)
            let low = unit.formatTemperature(today.minCelsius)
            return "\(location.name): \(temp), \(condition) (H: \(high) L: \(low))"
        }
        return "\(location.name): \(temp), \(condition)"
    }
}

/// Pure JSON decoding and URL construction for Open-Meteo geocoding and forecasts.
enum WeatherFeed {
    static func searchURL(query: String, locale: Locale = .current) -> URL? {
        let language = locale.language.languageCode?.identifier ?? "en"
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: "8"),
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "format", value: "json")
        ]
        return components?.url
    }

    static func forecastURL(for location: WeatherLocation) -> URL? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", location.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", location.longitude)),
            URLQueryItem(
                name: "current",
                value:
                    "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,"
                    + "weather_code,is_day"),
            URLQueryItem(
                name: "hourly",
                value: "temperature_2m,precipitation_probability,weather_code,is_day"),
            URLQueryItem(
                name: "daily",
                value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "forecast_days", value: "6"),
            URLQueryItem(name: "timezone", value: location.timezone ?? "auto")
        ]
        return components?.url
    }

    static func decodeLocations(_ data: Data) -> [WeatherLocation] {
        guard let payload = try? JSONDecoder().decode(GeocodingPayload.self, from: data),
            let results = payload.results
        else { return [] }
        return results.map { item in
            WeatherLocation(
                id: String(item.id), name: item.name, region: item.admin1, country: item.country,
                latitude: item.latitude, longitude: item.longitude, timezone: item.timezone)
        }
    }

    static func decodeForecast(
        _ data: Data, location: WeatherLocation, now: Date, locale: Locale = .current
    ) -> WeatherForecast? {
        guard let payload = try? JSONDecoder().decode(ForecastPayload.self, from: data) else {
            return nil
        }
        let current = WeatherCurrent(
            temperatureCelsius: payload.current.temperature2m,
            apparentCelsius: payload.current.apparentTemperature ?? payload.current.temperature2m,
            humidity: Int((payload.current.relativeHumidity2m ?? 0).rounded()),
            windKmh: payload.current.windSpeed10m ?? 0,
            weatherCode: payload.current.weatherCode ?? 0,
            isDay: (payload.current.isDay ?? 1) != 0)

        let hourlyTimes = payload.hourly?.time ?? []
        let hourlyTemps = payload.hourly?.temperature2m ?? []
        let hourlyProbs = payload.hourly?.precipitationProbability ?? []
        let hourlyCodes = payload.hourly?.weatherCode ?? []
        let hourlyDays = payload.hourly?.isDay ?? []

        let currentHourPrefix = String(payload.current.time.prefix(13))
        let startIndex =
            hourlyTimes.firstIndex(where: { String($0.prefix(13)) >= currentHourPrefix }) ?? 0
        var hourly: [WeatherHourlyPoint] = []
        if startIndex < hourlyTimes.count {
            for index in startIndex..<hourlyTimes.count {
                guard hourly.count < 8 else { break }
                guard let temp = element(hourlyTemps, at: index) ?? nil else { continue }
                let rawTime = hourlyTimes[index]
                let isNow = hourly.isEmpty && index == startIndex
                hourly.append(
                    WeatherHourlyPoint(
                        id: rawTime,
                        hourLabel: isNow
                            ? String(localized: "Now") : formatHour(rawTime, locale: locale),
                        temperatureCelsius: temp,
                        precipitationProbability: (element(hourlyProbs, at: index) ?? nil) ?? 0,
                        weatherCode: (element(hourlyCodes, at: index) ?? nil) ?? current.weatherCode,
                        isDay: ((element(hourlyDays, at: index) ?? nil) ?? (current.isDay ? 1 : 0))
                            != 0))
            }
        }

        let dailyTimes = payload.daily?.time ?? []
        let dailyMins = payload.daily?.temperature2mMin ?? []
        let dailyMaxs = payload.daily?.temperature2mMax ?? []
        let dailyProbs = payload.daily?.precipitationProbabilityMax ?? []
        let dailyCodes = payload.daily?.weatherCode ?? []

        var daily: [WeatherDailyPoint] = []
        for index in 0..<dailyTimes.count {
            guard daily.count < 5 else { break }
            guard let minTemp = element(dailyMins, at: index) ?? nil,
                let maxTemp = element(dailyMaxs, at: index) ?? nil
            else { continue }
            let rawDate = dailyTimes[index]
            daily.append(
                WeatherDailyPoint(
                    id: rawDate,
                    dayLabel: index == 0
                        ? String(localized: "Today") : formatDay(rawDate, locale: locale),
                    minCelsius: minTemp,
                    maxCelsius: maxTemp,
                    precipitationProbability: (element(dailyProbs, at: index) ?? nil) ?? 0,
                    weatherCode: (element(dailyCodes, at: index) ?? nil) ?? current.weatherCode))
        }

        return WeatherForecast(
            location: location, fetchedAt: now, current: current, hourly: hourly, daily: daily)
    }

    private static func formatHour(_ iso: String, locale: Locale) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd'T'HH:mm"
        guard let date = parser.date(from: iso) else {
            guard let tIndex = iso.firstIndex(of: "T") else { return iso }
            return String(iso[iso.index(after: tIndex)...].prefix(5))
        }
        let out = DateFormatter()
        out.locale = locale
        out.setLocalizedDateFormatFromTemplate("j")
        return out.string(from: date)
    }

    private static func formatDay(_ isoDate: String, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: isoDate) else { return isoDate }
        let out = DateFormatter()
        out.locale = locale
        out.dateFormat = "EEE"
        return out.string(from: date)
    }

    private static func element<T>(_ array: [T], at index: Int) -> T? {
        array.indices.contains(index) ? array[index] : nil
    }
}

private struct GeocodingPayload: Decodable {
    struct Result: Decodable {
        let id: Int
        let name: String
        let admin1: String?
        let country: String?
        let latitude: Double
        let longitude: Double
        let timezone: String?
    }
    let results: [Result]?
}

private struct ForecastPayload: Decodable {
    struct Current: Decodable {
        let time: String
        let temperature2m: Double
        let apparentTemperature: Double?
        let relativeHumidity2m: Double?
        let windSpeed10m: Double?
        let weatherCode: Int?
        let isDay: Int?

        enum CodingKeys: String, CodingKey {
            case time
            case temperature2m = "temperature_2m"
            case apparentTemperature = "apparent_temperature"
            case relativeHumidity2m = "relative_humidity_2m"
            case windSpeed10m = "wind_speed_10m"
            case weatherCode = "weather_code"
            case isDay = "is_day"
        }
    }

    struct Hourly: Decodable {
        let time: [String]
        let temperature2m: [Double?]?
        let precipitationProbability: [Int?]?
        let weatherCode: [Int?]?
        let isDay: [Int?]?

        enum CodingKeys: String, CodingKey {
            case time
            case temperature2m = "temperature_2m"
            case precipitationProbability = "precipitation_probability"
            case weatherCode = "weather_code"
            case isDay = "is_day"
        }
    }

    struct Daily: Decodable {
        let time: [String]
        let weatherCode: [Int?]?
        let temperature2mMax: [Double?]?
        let temperature2mMin: [Double?]?
        let precipitationProbabilityMax: [Int?]?

        enum CodingKeys: String, CodingKey {
            case time
            case weatherCode = "weather_code"
            case temperature2mMax = "temperature_2m_max"
            case temperature2mMin = "temperature_2m_min"
            case precipitationProbabilityMax = "precipitation_probability_max"
        }
    }

    let current: Current
    let hourly: Hourly?
    let daily: Daily?
}
