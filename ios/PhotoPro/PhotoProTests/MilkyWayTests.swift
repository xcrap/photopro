import Foundation
import Testing
@testable import PhotoPro

struct MilkyWayTests {
    private let newYork = (latitude: 40.713, longitude: -74.006, zone: TimeZone(identifier: "America/New_York")!)

    private func date(_ iso: String) -> Date { ISODate.parse(iso)! }

    private func night(_ day: String, _ latitude: Double, _ longitude: Double, _ zone: String, skyline: Double? = nil) -> MilkyWay.Night {
        MilkyWay.night(
            of: date(day), latitude: latitude, longitude: longitude, timeZone: TimeZone(identifier: zone)!,
            profile: skyline.map { level($0, latitude, longitude) }
        )
    }

    /// The same skyline in every direction.
    private func level(_ angle: Double, _ latitude: Double, _ longitude: Double) -> HorizonProfile {
        let rays = HorizonProfile.rayCount
        return HorizonProfile(
            latitude: latitude, longitude: longitude, elevation: 0, angles: Array(repeating: Float(angle), count: rays),
            distances: Array(repeating: 1000, count: rays), sea: Array(repeating: false, count: rays)
        )
    }

    private func minutes(_ a: Date?, _ iso: String) -> Double {
        a.map { abs($0.timeIntervalSince(date(iso))) / 60 } ?? .infinity
    }

    // MARK: - Position

    @Test func siderealTimeAndPrecessionMatchMeeus() {
        // Example 12.b: 10 April 1987, 19:21 UT.
        #expect(abs(MilkyWay.siderealTime(at: date("1987-04-10T19:21:00Z")) - 128.7378734) < 1e-5)
        // Example 21.b: θ Persei on 13.19 November 2028.
        let theta = MilkyWay.precess(41.054063, 49.227750, to: Date(timeIntervalSince1970: (2462088.69 - 2440587.5) * 86_400))
        #expect(abs(theta.rightAscension - 41.547214) < 1e-5)
        #expect(abs(theta.declination - 49.348483) < 1e-5)
    }

    /// Airless altitudes and azimuths from a separate calculation with rotation matrices, the IAU 2006
    /// precession and the Earth rotation angle.
    @Test(arguments: [
        (40.713, -74.006, "2026-06-15T05:00:00Z", 20.2366, 177.8143),
        (40.713, -74.006, "2027-02-20T10:00:00Z", 10.7099, 144.4922),
        (51.5074, -0.1278, "2027-02-20T10:00:00Z", 4.3645, 208.6492),
        (-33.8688, 151.2093, "2030-08-01T12:30:00Z", 70.6818, 278.5494),
        (-0.18, -78.47, "2026-06-15T05:00:00Z", 60.4391, 167.8683)
    ])
    func theCoreIsWhereAnotherCalculationPutsIt(latitude: Double, longitude: Double, instant: String, altitude: Double, azimuth: Double) {
        let position = MilkyWay.corePosition(at: date(instant), latitude: latitude, longitude: longitude)
        #expect(abs(position.azimuth - azimuth) < 0.02)
        // The app adds refraction, up to 0.2° at these altitudes.
        #expect((0...0.2).contains(position.altitude - altitude))
    }

    // MARK: - Windows

    /// Windows from the same separate calculation, with a low-precision Sun, near the new moon of 15 June 2026.
    @Test func aMoonlessSummerNightHasAWindowFromEveningToDawn() throws {
        let night = night("2026-06-14T16:00:00Z", newYork.latitude, newYork.longitude, newYork.zone.identifier)
        let window = try #require(night.window)
        #expect(minutes(window.start, "2026-06-15T02:34:40Z") < 1)
        #expect(minutes(window.end, "2026-06-15T07:18:00Z") < 1)
        #expect(window.before == .bright)
        #expect(window.after == .bright)
        #expect(window.isMoonless && !night.isTwilight && night.obstacle == nil)
        // On the meridian, due south.
        #expect(abs(window.position.azimuth - 180) < 0.1)
        #expect(abs(window.position.altitude - 20.3) < 0.1)
        #expect(night.path.contains { $0.time > window.start && $0.time < window.end })
    }

    @Test func theSkylineShortensTheWindow() throws {
        let night = night("2026-06-14T16:00:00Z", newYork.latitude, newYork.longitude, newYork.zone.identifier, skyline: 15 - TerrainHorizon.levelDip)
        let window = try #require(night.window)
        #expect(minutes(window.start, "2026-06-15T03:10:00Z") < 1)
        #expect(minutes(window.end, "2026-06-15T07:08:40Z") < 1)
        #expect(window.before == .hidden)
        #expect(window.after == .hidden)

        let valley = self.night("2026-06-14T16:00:00Z", newYork.latitude, newYork.longitude, newYork.zone.identifier, skyline: 25)
        #expect(valley.window == nil)
        #expect(valley.obstacle == .skyline)
        #expect(!valley.path.isEmpty)
    }

    @Test func farSouthTheCorePassesOverhead() throws {
        let night = night("2026-06-15T02:00:00Z", -33.8688, 151.2093, "Australia/Sydney")
        let window = try #require(night.window)
        #expect(minutes(window.start, "2026-06-15T08:22:20Z") < 1)
        #expect(minutes(window.end, "2026-06-15T19:29:00Z") < 1)
        #expect(window.position.altitude > 84)
    }

    @Test func aNightWithoutAWindowSaysWhy() {
        // In December the core is near the Sun.
        #expect(night("2026-12-23T17:00:00Z", newYork.latitude, newYork.longitude, newYork.zone.identifier).obstacle == .season)
        // At 64° north the core stays below 5°, and at 55° the June night does not reach nautical darkness.
        #expect(night("2026-06-14T12:00:00Z", 64.1466, -21.9426, "Atlantic/Reykjavik").obstacle == .latitude)
        #expect(night("2026-06-20T12:00:00Z", 55.7, 12.57, "Europe/Copenhagen").obstacle == .noDarkness)
    }

    @Test func whiteNightsUseNauticalDarkness() throws {
        let night = night("2026-06-14T11:00:00Z", 51.5074, -0.1278, "Europe/London")
        let window = try #require(night.window)
        #expect(night.isTwilight)
        #expect(minutes(window.start, "2026-06-14T22:20:20Z") < 1)
        #expect(minutes(window.end, "2026-06-15T01:41:20Z") < 1)
    }

    @Test func theMoonEndsAWindowOrLightsAllOfIt() throws {
        let zone = newYork.zone.identifier
        // Full moon on 30 June 2026: it is up all night, so the window is there but with moonlight.
        let bright = try #require(night("2026-06-29T16:00:00Z", newYork.latitude, newYork.longitude, zone).window)
        #expect(!bright.isMoonless)
        // A week earlier the half Moon sets in the night, and the window starts then.
        let half = try #require(night("2026-06-21T16:00:00Z", newYork.latitude, newYork.longitude, zone).window)
        #expect(half.isMoonless)
        #expect(half.before == .moonlit)
        #expect(half.before.reason(starting: true) == "Moonlight fades enough")
        let set = try #require(MoonCalculator.getMoonCrossings(
            date: date("2026-06-22T16:00:00Z"), lat: newYork.latitude, lon: newYork.longitude, timeZone: newYork.zone).sets.first)
        // Within its last degrees the Moon no longer counts.
        #expect((0...40 * 60).contains(set.timeIntervalSince(half.start)))
    }

    @Test func moonlightCanEndTheWindowAnHourAfterMoonrise() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let window = try #require(night("2027-03-02T13:00:00Z", 37.74, -25.67, zone.identifier).window)
        let rise = try #require(MoonCalculator.getMoonCrossings(
            date: window.end, lat: 37.74, lon: -25.67, timeZone: zone
        ).rises.first)
        #expect(window.end.timeIntervalSince(rise) > 55 * 60)
        #expect(window.after.reason(starting: false) == "Moonlight becomes too strong")
    }

    @Test func aSouthPolarNightLastsFromNoonToNoon() throws {
        let night = night("2026-06-15T12:00:00Z", -89, 0, "UTC")
        let window = try #require(night.window)
        #expect(window.duration == 86_400)
        #expect(window.before == .clear && window.after == .clear)
        #expect(window.contains(window.best))
    }

    // MARK: - The nights ahead

    @Test func theNextPeriodsStartWithTheSeasonAndFollowTheMoon() throws {
        let clock = ContinuousClock()
        var periods: [MilkyWay.Period] = []
        let time = clock.measure {
            periods = MilkyWay.periods(from: date("2026-12-23T17:00:00Z"), count: 3, latitude: newYork.latitude,
                                       longitude: newYork.longitude, timeZone: newYork.zone, profile: nil)
        }
        #expect(time < .seconds(5))
        #expect(periods.count == 3)
        let first = try #require(periods.first)
        #expect(Formatting.string(from: first.first, pattern: "yyyy-MM", timeZone: newYork.zone) == "2027-02")
        for period in periods {
            let window = try #require(period.best.window)
            #expect(window.isMoonless && window.duration >= MilkyWay.shortestWindow)
            #expect(period.first <= period.best.evening && period.best.evening <= period.last)
        }
        // A new moon falls inside each, and a full moon between them.
        #expect(zip(periods, periods.dropFirst()).allSatisfy { $0.last < $1.first })
        #expect(MilkyWay.periods(from: date("2026-12-23T17:00:00Z"), count: 3, latitude: 64, longitude: -22,
                                 timeZone: TimeZone(identifier: "Atlantic/Reykjavik")!, profile: nil).isEmpty)
    }

    @Test func aWindowBeforeDawnBelongsToLastNightUntilItEnds() async throws {
        let day = AstroDateHelper.localMidnight(for: date("2026-06-15T16:00:00Z"), in: newYork.zone)
        let forecast = await MilkyWayForecast.calculate(
            day: day, latitude: newYork.latitude, longitude: newYork.longitude, timeZone: newYork.zone, profile: nil
        )
        let last = try #require(forecast.lastNight.window)
        #expect(forecast.current(at: last.start, live: true).evening == forecast.lastNight.evening)
        #expect(forecast.current(at: last.end, live: true).evening == forecast.tonight.evening)
        #expect(forecast.current(at: last.start, live: false).evening == forecast.tonight.evening)
    }
}
