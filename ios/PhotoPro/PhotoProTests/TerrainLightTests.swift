import Foundation
import Testing
@testable import PhotoPro

extension HorizonProfile {
    /// Level ground or open sea, as the ray march reports it for the 1.7 m eye.
    static func level(latitude: Double, longitude: Double) -> HorizonProfile {
        ridge(latitude: latitude, longitude: longitude, angle: -TerrainHorizon.levelDip)
    }

    /// The same skyline angle in every direction.
    static func ridge(latitude: Double, longitude: Double, angle: Double) -> HorizonProfile {
        HorizonProfile(latitude: latitude, longitude: longitude, elevation: 0,
                       angles: [Float(angle)], distances: [5000], sea: [angle < 0])
    }
}

/// Terrain light against the listed rise and set. The USNO times (aa.usno.navy.mil/api/rstt/oneday,
/// rounded to the minute) are for the UT day; each site's local day below contains both events.
struct TerrainLightTests {
    struct Site: Sendable, CustomTestStringConvertible {
        let name: String
        let latitude: Double
        let longitude: Double
        let zone: String
        let noon: String
        let usnoMoonrise: String
        let usnoMoonset: String
        let usnoSunrise: String
        let usnoSunset: String
        var testDescription: String { name }
    }

    static let sites = [
        Site(name: "Lisbon", latitude: 38.7223, longitude: -9.1393, zone: "Europe/Lisbon",
             noon: "2026-12-24T12:00:00Z", usnoMoonrise: "2026-12-24T17:49:00Z", usnoMoonset: "2026-12-24T08:30:00Z",
             usnoSunrise: "2026-12-24T07:52:00Z", usnoSunset: "2026-12-24T17:20:00Z"),
        Site(name: "Ponta Delgada", latitude: 37.741, longitude: -25.67, zone: "Atlantic/Azores",
             noon: "2026-12-24T13:00:00Z", usnoMoonrise: "2026-12-24T19:02:00Z", usnoMoonset: "2026-12-24T09:35:00Z",
             usnoSunrise: "2026-12-24T08:56:00Z", usnoSunset: "2026-12-24T18:29:00Z"),
        // The Moon only grazes the horizon: it is down for 34 minutes at Tromsø and up for 34 at Longyearbyen.
        Site(name: "Tromsø", latitude: 69.6492, longitude: 18.9553, zone: "Europe/Oslo",
             noon: "2026-09-29T10:00:00Z", usnoMoonrise: "2026-09-29T12:54:00Z", usnoMoonset: "2026-09-29T12:20:00Z",
             usnoSunrise: "2026-09-29T04:51:00Z", usnoSunset: "2026-09-29T16:16:00Z"),
        Site(name: "Longyearbyen", latitude: 78.2232, longitude: 15.6267, zone: "Arctic/Longyearbyen",
             noon: "2026-09-13T10:00:00Z", usnoMoonrise: "2026-09-13T12:00:00Z", usnoMoonset: "2026-09-13T12:34:00Z",
             usnoSunrise: "2026-09-13T03:22:00Z", usnoSunset: "2026-09-13T18:20:00Z")
    ]

    private func utc(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    /// Over level ground the Moon clears the terrain at moonrise and drops behind it at moonset, at
    /// every latitude. With 29′ of refraction below the horizon the Tromsø moonrise came 12 minutes
    /// late and the Longyearbyen Moon never cleared.
    @Test(arguments: sites)
    func levelGroundGivesTheListedMoonriseAndMoonset(site: Site) throws {
        let zone = try #require(TimeZone(identifier: site.zone))
        let date = try utc(site.noon)
        let listed = MoonCalculator.getMoonRiseSet(date: date, lat: site.latitude, lon: site.longitude, timeZone: zone)
        let rise = try #require(listed.rise)
        let set = try #require(listed.set)
        #expect(abs(rise.timeIntervalSince(try utc(site.usnoMoonrise))) <= 45)
        #expect(abs(set.timeIntervalSince(try utc(site.usnoMoonset))) <= 45)

        let level = HorizonProfile.level(latitude: site.latitude, longitude: site.longitude)
        let light = TerrainHorizon.light(.moon, on: date, profile: level, timeZone: zone)
        #expect(abs(try #require(light.first).timeIntervalSince(rise)) < 5)
        #expect(abs(try #require(light.last).timeIntervalSince(set)) < 5)
    }

    /// Over level ground first and last light are sunrise and sunset. SunCalc's original times came
    /// from an hour-angle formula that was a minute or more away from its own Sun position, so the
    /// two could not agree; `getTimes` now solves on that position.
    @Test(arguments: sites)
    func levelGroundGivesTheListedSunriseAndSunset(site: Site) throws {
        let zone = try #require(TimeZone(identifier: site.zone))
        let date = try utc(site.noon)
        let listed = SunCalculator.getSunTimes(date: date, lat: site.latitude, lon: site.longitude, timeZone: zone)
        let rise = try #require(listed.sunrise)
        let set = try #require(listed.sunset)
        #expect(abs(rise.timeIntervalSince(try utc(site.usnoSunrise))) <= 45)
        #expect(abs(set.timeIntervalSince(try utc(site.usnoSunset))) <= 45)

        let level = HorizonProfile.level(latitude: site.latitude, longitude: site.longitude)
        let summary = TerrainLightSummary(profile: level, day: date, timeZone: zone)
        #expect(abs(try #require(summary.sun.first).timeIntervalSince(rise)) < 5)
        #expect(abs(try #require(summary.sun.last).timeIntervalSince(set)) < 5)
        // The Sun tab's row reads "Same as sunrise" and "Same as sunset".
        #expect(summary.riseDelayMinutes == 0)
        #expect(summary.setLeadMinutes == 0)
    }

    @Test func aRidgeCanMoveLastLightIntoTheDayBeforeSunset() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let day = PlannerDay(containing: try utc("2027-06-21T12:00:00Z"), in: zone)
        let ridge = HorizonProfile.ridge(latitude: 64.1466, longitude: -21.9426, angle: 1)
        let summary = TerrainLightSummary(profile: ridge, day: day.start, timeZone: zone)
        let last = try #require(summary.sun.last)
        let sunset = try #require(summary.sunset)
        // Last light at 23:35 precedes tomorrow's 00:03 sunset. Today's 00:03 belongs to last night.
        #expect(last < day.end && sunset > day.end)
        #expect((27...30).contains(try #require(summary.setLeadMinutes)))
    }

    @Test func aRidgeInTheMidnightSunHasNoSunsetToCompareWith() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let ridge = HorizonProfile.ridge(latitude: 69.6492, longitude: 18.9553, angle: 1)
        let summary = TerrainLightSummary(profile: ridge, day: try utc("2026-05-18T10:00:00Z"), timeZone: zone)
        // Tromsø's only sunset was at 00:29. The ridge hides the midnight sun the following evening.
        #expect(summary.sun.last != nil)
        #expect(summary.setLeadMinutes == nil)
        #expect(summary.riseDelayMinutes != nil)
    }

    /// A ridge 3° high all round. The Moon clears it when its upper limb appears 3° above level
    /// ground. The fork's tests check the refraction there (about 14′, not the horizon's 34′).
    @Test func aRidgeIsClearedWhenTheUpperLimbAppearsAboveIt() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let date = try utc("2026-12-24T12:00:00Z")
        let (lat, lon) = (38.7223, -9.1393)
        let ridge = HorizonProfile.ridge(latitude: lat, longitude: lon, angle: 3)
        let rise = try #require(MoonCalculator.getMoonRiseSet(date: date, lat: lat, lon: lon, timeZone: zone).rise)
        let clears = try #require(TerrainHorizon.light(.moon, on: date, profile: ridge, timeZone: zone).first)
        // 3° at Lisbon's latitude take about a quarter of an hour.
        #expect(clears.timeIntervalSince(rise) > 10 * 60 && clears.timeIntervalSince(rise) < 25 * 60)

        let limb = TerrainHorizon.apparentPosition(.moon, at: clears, latitude: lat, longitude: lon).upperLimb
        #expect(abs(limb - (3 + TerrainHorizon.levelDip)) < 0.005)
        #expect(abs(TerrainHorizon.levelDip - 0.039) < 0.0005)
    }

    /// At Lisbon the Sun rises near 119° behind an 8° ridge that falls to 2° past 125°, and sets near 241°
    /// behind the mirror image. The card quotes the skyline the Sun clears, not the one at sunrise.
    @Test func theQuotedSkylineIsTheOneTheSunClears() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let (lat, lon) = (38.7223, -9.1393)
        let high = (0..<720).map { abs($0 - 360) > 110 }
        let profile = HorizonProfile(latitude: lat, longitude: lon, elevation: 0, angles: high.map { $0 ? 8 : 2 },
                                     distances: high.map { $0 ? 3_000 : 9_000 }, sea: high.map { _ in false })
        let summary = TerrainLightSummary(profile: profile, day: try utc("2026-12-24T12:00:00Z"), timeZone: zone)
        for (instant, quoted) in [(summary.sun.first, summary.riseSkyline), (summary.sun.last, summary.setSkyline)] {
            let limb = TerrainHorizon.apparentPosition(.sun, at: try #require(instant), latitude: lat, longitude: lon).upperLimb
            #expect(limb > 3 && limb < 7)
            // The edge between the ridges is steep: 5 s of the bisection move the skyline 0.2°.
            #expect(abs(try #require(quoted).angle + TerrainHorizon.levelDip - limb) < 0.3)
        }
    }

    /// The moving ray is solid from the listed moonrise on, and the sky path ends on the rise and set
    /// rays. A fixed −0.34° for the centre drew the ray dashed at the rise of a near Moon (Lisbon, a
    /// supermoon) and ended the Longyearbyen path 0.7° from the rays.
    @Test(arguments: sites)
    func thePlannerHorizonIsTheListedRiseAndSet(site: Site) throws {
        let zone = try #require(TimeZone(identifier: site.zone))
        let day = PlannerDay(containing: try utc(site.noon), in: zone)
        let (lat, lon) = (site.latitude, site.longitude)
        let events = PlannerRays.events(.moon, day: day, lat: lat, lon: lon)
        let rise = try #require(events.first { $0.kind == .moonrise })
        let set = try #require(events.first { $0.kind == .moonset })

        #expect(PlannerRays.position(.moon, at: rise.time.addingTimeInterval(2), lat: lat, lon: lon).kind == .moonNow)
        #expect(PlannerRays.position(.moon, at: rise.time.addingTimeInterval(-2), lat: lat, lon: lon).kind == .moonBelow)
        #expect(PlannerRays.position(.moon, at: set.time.addingTimeInterval(-2), lat: lat, lon: lon).kind == .moonNow)
        #expect(PlannerRays.position(.moon, at: set.time.addingTimeInterval(2), lat: lat, lon: lon).kind == .moonBelow)

        let runs = SkyPath.runs(.moon, from: day.start, to: day.end, lat: lat, lon: lon)
        let starts = runs.compactMap(\.first).filter { $0.altitude == 0 }
        let ends = runs.compactMap(\.last).filter { $0.altitude == 0 }
        #expect(starts.count == 1 && ends.count == 1)
        #expect(abs(try #require(starts.first).azimuth - rise.azimuth) < 0.1)
        #expect(abs(try #require(ends.first).azimuth - set.azimuth) < 0.1)
    }
}
