import Foundation
import Testing
@testable import PhotoPro

struct MoonModelTests {
    private func utc(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    /// Published instants (USNO): full moon 2026-12-24 01:28 UTC, new moon 2026-08-12 17:36 UTC.
    @Test func phaseInstantsUseTerrestrialTime() throws {
        let full = MoonEphemeris.findPhaseInstants(start: try utc("2026-12-20T00:00:00Z"), end: try utc("2026-12-28T00:00:00Z"), target: .full)
        let new = MoonEphemeris.findPhaseInstants(start: try utc("2026-08-08T00:00:00Z"), end: try utc("2026-08-16T00:00:00Z"), target: .new)
        #expect(full.count == 1 && new.count == 1)
        #expect(abs(try #require(full.first).timeIntervalSince(try utc("2026-12-24T01:28:00Z"))) < 60)
        #expect(abs(try #require(new.first).timeIntervalSince(try utc("2026-08-12T17:36:00Z"))) < 60)
    }

    /// ALGORITHM.md → "Special Moon Events" sanity list.
    @Test func supermoonListReproduces() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        let fullMoons = FullMoonFinder.findFullMoons(from: try utc("2024-01-01T00:00:00Z"), to: try utc("2027-01-01T00:00:00Z"), timeZone: zone)
        let supermoons = fullMoons.filter(\.isSupermoon).map { Formatting.string(from: $0.date, pattern: "yyyy-MM-dd", timeZone: zone) }
        #expect(supermoons == ["2024-08-19", "2024-09-18", "2024-10-17", "2024-11-15", "2025-10-07",
                               "2025-11-05", "2025-12-04", "2026-11-24", "2026-12-24"])
    }

    /// The Moon's sign follows its Meeus longitude: Leo in Meeus example 47.a (λ 133.16°), Cancer at the
    /// December 2026 full moon (opposite the Sun at about 272°).
    @Test func moonZodiacSignUsesTheMeeusLongitude() throws {
        let example = Date(timeIntervalSince1970: (2448724.5 - 2440587.5) * 86400 - 69)
        #expect(Zodiac.getMoonZodiacSign(date: example) == "Leo")
        #expect(Zodiac.getMoonZodiacSign(date: try utc("2026-12-24T01:28:00Z")) == "Cancer")
        let signs = ["Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo", "Libra", "Scorpio", "Sagittarius", "Capricorn", "Aquarius", "Pisces"]
        var date = try utc("2026-01-01T00:00:00Z")
        for _ in 0..<60 {
            let longitude = MoonEphemeris.eclipticLongitude(at: date)
            #expect(Zodiac.getMoonZodiacSign(date: date) == signs[Int(longitude / 30)])
            date = date.addingTimeInterval(13 * 3600)
        }
    }

    /// At Tromsø the Moon is circumpolar near the December 2026 full moon and never rises in late June 2026.
    @Test func polarMoonKeepsItsReason() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let up = MoonCalculator.getMoonData(date: try utc("2026-12-24T11:00:00Z"), lat: 69.6492, lon: 18.9553, timeZone: zone)
        #expect(up.moonrise == nil && up.moonset == nil)
        #expect(up.alwaysUp && !up.alwaysDown)
        #expect(up.riseSetNotice == "Moon stays up all day")

        let down = MoonCalculator.getMoonData(date: try utc("2026-06-30T11:00:00Z"), lat: 69.6492, lon: 18.9553, timeZone: zone)
        #expect(down.moonrise == nil && down.moonset == nil)
        #expect(!down.alwaysUp && down.alwaysDown)
        #expect(down.riseSetNotice == "Moon stays below the horizon")

        let ordinary = MoonCalculator.getMoonData(date: try utc("2026-11-01T11:00:00Z"), lat: 69.6492, lon: 18.9553, timeZone: zone)
        #expect(ordinary.moonrise != nil && ordinary.riseSetNotice == nil)
    }

    /// Fairbanks, 28 July 2026: moonrise at 00:38 and at 23:41, moonset at 01:35.
    @Test func aDayCanHaveTwoMoonrises() throws {
        let zone = try #require(TimeZone(identifier: "America/Anchorage"))
        let moon = MoonCalculator.getMoonData(date: try utc("2026-07-28T20:00:00Z"), lat: 64.84, lon: -147.72, timeZone: zone)
        #expect(moon.moonrises.count == 2 && moon.moonsets.count == 1)
        #expect(moon.moonrise == moon.moonrises.first && moon.moonset == moon.moonsets.first)
        #expect(moon.riseSetNotice == nil)
    }

    /// New York: full at 20:28 on 23 December 2026. Live lists keep it until noon on the 24th.
    @Test func aPassedFullMoonReadsAsPassed() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let full = try #require(FullMoonFinder.findFullMoons(startDate: try utc("2026-12-23T05:00:00Z"), months: 1, timeZone: zone).first)
        func label(_ now: String) throws -> String? {
            MoonInstant.passed(full.date, now: try utc(now), format: .twentyFourHour, timeZone: zone)
        }
        #expect(try label("2026-12-24T01:28:00Z") == nil)
        #expect(try label("2026-12-24T01:29:00Z") == "20:28 today")
        #expect(try label("2026-12-24T16:00:00Z") == "20:28 yesterday")
    }

    /// The card scores the 22:00 nearest the instant, then the next one while it is listed.
    @Test func aFullMoonIsScoredOnItsNearestEvening() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        func evening(_ instant: String, now: String) throws -> Date? {
            FullMoonFinder.weatherEvening(for: try utc(instant), now: try utc(now), timeZone: zone)
        }
        // Full at 01:28 on the 24th: the evening of the 23rd is 3.5 hours away.
        #expect(try evening("2026-12-24T01:28:00Z", now: "2026-12-20T12:00:00Z") == utc("2026-12-23T22:00:00Z"))
        #expect(try evening("2026-12-24T01:28:00Z", now: "2026-12-23T22:30:00Z") == utc("2026-12-23T22:00:00Z"))
        #expect(try evening("2026-12-24T01:28:00Z", now: "2026-12-24T09:00:00Z") == utc("2026-12-24T22:00:00Z"))
        #expect(try evening("2026-12-24T01:28:00Z", now: "2026-12-25T09:00:00Z") == nil)
        #expect(try evening("2026-12-24T16:00:00Z", now: "2026-12-20T12:00:00Z") == utc("2026-12-24T22:00:00Z"))
    }

    /// "Supermoon distance" belongs to the full moon; a close crescent is only near perigee.
    @Test func supermoonNoteNeedsAFullMoon() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        let full = MoonCalculator.getMoonData(date: try utc("2026-12-24T01:28:00Z"), lat: 38.7223, lon: -9.1393, timeZone: zone)
        #expect(full.distance < MoonEphemeris.supermoonDistanceKm)
        #expect(full.isNearFull)

        // Perigee a day after the 2026-05-16 new moon. Horizons: 358,257 km, 2.3% illuminated.
        let crescent = MoonCalculator.getMoonData(date: try utc("2026-05-18T00:00:00Z"), lat: 38.7223, lon: -9.1393, timeZone: zone)
        #expect(crescent.distance < MoonEphemeris.supermoonDistanceKm)
        #expect(crescent.illumination < 15)
        #expect(!crescent.isNearFull)
    }

    /// The map path meets the horizon at the rise and set rays.
    @Test func skyPathHorizonMatchesMoonriseAndMoonset() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        var date = try utc("2026-12-01T12:00:00Z")
        for _ in 0..<20 {
            let times = MoonCalculator.getMoonRiseSet(date: date, lat: 38.7223, lon: -9.1393, timeZone: zone)
            for event in [times.rise, times.set].compactMap({ $0 }) {
                // The path follows the upper limb, which is on the horizon at rise and set whatever the Moon's distance.
                #expect(abs(SkyPath.position(.moon, at: event, lat: 38.7223, lon: -9.1393).point.altitude) < 0.001)
            }
            date = date.addingTimeInterval(86_400)
        }
    }
}
