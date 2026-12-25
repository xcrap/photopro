import Foundation
import Testing
@testable import PhotoPro

struct WeatherTests {
    @Test func partlyCloudySkiesAreNotDescribedAsClear() {
        let summary = WeatherScoring.summarizeNight(clearSkyScore: 55, windScore: 100, humidityScore: 60)
        #expect(summary == "Look for gaps in the clouds")
    }

    private let zone = TimeZone(identifier: "Atlantic/Azores")!
    private let sunset = ISODate.parse("2027-01-01T18:00:00Z")!
    private let night = ISODate.parse("2027-01-02T03:00:00Z")!
    private let latitude = 37.741
    private let longitude = -25.67

    /// The Sun sets between forecast hours: at 17:39 on January 1 in the Azores.
    private func sunsetTime(_ day: Date) throws -> Date {
        try #require(SunCalculator.getSunTimes(date: day, lat: latitude, lon: longitude, timeZone: zone).sunset)
    }

    private func forecast(hours: [Date], wind: [Double], reportedZone: String = "Atlantic/Azores") throws -> WeatherForecast {
        let data = try JSONSerialization.data(withJSONObject: [
            "timezone": reportedZone,
            "hourly": [
                "time": hours.map(\.timeIntervalSince1970),
                "wind_speed_10m": wind,
                "cloud_cover": hours.map { _ in 0 },
                "cloud_cover_low": hours.map { _ in 0 },
                "cloud_cover_mid": hours.map { _ in 0 },
                "cloud_cover_high": hours.map { _ in 55 },
                "relative_humidity_2m": hours.map { _ in 60 }
            ]
        ])
        return try WeatherService.decodeForecast(data, latitude: latitude, longitude: longitude)
    }

    @Test func aDaytimeMeteorPeakUsesTheNearestDarkForecastHour() throws {
        // The Geminids of 2026 peak around 12:40 in the Azores, with the Sun well up.
        let noon = try Date("2026-12-14T13:00:00Z", strategy: .iso8601)
        let dusk = noon.addingTimeInterval(7 * 3600)
        let event = try #require(MeteorCalculator.getNextMeteorShower(
            fromDate: noon.addingTimeInterval(-86_400), userLatitude: latitude, timeZone: zone
        ))
        #expect(event.name == "Geminids")
        #expect(SunCalculator.getSunPosition(date: event.peakDate, lat: latitude, lon: longitude).altitude > 10)
        let data = try forecast(hours: [noon, dusk], wind: [0, 3])
        let hour = WeatherScoring.nightNearPeak(forecast: data, shower: event, now: noon, zone: zone)
        #expect(hour?.time == dusk)
        let dayOnly = try forecast(hours: [noon], wind: [0])
        #expect(WeatherScoring.nightNearPeak(forecast: dayOnly, shower: event, now: noon, zone: zone) == nil)
    }

    @Test func overnightWinnerKeepsItsActualDate() throws {
        let data = try forecast(hours: [sunset, night], wind: [15, 5])
        let days = WeatherScoring.buildDailyPhotoScores(data, now: sunset)
        let day = try #require(days.first)
        #expect(days.count == 1)
        #expect(day.date == "2027-01-01")
        #expect(day.windows.map(\.profile) == [.sunset, .night])
        #expect(day.bestTime == night)
        #expect(day.bestProfile == .night)
        // The Moon is 27% lit but below the horizon at 02:00, so it takes nothing off.
        #expect(day.score == 100)
        #expect(Formatting.formatDateTime(day.bestTime, format: .twentyFourHour, timeZone: zone) == "Jan 2, 02:00")
    }

    @Test func weekComparesEveryWindowAndKeepsTheEarliestTie() throws {
        let nextSunset = sunset.addingTimeInterval(86_400)
        let data = try forecast(
            hours: [sunset, night, nextSunset, nextSunset.addingTimeInterval(86_400)],
            wind: [15, 5, 6, 6]
        )
        let days = WeatherScoring.buildDailyPhotoScores(data, now: sunset)
        let week = WeekComparison(days: days, selectedDate: night, now: sunset, zone: zone)

        #expect(week.rows.count == 3)
        #expect(try week.rows[0].window(.sunset)?.bestTime == sunsetTime(sunset))
        #expect(week.rows[0].window(.night)?.bestTime == night)
        // The first night and the two later sunsets all score 100.
        #expect(try week.rows[1].window(.sunset)?.bestTime == sunsetTime(nextSunset))
        #expect(week.rows.map(\.day.score) == [100, 100, 100])
        #expect(week.best?.id == "2027-01-01")
        #expect(week.best?.day.bestTime == night)
        // The night hour is on the date of the second row.
        #expect(week.selectedID == "2027-01-02")
    }

    @Test func weekMarksTheThirdDayAfterTodayAsLessCertain() throws {
        let evenings = (0..<5).map { sunset.addingTimeInterval(Double($0) * 86_400) }
        let days = try WeatherScoring.buildDailyPhotoScores(forecast(hours: evenings, wind: evenings.map { _ in 5 }), now: sunset)
        #expect(WeekComparison(days: days, selectedDate: nil, now: sunset, zone: zone).rows.map(\.isUncertain)
                == [false, false, false, true, true])
        // After midnight the first row is still last evening's.
        #expect(WeekComparison(days: days, selectedDate: nil, now: night, zone: zone).rows.map(\.isUncertain)
                == [false, false, false, false, true])
    }

    @Test func weekKeepsAnOvernightRowWhenSunsetHasElapsed() throws {
        let data = try forecast(hours: [sunset, night], wind: [8, 5])
        let days = WeatherScoring.buildDailyPhotoScores(data, now: night)
        let week = WeekComparison(days: days, selectedDate: night, now: night, zone: zone)

        #expect(week.rows.count == 1)
        #expect(week.rows.first?.window(.sunset) == nil)
        #expect(week.selectedID == "2027-01-01")
        #expect(week.best?.day.bestTime == night)
    }

    @MainActor
    @Test func homeShowsNextWindowsWithoutBorrowingOtherEveningsForAPinnedDay() throws {
        let nextSunset = sunset.addingTimeInterval(86_400)
        let data = try forecast(hours: [sunset, night, nextSunset], wind: [5, 6, 8])
        let days = WeatherScoring.buildDailyPhotoScores(data, now: night)
        let live = ShootingForecast.windows(in: days, pinnedDate: nil, zone: zone)
        // In the order they come.
        #expect(live.map(\.dayID) == ["2027-01-01", "2027-01-02"])
        #expect(try live.map(\.window.bestTime) == [night, sunsetTime(nextSunset)])
        let pinned = ShootingForecast.windows(in: days, pinnedDate: sunset, zone: zone)
        #expect(pinned.map(\.window.bestTime) == [night])
        let earlier = sunset.addingTimeInterval(-86_400)
        #expect(ShootingForecast.windows(in: days, pinnedDate: earlier, zone: zone).isEmpty)
    }

    @Test func trendComparesTheSameProfileOfConsecutiveDays() throws {
        // The next night is best at 21:00. At 02:00, the first night's best hour, it is worse.
        let evening = night.addingTimeInterval(19 * 3600)
        let sameHour = night.addingTimeInterval(24 * 3600)
        let afterDawn = night.addingTimeInterval(30 * 3600)
        let nextSunset = sunset.addingTimeInterval(24 * 3600)
        let whole = try forecast(
            hours: [sunset, night, nextSunset, evening, sameHour, afterDawn],
            wind: [8, 10, 20, 5, 20, 20], reportedZone: "Asia/Tokyo"
        )
        let day = try #require(WeatherScoring.buildDailyPhotoScores(whole, now: sunset, timeZone: zone).first)
        #expect(day.date == "2027-01-01")
        #expect(day.bestProfile == .sunset)
        #expect(day.score == 100)
        #expect(day.trendDelta == -3)
        #expect(day.windows.last?.profile == .night)
        #expect(day.windows.last?.trendDelta == 15)
        #expect(day.windows.last?.trend == .improving)

        // The best of half a night is no comparison, and a missing day is not skipped.
        let cut = try forecast(hours: [night, evening], wind: [10, 5])
        let first = try #require(WeatherScoring.buildDailyPhotoScores(cut, now: sunset).first)
        #expect(first.trend == nil)
        let gap = try forecast(hours: [sunset, nextSunset.addingTimeInterval(86_400), afterDawn.addingTimeInterval(86_400)], wind: [8, 5, 5])
        #expect(WeatherScoring.buildDailyPhotoScores(gap, now: sunset).first?.trendDelta == nil)
    }

    // MARK: - Score rules

    private func hour(
        at time: Date? = nil, wind: Double = 5, low: Int = 0, mid: Int = 0, high: Int = 0,
        gusts: Double? = nil, rain: Double? = nil, place: HourlyWeather.Place? = nil
    ) -> HourlyWeather {
        HourlyWeather(time: time ?? night, windSpeed: wind, cloudCover: max(low, mid, high), cloudCoverLow: low,
                      cloudCoverMid: mid, cloudCoverHigh: high, humidity: 60, windGusts: gusts, precipitation: rain, place: place)
    }

    private func score(_ profile: WeatherProfile, _ weather: HourlyWeather) -> ScoredConditions {
        WeatherScoring.scoreWeatherConditions(profile: profile, weather: weather, moonlight: 0)
    }

    @Test func halfPointsRoundUpAtTheGoodThreshold() {
        // Factory weights on 57, 100 and 53 yield 69.5.
        let standard = score(.sunset, hour(wind: 24.1, low: 43, high: 55))
        #expect(standard.score == 70 && standard.rating == "Good")

        // 59% of 70, 30% of 72 and 11% of 60 also yield 69.5.
        var rules = ScoringRules.standard
        rules.sunset = rules.sunset.setting(.wind, to: 11)
        let weather = hour(wind: 22, low: 30, high: 41)
        let custom = WeatherScoring.scoreWeatherConditions(profile: .sunset, weather: weather, rules: rules)
        #expect(custom.score == 70 && WeatherScoring.isGoodWeather(custom.score))
    }

    @Test func halfPointsRoundTheSameInTheScoreAndBreakdown() {
        #expect(WeatherScoring.scoreWind(8.3, ideal: 8, max: 12) == 93)
        #expect(WeatherScoring.scoreWind(8.30001, ideal: 8, max: 12) == 92)
        let mean = [64.4, 64.4, 64.4, 64.5].reduce(0, +) / 4
        #expect(WeatherScoring.scoreWind(mean, ideal: 64, max: 65) == 58)
        let moonlit = WeatherScoring.scoreWeatherConditions(profile: .night, weather: hour(), moonlight: 87)
        #expect(moonlit.score == 57)
        #expect(moonlit.breakdown.contains(ScoreComponent(label: "Sky limit", value: 57)))

        var rules = ScoringRules.standard
        rules.sunrise.rainPenalty = 25
        let wet = WeatherScoring.scoreWeatherConditions(profile: .sunrise, weather: hour(high: 55, rain: 1.7), rules: rules)
        #expect(wet.score == 58)
        #expect(wet.breakdown.contains(ScoreComponent(label: "Dry weather", value: 58)))
    }

    @Test(arguments: [WeatherProfile.sunset, .night, .clearSky])
    func aSkyThatTheSummaryCallsCloudyIsNeverGood(profile: WeatherProfile) {
        let warnings = ["Lower clouds may block sunset color", "Clouds likely limit night visibility", "Clouds may hide the view"]
        var previous = score(profile, hour(high: 55)).score
        for low in 0...100 {
            let sky = score(profile, hour(low: low, high: 55))
            if warnings.contains(sky.summary) { #expect(sky.score < 70, "\(low)% low cloud") }
            // The limit is a slope, not a step.
            #expect(sky.score <= previous && previous - sky.score <= 1, "\(low)% low cloud")
            previous = sky.score
        }
        #expect(previous <= 40)
    }

    @Test func aBlockedSunsetScoresBelowACloudlessOne() {
        let blocked = score(.sunset, hour(low: 100, high: 55))
        let cloudless = score(.sunset, hour())
        #expect(blocked.score == 40)
        #expect(cloudless.score == 70)
        #expect(cloudless.summary == "Clear sky with little sunset color")
        #expect(score(.night, hour(low: 100)).score == 20)
    }

    @Test(arguments: [WeatherProfile.sunset, .night, .clearSky])
    func rainCountsMoreThanDrizzle(profile: WeatherProfile) {
        let high = profile == .sunset ? 55 : 0
        func result(_ rain: Double?) -> ScoredConditions { score(profile, hour(high: high, rain: rain)) }
        #expect([nil, 0, 0.2, 1, 2.5, 20].map { result($0).score } == [100, 100, 94, 68, 20, 20])
        #expect(result(0.2).summary == "Light rain or snow is possible")
        #expect(result(1).summary == "Rain or snow may spoil the shoot")
        #expect(result(1).breakdown.last == ScoreComponent(label: "Dry weather", value: 68))
        #expect(!result(nil).breakdown.contains { $0.label == "Dry weather" })
    }

    @Test func onlyUnusualGustsLowerAScore() {
        func result(_ gusts: Double?) -> Int { score(.sunset, hour(wind: 6, high: 55, gusts: gusts)).score }
        #expect([nil, 12, 25, 50, 100].map(result) == [100, 100, 100, 97, 90])
    }

    @Test func aNightMeanAtTheRainThresholdStillWarns() {
        func summary(_ rain: [Double]) -> String {
            score(.night, hour(rain: rain.reduce(0, +) / Double(rain.count))).summary
        }
        #expect(summary([0.3, 0.3, 0]) == "Light rain or snow is possible")
        #expect(summary([0.7, 1.4, 0.9]) == "Rain or snow may spoil the shoot")
        #expect(summary([0.19999]) == "Mostly clear with light wind")
        #expect(summary([0.99999]) == "Light rain or snow is possible")
    }

    @Test func theSunsetSummaryHonorsExactPointLosses() {
        // 4.2 + 8.4 + 2.4 is exactly the 15 point cutoff. A tenth more falls outside it.
        let edge = score(.sunset, hour(wind: 17.2, low: 7, high: 41))
        #expect(edge.score == 85)
        #expect(edge.summary == "Light wind and high clouds favor sunset color")
        #expect(score(.sunset, hour(wind: 17.5, low: 7, high: 41)).summary == "Few high clouds to catch sunset color")

        // At 7.8 points each, wind does not cost more than the lower clouds.
        #expect(score(.sunset, hour(wind: 33.4, low: 13, high: 55)).summary == "High clouds favor sunset color")
        #expect(score(.sunset, hour(wind: 33.7, low: 13, high: 55)).summary == "Wind may shake a long lens")
    }

    @Test func windNeverOutvotesTheSky() {
        // New York, 25 and 27 December 2026: clear with 32 km/h against overcast and calm.
        let clear = score(.sunset, hour(wind: 31.9, low: 5, gusts: 53.6, rain: 0))
        let overcast = score(.sunset, hour(wind: 6, low: 100, mid: 100, high: 100, gusts: 7.2, rain: 0.4))
        #expect(clear.score == 60)
        // The empty sky takes 30 points and the wind 7.
        #expect(clear.summary == "Clear sky with little sunset color")
        #expect(score(.sunset, hour(wind: 35, high: 55)).summary == "Wind may shake a long lens")
        #expect(overcast.score == 11)
        for wind in stride(from: 0.0, through: 80, by: 5) {
            #expect(score(.sunset, hour(wind: wind)).score > score(.sunset, hour(low: 100, high: 55)).score)
            #expect(score(.sunset, hour(wind: wind, high: 55)).score >= 90)
        }
    }

    /// The reason never contradicts the score, nor blames what costs little.
    @Test func theReasonNamesWhatCostsTheMostPoints() {
        func result(low: Int = 0, high: Int = 55, wind: Double = 5) -> ScoredConditions {
            score(.sunset, hour(wind: wind, low: low, high: high))
        }
        #expect(result(low: 15).score == 85 + 6)
        #expect(result(low: 15).summary == "Light wind and high clouds favor sunset color")
        #expect(result(low: 40).summary == "Lower clouds may hide some sunset color")
        #expect(result(high: 25).summary == "Few high clouds to catch sunset color")
        #expect(result(high: 100).summary == "Dense high clouds may mute sunset color")
        for low in stride(from: 0, through: 100, by: 5) {
            for high in stride(from: 0, through: 100, by: 5) {
                for wind in [0.0, 15, 25, 60] {
                    let sky = result(low: low, high: high, wind: wind)
                    #expect(!sky.summary.contains("Mixed"))
                    if sky.score >= 85, wind < 20 { #expect(sky.summary.contains("favor"), "\(low) \(high) \(wind): \(sky.score) \(sky.summary)") }
                    if sky.summary.contains("favor") { #expect(sky.score >= 70, "\(low) \(high) \(wind)") }
                }
            }
        }
    }

    @Test func aBrightMoonKeepsANightFromBeingGood() {
        func night(_ moonlight: Double, low: Int = 0) -> ScoredConditions {
            WeatherScoring.scoreWeatherConditions(profile: .night, weather: hour(low: low), moonlight: moonlight)
        }
        #expect(night(0).score == 100)
        #expect(!night(0).breakdown.contains { $0.label == "Sky limit" })
        #expect(night(100).score == 50)
        #expect(night(100).breakdown.contains(ScoreComponent(label: "Sky limit", value: 50)))
        #expect(night(100).summary == "Bright moonlight hides the fainter stars")
        #expect(night(30).score == 85 && night(60).score == 70 && night(62).score < 70)
        // The clouds stay the news when they hide the sky, moonlit or not.
        #expect(night(100, low: 90).summary == "Clouds likely limit night visibility")
        #expect(night(100, low: 90).score < night(0, low: 90).score)
        // An eclipse or a full moon is watched in that light.
        #expect(WeatherScoring.scoreWeatherConditions(profile: .clearSky, weather: hour(), moonlight: 100).score == 100)
    }

    @Test func oneClearHourDoesNotMakeAGoodNight() throws {
        let hours = (0..<10).map { night.addingTimeInterval(Double($0 - 6) * 3600) }
        func window(clear: Set<Int>) throws -> PhotoWindow {
            var data = try forecast(hours: hours, wind: hours.map { _ in 5 })
            data.hourly.cloudCoverLow = hours.indices.map { clear.contains($0) ? 0 : 100 }
            data.hourly.cloudCover = data.hourly.cloudCoverLow
            return try #require(WeatherScoring.buildDailyPhotoScores(data, now: hours[0]).first?.windows.first { $0.profile == .night })
        }
        let one = try window(clear: [4]), three = try window(clear: [4, 5, 6])
        #expect(one.score < 60)
        #expect(three.score == 100)
        #expect(three.bestTime == hours[4])
        #expect(three.end == hours[7])
        // What is left of a night can be shorter.
        var last = try forecast(hours: hours, wind: hours.map { _ in 5 })
        last.hourly.cloudCoverLow = hours.map { _ in 0 }
        let end = try #require(WeatherScoring.buildDailyPhotoScores(last, now: hours[9]).first?.windows.first)
        #expect(end.bestTime == hours[9] && end.end == hours[9].addingTimeInterval(3600))
    }

    /// An hour in which the Moon rises is not a dark one, even if the Moon is still down when it starts.
    @Test func theBestHoursEndWhenTheMoonRises() throws {
        let hours = try (0..<12).map { try Date("2026-12-28T20:00:00Z", strategy: .iso8601).addingTimeInterval(Double($0) * 3600) }
        let rise = try #require(MoonCalculator.getMoonRiseSet(date: hours[0], lat: latitude, lon: longitude, timeZone: zone).rise)
        let last = try #require(hours.lastIndex { $0 <= rise })
        #expect(last >= 3)
        // A little calmer from an hour before the Moon rises on.
        var data = try forecast(hours: hours, wind: hours.indices.map { $0 < last - 1 ? 8.6 : 8 })
        data.hourly.cloudCoverLow = hours.map { _ in 0 }
        let window = try #require(WeatherScoring.buildDailyPhotoScores(data, now: hours[0]).first?.windows.first { $0.profile == .night })
        let place = HourlyWeather.Place(latitude: latitude, longitude: longitude)
        #expect(WeatherScoring.moonlight(at: window.end, place: place) < 5)
        #expect(WeatherScoring.moonlight(at: window.end.addingTimeInterval(3600), place: place) > 50)
        #expect(window.end == window.bestTime.addingTimeInterval(3 * 3600))
        #expect(window.score >= 95)
    }

    /// Open-Meteo gives the rain and gusts of the hour before each time, for a night as for a sunset.
    @Test func aNightHourHasItsOwnRain() throws {
        let hours = (0..<3).map { night.addingTimeInterval(Double($0) * 3600) }
        var data = try forecast(hours: hours, wind: [5, 5, 5])
        data.hourly.precipitation = [9, 0, 0.4]
        data.hourly.windGusts10m = [90, 10, 12]
        #expect(WeatherScoring.getScoreForTime(forecast: data, time: hours[0], profile: .night)?.precipitation == 0)
        #expect(WeatherScoring.getScoreForTime(forecast: data, time: hours[1], profile: .night)?.precipitation == 0.4)
        let window = try #require(WeatherScoring.buildDailyPhotoScores(data, now: hours[0]).first?.windows.first)
        #expect(window.conditions.windGusts == 12)
        #expect(window.score > 80)
    }

    @Test func aSunsetIsScoredAtItsOwnTime() throws {
        // The Sun sets about 39 minutes past 17:00, so the later hour counts for more.
        let time = try sunsetTime(sunset)
        let share = time.timeIntervalSince(sunset) / 3600
        #expect(share > 0.5 && share < 0.8)
        var data = try forecast(hours: (-2...3).map { sunset.addingTimeInterval(Double($0) * 3600) }, wind: [0, 0, 10, 20, 0, 0])
        data.hourly.cloudCoverLow = [0, 0, 0, 100, 0, 0]
        // Of the hour before each time: only the values at 18:00 cover the sunset.
        data.hourly.precipitation = [9, 9, 9, 0.4, 9, 9]
        data.hourly.windGusts10m = [99, 99, 99, 30, 99, 99]
        let weather = try #require(WeatherScoring.weather(at: time, in: data))
        #expect(weather.time == time)
        #expect(abs(weather.windSpeed - (10 + 10 * share)) < 1e-9)
        #expect(weather.cloudCoverLow == Int((100 * share).rounded()))
        #expect(weather.cloudCoverHigh == 55)
        #expect(weather.precipitation == 0.4)
        #expect(weather.windGusts == 30)

        // Home, Week and a Moon alignment at that sunset agree.
        let window = try #require(WeatherScoring.buildDailyPhotoScores(data, now: sunset).first?.windows.first)
        #expect(window.profile == .sunset)
        #expect(window.bestTime == time)
        #expect(window.score == WeatherScoring.getScoreForTime(forecast: data, time: time, profile: .sunset)?.score)

        // On the hour, that hour's sky and the rain that follows.
        let exact = try #require(WeatherScoring.weather(at: sunset, in: data))
        #expect(exact.windSpeed == 10)
        #expect(exact.cloudCoverLow == 0)
        #expect(exact.precipitation == 0.4)
        // Two hours past the end of the forecast there is no weather left to use.
        #expect(WeatherScoring.weather(at: sunset.addingTimeInterval(5 * 3600), in: data)?.precipitation == 9)
        #expect(WeatherScoring.weather(at: sunset.addingTimeInterval(5.1 * 3600), in: data) == nil)
    }

    @Test func aSunriseIsScoredLikeASunsetUntilItsGoldenHourEnds() throws {
        // In the Azores on January 2 the Sun rises between 07:00 and 08:00, before that day's sunset.
        let start = try Date("2027-01-02T01:00:00Z", strategy: .iso8601)
        let hours = (0..<48).map { start.addingTimeInterval(Double($0) * 3600) }
        var data = try forecast(hours: hours, wind: hours.map { _ in 0 })
        let sun = SunCalculator.getSunTimes(date: hours[12], lat: latitude, lon: longitude, timeZone: zone)
        let sunrise = try #require(sun.sunrise), sunset = try #require(sun.sunset), light = try #require(sun.goldenHourMorningEnd)
        let after = try #require(hours.firstIndex { $0 > sunrise })
        data.hourly.precipitation = hours.map { _ in 0 }
        data.hourly.precipitation?[after] = 1

        func day(at now: Date) throws -> DailyPhotoScore {
            try #require(WeatherScoring.buildDailyPhotoScores(data, now: now).first { $0.date == "2027-01-02" })
        }
        let whole = try day(at: start)
        #expect(whole.windows.map(\.profile) == [.sunrise, .sunset, .night])
        #expect(whole.windows.prefix(2).map(\.bestTime) == [sunrise, sunset])
        // The rain falls in the hour that contains the sunrise. The same dry sky at sunset is perfect.
        #expect(whole.windows.map(\.score).prefix(2) == [68, 100])
        #expect(whole.bestProfile == .sunset)
        #expect(whole.windows[0].conditions.summary == "Rain or snow may spoil the shoot")
        #expect(whole.windows[0].trendDelta == 32)

        #expect(try day(at: light.addingTimeInterval(-1)).windows.first?.profile == .sunrise)
        #expect(try day(at: light).windows.first?.profile == .sunset)

        // Equal scores: the earlier one is the best of the day.
        data.hourly.precipitation = nil
        #expect(try day(at: start).bestProfile == .sunrise)
        let summary = WeatherScoring.summarizeSunset(.sunrise, windScore: 100, highCloudScore: 100, blockingCloudScore: 20, highCloud: 50, precipitation: 0)
        #expect(summary == "Lower clouds may block sunrise color")
    }

    @Test func moonlightCountsOnlyWhileTheMoonIsUp() throws {
        // The half Moon of January 15 sets after midnight in the Azores.
        let evening = try Date("2027-01-15T22:00:00Z", strategy: .iso8601)
        let place = HourlyWeather.Place(latitude: latitude, longitude: longitude)
        func moon(_ time: Date) -> Int {
            WeatherScoring.scoreWeatherConditions(profile: .night, weather: hour(at: time, place: place)).moonScore
        }
        #expect(moon(evening) == 49)
        #expect(moon(evening.addingTimeInterval(5 * 3600)) == 100)
        // It fades in over its first 10° rather than all at once.
        let set = try #require(MoonCalculator.getMoonRiseSet(date: evening.addingTimeInterval(4 * 3600), lat: latitude, lon: longitude, timeZone: zone).set)
        #expect(moon(set) == 100)
        #expect((85...99).contains(moon(set.addingTimeInterval(-15 * 60))))
    }

    @Test func aSunsetIsOverAtCivilDusk() throws {
        // At Quito the Sun is 6° down about 21 minutes after it sets.
        let light = try Date("2027-03-10T23:00:00Z", strategy: .iso8601)
        let dark = light.addingTimeInterval(3600)
        var data = try forecast(hours: [light, dark], wind: [12, 0], reportedZone: "America/Guayaquil")
        data.latitude = -0.18
        data.longitude = -78.47
        let quito = data.timeZone
        let times = SunCalculator.getSunTimes(date: light, lat: data.latitude, lon: data.longitude, timeZone: quito)
        let dusk = try #require(times.dusk)
        func windows(_ now: Date) -> [Date] {
            WeatherScoring.buildDailyPhotoScores(data, now: now).first?.windows.map(\.bestTime) ?? []
        }
        #expect(try windows(light) == [#require(times.sunset), dark])
        #expect(try windows(dusk.addingTimeInterval(-1)) == [#require(times.sunset), dark])
        #expect(windows(dusk) == [dark])
        // In a white night there is no dusk: it is over after an hour.
        let summer = try Date("2027-06-21T12:00:00Z", strategy: .iso8601)
        let trondheim = WeatherScoring.candidateWindows(day: summer, latitude: 63.43, longitude: 10.4, timeZone: try #require(TimeZone(identifier: "Europe/Oslo")))
        let late = try #require(trondheim.sunset)
        #expect(late.end == late.time.addingTimeInterval(3600))
    }

    @Test func theBestNightPrefersTheDarkestHoursLeft() throws {
        // In the Azores the Sun is 16° down at 19:00, 28° at 20:00 and 11° at 07:00.
        let hours = [20, 21, 22, 23, 32].map { sunset.addingTimeInterval(Double($0 - 18) * 3600) }
        let data = try forecast(hours: hours, wind: [0, 10, 10, 10, 0])
        func best(_ now: Date) -> Date? { WeatherScoring.buildDailyPhotoScores(data, now: now).first?.bestTime }
        #expect(best(hours[0]) == hours[1])
        // What is left of the dark counts more than a longer stretch into the dawn.
        #expect(best(hours[3]) == hours[3])
        #expect(best(hours[4]) == hours[4])
        let twilight = try forecast(hours: [hours[0], hours[4]], wind: [10, 0])
        #expect(WeatherScoring.buildDailyPhotoScores(twilight, now: hours[0]).first?.bestTime == hours[0])
    }

    /// Open-Meteo's times start at local midnight, but its values are those of whole hours in UTC.
    @Test(arguments: [
        ("Asia/Kolkata", 19_800, "2027-01-01T18:30:00Z", "2027-01-01T19:00:00Z"),
        ("Asia/Kathmandu", 20_700, "2027-01-01T18:15:00Z", "2027-01-01T19:00:00Z"),
        ("America/St_Johns", -12_600, "2027-01-02T03:30:00Z", "2027-01-02T03:00:00Z"),
        ("America/New_York", -18_000, "2027-01-02T05:00:00Z", "2027-01-02T05:00:00Z"),
        // Nothing changes once the service sends the right times.
        ("Asia/Kolkata", 19_800, "2027-01-01T19:00:00Z", "2027-01-01T19:00:00Z")
    ])
    func forecastHoursAreWholeInUTC(zoneID: String, offset: Int, sent: String, hour: String) throws {
        let time = try Date(sent, strategy: .iso8601)
        let data = try JSONSerialization.data(withJSONObject: [
            "timezone": zoneID, "utc_offset_seconds": offset,
            "hourly": ["time": [time.timeIntervalSince1970], "wind_speed_10m": [5], "cloud_cover": [0], "cloud_cover_low": [0],
                       "cloud_cover_mid": [0], "cloud_cover_high": [0], "relative_humidity_2m": [60]]
        ])
        let forecast = try WeatherService.decodeForecast(data, latitude: latitude, longitude: longitude)
        #expect(try forecast.points.first?.time == Date(hour, strategy: .iso8601))
    }

    @Test(arguments: [
        ("Asia/Kolkata", 28.614, 77.209), ("Asia/Kathmandu", 27.717, 85.324), ("America/St_Johns", 47.561, -52.713)
    ])
    func forecastHoursOffTheLocalHourAreScoredAtTheirOwnTime(zoneID: String, lat: Double, lon: Double) throws {
        let local = try #require(TimeZone(identifier: zoneID))
        let calendar = AstroDateHelper.calendar(for: local)
        func time(_ day: Int, _ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour)))
        }
        // Overcast but for the three hours from the ones that contain 22:00 on the 2nd and 02:00 on the 4th.
        let evening = try WeatherForecast.hourStart(of: time(2, 22)), night = try WeatherForecast.hourStart(of: time(4, 2))
        let sunset = try #require(SunCalculator.getSunTimes(date: time(3, 12), lat: lat, lon: lon, timeZone: local).sunset)
        let midnight = try time(2, 0)
        let shift = Double(local.secondsFromGMT(for: midnight) % 3600)
        // As Open-Meteo sends them.
        let sent = (0..<8 * 24).map { midnight.addingTimeInterval(Double($0) * 3600) }
        let hours = sent.map { $0.addingTimeInterval(shift) }
        let clouds = hours.map { hour in [evening, night].contains { (0..<3 * 3600).contains(hour.timeIntervalSince($0)) } ? 0 : 100 }
        let data = try JSONSerialization.data(withJSONObject: [
            "timezone": zoneID, "utc_offset_seconds": local.secondsFromGMT(for: midnight),
            "hourly": [
                "time": sent.map(\.timeIntervalSince1970), "wind_speed_10m": hours.map { _ in 5 },
                "cloud_cover": clouds, "cloud_cover_low": clouds, "cloud_cover_mid": clouds, "cloud_cover_high": clouds,
                "relative_humidity_2m": hours.map { _ in 60 },
                // The total of the hour before each time.
                "precipitation": hours.map { (0..<3600).contains($0.timeIntervalSince(sunset)) ? 1.5 : 0 }
            ]
        ])
        let forecast = try WeatherService.decodeForecast(data, latitude: lat, longitude: lon)
        #expect(forecast.points.map(\.time) == hours)
        #expect(try WeatherScoring.getScoreForTime(forecast: forecast, time: time(2, 22), profile: .clearSky)?.cloudCover == 0)

        let days = try WeatherScoring.buildDailyPhotoScores(forecast, now: time(2, 12))
        #expect(days.map(\.date) == (2...8).map { "2027-01-0\($0)" })
        #expect(days[0].windows.last?.bestTime == evening)
        #expect(days[1].windows.last?.bestTime == night)
        #expect(days[1].windows.first { $0.profile == .sunset }?.conditions.precipitation == 1.5)
        #expect(days[0].windows.first { $0.profile == .sunset }?.conditions.precipitation == 0)
        // An hour counts until it ends, not until the local hour does.
        func best(_ now: Date) -> Date? { WeatherScoring.buildDailyPhotoScores(forecast, now: now).first?.windows.last?.bestTime }
        #expect(best(night.addingTimeInterval(3599)) == night)
        #expect(best(night.addingTimeInterval(3600)) != night)
    }

    @Test func eightDaysFillSevenRowsAndTheLastTrend() throws {
        // On May 27 the Sun is not yet 6° down in Oslo at 23:00, the last hour of a seven-day forecast.
        let start = try Date("2027-05-20T22:00:00Z", strategy: .iso8601)
        func rows(days: Int) throws -> [DailyPhotoScore] {
            let hours = (0..<days * 24).map { start.addingTimeInterval(Double($0) * 3600) }
            var data = try forecast(hours: hours, wind: hours.map { _ in 5 }, reportedZone: "Europe/Oslo")
            data.latitude = 59.913
            data.longitude = 10.752
            return WeatherScoring.buildDailyPhotoScores(data, now: start.addingTimeInterval(12 * 3600))
        }
        let short = try rows(days: 7)
        let full = try rows(days: 8)
        #expect(full.count == 7)
        #expect(full.map(\.date) == short.map(\.date))
        #expect(short.last?.windows.map(\.profile) == [.sunrise, .sunset])
        #expect(full.last?.windows.map(\.profile) == [.sunrise, .sunset, .night])
        #expect(full.last?.windows.first?.trendDelta == 0)
        #expect(short.last?.windows.first?.trendDelta == nil)
    }

    @Test func aForecastSavedBeforeRainAndGustsStillScores() throws {
        let saved = Data("""
        {"latitude":37.741,"longitude":-25.67,"timezone":"Atlantic/Azores","fetchedAt":1798826400,
        "hourly":{"time":[\(sunset.timeIntervalSince1970)],"windSpeed10m":[5],"cloudCover":[55],"cloudCoverLow":[0],
        "cloudCoverMid":[0],"cloudCoverHigh":[55],"relativeHumidity2m":[60]}}
        """.utf8)
        let old = try JSONDecoder().decode(WeatherForecast.self, from: saved)
        let day = try #require(WeatherScoring.buildDailyPhotoScores(old, now: sunset).first)
        #expect(day.score == 100)
        #expect(day.conditions.windGusts == nil)
        #expect(day.conditions.precipitation == nil)
    }

    @Test func incompleteWeatherCannotWin() throws {
        let data = Data("""
        {"hourly":{"time":[1800000000],"wind_speed_10m":[null],"cloud_cover":[null],
        "cloud_cover_low":[null],"cloud_cover_mid":[null],"cloud_cover_high":[null],
        "relative_humidity_2m":[null]}}
        """.utf8)
        #expect(throws: WeatherServiceError.self) {
            try WeatherService.decodeForecast(data, latitude: latitude, longitude: longitude)
        }
        let truncated = try forecast(hours: [sunset, night], wind: [12])
        #expect(truncated.hourly.count == 1)
        #expect(truncated.points.first?.time == sunset)
    }

    @MainActor
    @Test func cacheExpiresAndPastHoursDropOutEvenOffline() async throws {
        let suite = "WeatherTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let initial = sunset.addingTimeInterval(15 * 60)
        var sample = try forecast(hours: [sunset, night], wind: [8, 5])
        sample.fetchedAt = initial.timeIntervalSince1970
        let store = WeatherStore(defaults: defaults) { [sample] _, _ in sample }
        await store.fetchForecast(latitude: latitude, longitude: longitude)
        let cached = WeatherStore(defaults: defaults)
        func check(at date: Date) {
            cached.prepare(latitude: latitude, longitude: longitude, timeZone: zone, now: date)
        }
        check(at: initial)
        #expect(try cached.dailyScores.first?.bestTime == sunsetTime(sunset))
        #expect(cached.nextCheck(after: initial) == 45 * 60)
        #expect(!cached.isStale)
        check(at: initial.addingTimeInterval(3 * 3600))
        #expect(cached.isStale)
        #expect(cached.dailyScores.first?.bestTime == night)
        check(at: night.addingTimeInterval(3599))
        #expect(cached.dailyScores.first?.bestTime == night)
        check(at: night.addingTimeInterval(3600))
        #expect(cached.dailyScores.isEmpty)
    }

    @MainActor
    @Test func lateResponseCannotReplaceTheNewLocation() async throws {
        let suite = "WeatherTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = try forecast(hours: [sunset], wind: [10])
        var new = old
        new.latitude = 40
        let gate = AsyncStream<CheckedContinuation<WeatherForecast, Never>>.makeStream()
        var iterator = gate.stream.makeAsyncIterator()
        let store = WeatherStore(defaults: defaults) { [new] lat, _ in
            if lat == new.latitude { return new }
            return await withCheckedContinuation { gate.continuation.yield($0) }
        }
        let first = Task { await store.fetchForecast(latitude: old.latitude, longitude: old.longitude) }
        let delayed = try #require(await iterator.next())
        await store.fetchForecast(latitude: new.latitude, longitude: new.longitude)
        delayed.resume(returning: old)
        await first.value
        #expect(store.forecast?.cacheKey == new.cacheKey)
        #expect(!store.isLoading)
    }
}
