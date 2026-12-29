import SwiftUI

struct WeatherScreen: PaletteScreen {
    let coordinator: WeatherCoordinator
    let query: String

    private var store: WeatherStore { coordinator.store }
    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isCitySearch: Bool { !trimmedQuery.isEmpty }

    var rows: [WeatherLocation] {
        guard isCitySearch, store.searchedQuery == trimmedQuery else { return [] }
        return store.searchResults
    }

    var actsWithoutRows: Bool { !isCitySearch && store.forecast != nil }

    var primaryActionTitle: String {
        isCitySearch ? String(localized: "Select City") : String(localized: "Copy Forecast")
    }

    func hasPrimaryAction(at selection: Int) -> Bool {
        isCitySearch ? rows.indices.contains(selection) : store.forecast != nil
    }

    func hasActions(at selection: Int) -> Bool {
        isCitySearch ? rows.indices.contains(selection) : store.location != nil
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        if isCitySearch {
            guard rows.indices.contains(selection) else { return nil }
            let city = rows[selection]
            return PopoverMenuContent(
                header: city.name,
                items: [
                    PopoverMenuItem(
                        title: String(localized: "Select City"),
                        systemImage: "location.fill", shortcut: "↵"
                    ) {
                        coordinator.select(city)
                    }
                ])
        }
        guard let location = store.location else { return nil }
        var items: [PopoverMenuItem] = []
        if store.forecast != nil {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Copy Forecast"), systemImage: "doc.on.doc",
                    shortcut: "↵"
                ) {
                    coordinator.copySummary()
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Refresh Forecast"), systemImage: "arrow.clockwise",
                startsSection: !items.isEmpty, shortcut: "⌘R"
            ) {
                coordinator.refresh()
            })
        items.append(
            PopoverMenuItem(
                title: store.unit.toggleLabel, systemImage: "thermometer.medium"
            ) {
                coordinator.toggleUnit()
            })
        return PopoverMenuContent(header: location.name, items: items)
    }

    func activate(at selection: Int) {
        if isCitySearch {
            guard rows.indices.contains(selection) else { return }
            coordinator.select(rows[selection])
        } else {
            coordinator.copySummary()
        }
    }

    func secondary(at selection: Int) -> Bool {
        guard !isCitySearch else { return false }
        coordinator.toggleUnit()
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard !isCitySearch, shortcut == .restart else { return false }
        coordinator.refresh()
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            WeatherBodyView(
                coordinator: coordinator, query: trimmedQuery, selection: selection, scroll: scroll))
    }
}

private struct WeatherBodyView: View {
    @Environment(\.metrics) private var metrics
    let coordinator: WeatherCoordinator
    let query: String
    let selection: Int
    let scroll: ScrollIntent

    private var store: WeatherStore { coordinator.store }

    var body: some View {
        Group {
            if !query.isEmpty {
                citySearchBody
            } else if let forecast = store.forecast {
                WeatherForecastView(
                    forecast: forecast, unit: store.unit, isLoading: store.isLoading,
                    onToggleUnit: { coordinator.toggleUnit() },
                    onRefresh: { coordinator.refresh() })
            } else if store.isLoading {
                VStack(spacing: metrics.spacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("Loading forecast…")
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.errorMessage {
                EmptyResults(text: error)
            } else {
                EmptyResults(text: String(localized: "Search for a city to view the forecast"))
            }
        }
        .task(id: query) {
            await store.searchLocations(query)
        }
    }

    @ViewBuilder
    private var citySearchBody: some View {
        let isCurrent = store.searchedQuery == query
        let cities = isCurrent ? store.searchResults : []
        if cities.isEmpty {
            if query.count < 2 {
                EmptyResults(text: String(localized: "Type at least two letters to search cities"))
            } else if store.isSearching || !isCurrent {
                VStack(spacing: metrics.spacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("Searching cities…")
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let searchError = store.searchError {
                EmptyResults(text: searchError)
            } else {
                EmptyResults(text: String(localized: "No matching cities found"))
            }
        } else {
            PaletteRowList(
                items: cities,
                selectedID: cities.indices.contains(selection) ? cities[selection].id : nil,
                scroll: scroll,
                onActivate: { coordinator.select($0) }
            ) { city, selected in
                PaletteListRow(
                    title: city.name, detail: city.subtitle.isEmpty ? nil : city.subtitle,
                    selected: selected
                ) {
                    IconTile(symbol: "mappin.and.ellipse", tint: .blue)
                }
            }
        }
    }
}

private struct WeatherForecastView: View {
    @Environment(\.metrics) private var metrics
    let forecast: WeatherForecast
    let unit: WeatherUnit
    let isLoading: Bool
    let onToggleUnit: () -> Void
    let onRefresh: () -> Void

    private var condition: WeatherCondition {
        WeatherCondition(code: forecast.current.weatherCode, isDay: forecast.current.isDay)
    }

    private var weekMin: Double {
        forecast.daily.map(\.minCelsius).min() ?? forecast.current.temperatureCelsius
    }

    private var weekMax: Double {
        forecast.daily.map(\.maxCelsius).max() ?? forecast.current.temperatureCelsius
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.spacing.lg) {
                heroCard
                if !forecast.hourly.isEmpty {
                    hourlySection
                }
                if !forecast.daily.isEmpty {
                    dailySection
                }
            }
            .padding(metrics.spacing.lg)
            .hideNativeScrollers()
        }
        .edgeDissolve()
        .thinScrollbar()
    }

    private var heroCard: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
        return HStack(alignment: .center, spacing: metrics.spacing.lg) {
            Image(systemName: condition.systemImage)
                .font(.system(size: 36))
                .symbolRenderingMode(.multicolor)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: metrics.spacing.sm) {
                    Text(forecast.location.name)
                        .font(.system(size: 16, weight: .semibold))
                    if isLoading {
                        ProgressView().controlSize(.mini)
                    }
                }
                if !forecast.location.subtitle.isEmpty {
                    Text(forecast.location.subtitle)
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(.secondary)
                }
                Text(detailStats)
                    .font(metrics.typography.rowTrailing.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Button(action: onToggleUnit) {
                    Text(unit.formatTemperature(forecast.current.temperatureCelsius, includeUnit: true))
                        .font(.system(size: 28, weight: .light).monospacedDigit())
                }
                .buttonStyle(.plain)
                .help(unit.toggleLabel)
                Text(condition.summary)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(metrics.spacing.lg)
        .background(Color.clear.glassEffect(.regular, in: shape))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
    }

    private var detailStats: String {
        let feels = unit.formatTemperature(forecast.current.apparentCelsius)
        let wind = unit.formatWind(forecast.current.windKmh)
        return String(
            localized: "Feels like \(feels) · Humidity \(forecast.current.humidity)% · Wind \(wind)")
    }

    private var hourlySection: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            Text("Next 8 Hours")
                .font(metrics.typography.sectionHeader)
                .foregroundStyle(.secondary)
            HStack(spacing: metrics.spacing.sm) {
                ForEach(forecast.hourly) { hour in
                    let hourCondition = WeatherCondition(code: hour.weatherCode, isDay: hour.isDay)
                    VStack(spacing: 4) {
                        Text(hour.hourLabel)
                            .font(metrics.typography.keyCap.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Image(systemName: hourCondition.systemImage)
                            .font(.system(size: 15))
                            .symbolRenderingMode(.multicolor)
                            .frame(height: 18)
                        Text(unit.formatTemperature(hour.temperatureCelsius))
                            .font(metrics.typography.menuRow.monospacedDigit().weight(.medium))
                        Text(verbatim: hour.precipitationProbability > 0 ? "\(hour.precipitationProbability)%" : " ")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.cyan)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, metrics.spacing.sm)
                }
            }
            .padding(.horizontal, metrics.spacing.sm)
            .background(Color.clear.glassEffect(.regular, in: shape))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        }
    }

    private var dailySection: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
        let span = max(1, weekMax - weekMin)
        return VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            Text("Next 5 Days")
                .font(metrics.typography.sectionHeader)
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(Array(forecast.daily.enumerated()), id: \.element.id) { index, day in
                    let dayCondition = WeatherCondition(code: day.weatherCode, isDay: true)
                    HStack(spacing: metrics.spacing.md) {
                        Text(day.dayLabel)
                            .font(metrics.typography.menuRow)
                            .frame(width: 56, alignment: .leading)
                        Image(systemName: dayCondition.systemImage)
                            .font(.system(size: 14))
                            .symbolRenderingMode(.multicolor)
                            .frame(width: 22)
                        Text(verbatim: day.precipitationProbability > 0 ? "\(day.precipitationProbability)%" : "")
                            .font(metrics.typography.keyCap.monospacedDigit())
                            .foregroundStyle(.cyan)
                            .frame(width: 34, alignment: .trailing)
                        Text(unit.formatTemperature(day.minCelsius))
                            .font(metrics.typography.menuRow.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .trailing)
                        rangeBar(
                            lowFraction: (day.minCelsius - weekMin) / span,
                            highFraction: (day.maxCelsius - weekMin) / span)
                        Text(unit.formatTemperature(day.maxCelsius))
                            .font(metrics.typography.menuRow.monospacedDigit().weight(.medium))
                            .frame(width: 34, alignment: .trailing)
                    }
                    .padding(.horizontal, metrics.spacing.md)
                    .padding(.vertical, metrics.spacing.sm)
                    if index < forecast.daily.count - 1 {
                        Divider().overlay(Theme.Colors.separator)
                    }
                }
            }
            .background(Color.clear.glassEffect(.regular, in: shape))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        }
    }

    private func rangeBar(lowFraction: Double, highFraction: Double) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let start = max(0, min(1, lowFraction)) * width
            let end = max(start + 6, min(1, highFraction) * width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Colors.cardFill)
                    .frame(height: 5)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.cyan, .orange], startPoint: .leading, endPoint: .trailing)
                    )
                    .frame(width: max(6, end - start), height: 5)
                    .offset(x: start)
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 14)
    }
}
