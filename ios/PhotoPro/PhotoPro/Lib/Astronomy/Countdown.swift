import Foundation

enum CountdownEventType: String, Sendable {
    case goldenHourAM = "golden-hour-am"
    case goldenHourPM = "golden-hour-pm"
    case blueHourAM = "blue-hour-am"
    case blueHourPM = "blue-hour-pm"
    case sunrise
    case sunset
    case moonrise
    case moonset
    case meteorShower = "meteor-shower"

    var label: String {
        switch self {
        case .goldenHourAM: return "Morning golden hour"
        case .goldenHourPM: return "Golden hour"
        case .blueHourAM: return "Morning blue hour"
        case .blueHourPM: return "Blue hour"
        case .sunrise: return "Sunrise"
        case .sunset: return "Sunset"
        case .moonrise: return "Moonrise"
        case .moonset: return "Moonset"
        case .meteorShower: return "Meteor shower"
        }
    }

    var icon: String {
        switch self {
        case .goldenHourAM, .goldenHourPM: return "sun.horizon.fill"
        case .blueHourAM, .blueHourPM: return "sun.haze.fill"
        case .sunrise: return "sunrise.fill"
        case .sunset: return "sunset.fill"
        case .moonrise: return "moonrise.fill"
        case .moonset: return "moonset.fill"
        case .meteorShower: return "sparkle"
        }
    }

    var isLunar: Bool { self == .moonrise || self == .moonset }
}

struct CountdownEvent: Sendable {
    var type: CountdownEventType
    var label: String
    var time: Date
    var secondsUntil: Int
}

enum Countdown {
    private static let meteorMinZhr = 50
    private static let meteorMaxDays: Double = 30

    private typealias Candidate = (type: CountdownEventType, time: Date?, label: String?)

    private static func sunCandidates(_ sunTimes: SunTimes) -> [Candidate] {
        [
            (.blueHourAM, sunTimes.blueHourMorningStart, nil),
            (.sunrise, sunTimes.sunrise, nil),
            (.goldenHourAM, sunTimes.goldenHourMorningStart, nil),
            (.goldenHourPM, sunTimes.goldenHourStart, nil),
            (.sunset, sunTimes.sunset, nil),
            (.blueHourPM, sunTimes.blueHourEveningStart, nil),
        ]
    }

    private static func meteorCandidate(now: Date, latitude: Double, longitude: Double, timeZone: TimeZone) -> Candidate? {
        let shower = MeteorCalculator
            .getUpcomingMeteorShowers(fromDate: now, months: 2, userLatitude: latitude, longitude: longitude, timeZone: timeZone)
            .first { shower in
                let daysUntil = shower.peakDate.timeIntervalSince(now) / 86400
                return shower.zhr >= meteorMinZhr && shower.maxRadiantAltitude != nil // nil: no dark sky at the peak
                    && daysUntil > 0 && daysUntil <= meteorMaxDays
            }
        guard let shower else { return nil }
        return (.meteorShower, shower.peakDate, shower.name)
    }

    private static func nearest(_ candidates: [Candidate], now: Date) -> CountdownEvent? {
        let next = candidates.lazy
            .compactMap { c -> (type: CountdownEventType, time: Date, label: String?)? in
                guard let time = c.time, time > now else { return nil } // absent events skipped
                return (c.type, time, c.label)
            }
            .min { $0.time < $1.time }

        guard let next else { return nil }
        return CountdownEvent(
            type: next.type,
            label: next.label ?? next.type.label,
            time: next.time,
            secondsUntil: Int(next.time.timeIntervalSince(now))
        )
    }

    /// Next photography event across today and tomorrow (location-local days) and yesterday's
    /// Sun events, plus ZHR ≥ 50 meteor showers peaking within 30 days (ALGORITHM.md → "Countdown").
    static func getNextEvent(now: Date, latitude: Double, longitude: Double, timeZone: TimeZone) -> CountdownEvent? {
        var candidates: [Candidate] = []
        let calendar = AstroDateHelper.calendar(for: timeZone)
        guard let today = calendar.dateInterval(of: .day, for: now) else { return nil }
        // At high latitudes yesterday's sunset or evening twilight can fall after local midnight.
        let yesterday = SunCalculator.getSunTimes(date: today.start.addingTimeInterval(-1),
                                                  lat: latitude, lon: longitude, timeZone: timeZone)
        candidates += sunCandidates(yesterday)
        for day in [today.start, today.end] {
            let sun = SunCalculator.getSunTimes(date: day, lat: latitude, lon: longitude, timeZone: timeZone)
            let moon = MoonCalculator.getMoonCrossings(date: day, lat: latitude, lon: longitude, timeZone: timeZone)
            candidates += sunCandidates(sun)
            candidates += moon.rises.map { (.moonrise, $0, nil) } + moon.sets.map { (.moonset, $0, nil) }
        }
        if let meteor = meteorCandidate(now: now, latitude: latitude, longitude: longitude, timeZone: timeZone) {
            candidates.append(meteor)
        }
        return nearest(candidates, now: now)
    }
}
