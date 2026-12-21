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

    @Test func weekComparesOnlyTheChosenProfileAndKeepsTheEarliestTie() throws {
        let nextSunset = sunset.addingTimeInterval(86_400)
        let data = try forecast(
            hours: [sunset, night, nextSunset, nextSunset.addingTimeInterval(86_400)],
            wind: [15, 5, 6, 6]
        )
        let days = WeatherScoring.buildDailyPhotoScores(data, now: sunset)
        let sunsets = WeekComparison(days: days, profile: .sunset, selectedDate: nil, zone: zone)
        let nights = WeekComparison(days: days, profile: .night, selectedDate: night, zone: zone)

        #expect(sunsets.rows.count == 3)
        #expect(sunsets.rows.first?.window?.bestTime == sunset)
        #expect(sunsets.best?.window?.bestTime == nextSunset)
        #expect(nights.best?.window?.bestTime == night)
        #expect(nights.best?.id == "2027-01-01")
        #expect(nights.selectedID == "2027-01-02")
    }

    @Test func weekKeepsAnOvernightRowWhenSunsetHasElapsed() throws {
        let data = try forecast(hours: [sunset, night], wind: [8, 5])
        let days = WeatherScoring.buildDailyPhotoScores(data, now: night)
        let sunsets = WeekComparison(days: days, profile: .sunset, selectedDate: nil, zone: zone)
        let nights = WeekComparison(days: days, profile: .night, selectedDate: night, zone: zone)

        #expect(sunsets.rows.count == 1)
        #expect(sunsets.rows.first?.window == nil)
        #expect(sunsets.best == nil)
        #expect(nights.selectedID == "2027-01-01")
        #expect(nights.best?.window?.bestTime == night)
    }

    @MainActor
    @Test func homeShowsNextWindowsWithoutBorrowingOtherEveningsForAPinnedDay() throws {
        let nextSunset = sunset.addingTimeInterval(86_400)
        let data = try forecast(hours: [sunset, night, nextSunset], wind: [5, 6, 8])
        let days = WeatherScoring.buildDailyPhotoScores(data, now: night)
        let live = ShootingForecast.windows(in: days, pinnedDate: nil, zone: zone)
        #expect(live.map(\.dayID) == ["2027-01-02", "2027-01-01"])
        #expect(live.map(\.window.bestTime) == [nextSunset, night])
        let pinned = ShootingForecast.windows(in: days, pinnedDate: sunset, zone: zone)
        #expect(pinned.map(\.window.bestTime) == [night])
        let earlier = sunset.addingTimeInterval(-86_400)
        #expect(ShootingForecast.windows(in: days, pinnedDate: earlier, zone: zone).isEmpty)
    }

    @Test func trendComparesTheBestHoursOfConsecutiveDays() throws {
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
        #expect(day.trendDelta == -40)
        #expect(day.alternate?.trendDelta == 15)
        #expect(day.alternate?.trend == .improving)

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
        WeatherScoring.scoreWeatherConditions(profile: profile, weather: weather, moonIllumination: 0)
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
        #expect([nil, 12, 20, 30, 40].map(result) == [100, 100, 100, 76, 60])
    }

    @Test func moonlightCountsOnlyWhileTheMoonIsUp() throws {
        // The half Moon of January 15 sets after midnight in the Azores.
        let evening = try Date("2027-01-15T22:00:00Z", strategy: .iso8601)
        let place = HourlyWeather.Place(latitude: latitude, longitude: longitude)
        func moon(_ time: Date) -> Int {
            WeatherScoring.scoreNightConditions(hour(at: time, place: place)).moonScore
        }
        #expect(moon(evening) == 49)
        #expect(moon(evening.addingTimeInterval(5 * 3600)) == 100)
        // It fades in over its first 10° rather than all at once.
        let set = try #require(MoonCalculator.getMoonRiseSet(date: evening.addingTimeInterval(4 * 3600), lat: latitude, lon: longitude, timeZone: zone).set)
        #expect(moon(set) == 100)
        #expect((85...99).contains(moon(set.addingTimeInterval(-15 * 60))))
    }

    @Test func theBestSunsetIsNotAfterCivilTwilight() throws {
        // At Quito the Sun is 9° down 35 minutes after it sets.
        let light = try Date("2027-03-10T23:00:00Z", strategy: .iso8601)
        let dark = light.addingTimeInterval(3600)
        var data = try forecast(hours: [light, dark], wind: [12, 0], reportedZone: "America/Guayaquil")
        data.latitude = -0.18
        data.longitude = -78.47
        let quito = data.timeZone
        let bounds = WeatherScoring.candidateWindows(day: light, latitude: data.latitude, longitude: data.longitude, timeZone: quito)
        #expect(bounds.sunset?.contains(dark) == true)
        let day = try #require(WeatherScoring.buildDailyPhotoScores(data, now: light).first)
        #expect(day.windows.first { $0.profile == .sunset }?.bestTime == light)
        #expect(day.windows.first { $0.profile == .night }?.bestTime == dark)
    }

    @Test func theBestNightPrefersTheDarkestHoursLeft() throws {
        // In the Azores the Sun is 16° down at 19:00, 28° at 20:00 and 11° at 07:00.
        let hours = [20, 21, 32].map { sunset.addingTimeInterval(Double($0 - 18) * 3600) }
        let data = try forecast(hours: hours, wind: [0, 10, 0])
        func best(_ now: Date) -> Date? { WeatherScoring.buildDailyPhotoScores(data, now: now).first?.bestTime }
        #expect(best(hours[0]) == hours[1])
        #expect(best(hours[2]) == hours[2])
        let twilight = try forecast(hours: [hours[0], hours[2]], wind: [10, 0])
        #expect(WeatherScoring.buildDailyPhotoScores(twilight, now: hours[0]).first?.bestTime == hours[0])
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
        #expect(short.last?.windows.map(\.profile) == [.sunset])
        #expect(full.last?.windows.map(\.profile) == [.sunset, .night])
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
        #expect(cached.dailyScores.first?.bestTime == sunset)
        #expect(cached.nextCheck(after: initial, timeZone: zone) == 45 * 60)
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
