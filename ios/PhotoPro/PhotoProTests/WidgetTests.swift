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

    @Test func theSunsetWinsATieWithTheSunrise() throws {
        // High cloud all day favors both, and costs the night its clear sky.
        var forecast = try forecast(fetchedAt: morning)
        forecast.hourly.cloudCover = forecast.hourly.time.map { _ in 55 }
        forecast.hourly.cloudCoverHigh = forecast.hourly.cloudCover
        let snapshot = LightSnapshot(place: place, forecast: forecast, at: morning)
        #expect(snapshot.sunset == 100 && snapshot.sunrise == 100)
        #expect(snapshot.best?.profile == .sunset)
    }

    @Test func anOldForecastShowsNoScore() throws {
        let forecast = try forecast(fetchedAt: morning)
        #expect(LightSnapshot(place: place, forecast: forecast, at: morning.addingTimeInterval(23 * 3600)).best != nil)
        #expect(LightSnapshot(place: place, forecast: forecast, at: morning.addingTimeInterval(25 * 3600)).best == nil)
        #expect(LightSnapshot(place: place, forecast: nil, at: morning).best == nil)
    }

    @Test(arguments: [0.0, 0.1, WeatherForecast.trustedAge - 600])
    func offlineScoresExpireEvenIfTheNextReloadIsDelayed(age: TimeInterval) throws {
        let forecast = try forecast(fetchedAt: morning.addingTimeInterval(-age))
        let expiry = Date(timeIntervalSince1970: forecast.fetchedAt + WeatherForecast.trustedAge)
        let instants = LightSnapshot.instants(place: place, forecast: forecast, from: morning)
        let afterExpiry = try #require(instants.first { $0 > expiry })
        #expect(afterExpiry == expiry.addingTimeInterval(1))
        #expect(LightSnapshot(place: place, forecast: forecast, at: morning).best != nil)
        #expect(LightSnapshot(place: place, forecast: forecast, at: afterExpiry).best == nil)
    }

    @Test func aForecastTheWidgetLoadsItselfIsInItsFirstDrawing() async throws {
        let suite = "WidgetTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = WidgetData(defaults: defaults)
        #expect(await data.timeline { _, _ in throw CancellationError() } == nil)

        _ = data.publish(place, forecast: nil)
        let hours = (0..<72).map { Date.now.timeIntervalSince1970.rounded(.down) + Double($0 - 24) * 3600 }
        let template = try forecast(fetchedAt: morning)
        let timeline = try #require(await data.timeline { _, _ in
            try await Task.sleep(for: .milliseconds(100))
            var forecast = template
            forecast.hourly.time = hours
            forecast.fetchedAt = Date.now.timeIntervalSince1970
            return forecast
        })
        #expect(timeline.snapshots.first?.best != nil)
        #expect(data.forecast(for: place) != nil)
        #expect(timeline.refresh > .now.addingTimeInterval(2.9 * 3600))

        // Without a forecast it still shows the light, and tries again after an hour.
        _ = data.publish(WidgetPlace(name: "Azores", latitude: 37.741, longitude: -25.67, timeZoneIdentifier: "Atlantic/Azores", timeFormat: .twentyFourHour), forecast: nil)
        let empty = try #require(await data.timeline { _, _ in throw CancellationError() })
        #expect(empty.snapshots.first?.events.isEmpty == false && empty.snapshots.first?.best == nil)
        #expect(empty.refresh < .now.addingTimeInterval(3601))
    }

    @Test func aClockCorrectionDoesNotBlockWidgetDownloadsOrDelayRetries() async throws {
        let suite = "WidgetTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = WidgetData(defaults: defaults)
        let now = Date.now, tomorrow = now.addingTimeInterval(86_400)
        let future = try forecast(fetchedAt: tomorrow)
        #expect(data.publish(place, forecast: future, now: tomorrow))
        #expect(data.forecast(for: place, at: now) == nil)

        let offline = try #require(await data.timeline { _, _ in throw URLError(.notConnectedToInternet) })
        #expect(offline.snapshots.first?.best == nil)
        #expect(offline.refresh <= Date.now.addingTimeInterval(3600))

        var current = try forecast(fetchedAt: now)
        current.hourly.time = (0..<72).map { WeatherForecast.hourStart(of: now).timeIntervalSince1970 + Double($0 - 8) * 3600 }
        let timeline = try #require(await data.timeline { _, _ in current })
        #expect(timeline.snapshots.first?.best != nil)
        #expect(timeline.refresh == Date(timeIntervalSince1970: current.fetchedAt + WeatherForecast.refreshAge))
        #expect(data.forecast(for: place)?.fetchedAt == current.fetchedAt)
    }

    @Test func aClockCorrectionAllowsTheAppToReplaceTheWidgetsForecast() throws {
        try withData { data in
            let tomorrow = morning.addingTimeInterval(86_400)
            let future = try forecast(fetchedAt: tomorrow)
            let current = try forecast(fetchedAt: morning)
            #expect(data.publish(place, forecast: future, now: tomorrow))
            #expect(data.publish(place, forecast: current, now: morning))
            #expect(!data.publish(place, forecast: future, now: morning))
            #expect(data.forecast(for: place, at: morning)?.fetchedAt == current.fetchedAt)
        }
    }

    @Test func unreadableRulesKeepTheWidgetsPlace() throws {
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(place)) as? [String: Any])
        fields["scoringRules"] = ["unknown": true]
        let restored = try JSONDecoder().decode(WidgetPlace.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(restored == place)
        #expect(restored.rules == .standard)
    }

    @Test func aPresetChangeDuringDownloadReachesTheFirstWidgetDrawing() async throws {
        let suite = "WidgetTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = WidgetData(defaults: defaults)
        #expect(data.publish(place, forecast: nil))
        var updated = place
        var rules = ScoringRules.standard
        rules.sunrise.idealHighCloud = 0
        updated.scoringRules = rules
        let now = Date.now
        var latest = try forecast(fetchedAt: now)
        latest.hourly.time = (0..<72).map { WeatherForecast.hourStart(of: now).timeIntervalSince1970 + Double($0 - 8) * 3600 }
        let result = await data.timeline { _, _ in
            _ = data.publish(updated, forecast: nil)
            return latest
        }
        let snapshot = try #require(result?.snapshots.first)
        #expect(snapshot.place == updated)
        #expect(snapshot.sunrise == 100)
        #expect(data.forecast(for: updated)?.fetchedAt == latest.fetchedAt)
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

    /// Far north one golden hour runs all day in winter and through the night in summer.
    @Test func aLongGoldenHourIsNotMissing() throws {
        let reykjavik = WidgetPlace(name: "Reykjavik", latitude: 64.146, longitude: -21.942, timeZoneIdentifier: "Atlantic/Reykjavik", timeFormat: .twentyFourHour)
        let utc = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        func golden(_ instant: String) throws -> [String] {
            let hour = try #require(LightSnapshot(place: reykjavik, forecast: nil, at: Date(instant, strategy: .iso8601)).golden)
            return [hour.start, hour.end].map { Formatting.formatDateTime($0, format: .twentyFourHour, timeZone: utc) }
        }
        #expect(try golden("2026-12-21T08:00:00Z") == ["Dec 21, 10:30", "Dec 21, 16:21"])
        #expect(try golden("2026-12-21T13:00:00Z") == ["Dec 21, 10:30", "Dec 21, 16:21"])
        #expect(try golden("2026-12-21T17:00:00Z").first?.hasPrefix("Dec 22, 10:3") == true)
        // Asked during the day, in the evening and after midnight, it is the same one.
        let summer = try golden("2026-06-21T12:00:00Z")
        #expect(summer.first == "Jun 21, 22:06" && summer.last?.hasPrefix("Jun 22, 04:5") == true)
        #expect(try golden("2026-06-21T23:00:00Z") == summer)
        #expect(try golden("2026-06-22T02:00:00Z") == summer)
        // No countdown runs that long.
        #expect(GoldenHourCountdown.upcoming(
            at: AlertPlace(name: "Reykjavik", latitude: 64.146, longitude: -21.942, timeZoneIdentifier: "Atlantic/Reykjavik"),
            mornings: true, format: .twentyFourHour, now: try Date("2026-12-21T08:00:00Z", strategy: .iso8601)
        ).isEmpty)
    }

    @Test func aPolarNightSaysSo() {
        let pole = WidgetPlace(name: "Pole", latitude: 89, longitude: 0, timeZoneIdentifier: "UTC", timeFormat: .twentyFourHour)
        let snapshot = LightSnapshot(place: pole, forecast: nil, at: morning)
        #expect(snapshot.events.isEmpty)
        #expect(snapshot.golden == nil && !snapshot.isGoldenAllDay)
        #expect(snapshot.polarMessage == "Sun stays below the horizon")
        // At the pole the Sun is 0° to −4° high around the clock for a few days.
        let equinox = LightSnapshot(place: pole, forecast: nil, at: ISODate.parse("2027-03-20T12:00:00Z")!)
        #expect(equinox.golden == nil && equinox.isGoldenAllDay)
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
            #expect(data.publish(place, forecast: old, now: morning))
            #expect(!data.publish(place, forecast: old, now: morning))
            #expect(data.place == place)
            #expect(data.forecast(for: place, at: morning)?.fetchedAt == old.fetchedAt)

            // The widget loaded a newer one itself: the app's older one does not replace it.
            let later = morning.addingTimeInterval(600)
            let newer = try forecast(fetchedAt: later)
            #expect(data.publish(place, forecast: newer, now: later))
            #expect(!data.publish(place, forecast: old, now: later))
            #expect(data.forecast(for: place, at: later)?.fetchedAt == newer.fetchedAt)

            // Another place never shows the first one's weather.
            var moved = place
            moved.latitude = 41
            #expect(data.publish(moved, forecast: nil, now: later))
            #expect(data.forecast(for: moved, at: later) == nil)
            #expect(!data.publish(moved, forecast: old, now: later))
        }
    }
}
