import Foundation
import Testing
@testable import PhotoPro

struct MapTests {
    @Test(arguments: [
        ("Atlantic/Azores", "2027-03-28T13:00:00Z", 1380),
        ("Atlantic/Azores", "2027-10-31T13:00:00Z", 1500),
        ("America/New_York", "2027-03-14T13:00:00Z", 1380),
        ("America/New_York", "2027-11-07T13:00:00Z", 1500),
        ("Australia/Lord_Howe", "2027-10-03T02:00:00Z", 1410),
        ("Pacific/Kiritimati", "2027-01-22T13:00:00Z", 1440)
    ])
    func sliderCoversOnlyTheLocalDay(zoneID: String, instant: String, minutes: Int) throws {
        let zone = try #require(TimeZone(identifier: zoneID))
        let date = try Date(instant, strategy: .iso8601)
        let day = PlannerDay(containing: date, in: zone)
        #expect(day.lastMinute == Double(minutes - 1))
        #expect(day.time(at: -1) == day.start)
        #expect(day.time(at: Double(minutes)) == day.end.addingTimeInterval(-60))
        #expect(AstroDateHelper.isSameDay(day.start, date, in: zone))
        #expect(AstroDateHelper.isSameDay(day.time(at: day.lastMinute), date, in: zone))
        #expect(!AstroDateHelper.isSameDay(day.end, date, in: zone))
    }

    @Test func repeatedLocalHourKeepsBothInstants() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let day = PlannerDay(containing: try Date("2027-11-07T13:00:00Z", strategy: .iso8601), in: zone)
        let first = day.time(at: 90)
        let second = day.time(at: 150)
        let calendar = AstroDateHelper.calendar(for: zone)
        #expect(calendar.component(.hour, from: first) == 1)
        #expect(calendar.component(.hour, from: second) == 1)
        #expect(day.minute(at: first) == 90)
        #expect(day.minute(at: second) == 150)
        #expect(day.matching(second, from: zone) == second)
        #expect(zone.secondsFromGMT(for: first) != zone.secondsFromGMT(for: second))
    }

    @Test func movingToDayWithMissingMidnightUsesFirstValidMinute() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let day = PlannerDay(containing: try Date("2027-03-28T13:00:00Z", strategy: .iso8601), in: zone)
        let before = try Date("2027-03-27T01:30:00Z", strategy: .iso8601)
        #expect(day.matching(before, from: zone) == day.start)
        #expect(AstroDateHelper.calendar(for: zone).component(.hour, from: day.start) == 1)
    }

    @Test @MainActor func eventPreviewLeavesTheOriginalDayUntilExplicitlyChanged() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let now = try Date("2027-01-02T18:00:00Z", strategy: .iso8601)
        let shared = PlanningStore(now: now)
        shared.select(now.addingTimeInterval(86_400), in: zone)
        let original = shared.pinnedDay
        let event = try Date("2027-01-22T09:06:13Z", strategy: .iso8601).addingTimeInterval(0.146)
        let preview = MapPreviewDay(time: event, in: zone, now: now)
        let day = PlannerDay(containing: preview.store.date(in: zone), in: zone)
        let ray = PlannerRays.position(.moon, at: day.matching(event, from: zone), lat: 37.74, lon: -25.67)
        #expect(ray.time == event)
        #expect(abs(ray.azimuth - 299.01) < 0.1)
        #expect(!preview.dayChanged)
        preview.apply(to: shared, in: zone)
        #expect(shared.pinnedDay == original)

        preview.store.move(by: 1, in: zone)
        #expect(preview.dayChanged)
        preview.apply(to: shared, in: zone)
        #expect(shared.pinnedDay?.day == 23)
    }

    @Test @MainActor func todayRestoresLiveModeEvenOnTheSameDate() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let now = try Date("2027-01-22T09:00:00Z", strategy: .iso8601)
        let shared = PlanningStore(now: now)
        shared.select(now, in: zone)
        let preview = MapPreviewDay(time: now.addingTimeInterval(3600), in: zone, now: now)
        preview.store.today()
        #expect(preview.dayChanged)
        preview.apply(to: shared, in: zone)
        #expect(shared.isLive)
        #expect(shared.date(in: zone) == now)
    }

    @Test func clearanceAndRealHorizonUseTheSameUpperEdge() throws {
        let time = try Date("2027-01-22T08:57:30Z", strategy: .iso8601)
        for elevation: Float in [0, 15] {
            let profile = HorizonProfile(latitude: 37.74, longitude: -25.67, elevation: 0,
                                         angles: [elevation], distances: [1000], sea: [false])
            let clearance = PlannerRays.clearance(.moon, at: time, profile: profile)
            #expect((clearance > 0) == TerrainHorizon.isVisible(.moon, at: time, profile: profile))
            #expect((clearance > 0) == (elevation == 0))
        }
        #expect(SkyPath.distance(altitude: 90.5, radius: 5_000) >= 0)
    }
}
