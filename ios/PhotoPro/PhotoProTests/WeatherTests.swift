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
        #expect(day.score == 96)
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

    @Test func trendRequiresTheExactHourAndUsesTheSameProfile() throws {
        let nearby = try forecast(hours: [night, night.addingTimeInterval(23 * 3600)], wind: [5, 20])
        let first = try #require(WeatherScoring.buildDailyPhotoScores(nearby, now: sunset).first)
        #expect(first.trend == nil)
        #expect(first.trendDelta == nil)

        let exact = try forecast(
            hours: [sunset, night, night.addingTimeInterval(24 * 3600)],
            wind: [8, 5, 20], reportedZone: "Asia/Tokyo"
        )
        let day = try #require(WeatherScoring.buildDailyPhotoScores(exact, now: sunset, timeZone: zone).first)
        #expect(day.date == "2027-01-01")
        #expect(day.bestProfile == .sunset)
        #expect(day.score == 100)
        #expect(day.trend == nil)
        #expect(day.alternate?.trend == .declining)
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
