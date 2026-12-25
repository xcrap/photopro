import Foundation
import Observation

/// Keeps the alerts iOS will send in step with the places, the forecasts and the settings. Every
/// refresh plans them all again, so a worse forecast also takes back an alert not sent yet.
@MainActor
@Observable
final class AlertStore {
    /// What a plan depends on besides the settings.
    struct Context: Equatable {
        /// A pin can be used to load a forecast even before its time zone is known.
        var current: SavedLocation?
        var isResolvingTimeZone = false
        var fallbackTimeZoneIdentifier: String?
        var publicLabel: String?
        var saved: [SavedLocation]
        var timeFormat: TimeFormat
        var rules = ScoringRules.standard
        /// The name of `current` is about to be replaced: it is still being looked up.
        var isNaming = false

        init(current: SavedLocation?, saved: [SavedLocation], timeFormat: TimeFormat, isNaming: Bool = false) {
            self.current = current
            self.saved = saved
            self.timeFormat = timeFormat
            self.isNaming = isNaming
        }

        @MainActor
        init(location: LocationStore, settings: SettingsStore) {
            self.init(
                current: SavedLocation(
                    id: "current", name: location.name ?? "", latitude: location.latitude, longitude: location.longitude,
                    timeZoneIdentifier: location.coordinateTimeZoneIdentifier
                ),
                saved: location.savedLocations, timeFormat: settings.timeFormat, isNaming: location.isResolvingName
            )
            isResolvingTimeZone = location.isResolvingTimeZone
            publicLabel = location.publicPlaceName
            if location.coordinateTimeZoneIdentifier == nil { fallbackTimeZoneIdentifier = location.timeZoneIdentifier }
            rules = settings.activePreset.rules
        }
    }

    private(set) var settings = AlertSettings()
    /// Whether iOS may show the alerts; `nil` until the user has been asked.
    private(set) var isAllowed: Bool?

    /// Whether iOS may show the golden hour countdown, which has a permission of its own.
    private(set) var isCountdownAllowed = true

    /// The alerts are on and iOS shows them.
    var isActive: Bool { settings.isOn && isAllowed == true }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var isRead = false
    @ObservationIgnored private let cache: ForecastCache
    @ObservationIgnored private let center: any AlertCenter
    @ObservationIgnored private let countdowns: any CountdownCenter
    @ObservationIgnored private let load: WeatherStore.Loader
    /// How long a refresh waits for forecasts: a background run gets about 30 seconds in all.
    @ObservationIgnored private let loadingLimit: Duration
    /// When each alert is sent, to send no second one after it.
    @ObservationIgnored private var sendDates: [String: Date] = [:]
    /// Counts the refreshes: one of the app and one in the background can overlap, and the newer one counts.
    @ObservationIgnored private var refreshes = 0
    /// The latest refresh that actually changed the pending notifications.
    @ObservationIgnored private var scheduledRefresh = 0
    @ObservationIgnored private var countdownRefresh: Task<Void, Never>?

    /// Forecasts loaded at once.
    private static let downloads = 4
    private static let settingsKey = "photopro-alerts"
    private static let sendDatesKey = "photopro-alerts-good-light"
    private static let countdownKey = "photopro-countdowns"

    init(
        defaults: UserDefaults = .standard, storedIn file: URL? = nil, center: any AlertCenter = SystemAlertCenter(),
        countdowns: any CountdownCenter = SystemCountdownCenter(), loadingLimit: Duration = .seconds(20),
        load: @escaping WeatherStore.Loader = { try await WeatherService.fetchForecast(latitude: $0, longitude: $1) }
    ) {
        self.defaults = defaults
        self.file = file
        self.center = center
        self.countdowns = countdowns
        self.loadingLimit = loadingLimit
        self.load = load
        cache = ForecastCache(defaults: defaults)
        readStored()
    }

    /// Reads the stored settings, unless that is done. Until it succeeds nothing is planned: the alerts look
    /// switched off, which would take back those already waiting.
    /// - Returns: `false` while they are locked (see `StoredData`).
    @discardableResult
    func readStored() -> Bool {
        guard !isRead else { return true }
        do {
            let stored = try StoredData.value(forKey: Self.settingsKey, in: defaults, file: file) as? Data
            settings = stored.flatMap { try? JSONDecoder().decode(AlertSettings.self, from: $0) } ?? AlertSettings()
            sendDates = try StoredData.value(forKey: Self.sendDatesKey, in: defaults, file: file) as? [String: Date] ?? [:]
        } catch { return false }
        isRead = true
        return true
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

    /// When iOS should next run the app in the background, or `nil` when there is nothing to do.
    func nextRefresh(after now: Date = Date()) -> Date? {
        guard readStored() else { return now.addingTimeInterval(3600) }
        // Before iOS has been asked, `isAllowed` is nil. Only a refusal means that nothing is sent.
        let isOn = settings.isOn && isAllowed != false
        let wait: TimeInterval? = if isOn && settings.goodLight {
            WeatherForecast.refreshAge
        } else if isOn && (settings.goldenHour || settings.rareEvents) {
            // These are planned for weeks ahead.
            7 * 86_400
        } else {
            nil
        }
        return [wait.map(now.addingTimeInterval), nextCountdownEnd].compactMap { $0 }.min()
    }

    /// - Parameter inBackground: also loads the current place's forecast, which `WeatherStore` does while
    ///   the app is open, and sends an alert whose time has just passed.
    func refresh(
        _ context: Context, inBackground: Bool = false, now start: Date = Date(),
        resolvingWith location: LocationStore? = nil
    ) async {
        // An older SwiftUI task can finish awaiting a countdown after its replacement started.
        // Never let that cancelled task invalidate the replacement's plan.
        guard !Task.isCancelled, readStored() else { return }
        // Time goes on while forecasts load, and by hours when iOS suspends the app meanwhile.
        let offset = start.timeIntervalSinceNow
        func now() -> Date { Date(timeIntervalSinceNow: offset) }
        refreshes += 1
        let refresh = refreshes
        func isOutdated() -> Bool { Task.isCancelled || refresh != refreshes }

        func schedule(_ alerts: [PlannedAlert], preserving events: PendingEvents? = nil) async {
            // A newer schedule may finish while iOS is returning this one's result. Cancellation alone
            // does not undo requests iOS already accepted, so keep them until a plan replaces them.
            guard let taken = try? await center.schedule(alerts, preserving: events), refresh >= scheduledRefresh else { return }
            scheduledRefresh = refresh
            remember(alerts, taken: taken, now: now())
        }

        await checkPermission()
        guard !isOutdated() else { return }
        guard settings.isOn else {
            await schedule([])
            return
        }
        // The foreground observer runs again after geocoding. A cold background launch gets one pass.
        guard isActive, let shown = context.current, inBackground || !context.isResolvingTimeZone else { return }
        let settings = settings
        let forecasts = cache.all(at: now())
        var current = place(shown, savedID: nil, forecasts: forecasts, fallback: context.fallbackTimeZoneIdentifier)
        current.publicLabel = context.publicLabel
        /// Plans with the forecasts at hand and hands the plan to iOS.
        func apply(_ watched: [AlertPlace], catchUp: Bool, includeCurrent: Bool = true) async {
            let planned = now()
            let plan = await Self.plan(
                settings: settings, watched: watched, current: includeCurrent ? current : nil, sent: sendDates.filter { $0.value <= planned },
                catchUp: catchUp, format: context.timeFormat, now: planned, rules: context.rules
            )
            guard !isOutdated() else { return }
            // iOS has just sent those that came due meanwhile, from the plan before.
            let late = now()
            let alerts = plan.filter { $0.fireDate > late || sendDates[Self.key($0)].map { $0 > late } ?? true }
            await schedule(alerts, preserving: includeCurrent ? nil : PendingEvents(pin: shown, settings: settings))
        }
        var watched: [AlertPlace] = []
        if settings.goodLight {
            if settings.currentPlace { watched.append(current) }
            for saved in context.saved where settings.savedPlaceIDs.contains(saved.id) {
                let place = place(saved, savedID: saved.id, forecasts: forecasts)
                // The current place may be a saved one too: it counts once.
                guard !watched.contains(where: { Self.key($0) == Self.key(place) }) else { continue }
                watched.append(place)
            }
            if needsForecasts(watched, currentToo: inBackground, now: now()) {
                // Loading can take a while, and an alert that was just switched off must not come meanwhile.
                if !inBackground || current.timeZoneIdentifier != nil { await apply(watched, catchUp: false) }
                guard !isOutdated() else { return }
                let loaded = await loadForecasts(of: watched, currentToo: inBackground, now: now())
                guard !isOutdated() else { return }
                // A faster foreground request may have refreshed any of these places while the
                // slowest one loaded. Keep the latest forecast for both the cache and this plan.
                let finished = now()
                let saved = cache.all(at: finished)
                for index in watched.indices {
                    let key = Self.key(watched[index])
                    // A clock correction during the download can also invalidate the old copy.
                    watched[index].forecast = saved[key]
                    guard let fresh = loaded[index], fresh.cacheKey == key,
                          fresh.fetchedAt <= finished.timeIntervalSince1970 else { continue }
                    if let latest = watched[index].forecast, latest.fetchedAt >= fresh.fetchedAt { continue }
                    cache.save(fresh, now: finished)
                    watched[index].forecast = fresh
                }
                // A first forecast can supply the time zone for golden hour and rare events too.
                if let match = watched.first(where: { Self.key($0) == shown.key }) {
                    current.forecast = match.forecast
                }
            }
        }
        // The lookup runs alongside the downloads. Allow a short grace period for a cached or
        // fast forecast, without letting a stalled lookup consume the background task's budget.
        if inBackground {
            if let location {
                for _ in 0..<20 {
                    if !location.isResolvingTimeZone || current.placeTimeZone != nil { break }
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !isOutdated() else { return }
                }
                guard !isOutdated(), location.latitude == shown.latitude, location.longitude == shown.longitude else { return }
                current.timeZoneIdentifier = location.coordinateTimeZoneIdentifier
                current.fallbackTimeZoneIdentifier = location.timeZoneIdentifier
                current.name = location.name ?? ""
                current.publicLabel = location.publicPlaceName
                // Reverse geocoding also fills the saved copy, even when only that copy is watched.
                if let zone = current.timeZoneIdentifier {
                    for index in watched.indices where Self.key(watched[index]) == shown.key {
                        watched[index].timeZoneIdentifier = zone
                    }
                }
            }
            if current.placeTimeZone == nil {
                // Never schedule a distant pin in the phone's time zone. Independent saved places
                // still qualify, even if the current pin could not be resolved before suspension.
                let saved = watched.filter { $0.savedPlaceID != nil }
                if !saved.isEmpty { await apply(saved, catchUp: true, includeCurrent: false) }
                return
            }
            if let index = watched.firstIndex(where: { $0.savedPlaceID == nil }) { watched[index] = current }
        }
        await apply(watched, catchUp: inBackground)
    }

    /// The soonest first. A year of eclipses and moonrises takes a moment, so it is worked out off the main
    /// thread.
    @concurrent
    private static func plan(
        settings: AlertSettings, watched: [AlertPlace], current: AlertPlace?, sent: [String: Date], catchUp: Bool,
        format: TimeFormat, now: Date, rules: ScoringRules
    ) async -> [PlannedAlert] {
        let goodLight = AlertPlanner.goodLight(
            places: watched, minimumScore: settings.minimumScore, sunrises: settings.sunrises, sentDays: Set(sent.keys),
            catchUp: catchUp, format: format, now: now, rules: rules
        )
        var others: [PlannedAlert] = []
        if let current, settings.rareEvents { others += AlertPlanner.rareEvents(at: current, format: format, now: now) }
        if let current, settings.goldenHour { others += AlertPlanner.goldenHours(at: current, format: format, now: now) }
        // A move of the GPS position can put an alert that was just sent a little later again.
        others.removeAll { alert in sent[key(alert)].map { alert.fireDate.timeIntervalSince($0) < 1800 } ?? false }
        return (goodLight + others).sorted { $0.fireDate < $1.fireDate }
    }

    /// Good light goes by its evening or morning.
    nonisolated private static func key(_ alert: PlannedAlert) -> String {
        alert.id.replacingOccurrences(of: "goodLight-", with: "")
    }

    private func remember(_ planned: [PlannedAlert], taken: Set<String>, now: Date) {
        var dates = sendDates.filter {
            ($0.value <= now && $0.value > now.addingTimeInterval(-3 * 86_400)) || taken.contains($0.key)
        }
        for alert in planned {
            // Instead of one that iOS did not take, that of the plan before still waits.
            dates[Self.key(alert)] = taken.contains(alert.id) ? alert.fireDate : sendDates[Self.key(alert)]
        }
        sendDates = dates
        defaults.set(dates, forKey: Self.sendDatesKey)
    }

    // MARK: - Golden hour countdown

    /// When the countdown on screen, or the next one, ends.
    var nextCountdownEnd: Date? { countdowns.planned.map(\.golden.end).min() }

    /// Plans the countdowns of the coming days and removes those that are over or of another place.
    /// - Parameter inBackground: iOS does not let the app plan new ones then.
    func refreshCountdown(_ context: Context, inBackground: Bool = false, now: Date = Date()) async {
        guard !Task.isCancelled, readStored() else { return }
        // An ActivityKit removal already in progress can finish even after cancellation.
        // Let it finish before the next refresh reads the activities and dismissal history.
        let previous = countdownRefresh
        previous?.cancel()
        let refresh = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await applyCountdown(context, inBackground: inBackground, now: now)
        }
        countdownRefresh = refresh
        await withTaskCancellationHandler {
            await refresh.value
        } onCancel: {
            refresh.cancel()
        }
        if countdownRefresh == refresh { countdownRefresh = nil }
    }

    private func applyCountdown(_ context: Context, inBackground: Bool, now: Date) async {
        isCountdownAllowed = countdowns.isAvailable
        var wanted: [GoldenHourCountdown] = []
        if settings.countdown {
            // Until the new place's time zone is known, the countdowns already waiting stay.
            guard !context.isResolvingTimeZone, let shown = context.current else { return }
            var current = place(shown, savedID: nil, forecasts: cache.all(at: now), fallback: context.fallbackTimeZoneIdentifier)
            current.publicLabel = context.publicLabel
            wanted = GoldenHourCountdown.upcoming(
                at: current,
                mornings: settings.morningCountdown, format: context.timeFormat, now: now
            )
        }
        let planned = countdowns.planned
        // In the background iOS lets the app plan none, and a name still being looked up is replaced in a
        // moment. Until then the countdown of a place nearby stays: an old name is better than no countdown.
        let isSettled = !inBackground && !context.isNaming
        func covers(_ old: GoldenHourCountdown, _ new: GoldenHourCountdown) -> Bool {
            isSettled ? old.isSame(as: new) : old.isNear(new)
        }
        let outdated = planned.filter { old in !wanted.contains { covers(old, $0) } }
        // One that is gone although its time has not passed was swiped away: it does not come back. One
        // taken away here does, when its place is shown again.
        var starts = settings.countdown ? (try? StoredData.value(forKey: Self.countdownKey, in: defaults, file: file)) as? [Date] ?? [] : []
        starts.removeAll { $0 < now.addingTimeInterval(-86_400) }
        // Those with a successor go once that is planned.
        var replaced = outdated.filter { old in wanted.contains(where: old.isNear) }
        for countdown in outdated where !replaced.contains(countdown) {
            guard !Task.isCancelled else { break }
            await countdowns.remove(countdown)
            // A move can be interrupted between removals. Keep tracking any activity
            // still on the phone so a later swipe is remembered.
            starts.removeAll { abs(countdown.golden.start.timeIntervalSince($0)) < 60 }
        }
        defaults.set(starts, forKey: Self.countdownKey)
        for countdown in planned where countdown.golden.start <= now && !outdated.contains(countdown) {
            guard !Task.isCancelled else { break }
            await countdowns.followToEnd(countdown)
        }
        guard !inBackground, !Task.isCancelled else { return }

        // A nearby replacement may share its predecessor's start time.
        starts.removeAll { start in replaced.contains { abs($0.golden.start.timeIntervalSince(start)) < 60 } }
        for countdown in wanted where !planned.contains(where: { covers($0, countdown) }) {
            guard !Task.isCancelled else { break }
            let known = starts.contains { abs($0.timeIntervalSince(countdown.golden.start)) < 60 }
            guard !known || countdown.appears > now else { continue }
            let old = replaced.first(where: countdown.isNear)
            var isPlanned = countdowns.plan(countdown, now: now)
            if !isPlanned, !Task.isCancelled, let old {
                // iOS allows only so many at once.
                await countdowns.remove(old)
                replaced.removeAll { $0 == old }
                guard !Task.isCancelled else { break }
                isPlanned = countdowns.plan(countdown, now: now)
            }
            guard isPlanned else { break }
            if !known { starts.append(countdown.golden.start) }
            if let old, replaced.contains(old) {
                await countdowns.remove(old)
                replaced.removeAll { $0 == old }
            }
        }
        // The user has just left the app: the next return replaces what is left.
        starts += replaced.map(\.golden.start)
        defaults.set(starts, forKey: Self.countdownKey)
    }

    // MARK: - Forecasts

    private static func key(_ place: AlertPlace) -> String {
        LocationKey.make(latitude: place.latitude, longitude: place.longitude)
    }

    private func place(
        _ saved: SavedLocation, savedID: String?, forecasts: [String: WeatherForecast], fallback: String? = nil
    ) -> AlertPlace {
        AlertPlace(
            savedPlaceID: savedID, name: saved.name, latitude: saved.latitude, longitude: saved.longitude,
            timeZoneIdentifier: saved.timeZoneIdentifier,
            forecast: forecasts[saved.key], fallbackTimeZoneIdentifier: fallback
        )
    }

    private func needsForecasts(_ places: [AlertPlace], currentToo: Bool, now: Date) -> Bool {
        places.contains { place in
            (currentToo || place.savedPlaceID != nil) && place.forecast?.isWithin(WeatherForecast.refreshAge, at: now) != true
        }
    }

    /// Loads the forecasts that are more than three hours old, a few at once. A saved one whose load fails
    /// or takes too long still counts until it is a day old.
    private func loadForecasts(of places: [AlertPlace], currentToo: Bool, now: Date) async -> [Int: WeatherForecast] {
        var stale = places.enumerated().filter { needsForecasts([$0.element], currentToo: currentToo, now: now) }[...]
        let load = load, limit = loadingLimit
        var loaded: [Int: WeatherForecast] = [:]
        await withTaskGroup(of: (index: Int, forecast: WeatherForecast?)?.self) { group in
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            var loading = 0
            repeat {
                while loading < Self.downloads, let (index, place) = stale.popFirst() {
                    group.addTask { (index, try? await load(place.latitude, place.longitude)) }
                    loading += 1
                }
                guard let result = await group.next(), let result else { break }
                loading -= 1
                loaded[result.index] = result.forecast
            } while loading > 0
            group.cancelAll()
        }
        return loaded
    }
}
