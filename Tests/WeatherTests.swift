import Foundation

@main
@MainActor
struct WeatherTests {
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

    static func main() {
        testUnits()
        testDecodeLocations()
        testDecodeForecast()
        print("WeatherTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func testUnits() {
        expect(WeatherUnit.celsius.formatTemperature(20.4, includeUnit: true) == "20°C", "celsius")
        expect(WeatherUnit.fahrenheit.formatTemperature(0, includeUnit: true) == "32°F", "freezing F")
        expect(WeatherUnit.fahrenheit.formatTemperature(100) == "212°", "boiling F")
        expect(WeatherUnit.celsius.formatWind(16.2) == "16 km/h", "km/h")
        expect(WeatherUnit.fahrenheit.formatWind(16.0934) == "10 mph", "mph")
        expect(WeatherUnit.celsius.toggled == .fahrenheit, "toggle C->F")
    }

    static func testDecodeLocations() {
        let json = """
            {
              "results": [
                {
                  "id": 3530597,
                  "name": "Mexico City",
                  "admin1": "Mexico City",
                  "country": "Mexico",
                  "latitude": 19.4285,
                  "longitude": -99.1277,
                  "timezone": "America/Mexico_City"
                },
                {
                  "id": 1850147,
                  "name": "Tokyo",
                  "admin1": "Tokyo",
                  "country": "Japan",
                  "latitude": 35.6895,
                  "longitude": 139.6917,
                  "timezone": "Asia/Tokyo"
                }
              ]
            }
            """
        let locations = WeatherFeed.decodeLocations(Data(json.utf8))
        expect(locations.count == 2, "decodes two cities")
        expect(locations[0].subtitle == "Mexico", "deduplicates region matching city name")
    }

    static func testDecodeForecast() {
        let location = WeatherLocation(
            id: "1", name: "Mexico City", region: "CDMX", country: "Mexico",
            latitude: 19.43, longitude: -99.13, timezone: "America/Mexico_City")
        let hours = (8..<20).map { String(format: "2026-12-29T%02d:00", $0) }
        let temps = Array(repeating: 21.5, count: hours.count)
        let probs = Array(repeating: 15, count: hours.count)
        let codes = Array(repeating: 2, count: hours.count)
        let days = Array(repeating: 1, count: hours.count)
        let payload: [String: Any] = [
            "current": [
                "time": "2026-12-29T10:15",
                "temperature_2m": 22.0,
                "apparent_temperature": 21.0,
                "relative_humidity_2m": 45.0,
                "wind_speed_10m": 12.0,
                "weather_code": 2,
                "is_day": 1
            ],
            "hourly": [
                "time": hours,
                "temperature_2m": temps,
                "precipitation_probability": probs,
                "weather_code": codes,
                "is_day": days
            ],
            "daily": [
                "time": [
                    "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02",
                    "2027-01-03"
                ],
                "weather_code": [2, 0, 61, 3, 1, 0],
                "temperature_2m_max": [25.0, 26.0, 20.0, 22.0, 24.0, 25.0],
                "temperature_2m_min": [11.0, 12.0, 10.0, 9.0, 11.0, 12.0],
                "precipitation_probability_max": [10, 0, 80, 20, 5, 0]
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
            let forecast = WeatherFeed.decodeForecast(
                data, location: location, now: Date(timeIntervalSince1970: 1_000),
                locale: Locale(identifier: "en_US"))
        else {
            failures += 1
            print("FAIL: forecast decode failed")
            return
        }
        expect(forecast.hourly.count == 8, "slices next 8 hours")
        expect(forecast.hourly[0].hourLabel == "Now", "first hour starts at current hour as Now")
        expect(!forecast.hourly[1].hourLabel.isEmpty, "second hour formatted for locale")
        expect(forecast.daily.count == 5, "slices next 5 days")
        expect(forecast.daily[0].dayLabel == "Today", "first day is Today")
        let summary = forecast.summaryLine(unit: .celsius)
        expect(summary.contains("Mexico City: 22°C"), "summary includes city and temp: \(summary)")

        // Malformed / sparse Open-Meteo payloads with nulls and shorter arrays must never crash.
        let sparseJSON = """
            {
              "current": { "time": "2026-12-29T10:15", "temperature_2m": 18.0 },
              "hourly": {
                "time": ["2026-12-29T10:00", "2026-12-29T11:00", "2026-12-29T12:00"],
                "temperature_2m": [18.0, null]
              },
              "daily": {
                "time": ["2026-12-29", "2026-12-30"],
                "temperature_2m_min": [10.0],
                "temperature_2m_max": [20.0, null]
              }
            }
            """
        let sparse = WeatherFeed.decodeForecast(
            Data(sparseJSON.utf8), location: location, now: Date(timeIntervalSince1970: 1_000),
            locale: Locale(identifier: "en_US"))
        expect(sparse != nil, "decodes sparse forecast with nulls and short arrays")
        expect(sparse?.hourly.count == 1, "skips null and out-of-bounds hourly entries")
        expect(sparse?.daily.count == 1, "skips null and out-of-bounds daily entries")
    }
}
