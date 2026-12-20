import Foundation
@testable import SunCalc
import Testing

/// The Meeus ch. 47 Moon against independent references: Meeus's worked example 47.a, JPL Horizons
/// (ssd.jpl.nasa.gov, Moon 301, geodetic sites at sea level, airless apparent coordinates) and the
/// USNO rise/set service (aa.usno.navy.mil/api/rstt/oneday, times rounded to the minute).
struct MoonModelTests {
    private let degree = Double.pi / 180

    private func utc(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    /// Meeus example 47.a: 1992 April 12, 0h TD.
    @Test func reproducesMeeusExample47a() {
        let T = (2448724.5 - 2451545) / 36525
        let ecliptic = MoonUtils.getEclipticCoords(T: T)
        #expect(abs(ecliptic.longitude - 133.162655) < 1e-6)
        #expect(abs(ecliptic.latitude - -3.229126) < 1e-6)
        #expect(abs(ecliptic.distance - 368409.7) < 0.1)

        // Apparent right ascension 134.688470° and declination 13.768368° (nutation from the short series).
        let c = MoonUtils.getMoonCoords(d: 2448724.5 - 2451545 - MoonUtils.deltaT / 86400)
        #expect(abs(c.rightAscension / degree - 134.688470) < 0.0002)
        #expect(abs(c.declination / degree - 13.768368) < 0.0002)
    }

    /// The public ecliptic position is evaluated at TT = UT + ΔT.
    @Test func eclipticPositionUsesTerrestrialTime() {
        let tdMidnight = Date(timeIntervalSince1970: (2448724.5 - 2440587.5) * 86400)
        let moon = SunCalc.getMoonEclipticPosition(timeAndDate: tdMidnight.addingTimeInterval(-MoonUtils.deltaT))
        #expect(abs(moon.longitude - 133.162655) < 1e-6)
        #expect(abs(moon.latitude - -3.229126) < 1e-6)
        #expect(abs(moon.distance - 368409.7) < 0.1)
    }

    /// Horizons airless elevation and azimuth; the fork adds its own refraction to the elevation.
    @Test(arguments: [
        (40.7128, -74.006, "2026-04-12T15:00:00Z", 26.381658, 211.073328),
        (40.7128, -74.006, "2026-12-24T04:00:00Z", 70.987999, 131.590898),
        (38.7223, -9.1393, "2026-08-12T12:00:00Z", 66.870207, 160.725884),
        (38.7223, -9.1393, "2027-03-14T15:00:00Z", 54.248103, 97.726236),
        (69.6492, 18.9553, "2026-04-12T06:00:00Z", 1.118397, 171.203591),
        (69.6492, 18.9553, "2026-11-01T20:00:00Z", 4.367703, 44.776349)
    ])
    func positionMatchesHorizons(latitude: Double, longitude: Double, time: String, elevation: Double, azimuth: Double) throws {
        let position = SunCalc.getMoonPosition(timeAndDate: try utc(time), latitude: latitude, longitude: longitude)
        #expect(abs(position.geometricAltitude / degree - elevation) < 0.01)
        let refracted = elevation + PositionUtils.getAstroRefraction(h: elevation * degree) / degree
        #expect(abs(position.altitude / degree - refracted) < 0.01)
        let fromNorth = position.azimuth / degree + 180
        #expect(abs(fromNorth - azimuth) < 0.01)
    }

    /// Meeus 14.1 with Horizons' topocentric hour angle and declination.
    @Test(arguments: [
        (40.7128, -74.006, "2026-12-24T04:00:00Z", -1.057206600, 26.921849587),
        (38.7223, -9.1393, "2027-03-14T15:00:00Z", -2.687769927, 26.511746383),
        (69.6492, 18.9553, "2026-11-01T20:00:00Z", -8.814324161, 18.514997180)
    ])
    func parallacticAngleUsesTheTopocentricPlace(latitude: Double, longitude: Double, time: String, hours: Double, declination: Double) throws {
        let position = SunCalc.getMoonPosition(timeAndDate: try utc(time), latitude: latitude, longitude: longitude)
        let H = hours * 15 * degree, dec = declination * degree, phi = latitude * degree
        let expected = atan2(sin(H), tan(phi) * cos(dec) - sin(dec) * cos(H))
        #expect(abs(position.parallacticAngle - expected) < 0.02 * degree)
    }

    /// USNO first rise and set of the UTC day.
    @Test(arguments: [
        (40.7128, -74.006, "2026-11-01", "02:59", "18:07"),
        (40.7128, -74.006, "2027-03-14", "14:15", "05:14"),
        (38.7223, -9.1393, "2026-12-24", "17:49", "08:30"),
        (38.7223, -9.1393, "2026-08-12", "05:14", "19:36"),
        (69.6492, 18.9553, "2026-04-12", "04:50", "08:47"),
        (69.6492, 18.9553, "2026-11-01", "17:40", "16:01"),
        (69.6492, 18.9553, "2027-07-20", "21:06", "02:13")
    ])
    func riseAndSetMatchUSNO(latitude: Double, longitude: Double, day: String, rise: String, set: String) throws {
        let start = try utc(day + "T00:00:00Z")
        let times = SunCalc.getMoonTimes(date: start, latitude: latitude, longitude: longitude, until: start.addingTimeInterval(86400))
        let computedRise = try #require(times.rise)
        let computedSet = try #require(times.set)
        #expect(abs(computedRise.timeIntervalSince(try utc(day + "T" + rise + ":00Z"))) <= 60)
        #expect(abs(computedSet.timeIntervalSince(try utc(day + "T" + set + ":00Z"))) <= 60)
        #expect(!times.alwaysUp && !times.alwaysDown)
    }

    /// USNO lists no rise or set on these UTC days at Tromsø; in Horizons the Moon stays above +5.3° all
    /// of 2026-12-24 and below −5.7° all of 2026-06-30.
    @Test func polarMoonIsUpOrDownAllDay() throws {
        for (day, up) in [("2026-12-24", true), ("2026-06-30", false)] {
            let start = try utc(day + "T00:00:00Z")
            let times = SunCalc.getMoonTimes(date: start, latitude: 69.6492, longitude: 18.9553, until: start.addingTimeInterval(86400))
            #expect(times.rise == nil && times.set == nil)
            #expect(times.alwaysUp == up)
            #expect(times.alwaysDown == !up)
        }
    }

    @Test func emptyWindowHasNoEventsAndNoFlags() throws {
        let start = try utc("2026-12-24T00:00:00Z")
        let times = SunCalc.getMoonTimes(date: start, latitude: 69.6492, longitude: 18.9553, until: start)
        #expect(times.rise == nil && times.set == nil && !times.alwaysUp && !times.alwaysDown)
    }

    /// Rise and set searches interpolate the geocentric position between full evaluations.
    @Test func interpolatedTrackMatchesTheFullSeries() throws {
        let start = try utc("2026-03-08T05:00:00Z")
        let latitude = 69.6492, longitude = 18.9553
        let track = MoonTrack(start: start, seconds: 25 * 3600, latitude: latitude, longitude: longitude)
        let observer = MoonUtils.getObserver(phi: latitude * degree)
        for seconds in stride(from: 0.0, through: 25 * 3600, by: 997) {
            let d = DateUtils.toDays(date: start.addingTimeInterval(seconds))
            let c = MoonUtils.getMoonCoords(d: d)
            let H = MoonUtils.getSiderealTime(d: d, lw: -longitude * degree, equationOfEquinoxes: c.equationOfEquinoxes) - c.rightAscension
            let topocentric = MoonUtils.getTopocentric(hourAngle: H, declination: c.declination, distance: c.distance, observer: observer)
            let direct = PositionUtils.getAltitude(h: topocentric.hourAngle, phi: latitude * degree, dec: topocentric.declination)
            #expect(abs(track.altitude(seconds: seconds) - direct) < 1e-5 * degree)
        }
    }

    /// At rise and set the upper limb sits on the apparent horizon: its geometric altitude is −34′ and
    /// the position reports its apparent altitude as 0. USNO for 2026-12-24 at Lisbon: set 08:30, rise 17:49.
    @Test func riseAndSetHappenWithTheUpperLimbOnTheHorizon() throws {
        let start = try utc("2026-12-24T00:00:00Z")
        let times = SunCalc.getMoonTimes(date: start, latitude: 38.7223, longitude: -9.1393)
        let rise = try #require(times.rise)
        let set = try #require(times.set)
        #expect(abs(rise.timeIntervalSince(try utc("2026-12-24T17:49:00Z"))) <= 45)
        #expect(abs(set.timeIntervalSince(try utc("2026-12-24T08:30:00Z"))) <= 45)
        for event in [rise, set] {
            let position = SunCalc.getMoonPosition(timeAndDate: event, latitude: 38.7223, longitude: -9.1393)
            #expect(abs((position.geometricAltitude + position.semiDiameter) / degree - -34.0 / 60) < 0.0005)
            #expect(abs(position.upperLimbAltitude / degree) < 0.0005)
            // The centre is refracted less than the limb's 34′ would suggest: 37′ at −0.85°.
            #expect(abs(position.altitude / degree - -0.23) < 0.02)
        }
    }

    /// Moons that only graze the horizon, where a small error in altitude moves the time by minutes or
    /// removes the event. USNO: Tromsø 2026-09-29 sets 12:20 and rises 12:54; Longyearbyen 2026-09-13
    /// rises 12:00 and sets 12:34, and stays below the horizon on the 14th.
    @Test(arguments: [
        (69.6492, 18.9553, "2026-09-29T00:00:00Z", "2026-09-29T12:54:00Z", "2026-09-29T12:20:00Z"),
        (78.2232, 15.6267, "2026-09-13T00:00:00Z", "2026-09-13T12:00:00Z", "2026-09-13T12:34:00Z")
    ])
    func grazingMoonsRiseAndSetWithTheUpperLimbOnTheHorizon(
        latitude: Double, longitude: Double, day: String, usnoRise: String, usnoSet: String
    ) throws {
        let times = SunCalc.getMoonTimes(date: try utc(day), latitude: latitude, longitude: longitude)
        let rise = try #require(times.rise)
        let set = try #require(times.set)
        #expect(abs(rise.timeIntervalSince(try utc(usnoRise))) <= 45)
        #expect(abs(set.timeIntervalSince(try utc(usnoSet))) <= 45)
        for event in [rise, set] {
            let position = SunCalc.getMoonPosition(timeAndDate: event, latitude: latitude, longitude: longitude)
            #expect(abs(position.upperLimbAltitude / degree) < 0.0005)
        }
        // Up between the two only when it rises first, as at Longyearbyen.
        let between = Date(timeIntervalSince1970: (rise.timeIntervalSince1970 + set.timeIntervalSince1970) / 2)
        let limb = SunCalc.getMoonPosition(timeAndDate: between, latitude: latitude, longitude: longitude).upperLimbAltitude
        #expect((limb > 0) == (rise < set))
        #expect(abs(limb / degree) < 0.1)
    }

    @Test func longyearbyenMoonStaysDownTheDayAfterItsGraze() throws {
        let times = SunCalc.getMoonTimes(date: try utc("2026-09-14T00:00:00Z"), latitude: 78.2232, longitude: 15.6267)
        #expect(times.rise == nil && times.set == nil && times.alwaysDown)
    }

    /// Refraction is pinned to the 34′ that rise and set assume on the apparent horizon, and stays a
    /// standard curve: within 0.5′ of Bennett's formula (Meeus 16.3), which takes the apparent altitude.
    @Test func refractionIsThirtyFourMinutesOnTheApparentHorizon() {
        let horizon = PositionUtils.horizonRefraction
        #expect(abs(horizon / degree - 34.0 / 60) < 1e-12)
        #expect(abs(PositionUtils.getAstroRefraction(h: -horizon) - horizon) < 1e-12)

        for trueAltitude in stride(from: -34.0 / 60, through: 90, by: 0.25) {
            let refraction = PositionUtils.getAstroRefraction(h: trueAltitude * degree) / degree
            let apparent = trueAltitude + refraction
            let bennett = 1 / tan((apparent + 7.31 / (apparent + 4.4)) * degree) / 60
            #expect(abs(refraction - bennett) < 0.5 / 60, "true altitude \(trueAltitude)")
        }
    }

    /// The apparent altitude keeps rising with the true altitude, also below the horizon, where JS
    /// suncalc holds the refraction at its value for 0° (29′).
    @Test func apparentAltitudeRisesWithTheTrueAltitude() {
        var previous = -Double.infinity
        for trueAltitude in stride(from: -6.0, through: 6, by: 0.01) {
            let apparent = trueAltitude + PositionUtils.getAstroRefraction(h: trueAltitude * degree) / degree
            #expect(apparent > previous)
            previous = apparent
        }
        let floor = PositionUtils.refractionFloor
        #expect(abs(floor / degree - -1.897) < 0.001)
        #expect(PositionUtils.getAstroRefraction(h: -5 * degree) == PositionUtils.getAstroRefraction(h: floor))
        #expect(abs(PositionUtils.getAstroRefraction(h: floor) / degree - 0.736) < 0.001)
    }
}
