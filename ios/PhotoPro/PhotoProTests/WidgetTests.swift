import Foundation
import Testing
@testable import PhotoPro

struct WidgetTests {
    private let place = WidgetPlace(name: "New York", latitude: 40.713, longitude: -74.006, timeZoneIdentifier: "America/New_York", timeFormat: .twentyFourHour)
    private let zone = TimeZone(identifier: "America/New_York")!
    private let morning = ISODate.parse("2026-12-22T14:00:00Z")!

    private func forecast(fetchedAt: Date, latitude: Double = 40.713) throws -> WeatherForecast {
        let start = ISODate.parse("2026-12-22T05:00:00Z")!
        let times = (0..<72).map { start.timeIntervalSince1970 + Double($0) * 3600 }
        let data = try JSONSerialization.data(withJSONObject: [
            "timezone": "America/New_York",
            "hourly": [
                "time": times, "wind_speed_10m": times.map { _ in 2.0 }, "cloud_cover": times.map { _ in 0 },
                "cloud_cover_low": times.map { _ in 0 }, "cloud_cover_mid": times.map { _ in 0 },
                "cloud_cover_high": times.map { _ in 0 }, "relative_humidity_2m": times.map { _ in 45 }
            ]
        ])
        var forecast = try WeatherService.decodeForecast(data, latitude: latitude, longitude: -74.006)
        forecast.fetchedAt = fetchedAt.timeIntervalSince1970
        return forecast
    }

    private func withData(_ body: (WidgetData) throws -> Void) throws {
        let suite = "WidgetTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(WidgetData(defaults: defaults))
    }

    @Test func theScoresAreThoseOfTheWeekTab() throws {
        let forecast = try forecast(fetchedAt: morning)
        let snapshot = LightSnapshot(place: place, forecast: forecast, at: morning)
        let day = try #require(WeatherScoring.buildDailyPhotoScores(forecast, now: morning, timeZone: zone).first)
        #expect(snapshot.sunset == day.windows.first { $0.profile == .sunset }?.score)
        #expect(snapshot.night == day.windows.first { $0.profile == .night }?.score)
        #expect(snapshot.best?.score == day.score)
    }

    @Test func theSunriseIsTheNextOne() throws {
        // Overcast, but for a cloudless morning from 06:00 to 12:00 on December 22.
        let fiveAM = morning.addingTimeInterval(-4 * 3600)
        var forecast = try forecast(fetchedAt: fiveAM)
        let clear = fiveAM.timeIntervalSince1970 + 3600 ... fiveAM.timeIntervalSince1970 + 7 * 3600
        let clouds = forecast.hourly.time.map { clear.contains($0) ? 0 : 100 }
        forecast.hourly.cloudCover = clouds
        forecast.hourly.cloudCoverLow = clouds
        let early = LightSnapshot(place: place, forecast: forecast, at: fiveAM)
        #expect(early.sunrise == 70)
        #expect(early.sunset == nil)
        #expect(early.night != nil)
        #expect(early.best?.profile == .sunrise)
        // At 09:00 the golden hour is over, so it is tomorrow's.
        let later = LightSnapshot(place: place, forecast: forecast, at: morning)
        #expect(later.sunrise == 10)
        #expect(later.sunset == 10)
        #expect(LightSnapshot(place: place, forecast: nil, at: morning).sunrise == nil)
    }

    @Test func anOldForecastShowsNoScore() throws {
        let forecast = try forecast(fetchedAt: morning)
        #expect(LightSnapshot(place: place, forecast: forecast, at: morning.addingTimeInterval(23 * 3600)).best != nil)
        #expect(LightSnapshot(place: place, forecast: forecast, at: morning.addingTimeInterval(25 * 3600)).best == nil)
        #expect(LightSnapshot(place: place, forecast: nil, at: morning).best == nil)
    }

    @Test func eachDrawingStartsWithTheNextChangeOfLight() throws {
        let instants = LightSnapshot.instants(place: place, forecast: nil, from: morning)
        #expect(instants.first == morning)
        #expect(instants == instants.sorted() && Set(instants).count == instants.count)
        #expect(try #require(instants.last) <= morning.addingTimeInterval(86_400))
        for (index, instant) in instants.enumerated() {
            let snapshot = LightSnapshot(place: place, forecast: nil, at: instant)
            let next = try #require(snapshot.events.first)
            #expect(next.time > instant)
            #expect(snapshot.events.count == 4)
            // The next drawing comes no later than the change this one counts down to.
            if index + 1 < instants.count { #expect(instants[index + 1] <= next.time) }
        }
    }

    @Test func theGoldenHourCountsToItsStartAndThenToItsEnd() throws {
        let sun = SunCalculator.getSunTimes(date: morning, lat: place.latitude, lon: place.longitude, timeZone: zone)
        let start = try #require(sun.goldenHourStart), end = try #require(sun.goldenHourEnd)
        let evening = GoldenHour(start: start, end: end, crossing: sun.sunset, isMorning: false)
        #expect(LightSnapshot(place: place, forecast: nil, at: start.addingTimeInterval(-60)).golden == evening)
        #expect(LightSnapshot(place: place, forecast: nil, at: start.addingTimeInterval(60)).golden == evening)
        #expect(try #require(LightSnapshot(place: place, forecast: nil, at: end).golden).start > end)
    }

    @Test func aPolarNightSaysSo() {
        let pole = WidgetPlace(name: "Pole", latitude: 89, longitude: 0, timeZoneIdentifier: "UTC", timeFormat: .twentyFourHour)
        let snapshot = LightSnapshot(place: pole, forecast: nil, at: morning)
        #expect(snapshot.events.isEmpty)
        #expect(snapshot.golden == nil)
        #expect(snapshot.polarMessage == "Sun stays below the horizon")
    }

    @Test func aDayOfDrawingsIsQuick() throws {
        let forecast = try forecast(fetchedAt: morning)
        let time = ContinuousClock().measure {
            for instant in LightSnapshot.instants(place: place, forecast: forecast, from: morning) {
                _ = LightSnapshot(place: place, forecast: forecast, at: instant)
            }
        }
        #expect(time < .seconds(2))
    }

    @Test func theAppHandsOverOnlyWhatChanged() throws {
        try withData { data in
            let old = try forecast(fetchedAt: morning)
            #expect(data.publish(place, forecast: old))
            #expect(!data.publish(place, forecast: old))
            #expect(data.place == place)
            #expect(data.forecast(for: place)?.fetchedAt == old.fetchedAt)

            // The widget loaded a newer one itself: the app's older one does not replace it.
            let newer = try forecast(fetchedAt: morning.addingTimeInterval(600))
            data.save(newer)
            #expect(!data.publish(place, forecast: old))
            #expect(data.forecast(for: place)?.fetchedAt == newer.fetchedAt)

            // Another place never shows the first one's weather.
            var moved = place
            moved.latitude = 41
            #expect(data.publish(moved, forecast: nil))
            #expect(data.forecast(for: moved) == nil)
            #expect(!data.publish(moved, forecast: old))
        }
    }
}
