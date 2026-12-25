import Foundation

struct MoonData: Sendable {
    var phase: Double
    var phaseName: String
    var illumination: Double
    /// Elapsed days since the last calculated new moon.
    var age: Double?
    /// Geocentric distance from the Meeus ephemeris (km).
    var distance: Double
    var emoji: String
    /// Apparent altitude of the centre in degrees, for the position readout.
    var altitude: Double
    /// The upper limb is above the horizon, matching the listed rise and set.
    var isUp: Bool
    var azimuth: Double
    /// Degrees clockwise that the lit edge leans, seen from the place.
    var tiltAngle: Double
    /// Degrees clockwise from the zenith to the Moon's north pole, seen from the place.
    var axisTilt: Double
    /// Every moonrise and moonset of the local day: two of a kind can fall in one day at high latitudes.
    var moonrises: [Date]
    var moonsets: [Date]
    var moonrise: Date? { moonrises.first }
    var moonset: Date? { moonsets.first }
    /// No moonrise or moonset that local day and the Moon is up the whole time.
    var alwaysUp = false
    /// No moonrise or moonset that local day and the Moon is below the horizon the whole time.
    var alwaysDown = false

    /// Why moonrise and moonset are absent, worded like the Sun's polar notice.
    var riseSetNotice: String? {
        if alwaysUp { return "Moon stays up all day" }
        if alwaysDown { return "Moon stays below the horizon" }
        return nil
    }

    /// Inside the Full Moon phase window (phase 0.475–0.525, about 18 h either side of full).
    var isNearFull: Bool { phase >= 0.475 && phase < 0.525 }
}

struct MoonCrossing: Identifiable, Hashable, Sendable {
    let time: Date
    let isRise: Bool
    var id: Self { self }
}

/// Live lists keep a full, new or special moon through the night after its date
/// (ALGORITHM.md → "Listing full and special moons"), so its card must not read as still to come.
enum MoonInstant {
    /// "01:28 today" once the instant has passed; nil while it is ahead.
    static func passed(_ instant: Date, now: Date, format: TimeFormat, timeZone: TimeZone) -> String? {
        guard instant <= now else { return nil }
        let time = Formatting.formatTime(instant, format: format, timeZone: timeZone)
        switch AstroDateHelper.dayDifference(from: now, to: instant, in: timeZone) {
        case 0: return "\(time) today"
        case -1: return "\(time) yesterday"
        default: return "\(time) on \(Formatting.formatDateShort(instant, timeZone: timeZone))"
        }
    }
}

struct FullMoonEvent: Identifiable, Sendable {
    var id: String { "\(date.timeIntervalSince1970)" }
    var date: Date
    var name: String
    var folkName: String
    var isSupermoon: Bool
    /// Meeus distance at the full moon instant (km).
    var distance: Double?
}
