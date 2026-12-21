import Foundation
import Testing
@testable import PhotoPro

@MainActor
struct PlanningStoreTests {
    @Test func choosingTodayReturnsToLiveMode() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let now = try Date("2026-12-20T15:00:00Z", strategy: .iso8601)
        let plan = PlanningStore(now: now)

        plan.choose(try Date("2026-12-22T12:00:00Z", strategy: .iso8601), in: zone)
        #expect(!plan.isLive)
        #expect(plan.pinnedDay?.day == 22)

        // Any time on today's local date, as a date picker may keep the previous time of day.
        plan.choose(try Date("2026-12-20T01:30:00Z", strategy: .iso8601), in: zone)
        #expect(plan.isLive)
        #expect(plan.date(in: zone) == now)
        #expect(plan.eventsStart(in: zone) == now)
    }

    @Test func todayIsTheLocationsDayAcrossTheDateLine() throws {
        let kiritimati = try #require(TimeZone(identifier: "Pacific/Kiritimati"))
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        // 10:00 on Jan 23 in Kiritimati, 15:00 on Jan 22 in New York.
        let now = try Date("2027-01-22T20:00:00Z", strategy: .iso8601)
        let plan = PlanningStore(now: now)

        plan.choose(try Date("2027-01-22T22:00:00Z", strategy: .iso8601), in: kiritimati)
        #expect(plan.isLive)

        plan.choose(try Date("2027-01-22T08:00:00Z", strategy: .iso8601), in: kiritimati)
        #expect(!plan.isLive)
        #expect(plan.pinnedDay?.day == 22)

        plan.choose(try Date("2027-01-22T08:00:00Z", strategy: .iso8601), in: newYork)
        #expect(plan.isLive)
    }

    @Test func theClockTickLandsJustAfterLocalMidnight() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        // 23:59:50 on March 9 in New York: the next update comes just after midnight, not 30 s later.
        let late = try Date("2027-03-10T04:59:50Z", strategy: .iso8601)
        let tick = PlanningStore.nextTick(after: late, in: zone)
        #expect(tick > 10 && tick < 10.2)
        #expect(!AstroDateHelper.isSameDay(late, late.addingTimeInterval(tick), in: zone))

        // Otherwise every 30 seconds, also at midnight itself and at midnight in another zone.
        #expect(PlanningStore.nextTick(after: late.addingTimeInterval(10), in: zone) == 30)
        #expect(PlanningStore.nextTick(after: try Date("2027-03-09T17:00:00Z", strategy: .iso8601), in: zone) == 30)
        #expect(PlanningStore.nextTick(after: late, in: try #require(TimeZone(identifier: "Atlantic/Azores"))) == 30)
    }

    @Test func selectStillPinsTodayForMapPreviews() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let now = try Date("2026-12-20T15:00:00Z", strategy: .iso8601)
        let plan = PlanningStore(now: now)
        plan.select(now, in: zone)
        #expect(!plan.isLive)
        #expect(plan.pinnedDay?.day == 20)

        plan.move(by: 1, in: zone)
        #expect(plan.pinnedDay?.day == 21)
        plan.move(by: -1, in: zone)
        #expect(plan.isLive)
    }

    @Test func aFullMoonStaysListedThroughTheNightAfterItsDate() throws {
        // Full at 20:28 on December 23 in New York, 01:28 on December 24 in Lisbon and 12:28 in Sydney.
        let full = try Date("2026-12-24T01:28:33Z", strategy: .iso8601)
        for (id, lastListed, firstGone) in [
            ("America/New_York", "2026-12-24T16:59:00Z", "2026-12-24T17:00:00Z"),
            ("Europe/Lisbon", "2026-12-25T11:59:00Z", "2026-12-25T12:00:00Z"),
            ("Australia/Sydney", "2026-12-25T00:59:00Z", "2026-12-25T01:00:00Z"),
        ] {
            let zone = try #require(TimeZone(identifier: id))
            let plan = PlanningStore(now: try Date(lastListed, strategy: .iso8601))
            #expect(plan.moonsStart(in: zone) <= full, "\(id)")
            plan.refresh(at: try Date(firstGone, strategy: .iso8601))
            #expect(plan.moonsStart(in: zone) > full, "\(id)")
        }

        // A picked day starts at its own midnight.
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let plan = PlanningStore(now: full)
        plan.select(try Date("2027-03-10T09:00:00Z", strategy: .iso8601), in: zone)
        #expect(plan.moonsStart(in: zone) == plan.eventsStart(in: zone))
    }
}
