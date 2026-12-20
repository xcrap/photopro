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
}
