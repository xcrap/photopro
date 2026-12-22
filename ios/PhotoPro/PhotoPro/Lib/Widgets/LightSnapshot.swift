import Foundation

/// Everything one drawing of a widget shows, worked out for one instant.
struct LightSnapshot: Sendable {
    let date: Date
    let place: WidgetPlace
    let zone: TimeZone
    /// The next changes of light, today's and then tomorrow's. Empty when there are none.
    let events: [LightEvent]
    let golden: GoldenHour?
    /// Why there are no changes of light, on a polar day or night.
    let polarMessage: String?
    /// The best scores left this evening, or none without a forecast from the last 24 hours.
    private(set) var sunset: Int?
    private(set) var night: Int?

    var best: (label: String, score: Int)? {
        switch (sunset, night) {
        case let (sunset?, night?): sunset >= night ? ("Sunset", sunset) : ("Night", night)
        case let (sunset?, nil): ("Sunset", sunset)
        case let (nil, night?): ("Night", night)
        case (nil, nil): nil
        }
    }

    init(place: WidgetPlace, forecast: WeatherForecast?, at date: Date) {
        let zone = Self.zone(of: place, forecast: forecast)
        let sun = LocalSunDay(day: PlannerDay(containing: date, in: zone), lat: place.latitude, lon: place.longitude)
        self.date = date
        self.place = place
        self.zone = zone
        events = Array(LightEvent.upcoming(sun, after: date).prefix(4))
        golden = GoldenHour.next(sun, after: date)
        polarMessage = sun.polarState.message
        let evening = Self.evening(forecast, at: date, zone: zone)
        sunset = evening?.windows.first { $0.profile == .sunset }?.score
        night = evening?.windows.first { $0.profile == .night }?.score
    }

    /// For the widget gallery before the app was ever opened.
    static func sample(at date: Date) -> LightSnapshot {
        let place = WidgetPlace(
            name: "New York", latitude: 40.713, longitude: -74.006, timeZoneIdentifier: "America/New_York", timeFormat: .twentyFourHour
        )
        var snapshot = LightSnapshot(place: place, forecast: nil, at: date)
        snapshot.sunset = 86
        snapshot.night = 72
        return snapshot
    }

    /// The evening in progress or still to come today. In a white night the first evening with a score
    /// can be days ahead, which is not today's score.
    private static func evening(_ forecast: WeatherForecast?, at date: Date, zone: TimeZone) -> DailyPhotoScore? {
        guard let forecast, forecast.isWithin(WeatherForecast.trustedAge, at: date),
              let first = WeatherScoring.buildDailyPhotoScores(forecast, now: date, timeZone: zone).first,
              AstroDateHelper.dayDifference(from: date, to: first.displayDate, in: zone) <= 0 else { return nil }
        return first
    }

    private static func zone(of place: WidgetPlace, forecast: WeatherForecast?) -> TimeZone {
        place.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? forecast?.timeZone ?? .current
    }

    /// When a widget must be drawn again over the next day: at each change of light, when a golden hour
    /// ends, and each hour of the next twelve, as the scores drop the hours gone by.
    static func instants(place: WidgetPlace, forecast: WeatherForecast?, from now: Date) -> [Date] {
        let zone = zone(of: place, forecast: forecast)
        let sun = LocalSunDay(day: PlannerDay(containing: now, in: zone), lat: place.latitude, lon: place.longitude)
        var times = LightEvent.upcoming(sun, after: now).map(\.time)
        var golden = GoldenHour.next(sun, after: now)
        while let hour = golden {
            times.append(hour.end)
            golden = GoldenHour.next(sun, after: hour.end)
        }
        let hour = AstroDateHelper.calendar(for: zone).dateInterval(of: .hour, for: now)?.end ?? now
        times += (0..<12).map { hour.addingTimeInterval(Double($0) * 3600) }
        return [now] + Set(times).filter { $0 > now && $0 <= now.addingTimeInterval(86_400) }.sorted()
    }
}
