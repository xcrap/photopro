import Foundation

/// The latest forecast of each place, saved on the device under the place's 3-decimal key. The app and
/// its alerts share it, so a place is loaded once.
struct ForecastCache {
    private static let key = "photopro-weather-cache-v2"
    /// Older forecasts than `trustedAge` are only kept for this many places.
    private static let limit = 20

    let defaults: UserDefaults

    func all() -> [String: WeatherForecast] {
        guard let data = (try? StoredData.value(forKey: Self.key, in: defaults)) as? Data,
              let saved = try? JSONDecoder().decode([String: WeatherForecast].self, from: data) else { return [:] }
        return saved
    }

    /// A clock correction can put a saved forecast in the future. It must not
    /// hide a valid download or stand in for a nearby place.
    func all(at now: Date) -> [String: WeatherForecast] {
        all().filter { $0.value.fetchedAt <= now.timeIntervalSince1970 }
    }

    /// The widgets load forecasts too. The scores and alerts then use the same one.
    func adopt(_ forecast: WeatherForecast?, now: Date = .now) {
        guard let forecast, forecast.fetchedAt <= now.timeIntervalSince1970,
              forecast.fetchedAt > (all(at: now)[forecast.cacheKey]?.fetchedAt ?? 0) else { return }
        save(forecast, now: now)
    }

    func save(_ forecast: WeatherForecast, now: Date = Date()) {
        var saved = all()
        saved[forecast.cacheKey] = forecast
        // Never one from the last day: with alerts for more places than the limit, each forecast would push
        // out another that is still in use.
        let old = saved.values.sorted { $0.fetchedAt > $1.fetchedAt }.dropFirst(Self.limit)
        for forecast in old where !forecast.isWithin(WeatherForecast.trustedAge, at: now) { saved[forecast.cacheKey] = nil }
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: Self.key) }
    }
}
