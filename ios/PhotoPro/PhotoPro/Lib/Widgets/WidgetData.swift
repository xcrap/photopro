import Foundation

/// The place the app shows, as its widgets need it.
struct WidgetPlace: Codable, Equatable, Sendable {
    var name: String
    var latitude: Double
    var longitude: Double
    /// `nil` until known: the widgets then use the forecast's zone.
    var timeZoneIdentifier: String?
    var timeFormat: TimeFormat

    var key: String { LocationKey.make(latitude: latitude, longitude: longitude) }
}

/// What the app hands to its widgets: the current place and its forecast, in storage only the two can
/// open. Saved places, settings and the app's own data stay where they were.
struct WidgetData {
    static let group = "group.com.cesarcouto.PhotoPro"
    static let widgetKind = "PhotoProLight"

    private static let placeKey = "place"
    private static let forecastKey = "forecast"

    let defaults: UserDefaults

    static var shared: WidgetData? { UserDefaults(suiteName: group).map(WidgetData.init) }

    var place: WidgetPlace? {
        defaults.data(forKey: Self.placeKey).flatMap { try? JSONDecoder().decode(WidgetPlace.self, from: $0) }
    }

    /// The forecast for `place`, never one left from another place.
    func forecast(for place: WidgetPlace) -> WeatherForecast? {
        guard let data = defaults.data(forKey: Self.forecastKey),
              let forecast = try? JSONDecoder().decode(WeatherForecast.self, from: data),
              forecast.cacheKey == place.key else { return nil }
        return forecast
    }

    func save(_ forecast: WeatherForecast) {
        if let data = try? JSONEncoder().encode(forecast) { defaults.set(data, forKey: Self.forecastKey) }
    }

    /// Saves what the app shows. A widget may have loaded a newer forecast itself, which stays.
    /// - Returns: whether anything changed, so the widgets need to be drawn again.
    func publish(_ newPlace: WidgetPlace, forecast newForecast: WeatherForecast?) -> Bool {
        var changed = false
        if place != newPlace, let data = try? JSONEncoder().encode(newPlace) {
            defaults.set(data, forKey: Self.placeKey)
            changed = true
        }
        if let newForecast, newForecast.cacheKey == newPlace.key,
           newForecast.fetchedAt > (forecast(for: newPlace)?.fetchedAt ?? 0) {
            save(newForecast)
            changed = true
        }
        return changed
    }
}
