import Foundation
@testable import SunCalc
import Testing

/// The Meeus ch. 25 Sun against independent references: Meeus's worked example 25.a, JPL Horizons
/// (ssd.jpl.nasa.gov, Sun 10, geodetic sites at sea level, airless apparent coordinates) and the
/// USNO rise/set service (aa.usno.navy.mil/api/rstt/oneday, UT days, times rounded to the minute).
struct SunModelTests {
    private let degree = Double.pi / 180

    private static let horizonsPositions: [(Double, Double, String, Double, Double)] = [
        (40.7128, -74.006, "2029-07-22T09:42:12Z", 61.857082, -1.110254),
        (40.7128, -74.006, "2029-08-12T15:42:38Z", 141.067259, 58.935157),
        (38.7223, -9.1393, "2027-10-01T18:35:38Z", 268.883779, -3.914996),
        (38.7223, -9.1393, "2025-08-05T13:32:41Z", 210.048225, 65.490929),
        (37.741, -25.67, "2026-07-04T21:03:07Z", 299.348381, 0.010834),
        (37.741, -25.67, "2026-05-01T13:51:50Z", 187.571682, 67.290228),
        (69.6492, 18.9553, "2029-11-06T12:57:54Z", 215.802864, 0.228210),
        (69.6492, 18.9553, "2026-06-29T11:32:00Z", 193.998085, 43.090564),
        (78.2232, 15.6267, "2030-03-27T17:56:09Z", 283.638389, 0.061564),
        (78.2232, 15.6267, "2026-06-03T07:55:35Z", 130.698878, 30.354940),
        (-33.8688, 151.2093, "2025-02-23T08:49:51Z", 256.189757, -3.059233),
        (-33.8688, 151.2093, "2031-01-09T00:33:57Z", 64.511995, 67.387039),
        (-0.1807, -78.4678, "2027-11-26T00:01:37Z", 248.423025, -14.095593),
        (-0.1807, -78.4678, "2026-02-23T17:14:03Z", 161.092612, 79.993081),
        (64.1466, -21.9426, "2027-09-05T06:28:42Z", 74.002106, -0.036956),
        (64.1466, -21.9426, "2029-07-06T14:40:05Z", 203.120166, 46.989447)
    ]

    private static let usnoDays: [(Double, Double, String, [String])] = [
        (38.7223, -9.1393, "2026-03-20", ["06:14", "06:40", "12:44", "18:48", "19:15"]),
        (38.7223, -9.1393, "2026-06-21", ["04:40", "05:12", "12:38", "20:05", "20:37"]),
        (38.7223, -9.1393, "2026-12-21", ["07:21", "07:51", "12:35", "17:18", "17:48"]),
        (37.741, -25.67, "2026-12-21", ["08:25", "08:54", "13:41", "18:27", "18:57"]),
        (40.7128, -74.006, "2026-06-21", ["08:52", "09:25", "16:58", "00:31", "01:04"]),
        (-33.8688, 151.2093, "2026-12-21", ["18:12", "18:41", "01:53", "09:05", "09:35"]),
        (-0.1807, -78.4678, "2026-03-20", ["10:57", "11:18", "17:21", "23:24", "23:45"]),
        (64.1466, -21.9426, "2026-12-21", ["10:03", "11:22", "13:26", "15:29", "16:49"]),
        (69.6492, 18.9553, "2026-03-20", ["03:44", "04:44", "10:52", "17:02", "18:02"]),
        (69.6492, 18.9553, "2029-10-12", ["04:43", "05:44", "10:31", "15:16", "16:17"]),
        (78.2232, 15.6267, "2026-03-20", ["03:06", "04:52", "11:05", "17:22", "19:10"]),
        (78.2232, 15.6267, "2029-10-12", ["05:10", "07:01", "10:44", "14:24", "16:14"]),
        (50.5, 30.5, "2013-03-05", ["04:01", "04:34", "10:09", "15:46", "16:19"])
    ]

    private static let usnoOwnDays: [(Double, Double, String, [String])] = [
        (38.7223, -9.1393, "2026-06-21", ["05:12", "12:38", "20:05"]),
        (37.741, -25.67, "2026-12-21", ["08:54", "13:41", "18:27"]),
        (50.5, 30.5, "2013-03-05", ["04:34", "10:09", "15:46"]),
        (69.6492, 18.9553, "2026-09-29", ["04:51", "10:35", "16:16"]),
        (78.2232, 15.6267, "2026-09-13", ["03:22", "10:53", "18:20"]),
        (78.2232, 15.6267, "2026-09-14", ["03:29", "10:53", "18:12"])
    ]

    private static let limbSites: [(Double, Double)] = [
        (38.7223, -9.1393), (69.6492, 18.9553), (78.2232, 15.6267), (-33.8688, 151.2093)
    ]

    private func utc(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    /// The listed times of one kind in the three solar days around a UT day. A UT day's events can
    /// belong to two solar days (New York's sunset falls after 0h UT).
    private func listed(_ time: KeyPath<SunCalc, Date?>, day: String, latitude: Double, longitude: Double) throws -> [Date] {
        let noon = try utc(day + "T12:00:00Z")
        return [-1.0, 0, 1].compactMap { offset in
            SunCalc.getTimes(date: noon.addingTimeInterval(offset * 86400), latitude: latitude, longitude: longitude)[keyPath: time]
        }
    }

    /// Meeus example 25.a: 1992 October 13, 0h TD. Apparent α = 13h 13m 31.4s (198.38083°),
    /// δ = −7°47′06″ (−7.78507°), R = 0.99766.
    @Test func reproducesMeeusExample25a() {
        let c = SunUtils.getSunCoords(d: 2448908.5 - 2451545 - MoonUtils.deltaT / 86400)
        let rightAscension = (c.rightAscension / degree + 360).truncatingRemainder(dividingBy: 360)
        #expect(abs(rightAscension - 198.38083) < 0.001)
        #expect(abs(c.declination / degree - -7.78507) < 0.001)
        #expect(abs(c.distance / SunUtils.astronomicalUnit - 0.99766) < 0.00001)
    }

    /// Horizons airless azimuth (from north) and elevation, one instant near the horizon and one high
    /// in the sky per site. Horizons is topocentric; the fork leaves out the Sun's 0.002° of parallax.
    @Test(arguments: horizonsPositions)
    func positionMatchesHorizons(latitude: Double, longitude: Double, time: String, azimuth: Double, elevation: Double) throws {
        let position = SunCalc.getSunPosition(timeAndDate: try utc(time), latitude: latitude, longitude: longitude)
        #expect(abs(position.altitude / degree - elevation) < 0.015)
        var difference = position.azimuth / degree + 180 - azimuth
        if difference > 180 { difference -= 360 }
        if difference < -180 { difference += 360 }
        // On the sky: a degree of azimuth shrinks with the cosine of the elevation.
        #expect(abs(difference) * cos(elevation * degree) < 0.015)
    }

    /// USNO for the UT day: begin civil twilight, rise, upper transit, set, end civil twilight.
    @Test(arguments: usnoDays)
    func timesMatchUSNO(latitude: Double, longitude: Double, day: String, usno: [String]) throws {
        let kinds: [KeyPath<SunCalc, Date?>] = [\.dawn, \.sunrise, \.solarNoon, \.sunset, \.dusk]
        for (kind, time) in zip(kinds, usno) {
            let reference = try utc("\(day)T\(time):00Z")
            let nearest = try listed(kind, day: day, latitude: latitude, longitude: longitude)
                .map { abs($0.timeIntervalSince(reference)) }.min()
            // Half a minute of rounding at USNO and the model's own few seconds.
            #expect(try #require(nearest) < 45, "\(day) \(time)")
        }
    }

    /// Sunrise, solar noon and sunset of the solar day returned for noon UT, on days when all three
    /// fall inside that UT day, so a time listed under the wrong day fails. The last three are the
    /// days of the grazing moons of `MoonModelTests`.
    @Test(arguments: usnoOwnDays)
    func ownSolarDayMatchesUSNO(latitude: Double, longitude: Double, day: String, usno: [String]) throws {
        let times = SunCalc.getTimes(date: try utc(day + "T12:00:00Z"), latitude: latitude, longitude: longitude)
        for (listed, time) in zip([times.sunrise, times.solarNoon, times.sunset], usno) {
            let reference = try utc("\(day)T\(time):00Z")
            #expect(abs(try #require(listed).timeIntervalSince(reference)) < 45, "\(day) \(time)")
        }
    }

    /// USNO, 2026-06-21: the Sun is continuously above the horizon at Tromsø (transits 10:46 and
    /// 22:46) and at Longyearbyen. Sunrise and sunset stay absent; the transits are still listed.
    @Test func midnightSunHasNoSunriseOrSunset() throws {
        let tromso = SunCalc.getTimes(date: try utc("2026-06-21T12:00:00Z"), latitude: 69.6492, longitude: 18.9553)
        #expect(tromso.sunrise == nil && tromso.sunset == nil)
        #expect(tromso.dawn == nil && tromso.dusk == nil)
        #expect(tromso.goldenHourEnd != nil && tromso.goldenHour != nil)
        #expect(abs(try #require(tromso.solarNoon).timeIntervalSince(try utc("2026-06-21T10:46:00Z"))) < 45)

        // The lower transit at 22:46 opens the next solar day.
        let next = SunCalc.getTimes(date: try utc("2026-06-22T12:00:00Z"), latitude: 69.6492, longitude: 18.9553)
        #expect(abs(try #require(next.nadir).timeIntervalSince(try utc("2026-06-21T22:46:00Z"))) < 45)

        let longyearbyen = SunCalc.getTimes(date: try utc("2026-06-21T12:00:00Z"), latitude: 78.2232, longitude: 15.6267)
        #expect(longyearbyen.sunrise == nil && longyearbyen.sunset == nil)
    }

    /// USNO, 2026-12-21: the Sun is continuously below the horizon at Tromsø, with civil twilight from
    /// 08:31 to 12:53, and below the twilight limit all day at Longyearbyen.
    @Test func polarNightHasNoSunriseOrSunset() throws {
        let tromso = SunCalc.getTimes(date: try utc("2026-12-21T12:00:00Z"), latitude: 69.6492, longitude: 18.9553)
        #expect(tromso.sunrise == nil && tromso.sunset == nil)
        #expect(abs(try #require(tromso.dawn).timeIntervalSince(try utc("2026-12-21T08:31:00Z"))) < 45)
        #expect(abs(try #require(tromso.dusk).timeIntervalSince(try utc("2026-12-21T12:53:00Z"))) < 45)

        let longyearbyen = SunCalc.getTimes(date: try utc("2026-12-21T12:00:00Z"), latitude: 78.2232, longitude: 15.6267)
        #expect(longyearbyen.sunrise == nil && longyearbyen.sunset == nil)
        #expect(longyearbyen.dawn == nil && longyearbyen.dusk == nil)
        #expect(longyearbyen.solarNoon != nil)
    }

    /// USNO, Reykjavik 2026-06-21: sunset 00:04 and sunrise 02:55 UT, never darker than civil twilight.
    @Test func brightNightKeepsSunriseAndSunsetWithoutCivilTwilight() throws {
        let times = SunCalc.getTimes(date: try utc("2026-06-21T12:00:00Z"), latitude: 64.1466, longitude: -21.9426)
        #expect(abs(try #require(times.sunrise).timeIntervalSince(try utc("2026-06-21T02:55:00Z"))) < 45)
        #expect(times.dawn == nil && times.dusk == nil)

        let before = SunCalc.getTimes(date: try utc("2026-06-20T12:00:00Z"), latitude: 64.1466, longitude: -21.9426)
        #expect(abs(try #require(before.sunset).timeIntervalSince(try utc("2026-06-21T00:04:00Z"))) < 45)
    }

    /// Sunrise and sunset are the instants when the centre is at −0.833° on the position that
    /// `getSunPosition` returns, which puts the upper limb's apparent altitude at 0.
    @Test(arguments: limbSites)
    func sunriseAndSunsetHaveTheUpperLimbOnTheHorizon(latitude: Double, longitude: Double) throws {
        for day in ["2026-03-20", "2026-09-29", "2027-02-20"] {
            let times = SunCalc.getTimes(date: try utc(day + "T12:00:00Z"), latitude: latitude, longitude: longitude)
            for event in [try #require(times.sunrise), try #require(times.sunset)] {
                let position = SunCalc.getSunPosition(timeAndDate: event, latitude: latitude, longitude: longitude)
                // Half a second of bisection is at most 0.002° of altitude.
                #expect(abs(position.altitude / degree - SunCalc.sunriseAltitude) < 0.002)
                #expect(abs(position.upperLimbAltitude / degree) < 0.002)
            }
            let noon = try #require(times.solarNoon)
            #expect(try #require(times.sunrise) < noon && noon < (try #require(times.sunset)))
            #expect(try #require(times.nadir) < (try #require(times.sunrise)))
        }
    }

    /// On every day of a year in the Arctic, a listed time has the Sun at its altitude, and a time is
    /// absent only when the Sun does not cross it on that side of noon: the Sun stays below the
    /// altitude at solar noon, or is already above it at the lower transit on that side.
    @Test func listedTimesAreAtTheirAltitudeAndAbsentOnesAreNotCrossed() throws {
        let (latitude, longitude) = (69.6492, 18.9553)
        let start = try utc("2026-01-01T12:00:00Z")
        let pairs: [(Double, KeyPath<SunCalc, Date?>, KeyPath<SunCalc, Date?>)] = [
            (-0.833, \.sunrise, \.sunset), (-0.3, \.sunriseEnd, \.sunsetStart), (-6, \.dawn, \.dusk),
            (-12, \.nauticalDawn, \.nauticalDusk), (-18, \.nightEnd, \.night), (6, \.goldenHourEnd, \.goldenHour),
            (-4, \.blueHourEnd, \.blueHour)
        ]
        func altitude(_ date: Date) -> Double {
            SunCalc.getSunPosition(timeAndDate: date, latitude: latitude, longitude: longitude).altitude / degree
        }
        var daysWithoutSunrise = 0
        var singleCrossings = 0
        for day in 0..<365 {
            let date = start.addingTimeInterval(Double(day) * 86400)
            let times = SunCalc.getTimes(date: date, latitude: latitude, longitude: longitude)
            let next = SunCalc.getTimes(date: date.addingTimeInterval(86400), latitude: latitude, longitude: longitude)
            // The solar day runs from its own nadir to the next day's.
            let before = altitude(try #require(times.nadir))
            let noon = altitude(try #require(times.solarNoon))
            let after = altitude(try #require(next.nadir))
            for (h, morning, evening) in pairs {
                let rise = times[keyPath: morning], set = times[keyPath: evening]
                #expect((rise != nil) == (before < h && noon > h))
                #expect((set != nil) == (noon > h && after < h))
                for time in [rise, set].compactMap({ $0 }) { #expect(abs(altitude(time) - h) < 0.002) }
                if (rise == nil) != (set == nil) { singleCrossings += 1 }
            }
            if times.sunrise == nil { daysWithoutSunrise += 1 }
        }
        // Tromsø: about two months of midnight sun and seven weeks of polar night.
        #expect((95...125).contains(daysWithoutSunrise))
        // An altitude is crossed once on the solar day a spell begins or ends: two days a year for
        // each of the six altitudes the Sun stays above for part of the summer (all but +6°).
        #expect(singleCrossings == 12)
    }

    /// Tromsø 2026: the midnight sun begins with a sunrise that no sunset follows, on the solar day
    /// of May 18, and ends with a sunset that no sunrise came before, on that of July 25.
    @Test func midnightSunBeginsAndEndsWithASingleCrossing() throws {
        let first = SunCalc.getTimes(date: try utc("2026-05-18T10:00:00Z"), latitude: 69.6492, longitude: 18.9553)
        #expect(abs(try #require(first.sunrise).timeIntervalSince(try utc("2026-05-17T22:51:20Z"))) < 60)
        #expect(first.sunset == nil)
        let last = SunCalc.getTimes(date: try utc("2026-07-25T10:00:00Z"), latitude: 69.6492, longitude: 18.9553)
        #expect(last.sunrise == nil)
        #expect(abs(try #require(last.sunset).timeIntervalSince(try utc("2026-07-25T22:37:30Z"))) < 60)
    }

    /// The Sun's distance feeds the Moon's phase angle: 0.9833 AU in early January, 1.0167 AU in early July.
    @Test func distanceFollowsTheOrbit() throws {
        let perihelion = SunUtils.getSunCoords(d: DateUtils.toDays(date: try utc("2026-01-03T12:00:00Z")))
        let aphelion = SunUtils.getSunCoords(d: DateUtils.toDays(date: try utc("2026-07-06T12:00:00Z")))
        #expect(abs(perihelion.distance / SunUtils.astronomicalUnit - 0.9833) < 0.0002)
        #expect(abs(aphelion.distance / SunUtils.astronomicalUnit - 1.0167) < 0.0002)
    }
}
