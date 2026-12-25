import CoreGraphics
import Foundation
import Testing
@testable import PhotoPro

/// What the drawings and headlines of Home, Week, Moon and Night say.
struct ScreenTests {
    private let newYork = (lat: 40.7128, lon: -74.006, zone: TimeZone(identifier: "America/New_York")!)

    private func utc(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    private func sky(_ date: Date, lat: Double, lon: Double, zone: TimeZone) -> DaySky {
        let day = PlannerDay(containing: date, in: zone)
        return DaySky(DaySky.Key(start: day.start, end: day.end, latitude: lat, longitude: lon))
    }

    // MARK: - Light bands

    /// The bands are drawn from samples, so they must agree with the listed times.
    @Test func lightBandsMeetTheListedTimes() throws {
        // At Quito the blue hour is shorter than the step between two samples.
        for (lat, lon, zoneID) in [(40.7128, -74.006, "America/New_York"), (-0.18, -78.47, "America/Guayaquil"), (-33.87, 151.21, "Australia/Sydney")] {
            let zone = try #require(TimeZone(identifier: zoneID))
            let date = try utc("2026-12-23T18:00:00Z")
            let day = sky(date, lat: lat, lon: lon, zone: zone)
            let times = SunCalculator.getSunTimes(date: date, lat: lat, lon: lon, timeZone: zone)
            #expect(day.bands.map(\.light) == [.night, .twilight, .blue, .golden, .day, .golden, .blue, .twilight, .night])
            let listed = [times.nightEnd, times.blueHourMorningStart, times.goldenHourMorningStart, times.goldenHourMorningEnd,
                          times.goldenHourStart, times.goldenHourEnd, times.blueHourEveningEnd, times.nightStart]
            for (band, time) in zip(day.bands, listed) {
                #expect(abs(band.end.timeIntervalSince(try #require(time))) < 20)
            }
            #expect(day.bands.first?.start == day.start && day.bands.last?.end == day.end)
            for (band, next) in zip(day.bands, day.bands.dropFirst()) { #expect(band.end == next.start) }
        }
    }

    @Test func aPolarDayHasNoNightBand() throws {
        let zone = try #require(TimeZone(identifier: "Arctic/Longyearbyen"))
        #expect(sky(try utc("2026-06-21T10:00:00Z"), lat: 78.22, lon: 15.65, zone: zone).bands.map(\.light) == [.day])
        #expect(!sky(try utc("2026-12-21T10:00:00Z"), lat: 78.22, lon: 15.65, zone: zone).bands.contains { $0.light.rawValue > DayLight.twilight.rawValue })
    }

    @Test func theMoonIsUpBetweenItsListedTimes() throws {
        let date = try utc("2026-12-27T17:00:00Z")
        let day = sky(date, lat: newYork.lat, lon: newYork.lon, zone: newYork.zone)
        let moon = MoonCalculator.getMoonCrossings(date: date, lat: newYork.lat, lon: newYork.lon, timeZone: newYork.zone)
        let set = try #require(moon.sets.first), rise = try #require(moon.rises.first)
        #expect(set < rise)
        #expect(day.moonUp.count == 2)
        #expect(day.moonUp[0].start == day.start && abs(day.moonUp[0].end.timeIntervalSince(set)) < 30)
        #expect(abs(day.moonUp[1].start.timeIntervalSince(rise)) < 30 && day.moonUp[1].end == day.end)
    }

    // MARK: - Tonight

    private func night(_ evening: String, lat: Double, lon: Double, zone: TimeZone) throws -> NightSky? {
        NightSky(NightSky.Key(evening: AstroDateHelper.localNoon(for: try utc(evening), in: zone), latitude: lat, longitude: lon, timeZone: zone))
    }

    @Test func aNightCountsItsDarkHoursWithoutTheMoon() throws {
        // On December 27 the Moon rises after dark and stays up until the morning.
        let late = try #require(try night("2026-12-27T17:00:00Z", lat: newYork.lat, lon: newYork.lon, zone: newYork.zone))
        let dark = try #require(late.darkStart), rise = try #require(late.moonCrossings.first)
        #expect(rise.isRise && rise.time > dark)
        #expect(abs(late.sky.darkWithoutMoon - rise.time.timeIntervalSince(dark)) < 60)
        #expect(late.moonSummary(format: .twentyFourHour, timeZone: newYork.zone)
                == "From \(Formatting.formatTime(rise.time, format: .twentyFourHour, timeZone: newYork.zone))")

        // The full moon of December 23 is up from before sunset until after sunrise.
        let full = try #require(try night("2026-12-23T17:00:00Z", lat: newYork.lat, lon: newYork.lon, zone: newYork.zone))
        #expect(full.darkSummary == "The Moon is up through the dark hours")
        #expect(full.moonSummary(format: .twelveHour, timeZone: newYork.zone) == "Up all night")

        // Around the new moon all of the darkness counts.
        let new = try #require(try night("2027-01-07T17:00:00Z", lat: newYork.lat, lon: newYork.lon, zone: newYork.zone))
        let whole = try #require(new.darkEnd).timeIntervalSince(try #require(new.darkStart))
        #expect(abs(new.sky.darkWithoutMoon - whole) < 60)
    }

    @Test func polarNightsRunFromNoonToNoonAndPolarDaysHaveNone() throws {
        let zone = try #require(TimeZone(identifier: "Arctic/Longyearbyen"))
        let winter = try #require(try night("2026-12-21T11:00:00Z", lat: 78.22, lon: 15.65, zone: zone))
        #expect(winter.sunset == nil && winter.sunrise == nil)
        #expect(winter.sky.end.timeIntervalSince(winter.sky.start) == 86_400)
        #expect(try night("2026-06-21T10:00:00Z", lat: 78.22, lon: 15.65, zone: zone) == nil)
        // Edinburgh in June has a night, but no full darkness.
        let edinburgh = try #require(TimeZone(identifier: "Europe/London"))
        let bright = try #require(try night("2026-06-21T11:00:00Z", lat: 55.95, lon: -3.19, zone: edinburgh))
        #expect(bright.darkStart == nil)
        #expect(bright.darkSummary == "The sky does not get fully dark")
        // Six dark minutes in Paris, before the Moon rises, are not a dark night either.
        let paris = try #require(TimeZone(identifier: "Europe/Paris"))
        let short = try #require(try night("2026-06-11T10:00:00Z", lat: 48.857, lon: 2.352, zone: paris))
        #expect(short.darkStart != nil && short.darkSummary == "The sky does not get fully dark")
    }

    @Test func aNightWithoutAScoreSaysWhy() throws {
        let reykjavik = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let white = try #require(try night("2027-05-20T12:00:00Z", lat: 64.15, lon: -21.94, zone: reykjavik))
        #expect(white.unscored(at: try utc("2027-05-20T21:00:00Z")) == "Too bright for a night score")
        let ending = try #require(try night("2026-12-23T17:00:00Z", lat: newYork.lat, lon: newYork.lon, zone: newYork.zone))
        #expect(ending.unscored(at: try utc("2026-12-24T12:05:00Z")) == "This night is almost over")
        #expect(ending.unscored(at: try utc("2026-12-24T18:00:00Z")) == "This night is over")
        #expect(ending.unscored(at: try utc("2026-12-16T18:00:00Z")) == "Too far ahead for a night score")
        // In Umeå the Sun is 6° down from 0:15 to 0:54, so at no whole hour of the forecast.
        let stockholm = try #require(TimeZone(identifier: "Europe/Stockholm"))
        let short = try #require(try night("2027-05-20T10:00:00Z", lat: 63.83, lon: 20.26, zone: stockholm))
        #expect(short.sky.bands.contains { $0.light == .twilight })
        #expect(short.unscored(at: try utc("2027-05-20T19:00:00Z")) == "Too bright for a night score")
        // A polar night is scored until 6:00 and lasts until noon.
        let longyearbyen = try #require(TimeZone(identifier: "Arctic/Longyearbyen"))
        let polar = try #require(try night("2026-12-23T11:00:00Z", lat: 78.22, lon: 15.65, zone: longyearbyen))
        #expect(polar.unscored(at: try utc("2026-12-24T05:00:00Z")) == "The scored hours of this night are over")
        #expect(polar.unscored(at: try utc("2026-12-24T10:30:00Z")) == "This night is almost over")
    }

    /// The score takes the Moon into account, but not a sky that never gets dark.
    @Test func aGoodNightForStarsNeedsDarkHours() throws {
        let full = try #require(try night("2026-12-23T17:00:00Z", lat: newYork.lat, lon: newYork.lon, zone: newYork.zone))
        #expect(full.title(for: conditions(.night, 50)) == "Fair night for stars")
        #expect(full.title(for: conditions(.night, 49)) == "Poor night for stars")
        let new = try #require(try night("2027-01-07T17:00:00Z", lat: newYork.lat, lon: newYork.lon, zone: newYork.zone))
        #expect(new.title(for: conditions(.night, 85)) == "Excellent night for stars")
        let edinburgh = try #require(TimeZone(identifier: "Europe/London"))
        let bright = try #require(try night("2026-06-21T11:00:00Z", lat: 55.95, lon: -3.19, zone: edinburgh))
        #expect(bright.title(for: conditions(.night, 72)) == "Good weather, bright sky")
    }

    @MainActor
    @Test func windOnlyScoresDoNotPromiseClearSkiesOrGoodLight() throws {
        let morning = "2026-12-23T14:00:00Z"
        let full = try #require(try night(morning, lat: newYork.lat, lon: newYork.lon, zone: newYork.zone))
        var rules = ScoringRules.standard
        rules.night = rules.night.setting(.wind, to: 100)
        rules.night.limitClouds = false
        rules.night.limitMoon = false
        rules.sunset = rules.sunset.setting(.wind, to: 100)
        func forecast(_ profile: WeatherProfile, wind: Double = 0) -> DailyPhotoScore {
            let time = full.evening.addingTimeInterval(profile == .night ? 10 * 3600 : 4.5 * 3600)
            let hour = HourlyWeather(time: time, windSpeed: wind, cloudCover: 100, cloudCoverLow: 100,
                                     cloudCoverMid: 0, cloudCoverHigh: 0, humidity: 60)
            let score = WeatherScoring.scoreWeatherConditions(profile: profile, weather: hour, moonlight: 100, rules: rules)
            let window = PhotoWindow(bestTime: time, conditions: score)
            return DailyPhotoScore(date: "2026-12-23", displayDate: full.evening, windows: [window], best: window)
        }
        let calm = forecast(.night)
        #expect(calm.score == 100)
        #expect(full.title(for: calm.conditions) == "Excellent night score")
        let edinburgh = try #require(TimeZone(identifier: "Europe/London"))
        let bright = try #require(try night("2026-06-21T11:00:00Z", lat: 55.95, lon: -3.19, zone: edinburgh))
        #expect(bright.title(for: calm.conditions) == "Excellent score, bright sky")
        #expect(try headline([calm], now: morning) == "Excellent score tonight")
        #expect(try headline([forecast(.sunset)], now: morning) == "Excellent score for today's sunset")
        #expect(try headline([forecast(.sunset)], now: morning, live: false) == "Excellent score at sunset")
        #expect(try headline([forecast(.night, wind: 20)], now: morning) == "Poor score tonight")
    }

    @Test func aPolarNightNamesEveryMoonCrossing() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let tromso = try #require(try night("2026-12-26T11:00:00Z", lat: 69.65, lon: 18.96, zone: zone))
        #expect(tromso.moonCrossings.map(\.isRise) == [false, true, false])
        let times = tromso.moonCrossings.map { Formatting.formatTime($0.time, format: .twentyFourHour, timeZone: zone) }
        #expect(tromso.moonSummary(format: .twentyFourHour, timeZone: zone) == "Until \(times[0]), then \(times[1]) to \(times[2])")
        let longyearbyen = try #require(try night("2026-11-20T11:00:00Z", lat: 78.22, lon: 15.65, zone: zone))
        #expect(longyearbyen.moonCrossings.map(\.isRise) == [true, false, true])
        #expect(longyearbyen.moonSummary(format: .twentyFourHour, timeZone: zone).contains(", then from "))
    }

    /// Home, Week and Night change to the next night at the same moment.
    @Test func tonightLastsUntilCivilDawn() throws {
        func evening(_ now: String) throws -> Date {
            NightSky.evening(at: try utc(now), latitude: newYork.lat, longitude: newYork.lon, timeZone: newYork.zone)
        }
        // Civil dawn in New York on December 24 is at 11:47 UTC and sunrise at 12:17.
        #expect(try evening("2026-12-24T11:40:00Z") == utc("2026-12-23T17:00:00Z"))
        #expect(try evening("2026-12-24T12:00:00Z") == utc("2026-12-24T17:00:00Z"))
        #expect(try evening("2026-12-25T03:00:00Z") == utc("2026-12-24T17:00:00Z"))

        for (lat, lon, zoneID, day) in [
            (40.713, -74.006, "America/New_York", "2026-12-24T17:00:00Z"), (78.22, 15.65, "Arctic/Longyearbyen", "2026-12-24T11:00:00Z"),
            (63.43, 10.4, "Europe/Oslo", "2027-06-21T10:00:00Z"), (-54.8, -68.3, "America/Argentina/Ushuaia", "2026-12-24T15:00:00Z")
        ] {
            let zone = try #require(TimeZone(identifier: zoneID)), noon = AstroDateHelper.localNoon(for: try utc(day), in: zone)
            let times = SunCalculator.getSunTimes(date: noon, lat: lat, lon: lon, timeZone: zone)
            let end = try #require(SunCalculator.nightEnd(times, on: noon, timeZone: zone))
            func evening(_ now: Date) -> Date { NightSky.evening(at: now, latitude: lat, longitude: lon, timeZone: zone) }
            #expect(evening(end - 1) == AstroDateHelper.addDays(-1, to: noon, in: zone), "\(zoneID)")
            #expect(evening(end) == noon, "\(zoneID)")
        }
    }

    // MARK: - The Moon

    @Test func theLitPartMatchesThePhase() {
        let center = CGPoint(x: 100, y: 100)
        func lit(_ phase: Double, x: CGFloat) -> Bool {
            MoonDisc.litPath(center: center, radius: 100, phase: phase).contains(CGPoint(x: x, y: 99.5))
        }
        // Waxing from the right, then waning from the right too, so that the left stays lit.
        #expect(lit(0.1, x: 195) && !lit(0.1, x: 150))
        #expect(lit(0.25, x: 105) && !lit(0.25, x: 95))
        #expect(lit(0.4, x: 30) && !lit(0.4, x: 5))
        #expect(lit(0.5, x: 2) && lit(0.5, x: 198))
        #expect(lit(0.6, x: 170) && !lit(0.6, x: 195))
        #expect(lit(0.9, x: 5) && !lit(0.9, x: 50))
        // The width of the lit part on the equator is the illuminated fraction.
        let edge = 200 * (1 + cos(2 * Double.pi * 0.1)) / 2
        #expect(lit(0.1, x: edge + 1) && !lit(0.1, x: edge - 1))
    }

    /// Meeus example 53.a (1992-04-12 0h TD): the axis stands at position angle 15.08°.
    @Test func theAxisLeansLikeInMeeus() {
        let example = Date(timeIntervalSince1970: (2448724.5 - 2440587.5) * 86400 - 69)
        #expect(abs(MoonCalculator.northAngle(at: example) + 15.08) < 1.6)
    }

    private func moon(_ date: Date) -> MoonData {
        MoonCalculator.getMoonData(date: date, lat: newYork.lat, lon: newYork.lon, timeZone: newYork.zone)
    }

    /// The supermoon of 24 December 2026, 01:28 UTC, belongs to the evening of the 23rd in New York.
    @Test func aFullMoonHasOneNight() throws {
        let instant = try utc("2026-12-24T01:28:00Z")
        func contains(_ now: String, live: Bool = true) throws -> Bool {
            let date = try utc(now)
            return FullMoonNight.contains(date, of: instant, live: live, moon: moon(date), latitude: newYork.lat, longitude: newYork.lon, in: newYork.zone)
        }
        #expect(try contains("2026-12-23T14:00:00Z"))
        #expect(try contains("2026-12-24T08:00:00Z"))
        #expect(try !contains("2026-12-24T14:00:00Z")) // after moonset at 8:07
        #expect(try !contains("2026-12-24T17:00:00Z", live: false))
        #expect(try !contains("2026-12-22T17:00:00Z"))
        // At noon in Tokyo the nearest 22:00 is still the one before.
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        #expect(FullMoonNight.evening(of: instant, in: tokyo) == AstroDateHelper.localNoon(for: try utc("2026-12-24T03:00:00Z"), in: tokyo))
    }

    @Test func theFullMoonHeadlineLastsUntilTheUpperLimbSets() throws {
        let full = try utc("2026-12-24T01:28:00Z")
        let morning = try utc("2026-12-24T13:00:00Z")
        let set = try #require(moon(morning).moonset)
        let sunset = SunCalculator.getSunTimes(date: morning, lat: newYork.lat, lon: newYork.lon, timeZone: newYork.zone).sunset
        for offset in [-30.0, 30.0] {
            let now = set.addingTimeInterval(offset)
            let data = moon(now)
            #expect(data.altitude < 0)
            #expect(data.isUp == (offset < 0))
            let tonight = FullMoonNight.contains(now, of: full, live: true, moon: data, latitude: newYork.lat,
                                                 longitude: newYork.lon, in: newYork.zone)
            #expect(tonight == (offset < 0))
            let nextRise = FullMoonNight.riseAgainstSunset(data, sunset: sunset, now: now)
            #expect((nextRise == nil) == (offset < 0))
        }
    }

    @Test func aFullMoonThatRisesAfterMidnightKeepsItsNight() throws {
        let fairbanks = (lat: 64.84, lon: -147.72, zone: try #require(TimeZone(identifier: "America/Anchorage")))
        let full = try #require(FullMoonFinder.findFullMoons(startDate: try utc("2027-05-15T00:00:00Z"), months: 1, timeZone: fairbanks.zone).first)
        for time in ["2027-05-20T07:50:00Z", "2027-05-20T08:10:00Z", "2027-05-20T09:20:00Z"] {
            let date = try utc(time)
            let moon = MoonCalculator.getMoonData(date: date, lat: fairbanks.lat, lon: fairbanks.lon, timeZone: fairbanks.zone)
            #expect(FullMoonNight.contains(date, of: full.date, live: true, moon: moon, latitude: fairbanks.lat, longitude: fairbanks.lon, in: fairbanks.zone), "\(time)")
        }
        // On 6 July 2028 the Moon rises in Nome at 1:32, in the night before the full moon's own.
        let nome = (lat: 64.50, lon: -165.41, zone: try #require(TimeZone(identifier: "America/Nome")))
        let july = try #require(FullMoonFinder.findFullMoons(startDate: try utc("2028-07-01T12:00:00Z"), months: 1, timeZone: nome.zone).first)
        let noon = try utc("2028-07-06T20:00:00Z")
        let moon = MoonCalculator.getMoonData(date: noon, lat: nome.lat, lon: nome.lon, timeZone: nome.zone)
        #expect(FullMoonNight.contains(noon, of: july.date, live: false, moon: moon, latitude: nome.lat, longitude: nome.lon, in: nome.zone))
        #expect(!moon.moonrises.isEmpty && FullMoonNight.moonrise(of: july.date, moon: moon, in: nome.zone) == nil)
    }

    @Test func aFullMoonThatStaysDownHasNoNight() throws {
        func contains(_ now: String, lat: Double, lon: Double, zone zoneID: String) throws -> Bool {
            let date = try utc(now), zone = try #require(TimeZone(identifier: zoneID))
            let start = AstroDateHelper.localMidnight(for: date, in: zone)
            let full = try #require(FullMoonFinder.findFullMoons(startDate: start, months: 2, timeZone: zone).first)
            let moon = MoonCalculator.getMoonData(date: date, lat: lat, lon: lon, timeZone: zone)
            return FullMoonNight.contains(date, of: full.date, live: true, moon: moon, latitude: lat, longitude: lon, in: zone)
        }
        #expect(try !contains("2027-06-18T20:00:00Z", lat: 64.15, lon: -21.94, zone: "Atlantic/Reykjavik"))
        // In December it stays up all day there or further north.
        #expect(try contains("2026-12-23T20:00:00Z", lat: 78.22, lon: 15.65, zone: "Arctic/Longyearbyen"))
    }

    @Test func theExactFullMoonNamesAnotherDay() throws {
        func label(_ instant: String, on date: String) throws -> String {
            FullMoonNight.exactTime(of: try utc(instant), on: try utc(date), format: .twentyFourHour, timeZone: newYork.zone)
        }
        #expect(try label("2026-12-24T01:28:00Z", on: "2026-12-23T17:00:00Z") == "exactly full at 20:28")
        // Friday, January 22, at 7:17 belongs to Thursday's night.
        #expect(try label("2027-01-22T12:17:00Z", on: "2027-01-21T17:00:00Z") == "exactly full Fri at 07:17")
        #expect(try label("2027-01-22T12:17:00Z", on: "2027-01-22T08:00:00Z") == "exactly full at 07:17")
    }

    @Test func aShowerIsListedAgainAsSoonAsItLeaves() {
        for day in 0..<8 {
            let now = Date(timeIntervalSince1970: 1_818_244_800 + Double(day) * 86_400) // from 14 August 2027, after the Perseids
            let names = MeteorCalculator.getUpcomingMeteorShowers(
                fromDate: now, months: 12, userLatitude: newYork.lat, timeZone: newYork.zone, includingRecentPeaks: true
            ).map(\.name)
            #expect(names.filter { $0 == "Perseids" }.count == 1, "day \(day)")
            #expect(Set(names).count == names.count)
        }
    }

    @Test func moonriseIsComparedWithSunsetNearFullMoonOnly() throws {
        func gap(_ text: String, live: Bool = true) throws -> String? {
            let date = try utc(text)
            let sunset = SunCalculator.getSunTimes(date: date, lat: newYork.lat, lon: newYork.lon, timeZone: newYork.zone).sunset
            return FullMoonNight.riseAgainstSunset(moon(date), sunset: sunset, now: live ? date : nil)
        }
        // As many minutes as between the two times on screen.
        func minute(_ time: Date) -> Int {
            let parts = AstroDateHelper.calendar(for: newYork.zone).dateComponents([.hour, .minute], from: time)
            return parts.hour! * 60 + parts.minute!
        }
        let day = try utc("2026-12-23T14:00:00Z"), rise = try #require(moon(day).moonrises.first)
        let sunset = try #require(SunCalculator.getSunTimes(date: day, lat: newYork.lat, lon: newYork.lon, timeZone: newYork.zone).sunset)
        let minutes = minute(sunset) - minute(rise)
        #expect((34...36).contains(minutes))
        #expect(try gap("2026-12-23T14:00:00Z") == "Rises \(minutes) min before sunset")
        #expect(try gap("2026-12-24T02:00:00Z") == "Rose \(minutes) min before sunset")
        #expect(try gap("2026-12-24T02:00:00Z", live: false) == "Rises \(minutes) min before sunset")
        #expect(try gap("2026-12-16T17:00:00Z") == nil)
        // At 3:00 the Moon of the evening before is still up, and the next rise is not its own.
        #expect(try gap("2026-12-24T08:00:00Z") == nil)
        #expect(try gap("2026-12-24T14:00:00Z") == "Rises 41 min after sunset")
    }

    @Test func aLiveMoonShowsItsNextTimesAndAChosenDayItsOwn() throws {
        func crossings(_ text: String, live: Bool) throws -> [MoonCrossing] {
            MoonCalculator.getUpcomingCrossings(from: try utc(text), live: live, lat: newYork.lat, lon: newYork.lon, timeZone: newYork.zone)
        }
        let evening = try crossings("2026-12-24T02:00:00Z", live: true)
        #expect(evening.map(\.isRise) == [false, true])
        #expect(evening.allSatisfy { AstroDateHelper.isSameDay($0.time, (try? utc("2026-12-24T17:00:00Z")) ?? .distantPast, in: newYork.zone) })
        let day = try crossings("2026-12-23T05:00:00Z", live: false)
        #expect(day.map(\.isRise) == [false, true])
        #expect(day.allSatisfy { AstroDateHelper.isSameDay($0.time, (try? utc("2026-12-23T17:00:00Z")) ?? .distantPast, in: newYork.zone) })
    }

    // MARK: - The verdict on Home

    private func conditions(_ profile: WeatherProfile, _ score: Int) -> ScoredConditions {
        ScoredConditions(profile: profile, score: score, windScore: 0, cloudScore: 0, humidityScore: 0, moonScore: 0,
                         rating: Theme.scoreLabel(for: score), summary: "", breakdown: [], windSpeed: 0, cloudCover: 0, humidity: 0)
    }

    private func day(_ offset: Int, _ scores: [(WeatherProfile, Int)], sunset: Double = 4.5) throws -> DailyPhotoScore {
        // From December 23, 2026, a Wednesday, in New York.
        let noon = AstroDateHelper.addDays(offset, to: try utc("2026-12-23T17:00:00Z"), in: newYork.zone)
        let windows = scores.map { profile, score in
            let hours = profile == .sunrise ? -4.7 : profile == .sunset ? sunset : 10
            return PhotoWindow(bestTime: noon.addingTimeInterval(hours * 3600), conditions: conditions(profile, score))
        }
        let best = try #require(windows.max { $0.score < $1.score })
        return DailyPhotoScore(date: Formatting.string(from: noon, pattern: "yyyy-MM-dd", timeZone: newYork.zone),
                               displayDate: noon, windows: windows, best: best)
    }

    @MainActor
    private func headline(_ days: [DailyPhotoScore], now: String, live: Bool = true) throws -> String {
        let pinned = live ? nil : days.first?.displayDate
        return Verdict.headline(ShootingForecast.windows(in: days, pinnedDate: pinned, zone: newYork.zone),
                                live: live, now: try utc(now), zone: newYork.zone)
    }

    @MainActor
    @Test func theVerdictNamesTheBestComingLight() throws {
        let morning = "2026-12-23T14:00:00Z", evening = "2026-12-24T02:00:00Z", small = "2026-12-24T08:00:00Z"
        let tomorrow = try day(1, [(.sunrise, 20), (.sunset, 30), (.night, 40)])
        #expect(try headline([day(0, [(.sunset, 90), (.night, 40)]), tomorrow], now: morning) == "Excellent light for today's sunset")
        #expect(try headline([day(0, [(.sunset, 10), (.night, 72)]), tomorrow], now: morning) == "Good sky tonight")
        #expect(try headline([day(0, [(.night, 10)]), day(1, [(.sunrise, 55)])], now: evening) == "Fair light for tomorrow's sunrise")
        // After midnight it is still the night of the 23rd, and the sunrise is today's.
        #expect(try headline([day(0, [(.night, 70)]), tomorrow], now: small) == "Good sky tonight")
        #expect(try headline([day(0, [(.night, 10)]), day(1, [(.sunrise, 55)])], now: small) == "Fair light for today's sunrise")

        #expect(try headline([day(0, [(.sunset, 10), (.night, 20)]), tomorrow], now: morning) == "Poor light today")
        #expect(try headline([day(0, [(.night, 20)]), tomorrow], now: evening) == "Poor light tonight and tomorrow")
        #expect(try headline([day(0, [(.night, 20)]), tomorrow], now: small) == "Poor light today")
        #expect(try headline([day(0, [(.night, 20)])], now: evening) == "Poor sky tonight")
        // In a polar night the next sunrise can be days away, and in a white night there is no night score.
        #expect(try headline([day(0, [(.night, 20)]), day(3, [(.sunrise, 20), (.sunset, 20)])], now: evening) == "Poor sky tonight")
        #expect(try headline([day(1, [(.sunrise, 20)])], now: evening) == "Poor light tomorrow")

        #expect(try headline([day(2, [(.sunset, 80), (.night, 20)])], now: morning, live: false) == "Good light at sunset")
        #expect(try headline([day(2, [(.sunset, 20), (.night, 60)])], now: morning, live: false) == "Fair sky that night")
        #expect(try headline([day(2, [(.sunset, 20), (.night, 20)])], now: morning, live: false) == "Poor light on this day")
    }

    /// "Poor light today" is about the sunrise and sunset, so the reason is too.
    @MainActor
    @Test func theReasonIsThatOfTheLightInTheHeadline() throws {
        func reason(_ days: [DailyPhotoScore], now: String, live: Bool = true) throws -> WeatherProfile? {
            let pinned = live ? nil : days.first?.displayDate
            return Verdict.reason(ShootingForecast.windows(in: days, pinnedDate: pinned, zone: newYork.zone),
                                  live: live, now: try utc(now), zone: newYork.zone)?.window.profile
        }
        let morning = "2026-12-23T14:00:00Z", evening = "2026-12-24T02:00:00Z"
        #expect(try reason([day(0, [(.sunset, 10), (.night, 40)])], now: morning) == .sunset)
        #expect(try reason([day(0, [(.sunset, 10), (.night, 72)])], now: morning) == .night)
        #expect(try reason([day(0, [(.night, 20)])], now: evening) == .night)
        #expect(try reason([day(2, [(.sunset, 10), (.night, 40)])], now: morning, live: false) == .night)
    }

    @MainActor
    @Test func aBetterDayNeedsTenPointsMore() throws {
        let days = try [day(0, [(.sunset, 50)]), day(3, [(.night, 59)]), day(4, [(.sunrise, 60)]), day(5, [(.sunset, 60)])]
        let choice = try #require(Verdict.best(of: ShootingForecast.windows(in: days, pinnedDate: days[0].displayDate, zone: newYork.zone)))
        #expect(Verdict.better(than: choice, in: Array(days.prefix(2))) == nil)
        let better = try #require(Verdict.better(than: choice, in: days))
        #expect(better.id == "2026-12-27")
        let now = try utc("2026-12-23T14:00:00Z")
        #expect(Verdict.moment(better.bestProfile, on: better.displayDate, now: now, zone: newYork.zone) == "Sunday's sunrise")
        #expect(Verdict.moment(.night, on: days[1].displayDate, now: now, zone: newYork.zone) == "Saturday night")
        // At 3:00 on Thursday the night of Wednesday still runs, so the next one is not "tonight" too.
        let nights = try [day(0, [(.night, 15)]), day(1, [(.night, 53)])], small = try utc("2026-12-24T08:00:00Z")
        #expect(Verdict.moment(of: nights[0], in: nights, now: small, zone: newYork.zone) == "tonight")
        #expect(Verdict.moment(of: nights[1], in: nights, now: small, zone: newYork.zone) == "Thursday night")
        #expect(Verdict.moment(of: nights[1], in: [nights[1]], now: small, zone: newYork.zone) == "tonight")
    }

    /// Far north in June the sunset of a day comes after midnight, and its tile says "Tomorrow 00:03".
    @MainActor
    @Test func aSunsetAfterMidnightGoesByItsOwnDate() throws {
        let days = try [day(0, [(.sunset, 60)], sunset: 12.05), day(3, [(.sunset, 90)], sunset: 12.05)]
        let afternoon = "2026-12-23T19:00:00Z", midnight = "2026-12-24T05:01:00Z"
        #expect(try headline(days, now: afternoon) == "Fair light for tomorrow's sunset")
        #expect(try headline(days, now: midnight) == "Fair light for today's sunset")
        #expect(Verdict.moment(of: days[0], in: days, now: try utc(afternoon), zone: newYork.zone) == "tomorrow's sunset")
        #expect(Verdict.moment(of: days[0], in: days, now: try utc(midnight), zone: newYork.zone) == "today's sunset")
        #expect(Verdict.moment(of: days[1], in: days, now: try utc(afternoon), zone: newYork.zone) == "Sunday's sunset")
    }

    @MainActor
    @Test func homeDoesNotSendAPolarDayToWeek() {
        #expect(ShootingForecast.emptyMessage(hasForecast: true, hasScores: false, error: nil).text
                == "This forecast has no sunrise, sunset or night hours here.")
        #expect(ShootingForecast.emptyMessage(hasForecast: false, hasScores: false, error: "Offline").text == "Offline")
    }

    // MARK: - Labels under a chart

    @Test func axisLabelsStayInsideAndApart() {
        #expect(TimeAxis.origins(shares: [0.5], widths: [40], in: 200, spacing: 8) == [80])
        #expect(TimeAxis.origins(shares: [0, 1], widths: [40, 40], in: 200, spacing: 8) == [0, 160])
        #expect(TimeAxis.origins(shares: [0.5, 0.55], widths: [40, 40], in: 200, spacing: 8) == [80, 128])
        #expect(TimeAxis.origins(shares: [0.9, 0.95], widths: [40, 40], in: 200, spacing: 8) == [112, 160])
    }
}
