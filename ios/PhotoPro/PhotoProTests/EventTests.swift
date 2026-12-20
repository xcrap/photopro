import Foundation
import Testing
@testable import PhotoPro

struct EventTests {
    private let newYork = TimeZone(identifier: "America/New_York")!
    private let newYorkLatitude = 40.7128
    private let newYorkLongitude = -74.006

    private func date(_ string: String) throws -> Date {
        try Date(string, strategy: .iso8601)
    }

    // MARK: - Meteor showers

    /// IMO solar longitudes are J2000.0 values. Published IMO peaks: Perseids 2024 Aug 12 13h UT
    /// (λ 140.0°), Geminids 2024 Dec 14 01h UT (λ 262.2°).
    @Test(arguments: [
        (140.0, 2024, "2024-08-12T13:00:00Z"),
        (262.2, 2024, "2024-12-14T01:00:00Z"),
    ])
    func showerPeaksMatchPublishedIMOTimes(longitude: Double, year: Int, published: String) throws {
        let peak = SolarLongitude.findDateForSolarLongitude(longitude, year: year)
        #expect(abs(peak.timeIntervalSince(try date(published))) <= 3600)
        // Converged to seconds: the Sun moves about 0.0007° per minute.
        #expect(abs(SolarLongitude.getSolarLongitudeJ2000(peak) - longitude) < 0.0002)
    }

    @Test func quadrantidsAreFoundAcrossNewYear() throws {
        // IMO 2025: Jan 3, 15h UT (λ 283.15°).
        let shower2025 = try #require(MeteorCalculator.getNextMeteorShower(
            fromDate: try date("2024-12-28T00:00:00Z"), userLatitude: newYorkLatitude, timeZone: newYork
        ))
        #expect(shower2025.name == "Quadrantids")
        #expect(abs(shower2025.peakDate.timeIntervalSince(try date("2025-01-03T15:00:00Z"))) <= 3600)

        // The coming peak is in the night of Jan 3–4 in New York, not in daylight on Jan 3.
        let shower2027 = try #require(MeteorCalculator.getNextMeteorShower(
            fromDate: try date("2026-12-24T00:00:00Z"), userLatitude: newYorkLatitude, timeZone: newYork
        ))
        #expect(shower2027.name == "Quadrantids")
        #expect(abs(shower2027.peakDate.timeIntervalSince(try date("2027-01-04T03:25:00Z"))) <= 3600)
        let sun = SunCalculator.getSunPosition(date: shower2027.peakDate, lat: newYorkLatitude, lon: newYorkLongitude)
        #expect(sun.altitude < -18)
    }

    @Test func everyBundledShowerLongitudeIsInsideTheSearchWindow() {
        // Outside the window the search falls back to an estimate that can be days out.
        let longitudes = MeteorCalculator.bundledSolarLongitudes
        #expect(!longitudes.isEmpty && longitudes.count == MeteorCalculator.bundledShowerCount * 3)
        for year in 2024...2045 {
            for longitude in longitudes {
                let found = SolarLongitude.findDateForSolarLongitude(longitude, year: year)
                var residual = SolarLongitude.getSolarLongitudeJ2000(found) - longitude
                if residual > 180 { residual -= 360 }
                if residual < -180 { residual += 360 }
                #expect(abs(residual) < 0.01, "λ \(longitude)° in \(year) is off by \(residual)°")
            }
        }
    }

    @Test func orionidsStartOnTheirOwnLongitudeIn2027() throws {
        // λ 189° is 5.06 days after the uniform-motion estimate, outside the old ±5-day window.
        let found = SolarLongitude.findDateForSolarLongitude(189, year: 2027)
        #expect(abs(found.timeIntervalSince(try date("2027-10-02T19:33:00Z"))) < 1800)
    }

    @Test func solarLongitudeOfDateIsUnchangedForTheMoon() throws {
        // Meeus, Example 25.a: the Sun's true longitude at 1992 October 13.0 TD is 199.90988°.
        #expect(abs(SolarLongitude.getSolarLongitude(try date("1992-10-13T00:00:00Z")) - 199.90988) < 0.002)
        let instant = try date("2027-01-01T00:00:00Z")
        let difference = SolarLongitude.getSolarLongitude(instant) - SolarLongitude.getSolarLongitudeJ2000(instant)
        #expect(abs(difference - 0.377) < 0.001)
    }

    @Test func listsKeepAShowerForTwelveHoursAfterItsPeakButTheNextShowerSkipsIt() throws {
        let showers = MeteorCalculator.getMeteorShowers(year: 2026, userLatitude: newYorkLatitude, referenceDate: try date("2026-12-01T00:00:00Z"))
        let geminids = try #require(showers.first { $0.name == "Geminids" })

        let afterPeak = geminids.peakDate.addingTimeInterval(6 * 3600)
        let listed = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: afterPeak, months: 12, userLatitude: newYorkLatitude, timeZone: newYork, includingRecentPeaks: true
        )
        #expect(listed.first?.name == "Geminids")
        let next = MeteorCalculator.getNextMeteorShower(fromDate: afterPeak, userLatitude: newYorkLatitude, timeZone: newYork)
        #expect(next?.name == "Ursids")

        let later = geminids.peakDate.addingTimeInterval(MeteorCalculator.listedAfterPeak + 60)
        let laterList = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: later, months: 12, userLatitude: newYorkLatitude, timeZone: newYork, includingRecentPeaks: true
        )
        #expect(laterList.first?.name == "Ursids")
    }

    // MARK: - Eclipses

    private func eclipse(_ instant: String, _ category: EclipseCategory) throws -> EclipseEvent {
        let all = category == .solar ? EclipseCalculator.loadSolarEclipses() : EclipseCalculator.loadLunarEclipses()
        let target = try date(instant)
        return try #require(all.first { $0.date == target })
    }

    @Test func aLunarEclipseStaysListedUntilItEnds() throws {
        // Berlin: greatest eclipse at 17:52 CET; the eclipse lasts 5h 36m.
        let lunar = try eclipse("2028-12-31T16:52:00Z", .lunar)
        func listed(at now: Date) -> Bool {
            EclipseCalculator.getUpcomingEclipses(lunarData: [lunar], solarData: [], yearsRange: 1, now: now).isEmpty == false
        }
        #expect(listed(at: lunar.date.addingTimeInterval(60)))
        #expect(listed(at: lunar.date.addingTimeInterval(2 * 3600 + 47 * 60)))
        #expect(!listed(at: lunar.date.addingTimeInterval(2 * 3600 + 49 * 60)))
    }

    @Test func aSolarEclipseStaysListedForThreeHoursAfterGreatestEclipse() throws {
        // Totality lasts 6m 23s on the centre line, but local maxima are hours apart.
        let solar = try eclipse("2027-08-02T10:07:00Z", .solar)
        func listed(at now: Date) -> Bool {
            EclipseCalculator.getUpcomingEclipses(lunarData: [], solarData: [solar], yearsRange: 1, now: now).isEmpty == false
        }
        #expect(listed(at: solar.date.addingTimeInterval(2 * 3600)))
        #expect(!listed(at: solar.date.addingTimeInterval(3 * 3600 + 60)))
    }

    @Test func centralSolarEclipsesArePartialOutsideTheirPath() throws {
        let annular = try eclipse("2028-01-26T15:08:00Z", .solar)
        // Seville is in the "Annular at sunset" region, Madrid is not.
        #expect(EclipseCalculator.localType(annular, lat: 37.389, lon: -5.984) == .annular)
        #expect(EclipseCalculator.localType(annular, lat: 40.417, lon: -3.704) == .partial)
        // A path region is a box around the path, so only the match inside one is marked as rough.
        #expect(EclipseCalculator.isRoughPathMatch(annular, lat: 37.389, lon: -5.984))
        #expect(!EclipseCalculator.isRoughPathMatch(annular, lat: 40.417, lon: -3.704))

        let total = try eclipse("2027-08-02T10:07:00Z", .solar)
        #expect(EclipseCalculator.localType(total, lat: 36.14, lon: -5.35) == .total) // Gibraltar
        #expect(EclipseCalculator.localType(total, lat: 52.52, lon: 13.405) == .partial) // Berlin
        #expect(EclipseCalculator.getVisibilityForLocation(total, lat: 52.52, lon: 13.405) == 42)
    }

    @Test func shallowPenumbralEclipsesAreFlaggedAsInvisible() throws {
        #expect(EclipseCalculator.isTooFaintToSee(try eclipse("2027-07-18T16:03:00Z", .lunar)))
        #expect(!EclipseCalculator.isTooFaintToSee(try eclipse("2027-02-20T23:13:00Z", .lunar)))
        #expect(!EclipseCalculator.isTooFaintToSee(try eclipse("2028-12-31T16:52:00Z", .lunar)))
    }

    @Test func emptyStatesNameTheLastCoveredDate() throws {
        let lastSolar = try #require(EclipseCalculator.lastCoveredDate(for: .solar))
        #expect(lastSolar == (try date("2030-11-25T06:50:00Z")))
        let now = try date("2026-12-20T12:00:00Z")
        #expect(EclipseCalculator.dataEnd(for: .solar, yearsRange: 5, now: now) == lastSolar)
        #expect(EclipseCalculator.dataEnd(for: .solar, yearsRange: 2, now: now) == nil)
        #expect(CometCalculator.lastCoveredDate == (try date("2027-02-01T00:00:00Z")))
    }

    // MARK: - Bundled data

    private func rawCount(_ resource: String) throws -> Int {
        let url = try #require(Bundle.main.url(forResource: resource, withExtension: "json"))
        let array = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [Any])
        return array.count
    }

    @Test func everyBundledElementDecodes() throws {
        #expect(EclipseCalculator.loadSolarEclipses().count == (try rawCount("solar-eclipses")))
        #expect(EclipseCalculator.loadLunarEclipses().count == (try rawCount("lunar-eclipses")))
        #expect(MeteorCalculator.bundledShowerCount == (try rawCount("meteor-showers")))
        #expect(CometCalculator.bundledCometCount == (try rawCount("comets")))
        #expect(EclipseCalculator.loadSolarEclipses().count == 16)
        #expect(EclipseCalculator.loadLunarEclipses().count == 16)
        #expect(MeteorCalculator.bundledShowerCount == 9)
        #expect(CometCalculator.bundledCometCount == 1)
    }

    // MARK: - Weather

    private func hour(at time: Date, cloud: Int = 0, high: Int = 0, wind: Double = 0) -> HourlyWeather {
        HourlyWeather(time: time, windSpeed: wind, cloudCover: cloud, cloudCoverLow: 0,
                      cloudCoverMid: 0, cloudCoverHigh: high, humidity: 60)
    }

    @Test func clearSkyProfileRewardsNoCloudAndIgnoresTheMoon() throws {
        // At a full moon the night profile would lose its moon points.
        let fullMoon = try #require(FullMoonFinder.findFullMoons(
            startDate: try date("2027-01-01T00:00:00Z"), months: 1, timeZone: newYork
        ).first).date
        let clear = WeatherScoring.scoreWeatherConditions(profile: .clearSky, weather: hour(at: fullMoon))
        #expect(clear.score == 100)
        #expect(clear.rating == "Excellent")
        #expect(clear.moonScore == 0)
        #expect(!clear.breakdown.contains { $0.label == "Moon darkness" })

        let cirrus = hour(at: fullMoon, cloud: 55, high: 55)
        let scored = WeatherScoring.scoreWeatherConditions(profile: .clearSky, weather: cirrus)
        #expect(scored.score == 62)
        #expect(scored.summary == "Clouds may hide the view")
        // The sunset profile gives the same sky top marks.
        #expect(WeatherScoring.scoreWeatherConditions(profile: .sunset, weather: cirrus).score == 100)
    }

    @Test func aDaytimeCometPeakUsesTheNearestDarkForecastHour() throws {
        let comet = try #require(CometCalculator.getComets(userLatitude: newYorkLatitude, now: try date("2027-01-20T00:00:00Z")).first)
        #expect(comet.peakDate == (try date("2027-01-27T18:00:00Z"))) // 13:00 in New York
        let evening = comet.peakDate.addingTimeInterval(5 * 3600)
        let data = try JSONSerialization.data(withJSONObject: [
            "timezone": "America/New_York",
            "hourly": [
                "time": [comet.peakDate, evening].map(\.timeIntervalSince1970),
                "wind_speed_10m": [0, 3],
                "cloud_cover": [0, 0],
                "cloud_cover_low": [0, 0],
                "cloud_cover_mid": [0, 0],
                "cloud_cover_high": [0, 0],
                "relative_humidity_2m": [60, 60],
            ],
        ])
        let forecast = try WeatherService.decodeForecast(data, latitude: newYorkLatitude, longitude: newYorkLongitude)
        let now = try date("2027-01-27T12:00:00Z")
        #expect(WeatherScoring.nightNearPeak(forecast: forecast, comet: comet, now: now, zone: newYork)?.time == evening)
        let afterDark = evening.addingTimeInterval(3600)
        #expect(WeatherScoring.nightNearPeak(forecast: forecast, comet: comet, now: afterDark, zone: newYork) == nil)
    }
}
