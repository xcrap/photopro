import Foundation

/// Which night belongs to a full moon, and how its moonrise sits against sunset
/// (ALGORITHM.md → "The night of a full moon").
enum FullMoonNight {
    /// Local noon of the date on which the night starts: that of the 22:00 nearest the instant.
    static func evening(of instant: Date, in timeZone: TimeZone) -> Date {
        let nearest = FullMoonFinder.weatherEvening(for: instant, now: .distantPast, timeZone: timeZone) ?? instant
        return AstroDateHelper.localNoon(for: nearest, in: timeZone)
    }

    /// Whether the night of `instant` starts on the local day of `date`, with the Moon up for some of it:
    /// far north a summer full moon can stay down. A live night runs on past midnight until the Moon
    /// sets, also when it only rises after midnight.
    static func contains(_ date: Date, of instant: Date, live: Bool, moon: MoonData,
                         latitude: Double, longitude: Double, in timeZone: TimeZone) -> Bool {
        let evening = evening(of: instant, in: timeZone)
        switch AstroDateHelper.dayDifference(from: evening, to: date, in: timeZone) {
        case 0:
            let nextNoon = AstroDateHelper.addDays(1, to: evening, in: timeZone)
            return !DaySky(DaySky.Key(start: evening, end: nextNoon, latitude: latitude, longitude: longitude)).moonUp.isEmpty
        case 1:
            let noon = AstroDateHelper.localNoon(for: date, in: timeZone)
            return live && date < noon && (moon.altitude > 0 || moon.moonrises.contains { $0 > date && $0 < noon })
        default: return false
        }
    }

    /// The moonrise of that night, from the noon it starts on, when it is on the local day of `moon`.
    /// Far north a full moon can also rise early that day, which belongs to the night before.
    static func moonrise(of instant: Date, moon: MoonData, in timeZone: TimeZone) -> Date? {
        let noon = evening(of: instant, in: timeZone)
        let nextNoon = AstroDateHelper.addDays(1, to: noon, in: timeZone)
        return moon.moonrises.last { $0 >= noon && $0 < nextNoon }
    }

    /// "exactly full at 20:28", or "exactly full Fri at 07:17" when that is not on the day of `date`.
    static func exactTime(of instant: Date, on date: Date, format: TimeFormat, timeZone: TimeZone) -> String {
        let day = AstroDateHelper.isSameDay(instant, date, in: timeZone) ? "" : Formatting.string(from: instant, pattern: "EEE ", timeZone: timeZone)
        return "exactly full \(day)at \(Formatting.formatTime(instant, format: format, timeZone: timeZone))"
    }

    /// "Rises 35 min before sunset", near a full moon and within an hour: then the Moon and the
    /// landscape can be in the same light. Not while the Moon of the night before is still up.
    static func riseAgainstSunset(_ moon: MoonData, sunset: Date?, now: Date?) -> String? {
        guard moon.isNearFull, let sunset,
              let rise = moon.moonrises.min(by: { abs($0.timeIntervalSince(sunset)) < abs($1.timeIntervalSince(sunset)) }) else { return nil }
        let minutes = Int((rise.timeIntervalSince(sunset) / 60).rounded())
        guard abs(minutes) <= 60 else { return nil }
        let isAhead = now.map { $0 < rise } ?? true
        if now != nil, isAhead, moon.altitude > 0 { return nil }
        let verb = isAhead ? "Rises" : "Rose"
        return minutes == 0 ? "\(verb) at sunset" : "\(verb) \(abs(minutes)) min \(minutes < 0 ? "before" : "after") sunset"
    }
}
