import Foundation

/// The place and scoring rules the widgets need.
struct WidgetPlace: Codable, Equatable, Sendable {
    var name: String
    var latitude: Double
    var longitude: Double
    /// `nil` until known: the widgets then use the forecast's zone.
    var timeZoneIdentifier: String?
    var timeFormat: TimeFormat
    /// Optional for widgets last updated by an earlier release.
    var scoringRules: ScoringRules? = nil

    var rules: ScoringRules {
        guard let scoringRules, scoringRules.isValid else { return .standard }
        return scoringRules
    }

    var key: String { LocationKey.make(latitude: latitude, longitude: longitude) }
}

extension WidgetPlace {
    // A malformed or newer set of rules must not make the saved place unreadable.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        latitude = try values.decode(Double.self, forKey: .latitude)
        longitude = try values.decode(Double.self, forKey: .longitude)
        timeZoneIdentifier = try values.decodeIfPresent(String.self, forKey: .timeZoneIdentifier)
        timeFormat = try values.decode(TimeFormat.self, forKey: .timeFormat)
        scoringRules = try? values.decodeIfPresent(ScoringRules.self, forKey: .scoringRules)
    }
}

/// What the app hands to its widgets: the current place and its forecast, in storage only the two can
/// open. Saved places and the preset library stay in the app.
struct WidgetData {
    static let group = "group.com.cesarcouto.PhotoPro"
    static let widgetKind = "PhotoProLight"

    /// After a forecast that could not be loaded. iOS allows a widget a few dozen updates a day.
    private static let retryDelay: TimeInterval = 3600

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

    /// The drawings of a widget for the next day and when to make new ones, or `nil` without a place. Loads
    /// a forecast first when the saved one is more than three hours old.
    func timeline(
        load: (Double, Double) async throws -> WeatherForecast = { try await WeatherService.fetchForecast(latitude: $0, longitude: $1) }
    ) async -> (snapshots: [LightSnapshot], refresh: Date)? {
        guard let place else { return nil }
        var forecast = forecast(for: place)
        if forecast?.isWithin(WeatherForecast.refreshAge, at: .now) != true, let newer = try? await load(place.latitude, place.longitude) {
            forecast = newer
            // The app may have moved on to another place while this loaded.
            if self.place?.key == place.key, newer.fetchedAt > (self.forecast(for: place)?.fetchedAt ?? 0) { save(newer) }
        }
        // A scoring change during the download must not restore a previous configuration.
        guard let current = self.place else { return nil }
        let saved = self.forecast(for: current)
        if current.key != place.key || (saved?.fetchedAt ?? 0) > (forecast?.fetchedAt ?? 0) { forecast = saved }
        // Only now: a drawing from before the forecast was loaded would show none of its scores.
        let now = Date.now
        let snapshots = LightSnapshot.instants(place: current, forecast: forecast, from: now).map {
            LightSnapshot(place: current, forecast: forecast, at: $0)
        }
        let expiry = forecast.map { Date(timeIntervalSince1970: $0.fetchedAt + WeatherForecast.refreshAge) } ?? now
        return (snapshots, max(expiry, now.addingTimeInterval(Self.retryDelay)))
    }
}
