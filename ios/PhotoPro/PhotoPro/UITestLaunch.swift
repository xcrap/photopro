#if DEBUG
import Foundation

/// The app as the UI tests launch it, with `-uiTesting`: nothing kept from an earlier run, New York
/// with GPS off, and a forecast and skyline made here instead of downloaded. Only MapKit's map and
/// place search still use the network. Adding `-liveForecast` asks Open-Meteo for the forecast.
@MainActor
enum UITestLaunch {
    static let isActive = ProcessInfo.processInfo.arguments.contains("-uiTesting")

    /// Apart from the app's own preferences, and empty at every launch.
    private static let defaults: UserDefaults = {
        let suite = "photopro-ui-tests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }()

    /// With nothing stored, the store starts in New York with its time zone.
    static func locationStore() -> LocationStore {
        let store = LocationStore(defaults: defaults, usesGPS: false, reverseGeocode: { _, _ in nil })
        store.setGpsEnabled(false)
        return store
    }

    static func settingsStore() -> SettingsStore {
        let store = SettingsStore(defaults: defaults)
        store.timeFormat = .twelveHour
        return store
    }

    static func weatherStore(for location: LocationStore) -> WeatherStore {
        let live = ProcessInfo.processInfo.arguments.contains("-liveForecast")
        return WeatherStore(
            latitude: location.latitude, longitude: location.longitude, timeZone: location.timeZone, defaults: defaults
        ) { latitude, longitude in
            live ? try await WeatherService.fetchForecast(latitude: latitude, longitude: longitude)
                : forecast(latitude: latitude, longitude: longitude, now: Date())
        }
    }

    static func horizonStore() -> HorizonStore {
        HorizonStore(defaults: defaults) { latitude, longitude in
            let rays = HorizonProfile.rayCount
            return HorizonProfile(
                latitude: latitude, longitude: longitude, elevation: 10,
                angles: Array(repeating: 1, count: rays), distances: Array(repeating: 2_000, count: rays),
                sea: Array(repeating: false, count: rays)
            )
        }
    }

    /// Alerts and countdowns are always allowed and never reach iOS, so no test meets its permission dialog.
    static func alertStore() -> AlertStore {
        AlertStore(defaults: defaults, center: SilentAlertCenter(), countdowns: SilentCountdownCenter()) { latitude, longitude in
            forecast(latitude: latitude, longitude: longitude, now: Date())
        }
    }

    private struct SilentAlertCenter: AlertCenter {
        func isAllowed() async -> Bool? { true }
        func askPermission() async -> Bool { true }
        func schedule(_ alerts: [PlannedAlert], preserving events: PendingEvents?) async -> Set<String> { Set(alerts.map(\.id)) }
    }

    private struct SilentCountdownCenter: CountdownCenter {
        let isAvailable = true
        let planned: [GoldenHourCountdown] = []
        func plan(_ countdown: GoldenHourCountdown, now: Date) -> Bool { true }
        func followToEnd(_ countdown: GoldenHourCountdown) async {}
        func remove(_ countdown: GoldenHourCountdown) async {}
    }

    /// Adding `-openAlert` starts the app as the tap on an alert for 18:00 New York time does.
    static func openAlert(with router: AlertRouter) {
        guard ProcessInfo.processInfo.arguments.contains("-openAlert") else { return }
        let zone = TimeZone(identifier: "America/New_York")!
        let time = AstroDateHelper.localNoon(for: Date(), in: zone).addingTimeInterval(6 * 3600)
        router.open(AlertTarget(page: .sun, time: time))
    }

    /// Eight days from local midnight, like Open-Meteo's: high cloud by day, clear nights, and low
    /// cloud that changes from day to day so the scores differ.
    nonisolated static func forecast(latitude: Double, longitude: Double, now: Date) -> WeatherForecast {
        let zone = TimeZone(identifier: "America/New_York")!
        let start = AstroDateHelper.localMidnight(for: now, in: zone).timeIntervalSince1970
        let lowCloud = [20, 5, 40, 0, 60, 30, 10, 50]
        let hours = 0..<(lowCloud.count * 24)
        let low = hours.map { lowCloud[$0 / 24] }
        let high = hours.map { (7..<21).contains($0 % 24) ? 50 : 0 }
        return WeatherForecast(
            latitude: latitude, longitude: longitude, timezone: zone.identifier,
            hourly: .init(
                time: hours.map { start + Double($0) * 3600 },
                windSpeed10m: hours.map { _ in 8 },
                cloudCover: zip(low, high).map { max($0, $1) },
                cloudCoverLow: low,
                cloudCoverMid: hours.map { _ in 0 },
                cloudCoverHigh: high,
                relativeHumidity2m: hours.map { _ in 60 }
            ),
            fetchedAt: now.timeIntervalSince1970
        )
    }
}
#endif
