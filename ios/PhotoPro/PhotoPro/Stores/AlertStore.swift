import Foundation
import Observation

/// Keeps the alerts iOS will send in step with the places, the forecasts and the settings. Every
/// refresh plans them all again, so a worse forecast also takes back an alert not sent yet.
@MainActor
@Observable
final class AlertStore {
    /// What a plan depends on besides the settings.
    struct Context: Equatable {
        /// The place the app shows, or `nil` while its time zone is still being looked up.
        var current: SavedLocation?
        var saved: [SavedLocation]
        var timeFormat: TimeFormat

        init(current: SavedLocation?, saved: [SavedLocation], timeFormat: TimeFormat) {
            self.current = current
            self.saved = saved
            self.timeFormat = timeFormat
        }

        @MainActor
        init(location: LocationStore, settings: SettingsStore) {
            self.init(
                current: location.isResolvingTimeZone ? nil : SavedLocation(
                    id: "current", name: location.displayName, latitude: location.latitude, longitude: location.longitude,
                    timeZoneIdentifier: location.timeZoneIdentifier
                ),
                saved: location.savedLocations, timeFormat: settings.timeFormat
            )
        }
    }

    private(set) var settings: AlertSettings
    /// Whether iOS may show the alerts; `nil` until the user has been asked.
    private(set) var isAllowed: Bool?

    /// Whether iOS may show the golden hour countdown, which has a permission of its own.
    private(set) var isCountdownAllowed = true

    /// The alerts are on and iOS shows them.
    var isActive: Bool { settings.isOn && isAllowed == true }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let cache: ForecastCache
    @ObservationIgnored private let center: any AlertCenter
    @ObservationIgnored private let countdowns: any CountdownCenter
    @ObservationIgnored private let load: WeatherStore.Loader
    /// When each evening's and morning's good light alert is sent, to send no second one after it.
    @ObservationIgnored private var goodLightDates: [String: Date]

    private static let settingsKey = "photopro-alerts"
    private static let goodLightKey = "photopro-alerts-good-light"
    private static let countdownKey = "photopro-countdowns"

    init(
        defaults: UserDefaults = .standard, center: any AlertCenter = SystemAlertCenter(),
        countdowns: any CountdownCenter = SystemCountdownCenter(),
        load: @escaping WeatherStore.Loader = { try await WeatherService.fetchForecast(latitude: $0, longitude: $1) }
    ) {
        self.defaults = defaults
        self.center = center
        self.countdowns = countdowns
        self.load = load
        cache = ForecastCache(defaults: defaults)
        settings = defaults.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(AlertSettings.self, from: $0) } ?? AlertSettings()
        goodLightDates = defaults.dictionary(forKey: Self.goodLightKey) as? [String: Date] ?? [:]
    }

    // MARK: - Settings

    func update(_ change: (inout AlertSettings) -> Void) {
        var changed = settings
        change(&changed)
        guard changed != settings else { return }
        settings = changed
        if let data = try? JSONEncoder().encode(changed) { defaults.set(data, forKey: Self.settingsKey) }
    }

    /// The first time, iOS asks the user. If they decline, the switch goes back off.
    func setOn(_ on: Bool) async {
        guard on else { return update { $0.isOn = false } }
        let allowed = await center.askPermission()
        isAllowed = allowed
        update { $0.isOn = allowed }
    }

    /// The user can change the permission in iPhone Settings at any time.
    func checkPermission() async {
        isAllowed = await center.isAllowed()
        isCountdownAllowed = countdowns.isAvailable
    }

    // MARK: - Planning

    /// - Parameter inBackground: also loads the current place's forecast, which `WeatherStore` does while
    ///   the app is open, and sends an alert whose time has just passed.
    func refresh(_ context: Context, inBackground: Bool = false, now: Date = Date()) async {
        await checkPermission()
        guard !Task.isCancelled else { return }
        guard settings.isOn else {
            remember([], now: now)
            return await center.schedule([])
        }
        // Until the new place's time zone is known, the alerts already waiting stay.
        guard isActive, let shown = context.current else { return }
        let settings = settings
        let current = place(shown, savedID: nil)
        var watched: [AlertPlace] = []
        if settings.goodLight {
            let chosen = context.saved.filter { settings.savedPlaceIDs.contains($0.id) }
            if settings.currentPlace {
                watched.append(inBackground ? await withForecast(current, now: now) : current)
            }
            for saved in chosen {
                guard !Task.isCancelled else { return }
                let place = place(saved, savedID: saved.id)
                // The current place may be a saved one too: it counts once.
                guard !watched.contains(where: { Self.key($0) == Self.key(place) }) else { continue }
                watched.append(await withForecast(place, now: now))
            }
        }

        let sent = Set(goodLightDates.filter { $0.value <= now }.keys)
        let plan = await Self.plan(
            settings: settings, watched: watched, current: current, sentDays: sent, catchUp: inBackground,
            format: context.timeFormat, now: now
        )
        guard !Task.isCancelled else { return }
        await center.schedule(plan.goodLight + plan.others)
        remember(plan.goodLight, now: now)
    }

    /// A year of eclipses and moonrises takes a moment, so it is worked out off the main thread.
    @concurrent
    private static func plan(
        settings: AlertSettings, watched: [AlertPlace], current: AlertPlace, sentDays: Set<String>, catchUp: Bool,
        format: TimeFormat, now: Date
    ) async -> (goodLight: [PlannedAlert], others: [PlannedAlert]) {
        let goodLight = AlertPlanner.goodLight(
            places: watched, minimumScore: settings.minimumScore, sunrises: settings.sunrises, sentDays: sentDays,
            catchUp: catchUp, format: format, now: now
        )
        var others: [PlannedAlert] = []
        if settings.rareEvents { others += AlertPlanner.rareEvents(at: current, format: format, now: now) }
        if settings.goldenHour { others += AlertPlanner.goldenHours(at: current, format: format, now: now) }
        return (goodLight, others)
    }

    private func remember(_ goodLight: [PlannedAlert], now: Date) {
        let sent = goodLightDates.filter { $0.value <= now && $0.value > now.addingTimeInterval(-3 * 86_400) }
        let planned = goodLight.map { ($0.id.replacingOccurrences(of: "goodLight-", with: ""), $0.fireDate) }
        goodLightDates = sent.merging(planned) { $1 }
        defaults.set(goodLightDates, forKey: Self.goodLightKey)
    }

    // MARK: - Golden hour countdown

    /// When the countdown on screen, or the next one, ends.
    var nextCountdownEnd: Date? { countdowns.planned.map(\.golden.end).min() }

    /// Plans the countdowns of the coming days and removes those that are over or of another place.
    /// - Parameter inBackground: iOS does not let the app plan new ones then.
    func refreshCountdown(_ context: Context, inBackground: Bool = false, now: Date = Date()) async {
        isCountdownAllowed = countdowns.isAvailable
        var wanted: [GoldenHourCountdown] = []
        if settings.countdown {
            // Until the new place's time zone is known, the countdowns already waiting stay.
            guard let shown = context.current else { return }
            wanted = GoldenHourCountdown.upcoming(
                at: place(shown, savedID: nil), mornings: settings.morningCountdown, format: context.timeFormat, now: now
            )
        }
        let planned = countdowns.planned
        let outdated = planned.filter { !wanted.contains(where: $0.isSame) }
        // One that is gone although its time has not passed was swiped away: it does not come back. One
        // taken away here does, when its place is shown again.
        var starts = settings.countdown ? defaults.array(forKey: Self.countdownKey) as? [Date] ?? [] : []
        starts.removeAll { start in
            start < now.addingTimeInterval(-86_400) || outdated.contains { abs($0.golden.start.timeIntervalSince(start)) < 60 }
        }
        defaults.set(starts, forKey: Self.countdownKey)
        for countdown in outdated { await countdowns.remove(countdown) }
        for countdown in planned where countdown.golden.start <= now && !outdated.contains(countdown) {
            await countdowns.followToEnd(countdown)
        }
        guard !inBackground, !Task.isCancelled else { return }

        for countdown in wanted where !planned.contains(where: countdown.isSame) {
            let known = starts.contains { abs($0.timeIntervalSince(countdown.golden.start)) < 60 }
            guard !known || countdown.appears > now else { continue }
            guard countdowns.plan(countdown, now: now) else { break }
            if !known { starts.append(countdown.golden.start) }
        }
        defaults.set(starts, forKey: Self.countdownKey)
    }

    // MARK: - Forecasts

    private static func key(_ place: AlertPlace) -> String {
        LocationKey.make(latitude: place.latitude, longitude: place.longitude)
    }

    private func place(_ saved: SavedLocation, savedID: String?) -> AlertPlace {
        AlertPlace(
            savedPlaceID: savedID, name: saved.name, latitude: saved.latitude, longitude: saved.longitude,
            timeZoneIdentifier: saved.timeZoneIdentifier,
            forecast: cache.all()[LocationKey.make(latitude: saved.latitude, longitude: saved.longitude)]
        )
    }

    /// Loads the forecast if the saved one is more than three hours old. If that fails, the saved one
    /// still counts until it is a day old.
    private func withForecast(_ place: AlertPlace, now: Date) async -> AlertPlace {
        if place.forecast?.isWithin(WeatherForecast.refreshAge, at: now) == true { return place }
        guard let forecast = try? await load(place.latitude, place.longitude) else { return place }
        cache.save(forecast)
        var place = place
        place.forecast = forecast
        return place
    }
}
