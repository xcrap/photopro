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
    var altitude: Double
    var azimuth: Double
    var tiltAngle: Double
    var moonrise: Date?
    var moonset: Date?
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

struct FullMoonEvent: Identifiable, Sendable {
    var id: String { "\(date.timeIntervalSince1970)" }
    var date: Date
    var name: String
    var folkName: String
    var isSupermoon: Bool
    /// Meeus distance at the full moon instant (km).
    var distance: Double?
}
