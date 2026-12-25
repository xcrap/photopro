import Foundation

/// Everything one drawing of a widget shows, worked out for one instant.
struct LightSnapshot: Sendable {
    let date: Date
    let place: WidgetPlace
    let zone: TimeZone
    /// The next changes of light, today's and then tomorrow's. Empty when there are none.
    let events: [LightEvent]
    let golden: GoldenHour?
    /// Near the poles the Sun can stay in the golden hour around the clock.
    let isGoldenAllDay: Bool
    /// Why there are no changes of light, on a polar day or night.
    let polarMessage: String?
    /// The best scores left this evening and the next sunrise's, today or tomorrow. None without a
    /// forecast from the last 24 hours.
    private(set) var sunset: Int?
    private(set) var night: Int?
    private(set) var sunrise: Int?

    /// The highest of them, the sunset and then the night on a tie.
    var best: (profile: WeatherProfile, score: Int)? {
        // `max` keeps the first of equals.
        let scores: [(profile: WeatherProfile, score: Int?)] = [(.sunset, sunset), (.night, night), (.sunrise, sunrise)]
        return scores.compactMap { option in option.score.map { (option.profile, $0) } }.max { $0.1 < $1.1 }
    }

    init(place: WidgetPlace, forecast: WeatherForecast?, at date: Date) {
        let zone = Self.zone(of: place, forecast: forecast)
        let sun = LocalSunDay(day: PlannerDay(containing: date, in: zone), lat: place.latitude, lon: place.longitude)
        self.date = date
        self.place = place
        self.zone = zone
        events = Array(LightEvent.upcoming(sun, after: date).prefix(4))
        golden = GoldenHour.next(sun, after: date)
        isGoldenAllDay = golden == nil && sun.solar.goldenHourSpan == .allDayAndNight
        polarMessage = sun.polarState.message
        let days = Self.days(forecast, at: date, zone: zone, rules: place.rules)
        func score(_ profile: WeatherProfile, in days: [DailyPhotoScore]) -> Int? {
            days.lazy.compactMap { $0.windows.first { $0.profile == profile } }.first?.score
        }
        // In a white night the first evening with a score can be days ahead, which is not today's score.
        let evening = days.prefix(1).filter { AstroDateHelper.dayDifference(from: date, to: $0.displayDate, in: zone) <= 0 }
        sunset = score(.sunset, in: evening)
        night = score(.night, in: evening)
        sunrise = score(.sunrise, in: days)
    }

    /// For the widget gallery before the app was ever opened.
    static func sample(at date: Date) -> LightSnapshot {
        let place = WidgetPlace(
            name: "New York", latitude: 40.713, longitude: -74.006, timeZoneIdentifier: "America/New_York", timeFormat: .twentyFourHour
        )
        var snapshot = LightSnapshot(place: place, forecast: nil, at: date)
        snapshot.sunset = 86
        snapshot.night = 72
        snapshot.sunrise = 64
        return snapshot
    }

    /// What is left of last night, today and tomorrow.
    private static func days(_ forecast: WeatherForecast?, at date: Date, zone: TimeZone, rules: ScoringRules) -> [DailyPhotoScore] {
        guard let forecast, forecast.isWithin(WeatherForecast.trustedAge, at: date) else { return [] }
        return WeatherScoring.buildDailyPhotoScores(forecast, now: date, timeZone: zone, rules: rules)
            .filter { AstroDateHelper.dayDifference(from: date, to: $0.displayDate, in: zone) <= 1 }
    }

    private static func zone(of place: WidgetPlace, forecast: WeatherForecast?) -> TimeZone {
        .forPlace(verified: place.timeZoneIdentifier, forecast: forecast, fallback: place.fallbackTimeZoneIdentifier) ?? .current
    }

    /// When a widget must be drawn again over the next day: at each change of light, when a golden hour
    /// ends, and when a score is over: at each forecast hour of the next twelve and as the light goes.
    static func instants(place: WidgetPlace, forecast: WeatherForecast?, from now: Date) -> [Date] {
        let zone = zone(of: place, forecast: forecast)
        let sun = LocalSunDay(day: PlannerDay(containing: now, in: zone), lat: place.latitude, lon: place.longitude)
        var times = LightEvent.upcoming(sun, after: now).map(\.time)
        var golden = GoldenHour.next(sun, after: now)
        while let hour = golden {
            times.append(hour.end)
            golden = GoldenHour.next(sun, after: hour.end)
        }
        times += days(forecast, at: now, zone: zone, rules: place.rules).flatMap(\.windows).map(\.end)
        times += (1...12).map { WeatherForecast.hourStart(of: now).addingTimeInterval(Double($0) * 3600) }
        var upcoming = Set(times.filter { $0 > now && $0 <= now.addingTimeInterval(86_400) })
        // A fresh download can expire one second beyond the normal timeline. Keep that last
        // drawing even if WidgetKit cannot reload the forecast before then.
        if let forecast, forecast.isWithin(WeatherForecast.trustedAge, at: now) {
            upcoming.insert(Date(timeIntervalSince1970: forecast.fetchedAt + WeatherForecast.trustedAge + 1))
        }
        return [now] + upcoming.sorted()
    }
}
