import Foundation
import SunCalc

enum MoonCalculator {
    /// Map a phase value (0-1) to a human-readable phase name.
    static func getPhaseName(_ phase: Double) -> String {
        if phase < 0.025 || phase >= 0.975 { return "New Moon" }
        if phase < 0.225 { return "Waxing Crescent" }
        if phase < 0.275 { return "First Quarter" }
        if phase < 0.475 { return "Waxing Gibbous" }
        if phase < 0.525 { return "Full Moon" }
        if phase < 0.725 { return "Waning Gibbous" }
        if phase < 0.775 { return "Last Quarter" }
        return "Waning Crescent"
    }

    /// Map a phase value (0-1) to a moon phase emoji.
    static func getPhaseEmoji(_ phase: Double) -> String {
        if phase < 0.025 || phase >= 0.975 { return "\u{1F311}" }
        if phase < 0.225 { return "\u{1F312}" }
        if phase < 0.275 { return "\u{1F313}" }
        if phase < 0.475 { return "\u{1F314}" }
        if phase < 0.525 { return "\u{1F315}" }
        if phase < 0.725 { return "\u{1F316}" }
        if phase < 0.775 { return "\u{1F317}" }
        return "\u{1F318}"
    }

    /// SunCalc moon times for the local day (location time zone) containing `date`.
    private static func moonTimes(date: Date, lat: Double, lon: Double, timeZone: TimeZone) -> MoonTimes? {
        let calendar = AstroDateHelper.calendar(for: timeZone)
        guard let day = calendar.dateInterval(of: .day, for: date) else { return nil }
        return SunCalc.getMoonTimes(
            date: day.start,
            latitude: lat,
            longitude: lon,
            until: day.end
        )
    }

    /// Every moonrise and moonset during the local day (location time zone) containing `date`.
    static func getMoonCrossings(date: Date, lat: Double, lon: Double, timeZone: TimeZone) -> (rises: [Date], sets: [Date]) {
        let times = moonTimes(date: date, lat: lat, lon: lon, timeZone: timeZone)
        return (times?.rises ?? [], times?.sets ?? [])
    }

    /// From a live moment, the next moonrise and the next moonset up to the end of tomorrow. For a chosen
    /// day, every one of its own. In the order they come.
    static func getUpcomingCrossings(from start: Date, live: Bool, lat: Double, lon: Double, timeZone: TimeZone) -> [MoonCrossing] {
        func crossings(on date: Date) -> [MoonCrossing] {
            let day = getMoonCrossings(date: date, lat: lat, lon: lon, timeZone: timeZone)
            return day.rises.map { MoonCrossing(time: $0, isRise: true) } + day.sets.map { MoonCrossing(time: $0, isRise: false) }
        }
        let today = crossings(on: start).sorted { $0.time < $1.time }
        guard live else { return today }
        let tomorrow = crossings(on: AstroDateHelper.addDays(1, to: AstroDateHelper.localNoon(for: start, in: timeZone), in: timeZone))
        let ahead = (today + tomorrow).filter { $0.time > start }.sorted { $0.time < $1.time }
        return [ahead.first(where: \.isRise), ahead.first { !$0.isRise }].compactMap { $0 }.sorted { $0.time < $1.time }
    }

    /// The first moonrise and the first moonset of that local day.
    static func getMoonRiseSet(date: Date, lat: Double, lon: Double, timeZone: TimeZone) -> (rise: Date?, set: Date?) {
        let times = moonTimes(date: date, lat: lat, lon: lon, timeZone: timeZone)
        return (times?.rise, times?.set)
    }

    /// Get comprehensive moon data for a given instant and location.
    /// Rise/set are for the local day containing `date`; distance comes from the Meeus ephemeris.
    static func getMoonData(date: Date, lat: Double, lon: Double, timeZone: TimeZone) -> MoonData {
        let illumination = SunCalc.getMoonIllumination(timeAndDate: date)
        let position = SunCalc.getMoonPosition(timeAndDate: date, latitude: lat, longitude: lon)
        let riseSet = moonTimes(date: date, lat: lat, lon: lon, timeZone: timeZone)

        let phase = illumination.phase
        let fraction = illumination.fraction

        // Convert from radians to degrees, azimuth from south to from north
        let altitudeDeg = position.altitude * 180.0 / .pi
        let azimuthDeg = ((position.azimuth * 180.0 / .pi) + 180)
            .truncatingRemainder(dividingBy: 360)

        // Bright limb tilt as seen by the observer: illumination angle (from celestial north)
        // minus the parallactic angle (zenith → celestial north).
        let isWaxing = phase <= 0.5
        let zenithAngleDeg = (illumination.angle - position.parallacticAngle) * 180.0 / .pi
        let tiltAngle = -zenithAngleDeg + (isWaxing ? -90 : 90)

        return MoonData(
            phase: phase,
            phaseName: getPhaseName(phase),
            illumination: fraction * 100,
            age: MoonEphemeris.ageInDays(at: date),
            distance: MoonEphemeris.distanceKm(at: date),
            emoji: getPhaseEmoji(phase),
            altitude: altitudeDeg,
            isUp: position.upperLimbAltitude > 0,
            azimuth: azimuthDeg,
            tiltAngle: tiltAngle,
            axisTilt: position.parallacticAngle * 180 / .pi + northAngle(at: date),
            moonrises: riseSet?.rises ?? [],
            moonsets: riseSet?.sets ?? [],
            alwaysUp: riseSet?.alwaysUp ?? false,
            alwaysDown: riseSet?.alwaysDown ?? false
        )
    }

    /// The angle of celestial north east of the Moon's own north pole, in degrees
    /// (ALGORITHM.md → "The Moon's face"). The pole is taken as ecliptic north, which is at most 1.6° off.
    static func northAngle(at date: Date) -> Double {
        let moon = SunCalc.getMoonEclipticPosition(timeAndDate: date)
        let rad = Double.pi / 180, obliquity = 23.4393 * rad
        let longitude = moon.longitude * rad, latitude = moon.latitude * rad
        return atan2(sin(obliquity) * cos(longitude),
                     cos(obliquity) * cos(latitude) - sin(obliquity) * sin(latitude) * sin(longitude)) / rad
    }

    /// Moon illumination percentage (SunCalc fraction × 100) at an instant.
    static func illuminationPercent(at date: Date) -> Double {
        SunCalc.getMoonIllumination(timeAndDate: date).fraction * 100
    }
}
