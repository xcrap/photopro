import Foundation
import Observation

private let cacheTTL: TimeInterval = 3 * 60 * 60
private let maxCachedLocations = 10
private let cacheStorageKey = "photopro-weather-cache-v2"

/// Only the active location can publish scores. Manual refresh and automatic checks share
/// a request, so changing locations cannot leave a previous request in charge of loading state.
@MainActor
@Observable
final class WeatherStore {
    typealias Loader = @Sendable (Double, Double) async throws -> WeatherForecast
    private let defaults: UserDefaults
    private let load: Loader

    private(set) var forecast: WeatherForecast?
    private(set) var dailyScores: [DailyPhotoScore] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var lastUpdated: Date?
    private(set) var isStale = false

    @ObservationIgnored private var currentKey: String?
    @ObservationIgnored private var resolvedZone: TimeZone?
    @ObservationIgnored private var request: Task<WeatherForecast, Error>?
    @ObservationIgnored private var scoredHour: Date?
    @ObservationIgnored private var scoredZone: TimeZone?

    init(
        latitude: Double? = nil, longitude: Double? = nil, timeZone: TimeZone? = nil,
        defaults: UserDefaults = .standard, load: @escaping Loader = {
            try await WeatherService.fetchForecast(latitude: $0, longitude: $1)
        }
    ) {
        self.defaults = defaults
        self.load = load
        defaults.removeObject(forKey: "photopro-weather-cache-v1")
        if let latitude, let longitude {
            prepare(latitude: latitude, longitude: longitude, timeZone: timeZone)
        }
    }

    // MARK: - Cache

    private func readCache() -> [String: WeatherForecast] {
        guard let data = defaults.data(forKey: cacheStorageKey),
              let cache = try? JSONDecoder().decode([String: WeatherForecast].self, from: data) else {
            return [:]
        }
        return cache
    }

    private func writeCache(_ forecast: WeatherForecast) {
        var cache = readCache()
        cache[forecast.cacheKey] = forecast
        if cache.count > maxCachedLocations {
            let keep = cache
                .sorted { $0.value.fetchedAt > $1.value.fetchedAt }
                .prefix(maxCachedLocations)
            cache = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }

        if let data = try? JSONEncoder().encode(cache) {
            defaults.set(data, forKey: cacheStorageKey)
        }
    }

    /// Synchronously switch locations and remove elapsed hours before any network wait.
    /// The resolved coordinate zone has priority over the weather model's zone.
    func prepare(latitude: Double, longitude: Double, timeZone: TimeZone?, now: Date = Date()) {
        let key = LocationKey.make(latitude: latitude, longitude: longitude)
        resolvedZone = timeZone
        if currentKey != key {
            request?.cancel()
            request = nil
            isLoading = false
            currentKey = key
            error = nil
            apply(readCache()[key], now: now)
        } else {
            rescore(now: now)
        }
    }

    private func apply(_ value: WeatherForecast?, now: Date) {
        forecast = value
        lastUpdated = value.map { Date(timeIntervalSince1970: $0.fetchedAt) }
        scoredHour = nil
        if value == nil { dailyScores = [] }
        rescore(now: now)
    }

    private func rescore(now: Date) {
        guard let forecast, let lastUpdated else {
            isStale = false
            return
        }
        let age = now.timeIntervalSince(lastUpdated)
        isStale = age < 0 || age >= cacheTTL
        let zone = resolvedZone ?? forecast.timeZone
        let hour = AstroDateHelper.calendar(for: zone).dateInterval(of: .hour, for: now)?.start ?? now
        guard hour != scoredHour || zone != scoredZone else { return }
        scoredHour = hour
        scoredZone = zone
        dailyScores = WeatherScoring.buildDailyPhotoScores(forecast, now: now, timeZone: zone)
    }

    /// Wake on the next local hour or cache expiry. A failed fetch retries within 30 minutes.
    /// A failed manual refresh does not wake the loop: its warning clears at the check already
    /// scheduled, at most an hour later.
    func nextCheck(after now: Date, timeZone: TimeZone) -> TimeInterval {
        let calendar = AstroDateHelper.calendar(for: timeZone)
        let untilHour = calendar.dateInterval(of: .hour, for: now)?.end.timeIntervalSince(now) ?? 3600
        let remaining = (lastUpdated?.addingTimeInterval(cacheTTL).timeIntervalSince(now) ?? 0)
        let delay = remaining > 0 && !isStale && error == nil ? remaining : 30 * 60
        return max(1, min(untilHour, delay))
    }

    // MARK: - Fetch

    func fetchForecast(
        latitude: Double, longitude: Double, force: Bool = false, timeZone: TimeZone? = nil
    ) async {
        guard !Task.isCancelled else { return }
        prepare(latitude: latitude, longitude: longitude, timeZone: timeZone)
        guard force || forecast == nil || isStale else {
            // The saved forecast is still fresh, so an earlier failed refresh needs no warning.
            error = nil
            return
        }
        if let request {
            _ = await request.result
            return
        }

        let pending = Task { [load] in try await load(latitude, longitude) }
        request = pending
        isLoading = true
        error = nil

        let result = await pending.result
        // Identity also protects a rapid A → B → A switch.
        guard request == pending else { return }
        request = nil
        isLoading = false

        switch result {
        case .success(let value):
            apply(value, now: Date())
            writeCache(value)
        case .failure(let failure):
            rescore(now: Date())
            guard !(failure is CancellationError) else { return }
            error = forecast == nil ? failure.localizedDescription : "Live weather unavailable. Showing cached forecast."
        }
    }

    // MARK: - Score Helpers

    /// Keep a saved score useful offline while making its age clear at the point of use.
    func forecastWarning(format: TimeFormat, timeZone: TimeZone) -> String? {
        guard let lastUpdated, isStale || error != nil else { return nil }
        let timestamp = Formatting.formatDateTime(lastUpdated, format: format, timeZone: timeZone)
        let prefix = error == nil ? "" : "Live weather unavailable. "
        return "\(prefix)Saved forecast from \(timestamp)"
    }

    func getScoreForTime(_ time: Date, profile: WeatherProfile, moonIllumination: Double? = nil) -> ScoredConditions? {
        guard let forecast else { return nil }
        return WeatherScoring.getScoreForTime(forecast: forecast, time: time, profile: profile, moonIllumination: moonIllumination)
    }

    func getTopDays(count: Int) -> [DailyPhotoScore] {
        Array(
            dailyScores
                .filter { WeatherScoring.isGoodWeather($0.score) }
                .sorted { $0.score > $1.score }
                .prefix(count)
        )
        .sorted { $0.displayDate < $1.displayDate }
    }
}
