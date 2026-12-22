import Foundation

/// The latest forecast of each place, saved on the device under the place's 3-decimal key. The app and
/// its alerts share it, so a place is loaded once.
struct ForecastCache {
    private static let key = "photopro-weather-cache-v2"
    private static let limit = 20

    let defaults: UserDefaults

    func all() -> [String: WeatherForecast] {
        guard let data = defaults.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode([String: WeatherForecast].self, from: data) else { return [:] }
        return saved
    }

    func save(_ forecast: WeatherForecast) {
        var saved = all()
        saved[forecast.cacheKey] = forecast
        if saved.count > Self.limit {
            let newest = saved.sorted { $0.value.fetchedAt > $1.value.fetchedAt }.prefix(Self.limit)
            saved = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: Self.key) }
    }
}
