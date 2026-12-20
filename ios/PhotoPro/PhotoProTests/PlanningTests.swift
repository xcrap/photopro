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
        // JPL Horizons, Ponta Delgada at sea level, halfway between sunrise (08:53:50 UTC) and moonset
        // (08:59:18 UTC): the Sun at azimuth 114.93° and the Moon at 297.62°, so 2.69° from opposite.
        #expect(abs(event.azimuthDiff - 2.7) <= 0.1)
        let angle = Formatting.formatDegrees(event.azimuthDiff)
        #expect(event.alignmentDescription == "\(angle) from opposite")
        #expect(event.combinedScore(weather: nil) == nil)
        #expect(event.combinedScore(weather: 0) == (event.astronomyScore + 1) / 2)
        event.type = .moonriseSunrise
        #expect(event.alignmentDescription == "\(angle) apart")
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

    @MainActor
    @Test func lightTimelineHandlesLateNightsAndSpringClockChange() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let now = try Date("2027-03-28T00:55:00Z", strategy: .iso8601)
        func sun(_ day: Date) -> SunTimes {
            SunCalculator.getSunTimes(date: day, lat: 37.741, lon: -25.67, timeZone: zone)
        }
        let pinned = LightEvent.schedule(sun(now), on: now, zone: zone, live: false, tomorrow: sun)
        #expect(pinned.count == 8)
        #expect(pinned.allSatisfy { AstroDateHelper.isSameDay(now, $0.time, in: zone) })
        let next = LightEvent.schedule(sun(now), on: now, zone: zone, live: true, tomorrow: sun)
        #expect(next.count == 4)
        #expect(next.allSatisfy { Formatting.formatDate($0.time, timeZone: zone) == "Mar 28, 2027" })
        #expect(next.last?.title == "Sunrise")
        #expect(next.map(\.time) == next.map(\.time).sorted())
    }

    @MainActor
    @Test func timelineNeverInventsPolarEvents() throws {
        let zone = try #require(TimeZone(identifier: "Arctic/Longyearbyen"))
        let date = try Date("2027-06-21T12:00:00Z", strategy: .iso8601)
        let sun = SunCalculator.getSunTimes(date: date, lat: 78.22, lon: 15.65, timeZone: zone)
        let events = LightEvent.schedule(sun, on: date, zone: zone, live: true) { _ in
            Issue.record("A day without light changes should keep the polar notice")
            return sun
        }
        #expect(events.isEmpty)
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
