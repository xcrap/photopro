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

    /// At rise and set the upper limb sits on the horizon: the refracted centre is about 0.34° below it.
    @Test func riseHappensWithTheUpperLimbOnTheHorizon() throws {
        let start = try utc("2026-12-24T00:00:00Z")
        let rise = try #require(SunCalc.getMoonTimes(date: start, latitude: 38.7223, longitude: -9.1393).rise)
        let altitude = SunCalc.getMoonPosition(timeAndDate: rise, latitude: 38.7223, longitude: -9.1393).altitude / degree
        #expect(abs(altitude - -0.34) < 0.03)
    }
}
