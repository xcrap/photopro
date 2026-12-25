import CoreLocation
import Foundation
import Observation

/// Without a forecast of its own, a spot shows the nearest one saved up to this many metres away.
private let nearbyDistance: CLLocationDistance = 5_000
private let reconnectSettle: TimeInterval = 2
private let reconnectSpacing: TimeInterval = 30

/// Only the active location can publish scores. Manual refresh and automatic checks share
/// a request, so changing locations cannot leave a previous request in charge of loading state.
@MainActor
@Observable
final class WeatherStore {
    typealias Loader = @Sendable (Double, Double) async throws -> WeatherForecast
    private let cache: ForecastCache
    private let load: Loader

    private(set) var rules = ScoringRules.standard
    private(set) var forecast: WeatherForecast?
    private(set) var dailyScores: [DailyPhotoScore] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var lastUpdated: Date?
    private(set) var isStale = false
    /// Metres to the spot `forecast` was saved for, when that is not the current one. Such a forecast
    /// is never fresh, and its time zone says nothing about this spot.
    private(set) var borrowedFrom: CLLocationDistance?

    @ObservationIgnored private var currentKey: String?
    @ObservationIgnored private var resolvedZone: TimeZone?
    @ObservationIgnored private var request: Task<WeatherForecast, Error>?
    @ObservationIgnored private var lastRequest: Date?
    /// How long `dailyScores` hold.
    @ObservationIgnored private var scoredPeriod: Range<Date>?
    @ObservationIgnored private var scoredZone: TimeZone?

    init(
        latitude: Double? = nil, longitude: Double? = nil, timeZone: TimeZone? = nil,
        defaults: UserDefaults = .standard, load: @escaping Loader = {
            try await WeatherService.fetchForecast(latitude: $0, longitude: $1)
        }
    ) {
        cache = ForecastCache(defaults: defaults)
        self.load = load
        let oldCache = "photopro-weather-cache-v1"
        if defaults.object(forKey: oldCache) != nil { defaults.removeObject(forKey: oldCache) }
        if let latitude, let longitude {
            prepare(latitude: latitude, longitude: longitude, timeZone: timeZone)
        }
    }

    // MARK: - Cache

    /// The nearest saved forecast that still has hours ahead.
    private func nearbyForecast(
        _ latitude: Double, _ longitude: Double, in saved: [String: WeatherForecast], now: Date
    ) -> (forecast: WeatherForecast, distance: CLLocationDistance)? {
        let here = CLLocation(latitude: latitude, longitude: longitude)
        return saved.values
            .filter { ($0.hourly.time.last ?? 0) >= now.timeIntervalSince1970 }
            .map { ($0, here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))) }
            .filter { $0.1 <= nearbyDistance }
            .min { $0.1 < $1.1 }
    }

    /// Synchronously switch locations and remove elapsed hours before any network wait.
    /// The resolved coordinate zone has priority over the weather model's zone.
    func prepare(latitude: Double, longitude: Double, timeZone: TimeZone?, now: Date = Date()) {
        let key = LocationKey.make(latitude: latitude, longitude: longitude)
        resolvedZone = timeZone
        let moved = currentKey != key
        if moved {
            request?.cancel()
            request = nil
            isLoading = false
            currentKey = key
            error = nil
        }
        let saved = cache.all(at: now)
        if moved || (forecast?.fetchedAt ?? 0) > now.timeIntervalSince1970 {
            if let own = saved[key] {
                apply(own, now: now)
            } else {
                let nearby = nearbyForecast(latitude, longitude, in: saved, now: now)
                apply(nearby?.forecast, borrowedFrom: nearby?.distance, now: now)
            }
        } else if let own = saved[key],
                  borrowedFrom != nil || forecast == nil || own.fetchedAt > (forecast?.fetchedAt ?? 0) {
            // A widget or background alert may have newer data even while ours is still fresh.
            apply(own, now: now)
        } else {
            rescore(now: now)
        }
    }

    private func apply(_ value: WeatherForecast?, borrowedFrom distance: CLLocationDistance? = nil, now: Date) {
        forecast = value
        borrowedFrom = distance
        lastUpdated = value.map { Date(timeIntervalSince1970: $0.fetchedAt) }
        scoredPeriod = nil
        if value == nil { dailyScores = [] }
        rescore(now: now)
    }

    /// The raw forecast stays valid when the photographer changes their scoring preferences.
    func useRules(_ rules: ScoringRules, now: Date = Date()) {
        guard rules != self.rules else { return }
        self.rules = rules
        scoredPeriod = nil
        rescore(now: now)
    }

    private func rescore(now: Date) {
        guard let forecast, let lastUpdated else {
            isStale = false
            return
        }
        let age = now.timeIntervalSince(lastUpdated)
        isStale = borrowedFrom != nil || age < 0 || age >= WeatherForecast.refreshAge
        // Without a zone the screens use the device's, so a borrowed forecast is grouped in that one.
        let zone = resolvedZone ?? (borrowedFrom == nil ? forecast.timeZone : .current)
        guard scoredPeriod?.contains(now) != true || zone != scoredZone else { return }
        scoredZone = zone
        dailyScores = WeatherScoring.buildDailyPhotoScores(forecast, now: now, timeZone: zone, rules: rules)
        scoredPeriod = now..<nextChange(after: now)
    }

    /// When the next forecast hour starts, or before that a sunrise or sunset is over.
    private func nextChange(after now: Date) -> Date {
        dailyScores.flatMap(\.windows).map(\.end).filter { $0 > now }
            .reduce(WeatherForecast.hourStart(of: now).addingTimeInterval(3600), min)
    }

    /// Wake when the scores change or the cache expires. A failed fetch retries within 30 minutes.
    /// A failed manual refresh does not wake the loop: its warning clears at the check already
    /// scheduled, at most an hour later.
    func nextCheck(after now: Date) -> TimeInterval {
        let remaining = (lastUpdated?.addingTimeInterval(WeatherForecast.refreshAge).timeIntervalSince(now) ?? 0)
        let delay = remaining > 0 && !isStale && error == nil ? remaining : 30 * 60
        return max(1, min(nextChange(after: now).timeIntervalSince(now), delay))
    }

    /// How long to wait once the connection is back: it needs a moment to settle, and a link that
    /// keeps dropping must not cause a request each time.
    func reconnectDelay(after now: Date) -> TimeInterval {
        let spacing = lastRequest.map { reconnectSpacing - now.timeIntervalSince($0) } ?? 0
        return min(reconnectSpacing, max(reconnectSettle, spacing))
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
        lastRequest = Date()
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
            cache.save(value)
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
        let place = borrowedFrom.map {
            " for a spot \($0 < 1_000 ? "less than 1 km" : Formatting.formatDistance($0 / 1_000)) away"
        } ?? ""
        return "\(prefix)Saved forecast from \(timestamp)\(place)"
    }

    func getScoreForTime(_ time: Date, profile: WeatherProfile) -> ScoredConditions? {
        guard let forecast else { return nil }
        return WeatherScoring.getScoreForTime(forecast: forecast, time: time, profile: profile, rules: rules)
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

/// Tells a connection that came back from one that was there all along.
struct ConnectionReturn {
    private var wasOffline = false

    mutating func isBack(online: Bool) -> Bool {
        defer { wasOffline = !online }
        return online && wasOffline
    }
}
