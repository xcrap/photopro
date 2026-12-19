import Foundation
import Testing
@testable import PhotoPro

struct PlanningTests {
    @MainActor
    @Test func pinnedDateSurvivesMidnightAndInternationalDateLine() throws {
        let home = try #require(TimeZone(identifier: "America/New_York"))
        let away = try #require(TimeZone(identifier: "Pacific/Kiritimati"))
        let start = try Date("2027-03-14T04:55:00Z", strategy: .iso8601)
        let plan = PlanningStore(now: start)
        plan.move(by: 1, in: home)
        plan.refresh(at: start.addingTimeInterval(86_400))
        for zone in [home, away] {
            #expect(Formatting.formatDate(plan.date(in: zone), timeZone: zone) == "Mar 14, 2027")
            #expect(Formatting.formatTime(plan.date(in: zone), format: .twentyFourHour, timeZone: zone) == "12:00")
            #expect(Formatting.formatTime(plan.eventsStart(in: zone), format: .twentyFourHour, timeZone: zone) == "00:00")
        }
        plan.today()
        let newTime = start.addingTimeInterval(2 * 86_400)
        plan.refresh(at: newTime)
        #expect(plan.isLive)
        #expect(plan.date(in: away) == newTime)
        #expect(plan.eventsStart(in: home) == newTime)
    }

    @Test func crossPairShowsOppositionAndRealWeatherCoverage() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let date = try Date("2027-01-22T01:00:00Z", strategy: .iso8601)
        let events = ProximityFinder.findProximityEvents(startDate: date, days: 1, lat: 37.741, lon: -25.67, timeZone: zone)
        var event = try #require(events.first { $0.type == .moonsetSunrise })
        #expect(event.alignmentDescription == "2.0° from opposite")
        #expect(event.combinedScore(weather: nil) == nil)
        #expect(event.combinedScore(weather: 0) == (event.astronomyScore + 1) / 2)
        event.type = .moonriseSunrise
        #expect(event.alignmentDescription == "2.0° apart")
        event.timeDiffMinutes = 0.1
        #expect(event.timingDescription == "Moonrise within a minute of sunrise")
    }

    @Test func azoresDayAfterTheSpringClockChangeIsTomorrow() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let before = try Date("2027-03-28T22:00:00Z", strategy: .iso8601)
        let after = try Date("2027-03-29T00:15:00Z", strategy: .iso8601)
        #expect(Formatting.formatRelativeDay(after, from: before, timeZone: zone) == "Tomorrow")
        #expect(Formatting.formatDaysUntil(before, from: after, timeZone: zone) == "Yesterday")
    }

    @Test func rejectsInvalidCoordinates() {
        for input in ["", " ", "NaN", "inf", "90.1", "1.2.3"] {
            #expect(CoordinateInput.validated(latitude: input, longitude: "0") == nil)
        }
        #expect(CoordinateInput.validated(latitude: "0", longitude: "-180.1") == nil)
        #expect(CoordinateInput.validated(latitude: "37,741", longitude: "-25.67")?.latitude == 37.741)
    }

    @Test func durationRoundUpCarriesIntoHours() {
        #expect(Formatting.formatDuration(minutes: 59.9) == "1h")
        #expect(Formatting.formatDuration(minutes: 119.9) == "2h")
    }
}
