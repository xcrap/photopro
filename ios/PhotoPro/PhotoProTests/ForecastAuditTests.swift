import Foundation
import Synchronization
import Testing
@testable import PhotoPro

struct ForecastAuditTests {
    private func forecast(
        _ hours: [Date], latitude: Double = 37.741, longitude: Double = -25.67,
        zone: String = "Atlantic/Azores", clearAt: Date
    ) -> WeatherForecast {
        let clouds = hours.map { $0 == clearAt ? 0 : 100 }
        return WeatherForecast(
            latitude: latitude, longitude: longitude, timezone: zone,
            hourly: .init(
                time: hours.map(\.timeIntervalSince1970), windSpeed10m: hours.map { _ in 3 },
                cloudCover: clouds, cloudCoverLow: clouds, cloudCoverMid: clouds,
                cloudCoverHigh: clouds, relativeHumidity2m: hours.map { _ in 60 }
            ), fetchedAt: Date().timeIntervalSince1970
        )
    }

    @Test(arguments: [
        ("Europe/Oslo", 69.6492, 18.9553, "2027-04-29T03:00:00Z"),
        ("Atlantic/Reykjavik", 64.1466, -21.9426, "2027-05-19T05:00:00Z")
    ])
    func fiveAMDaylightIsNeverAShootingNight(
        zoneID: String, lat: Double, lon: Double, instant: String
    ) throws {
        let hour = try Date(instant, strategy: .iso8601)
        let data = forecast([hour], latitude: lat, longitude: lon, zone: zoneID, clearAt: hour)
        #expect(SunCalculator.getSunPosition(date: hour, lat: lat, lon: lon).altitude > 0)
        // Reykjavik is still in the golden hour after its sunrise, which is no night either.
        #expect(!WeatherScoring.buildDailyPhotoScores(data, now: hour).contains { $0.windows.contains { $0.profile == .night } })
        #expect(WeatherScoring.getScoreForTime(forecast: data, time: hour, profile: .night) == nil)
    }

    @Test func aCloudyDarkHourBeatsClearDaylightAndHasNoTwilightTrend() throws {
        let dark = try Date("2027-05-19T01:00:00Z", strategy: .iso8601)
        let daylight = dark.addingTimeInterval(4 * 3600)
        let tomorrow = dark.addingTimeInterval(24 * 3600)
        let data = forecast([dark, daylight, tomorrow], latitude: 64.1466, longitude: -21.9426,
                            zone: "Atlantic/Reykjavik", clearAt: daylight)
        let days = WeatherScoring.buildDailyPhotoScores(data, now: dark)
        let day = try #require(days.first)
        // The clear hour is just after the sunrise of the 19th, which is a window of that day.
        #expect(days.map(\.date) == ["2027-05-18", "2027-05-19"])
        #expect(days.last?.windows.map(\.profile) == [.sunrise])
        #expect(day.windows.map(\.profile) == [.night])
        #expect(day.bestTime == dark)
        #expect(day.bestProfile == .night)
        #expect(day.trendDelta == nil)
    }

    @Test func longyearbyenKeepsDeepPolarNightAndOmitsMidnightSun() throws {
        for month in ["06", "12"] {
            let start = try Date("2027-\(month)-21T17:00:00Z", strategy: .iso8601)
            let data = forecast([start], latitude: 78.2232, longitude: 15.6469,
                                zone: "Arctic/Longyearbyen", clearAt: start)
            let days = WeatherScoring.buildDailyPhotoScores(data, now: start)
            if month == "06" {
                #expect(days.isEmpty)
            } else {
                #expect(days.first?.bestTime == start)
                #expect(days.first?.bestProfile == .night)
            }
        }
    }

    @Test @MainActor func theWinningAzoresMidnightIsDistinctOnHomeWeekAndTheMap() throws {
        let first = try Date("2027-10-31T00:00:00Z", strategy: .iso8601)
        let second = first.addingTimeInterval(3600)
        for (winner, offset) in [(first, "UTC+0"), (second, "UTC−1")] {
            let data = forecast([first, second], clearAt: winner)
            let zone = data.timeZone
            let days = WeatherScoring.buildDailyPhotoScores(data, now: first)
            let week = WeekComparison(days: days, selectedDate: nil, now: first, zone: zone)
            let home = ShootingForecast.windows(in: days, pinnedDate: nil, zone: zone)
            let time = try #require(week.best?.window(.night)?.bestTime)
            #expect(home.first?.window.bestTime == time)
            #expect(time == winner)
            #expect(Formatting.formatForecastTime(time, format: .twelveHour, timeZone: zone) == "12:00 AM \(offset)")
            #expect(Formatting.formatDateTime(time, format: .twentyFourHour, timeZone: zone) == "Oct 31, 00:00 \(offset)")
            let shared = PlanningStore(now: first.addingTimeInterval(-3600))
            var preview = MapPreview()
            preview.open(time, in: zone, shared: shared)
            let plan = preview.plan(shared: shared)
            let day = PlannerDay(containing: plan.date(in: zone), in: zone)
            #expect(preview.time(on: day, plan: plan) == winner)
            #expect(day.minute(at: time) == (winner == first ? 0 : 60))
        }
    }

    @Test func offsetsRespectHalfHourRollbacksAndStayHiddenAtOtherTimes() throws {
        let zone = try #require(TimeZone(identifier: "Australia/Lord_Howe"))
        let first = try Date("2027-04-03T14:45:00Z", strategy: .iso8601)
        func display(_ minutes: Int) -> String {
            Formatting.formatForecastTime(first.addingTimeInterval(Double(minutes * 60)), format: .twentyFourHour, timeZone: zone)
        }
        #expect(display(-30) == "01:15")
        #expect(display(0) == "01:45 UTC+11")
        #expect(display(30) == "01:45 UTC+10:30")
        #expect(display(60) == "02:15")
    }

    @Test @MainActor func anOfflineEventScoreShowsWhenItWasSavedUntilRecovery() async throws {
        let suite = "ForecastAuditTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let hour = try Date("2027-10-31T01:00:00Z", strategy: .iso8601)
        let saved = Date().addingTimeInterval(-5 * 86_400)
        var sample = forecast([hour], clearAt: hour)
        sample.fetchedAt = saved.timeIntervalSince1970
        let lat = sample.latitude, lon = sample.longitude, zone = sample.timeZone
        let seed = WeatherStore(defaults: defaults) { [sample] _, _ in sample }
        await seed.fetchForecast(latitude: lat, longitude: lon)
        let online = Mutex(false)
        let store = WeatherStore(latitude: lat, longitude: lon, timeZone: zone, defaults: defaults) { [sample] _, _ in
            guard online.withLock({ $0 }) else { throw URLError(.notConnectedToInternet) }
            var fresh = sample
            fresh.fetchedAt = Date().timeIntervalSince1970
            return fresh
        }
        func warning() -> String? { store.forecastWarning(format: .twentyFourHour, timeZone: zone) }
        let stamp = Formatting.formatDateTime(saved, format: .twentyFourHour, timeZone: zone)
        #expect(store.getScoreForTime(hour, profile: .clearSky)?.score == 100)
        #expect(warning() == "Saved forecast from \(stamp)")
        await store.fetchForecast(latitude: lat, longitude: lon, force: true, timeZone: zone)
        #expect(warning() == "Live weather unavailable. Saved forecast from \(stamp)")
        online.withLock { $0 = true }
        await store.fetchForecast(latitude: lat, longitude: lon, force: true, timeZone: zone)
        #expect(warning() == nil)
        #expect(store.getScoreForTime(hour, profile: .clearSky)?.score == 100)
    }
}
