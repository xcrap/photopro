import Foundation
import SunCalc

enum SunCalculator {
    /// Sun times for the local day (location time zone) containing `date`.
    /// SunCalc is called at 12:00 local time; absent (polar) events stay `nil`.
    static func getSunTimes(date: Date, lat: Double, lon: Double, timeZone: TimeZone) -> SunTimes {
        let times = SunCalc.getTimes(
            date: AstroDateHelper.localNoon(for: date, in: timeZone),
            latitude: lat,
            longitude: lon
        )

        let noonAltitude = times.solarNoon.map { getSunPosition(date: $0, lat: lat, lon: lon).altitude }
        // The solar day's only crossing can fall after local midnight, as on the last day of the midnight sun.
        let day = PlannerDay(containing: date, in: timeZone)
        var polarState = PolarState.none
        if let noonAltitude, ![times.sunrise, times.sunset].compactMap({ $0 }).contains(where: day.contains) {
            polarState = noonAltitude > SunCalc.sunriseAltitude ? .alwaysUp : .alwaysDown
        }

        return SunTimes(
            sunrise: times.sunrise,
            sunset: times.sunset,
            solarNoon: times.solarNoon,
            // Photographer hours (ALGORITHM.md → "Photographer hours"):
            // blue −6° → −4°, golden −4° → +6° in the morning; mirrored in the evening.
            goldenHourStart: times.goldenHour,          // +6° setting
            goldenHourEnd: times.blueHour,              // −4° setting
            goldenHourMorningStart: times.blueHourEnd,  // −4° rising
            goldenHourMorningEnd: times.goldenHourEnd,  // +6° rising
            blueHourMorningStart: times.dawn,           // −6° rising
            blueHourMorningEnd: times.blueHourEnd,      // −4° rising
            blueHourEveningStart: times.blueHour,       // −4° setting
            blueHourEveningEnd: times.dusk,             // −6° setting
            dawn: times.dawn,
            dusk: times.dusk,
            nauticalDawn: times.nauticalDawn,
            nauticalDusk: times.nauticalDusk,
            nightStart: times.night,
            nightEnd: times.nightEnd,
            noonAltitude: noonAltitude,
            polarState: polarState,
            goldenHourSpan: span(lower: (-4, times.blueHourEnd ?? times.blueHour),
                                 upper: (6, times.goldenHourEnd ?? times.goldenHour), noonAltitude: noonAltitude),
            blueHourSpan: span(lower: (-6, times.dawn ?? times.dusk),
                               upper: (-4, times.blueHourEnd ?? times.blueHour), noonAltitude: noonAltitude)
        )
    }

    /// When the night before the day of `morning` is over for stars, and "tonight" becomes the next one
    /// (ALGORITHM.md → "Tonight"): civil dawn, or the sunrise of a white night. While the Sun stays more
    /// than 6° down all day it is 06:00. Nil when the Sun stays up.
    static func nightEnd(_ morning: SunTimes, on day: Date, timeZone: TimeZone) -> Date? {
        if let end = morning.dawn ?? morning.sunrise { return end }
        guard morning.polarState == .alwaysDown else { return nil }
        return AstroDateHelper.calendar(for: timeZone).date(bySettingHour: 6, minute: 0, second: 0, of: day)
    }

    /// How a window between two altitudes runs (ALGORITHM.md → "Photographer hours"), from either
    /// crossing of each: on the day a spell begins or ends the Sun crosses an altitude only once.
    private static func span(lower: (altitude: Double, crossing: Date?), upper: (altitude: Double, crossing: Date?),
                             noonAltitude: Double?) -> LightSpan {
        switch (lower.crossing != nil, upper.crossing != nil) {
        case (true, true): return .morningAndEvening
        case (true, false): return .allDay
        case (false, true): return .throughTheNight
        case (false, false):
            guard let noonAltitude, noonAltitude > lower.altitude, noonAltitude < upper.altitude else { return .none }
            return .allDayAndNight
        }
    }

    /// Get the sun's position in degrees (azimuth from north, clockwise).
    static func getSunPosition(date: Date, lat: Double, lon: Double) -> SunPosition {
        let pos = SunCalc.getSunPosition(timeAndDate: date, latitude: lat, longitude: lon)

        // SunCalc returns altitude in radians, azimuth in radians from south
        let altitudeDeg = pos.altitude * 180.0 / .pi
        let azimuthDeg = ((pos.azimuth * 180.0 / .pi) + 180).truncatingRemainder(dividingBy: 360)

        return SunPosition(altitude: altitudeDeg, azimuth: azimuthDeg)
    }
}
