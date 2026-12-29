import Foundation

/// Cacheless Open-Meteo client with preferences in `AppSettings` and forecast cache on disk.
@MainActor
@Observable
final class WeatherStore {
    private static let freshnessInterval: TimeInterval = 15 * 60

    private let settings: AppSettings
    private(set) var location: WeatherLocation?
    private(set) var forecast: WeatherForecast?
    private(set) var searchResults: [WeatherLocation] = []
    private(set) var searchedQuery = ""
    private(set) var searchError: String?
    private(set) var isSearching = false
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    var unit: WeatherUnit { settings.weatherUnit }

    private let fileURL: URL
    @ObservationIgnored private var forecastTask: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
        fileURL = AppPaths.caches().appendingPathComponent("weather-cache.json")
        if let raw = settings.weatherLocationJSON,
            let decoded = try? JSONDecoder().decode(WeatherLocation.self, from: Data(raw.utf8))
        {
            location = decoded
        }
        if let data = try? Data(contentsOf: fileURL),
            let cached = try? JSONDecoder().decode(WeatherForecast.self, from: data)
        {
            if location == nil || cached.location.id == location?.id {
                forecast = cached
                if location == nil {
                    location = cached.location
                    saveLocationPreference(cached.location)
                }
            }
        }
    }

    func refreshIfStale() {
        guard let location else { return }
        if let forecast, forecast.location.id == location.id,
            Date().timeIntervalSince(forecast.fetchedAt) < Self.freshnessInterval
        {
            return
        }
        loadForecast(for: location)
    }

    func refresh() {
        guard let location else { return }
        loadForecast(for: location)
    }

    func select(_ newLocation: WeatherLocation) {
        location = newLocation
        searchResults = []
        searchedQuery = ""
        searchError = nil
        errorMessage = nil
        if forecast?.location.id != newLocation.id { forecast = nil }
        saveLocationPreference(newLocation)
        loadForecast(for: newLocation)
    }

    func toggleUnit() {
        settings.weatherUnit = settings.weatherUnit.toggled
    }

    func searchLocations(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            searchResults = []
            searchedQuery = trimmed
            searchError = nil
            isSearching = false
            return
        }
        isSearching = true
        searchError = nil
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let outcome = await Self.fetchLocations(query: trimmed)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .success(let results):
            searchResults = results
            searchError = nil
        case .failure:
            searchResults = []
            searchError = String(localized: "Couldn't search cities. Check your connection.")
        }
        searchedQuery = trimmed
        isSearching = false
    }

    private func loadForecast(for target: WeatherLocation) {
        forecastTask?.cancel()
        isLoading = true
        errorMessage = nil
        forecastTask = Task { [weak self] in
            let loaded = await Self.fetchForecast(for: target)
            guard !Task.isCancelled, let self, self.location?.id == target.id else { return }
            self.isLoading = false
            if let loaded {
                self.forecast = loaded
                self.errorMessage = nil
                self.persistForecastCache(loaded)
            } else {
                self.errorMessage = String(localized: "Couldn't load the weather forecast.")
            }
        }
    }

    private func saveLocationPreference(_ location: WeatherLocation) {
        guard let data = try? JSONEncoder().encode(location),
            let text = String(bytes: data, encoding: .utf8)
        else { return }
        settings.weatherLocationJSON = text
    }

    private func persistForecastCache(_ forecast: WeatherForecast) {
        guard let data = try? JSONEncoder().encode(forecast) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    /// Cacheless, never `URLSession.shared`, so the snapshot on disk stays the only copy.
    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private enum FetchError: Error { case network }

    private nonisolated static func fetchLocations(query: String) async
        -> Result<[WeatherLocation], FetchError>
    {
        guard let url = WeatherFeed.searchURL(query: query),
            let data = await body(of: url)
        else { return .failure(.network) }
        return .success(WeatherFeed.decodeLocations(data))
    }

    private nonisolated static func fetchForecast(for location: WeatherLocation) async
        -> WeatherForecast?
    {
        guard let url = WeatherFeed.forecastURL(for: location),
            let data = await body(of: url)
        else { return nil }
        return WeatherFeed.decodeForecast(data, location: location, now: Date())
    }

    private nonisolated static func body(of url: URL) async -> Data? {
        let request = URLRequest(url: url, timeoutInterval: 15)
        guard let (data, response) = try? await session.data(for: request),
            let http = response as? HTTPURLResponse, http.statusCode == 200
        else { return nil }
        return data
    }
}
