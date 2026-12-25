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
    /// An earlier forecast or the previous nearby pin, used only without a better source.
    var fallbackTimeZoneIdentifier: String? = nil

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
        name = SavedLocation.publicName(try values.decode(String.self, forKey: .name))
        latitude = try values.decode(Double.self, forKey: .latitude)
        longitude = try values.decode(Double.self, forKey: .longitude)
        timeZoneIdentifier = try values.decodeIfPresent(String.self, forKey: .timeZoneIdentifier)
        fallbackTimeZoneIdentifier = try values.decodeIfPresent(String.self, forKey: .fallbackTimeZoneIdentifier)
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

    /// Ignore another place's forecast and a timestamp made invalid by a clock correction.
    func forecast(for place: WidgetPlace, at now: Date = .now) -> WeatherForecast? {
        guard let data = defaults.data(forKey: Self.forecastKey),
              let forecast = try? JSONDecoder().decode(WeatherForecast.self, from: data),
              forecast.cacheKey == place.key, forecast.fetchedAt <= now.timeIntervalSince1970 else { return nil }
        return forecast
    }

    @discardableResult
    private func saveIfNewer(_ candidate: WeatherForecast, for place: WidgetPlace, now: Date) -> Bool {
        guard candidate.cacheKey == place.key, candidate.fetchedAt <= now.timeIntervalSince1970,
              candidate.fetchedAt > (forecast(for: place, at: now)?.fetchedAt ?? 0),
              let data = try? JSONEncoder().encode(candidate) else { return false }
        defaults.set(data, forKey: Self.forecastKey)
        return true
    }

    /// Saves what the app shows. A widget may have loaded a newer forecast itself, which stays.
    /// - Returns: whether anything changed, so the widgets need to be drawn again.
    func publish(_ newPlace: WidgetPlace, forecast newForecast: WeatherForecast?, now: Date = .now) -> Bool {
        var changed = false
        if place != newPlace, let data = try? JSONEncoder().encode(newPlace) {
            defaults.set(data, forKey: Self.placeKey)
            changed = true
        }
        guard let newForecast else { return changed }
        return saveIfNewer(newForecast, for: newPlace, now: now) || changed
    }

    /// The drawings of a widget for the next day and when to make new ones, or `nil` without a place. Loads
    /// a forecast first when the saved one is more than three hours old.
    func timeline(
        load: (Double, Double) async throws -> WeatherForecast = { try await WeatherService.fetchForecast(latitude: $0, longitude: $1) }
    ) async -> (snapshots: [LightSnapshot], refresh: Date)? {
        guard let place else { return nil }
        if forecast(for: place)?.isWithin(WeatherForecast.refreshAge, at: .now) != true,
           let newer = try? await load(place.latitude, place.longitude), self.place?.key == place.key {
            saveIfNewer(newer, for: place, now: .now)
        }
        // The app may have changed place, rules or forecast during the download.
        guard let current = self.place else { return nil }
        let now = Date.now
        let forecast = self.forecast(for: current, at: now)
        let snapshots = LightSnapshot.instants(place: current, forecast: forecast, from: now).map {
            LightSnapshot(place: current, forecast: forecast, at: $0)
        }
        let expiry = forecast.map { Date(timeIntervalSince1970: $0.fetchedAt + WeatherForecast.refreshAge) } ?? now
        return (snapshots, max(expiry, now.addingTimeInterval(Self.retryDelay)))
    }
}
