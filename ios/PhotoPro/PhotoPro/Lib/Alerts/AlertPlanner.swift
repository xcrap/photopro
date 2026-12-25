import Foundation

/// A place to watch, with its latest forecast if there is one.
struct AlertPlace: Sendable {
    /// `nil` for the place the app shows.
    var savedPlaceID: String?
    var name: String
    var latitude: Double
    var longitude: Double
    /// `nil` until known: the forecast's zone counts then.
    var timeZoneIdentifier: String?
    var forecast: WeatherForecast?
    var fallbackTimeZoneIdentifier: String? = nil

    /// Overrides the visible name for unnamed GPS positions. The route keeps the original name.
    var publicLabel: String?
    var publicName: String { publicLabel ?? SavedLocation.publicName(name) }

    var placeTimeZone: TimeZone? {
        .forPlace(verified: timeZoneIdentifier, forecast: forecast, fallback: fallbackTimeZoneIdentifier)
    }
    var timeZone: TimeZone { placeTimeZone ?? .current }

    func target(_ page: AlertTarget.Page, at time: Date) -> AlertTarget {
        AlertTarget(page: page, time: time, savedPlaceID: savedPlaceID, place: SavedLocation(
            id: savedPlaceID ?? "current", name: name, latitude: latitude, longitude: longitude, timeZoneIdentifier: timeZoneIdentifier
        ), eveningTimeZoneIdentifier: page == .night ? placeTimeZone?.identifier : nil)
    }
}

/// Decides which alerts to send and when (ALGORITHM.md → "Alerts"). It only calculates: `AlertStore`
/// loads the forecasts and hands the result to iOS.
enum AlertPlanner {
    static let goodLightLead: TimeInterval = 3 * 3600
    /// An alert that a new forecast makes late is still sent until this long before the light.
    static let shortestLead: TimeInterval = 3600
    static let eventLead: TimeInterval = 3600
    static let goldenHourLead: TimeInterval = 30 * 60
    /// The best hour of a night can be long after bedtime, and a sunrise is planned before it: both are
    /// announced in the evening.
    private static let eveningHour = 20
    private static let dayBeforeHour = 10
    private static let minimumMeteorRate = 50
    /// iOS keeps at most 64 alerts of an app: 30 golden hours, two evenings, two mornings and these.
    static let rareEventLimit = 30
    static let goldenHourDays = 30

    // MARK: - Good light

    /// At most one alert for each evening, and with `sunrises` one for each morning, for the best moment
    /// of all places. The forecast must be at most a day old when the alert is sent.
    /// - Parameters:
    ///   - sentDays: evenings ("2026-12-22") and mornings ("sunrise-2026-12-23") that already had their alert.
    ///   - catchUp: send an alert whose time has just passed now, while there is still time to go. Only
    ///     for a refresh in the background: with the app open, the score is on the screen.
    static func goodLight(
        places: [AlertPlace], minimumScore: Int, sunrises: Bool = true, sentDays: Set<String> = [], catchUp: Bool = false,
        format: TimeFormat, now: Date, rules: ScoringRules = .standard
    ) -> [PlannedAlert] {
        var best: [String: (score: Int, moment: Date, alert: PlannedAlert)] = [:]
        for place in places {
            guard let forecast = place.forecast, forecast.isWithin(WeatherForecast.trustedAge, at: now) else { continue }
            for day in WeatherScoring.buildDailyPhotoScores(forecast, now: now, timeZone: place.timeZone, rules: rules) {
                for window in day.windows where window.score >= minimumScore && (sunrises || window.profile != .sunrise) {
                    let key = window.profile == .sunrise ? "sunrise-\(day.date)" : day.date
                    guard !sentDays.contains(key) else { continue }
                    let moment = moment(of: window, on: day, at: place)
                    guard let fireDate = fireDate(for: window, moment: moment, on: day, at: place, catchUp: catchUp, now: now),
                          forecast.isWithin(WeatherForecast.trustedAge, at: fireDate) else { continue }
                    // The earlier moment wins a tie, as on the Week tab.
                    if let other = best[key],
                       (other.score, -other.moment.timeIntervalSince1970) >= (window.score, -moment.timeIntervalSince1970) { continue }
                    best[key] = (window.score, moment, PlannedAlert(
                        id: "goodLight-\(key)", fireDate: fireDate,
                        title: "\(goodLightTitle(window, sentAt: fireDate, in: place.timeZone)) scores \(window.score)",
                        body: goodLightText(window, moment: moment, at: place, format: format),
                        target: place.target(window.profile.isSunEvent ? .sun : .moon, at: moment)
                    ))
                }
            }
        }
        return best.values.map(\.alert).sorted { $0.fireDate < $1.fireDate }
    }

    private static func goodLightTitle(_ window: PhotoWindow, sentAt fireDate: Date, in zone: TimeZone) -> String {
        switch window.profile {
        // Far north the Sun can rise again just before midnight.
        case .sunrise: AstroDateHelper.isSameDay(window.bestTime, fireDate, in: zone) ? "Sunrise" : "Tomorrow's sunrise"
        case .sunset: "Sunset"
        default: "Night sky"
        }
    }

    /// A sunrise or sunset shoot starts with its golden hour, a night one with its best hours.
    private static func moment(of window: PhotoWindow, on day: DailyPhotoScore, at place: AlertPlace) -> Date {
        guard window.profile.isSunEvent else { return window.bestTime }
        let sun = SunCalculator.getSunTimes(
            date: day.displayDate, lat: place.latitude, lon: place.longitude, timeZone: place.timeZone
        )
        return (window.profile == .sunrise ? sun.goldenHourMorningStart : sun.goldenHourStart) ?? window.bestTime
    }

    private static func fireDate(
        for window: PhotoWindow, moment: Date, on day: DailyPhotoScore, at place: AlertPlace, catchUp: Bool, now: Date
    ) -> Date? {
        var fireDate = moment.addingTimeInterval(-goodLightLead)
        var latest = moment.addingTimeInterval(-shortestLead)
        // The evening the night starts, or the one before the sunrise.
        let eveningDay = window.profile == .sunrise ? AstroDateHelper.addDays(-1, to: day.displayDate, in: place.timeZone) : day.displayDate
        if window.profile != .sunset, let evening = clock(eveningHour, on: eveningDay, in: place.timeZone) {
            fireDate = min(fireDate, evening)
            latest = min(latest, evening.addingTimeInterval(3600))
        }
        if fireDate > now { return fireDate }
        return catchUp && now <= latest ? now : nil
    }

    private static func goodLightText(_ window: PhotoWindow, moment: Date, at place: AlertPlace, format: TimeFormat) -> String {
        let time = Formatting.formatForecastTime(moment, format: format, timeZone: place.timeZone)
        let start = if !window.profile.isSunEvent {
            "Best from"
        } else if moment == window.bestTime {
            // The golden hour has no start: it lasts all day or all night.
            "\(window.profile.label) is at"
        } else {
            "Golden hour starts at"
        }
        return "\(start) \(time) in \(place.publicName). \(window.conditions.summary)."
    }

    // MARK: - Rare events

    /// Visible eclipses, strong meteor showers and supermoons of the next 12 months, each announced on
    /// the morning before its day or its night and again an hour before it starts.
    static func rareEvents(at place: AlertPlace, format: TimeFormat, now: Date) -> [PlannedAlert] {
        let alerts = (eclipses(at: place, now: now) + meteorNights(at: place, format: format, now: now) + supermoons(at: place, now: now))
            .flatMap { event -> [PlannedAlert] in
                let time = Formatting.formatTime(event.start, format: format, timeZone: place.timeZone)
                let body = "\(event.verb) at \(time) in \(place.publicName).\(event.detail.isEmpty ? "" : " ")\(event.detail)"
                let dayBefore = AstroDateHelper.addDays(-1, to: AstroDateHelper.localNoon(for: event.day, in: place.timeZone), in: place.timeZone)
                return [
                    clock(dayBeforeHour, on: dayBefore, in: place.timeZone).map {
                        PlannedAlert(id: "\(event.id)-day", fireDate: $0, title: event.tomorrow,
                                     body: body, target: event.target)
                    },
                    PlannedAlert(id: "\(event.id)-hour", fireDate: event.start.addingTimeInterval(-eventLead),
                                 title: event.soon, body: body, target: event.target)
                ].compactMap { $0 }
            }
            .filter { $0.fireDate > now }
            .sorted { $0.fireDate < $1.fireDate }
        return Array(alerts.prefix(rareEventLimit))
    }

    private struct RareEvent {
        let id: String
        /// The titles of its two alerts.
        let tomorrow: String
        let soon: String
        /// Its date, or the evening of its night: what starts after midnight still belongs to that night.
        let day: Date
        let verb: String
        let start: Date
        let detail: String
        let target: AlertTarget
    }

    private static func eclipses(at place: AlertPlace, now: Date) -> [RareEvent] {
        EclipseCalculator.upcoming(
            EclipseCalculator.loadSolarEclipses() + EclipseCalculator.loadLunarEclipses(), yearsRange: 1, now: now,
            lat: place.latitude, lon: place.longitude, visibleOnly: true
        )
        // A penumbral eclipse only dims the Moon a little: too faint to plan a photo for.
        .filter { $0.lunar?.type != .penumbral }
        .compactMap { eclipse in
            if let solar = eclipse.local {
                return RareEvent(
                    id: "eclipse-\(eclipse.id)", tomorrow: "Solar eclipse tomorrow", soon: "Solar eclipse in 1 hour",
                    day: solar.start, verb: "It starts", start: solar.start,
                    detail: "The Moon covers up to \(Int(solar.coverage.rounded()))% of the Sun. Use a solar filter.",
                    target: place.target(.sun, at: solar.peak)
                )
            }
            return eclipse.lunar.map { lunar in
                RareEvent(
                    id: "eclipse-\(eclipse.id)", tomorrow: "Lunar eclipse tomorrow", soon: "Lunar eclipse in 1 hour",
                    day: lunar.start, verb: "It starts", start: lunar.start,
                    detail: lunar.type == .total ? "It is total here." : "It is \(lunar.type.rawValue) here.",
                    target: place.target(.moon, at: lunar.peak)
                )
            }
        }
    }

    private static func meteorNights(at place: AlertPlace, format: TimeFormat, now: Date) -> [RareEvent] {
        MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: now, months: 12, userLatitude: place.latitude, longitude: place.longitude,
            timeZone: place.timeZone, includingRecentPeaks: true
        )
        .filter { $0.zhr >= minimumMeteorRate && $0.maxRadiantAltitude != nil }
        .compactMap { shower in
            let night = MeteorCalculator.nightNearPeak(of: shower, longitude: place.longitude)
            let evening = SunCalculator.getSunTimes(date: night.evening, lat: place.latitude, lon: place.longitude, timeZone: place.timeZone)
            let id = "meteors-\(shower.name)-\(Formatting.string(from: night.evening, pattern: "yyyy-MM-dd", timeZone: place.timeZone))"
            let rate = "Up to \(shower.zhr) meteors an hour under a perfect sky."
            let target = place.target(.night, at: night.evening)
            guard let dark = evening.nauticalDusk ?? evening.dusk else {
                // In continuous darkness there is no dusk to announce. Use the actual peak.
                guard let noon = evening.noonAltitude, noon < -6 else { return nil }
                return RareEvent(
                    id: id, tomorrow: "\(shower.name) peak tomorrow", soon: "\(shower.name) peak in 1 hour",
                    day: shower.peakDate, verb: "The shower peaks", start: shower.peakDate, detail: rate, target: target
                )
            }
            let morning = SunCalculator.getSunTimes(date: night.morning, lat: place.latitude, lon: place.longitude, timeZone: place.timeZone)
            let light = morning.nauticalDawn ?? morning.dawn
            let until = light.map { " It stays dark until \(Formatting.formatTime($0, format: format, timeZone: place.timeZone))." } ?? ""
            return RareEvent(
                id: id, tomorrow: "\(shower.name) peak tomorrow night", soon: "\(shower.name) peak tonight",
                day: night.evening, verb: "It gets dark", start: dark, detail: rate + until, target: target
            )
        }
    }

    /// The moonrise of the night Home names, when the Moon stands low and large on the horizon. Far north
    /// it can come after midnight, or not at all.
    private static func supermoons(at place: AlertPlace, now: Date) -> [RareEvent] {
        let start = AstroDateHelper.addDays(-1, to: now, in: place.timeZone)
        return FullMoonFinder.findFullMoons(startDate: start, months: 12, timeZone: place.timeZone)
            .filter(\.isSupermoon)
            .compactMap { full in
                let evening = FullMoonNight.evening(of: full.date, in: place.timeZone)
                let rise = (0...1).lazy.compactMap { day in
                    FullMoonNight.moonrise(of: full.date, moon: MoonCalculator.getMoonData(
                        date: AstroDateHelper.addDays(day, to: evening, in: place.timeZone),
                        lat: place.latitude, lon: place.longitude, timeZone: place.timeZone
                    ), in: place.timeZone)
                }.first
                return rise.map { rise in
                    RareEvent(
                        id: "supermoon-\(Formatting.string(from: full.date, pattern: "yyyy-MM-dd", timeZone: place.timeZone))",
                        tomorrow: "Supermoon tomorrow night", soon: "Supermoon rises in 1 hour",
                        day: evening, verb: "The Moon rises", start: rise,
                        detail: full.distance.map { "It is \(Formatting.formatDistance($0)) away, closer than most full moons." } ?? "",
                        target: place.target(.moon, at: rise)
                    )
                }
            }
    }

    // MARK: - Golden hour

    static func goldenHours(at place: AlertPlace, format: TimeFormat, now: Date) -> [PlannedAlert] {
        let today = AstroDateHelper.localNoon(for: now, in: place.timeZone)
        // Far north yesterday's can still start after midnight.
        return (-1..<goldenHourDays).compactMap { offset in
            let day = AstroDateHelper.addDays(offset, to: today, in: place.timeZone)
            let sun = SunCalculator.getSunTimes(date: day, lat: place.latitude, lon: place.longitude, timeZone: place.timeZone)
            guard let start = sun.goldenHourStart, start.addingTimeInterval(-goldenHourLead) > now else { return nil }
            let until = sun.goldenHourEnd.map { " and ends at \(Formatting.formatTime($0, format: format, timeZone: place.timeZone))" } ?? ""
            return PlannedAlert(
                id: "goldenHour-\(Formatting.string(from: day, pattern: "yyyy-MM-dd", timeZone: place.timeZone))",
                fireDate: start.addingTimeInterval(-goldenHourLead), title: "Golden hour in 30 minutes",
                body: "It starts at \(Formatting.formatTime(start, format: format, timeZone: place.timeZone)) in \(place.publicName)\(until).",
                target: place.target(.sun, at: start)
            )
        }
    }

    private static func clock(_ hour: Int, on date: Date, in zone: TimeZone) -> Date? {
        AstroDateHelper.calendar(for: zone).date(bySettingHour: hour, minute: 0, second: 0, of: AstroDateHelper.localMidnight(for: date, in: zone))
    }
}
