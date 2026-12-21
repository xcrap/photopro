import Foundation
import MapKit
import Testing
@testable import PhotoPro

struct MapPlannerTests {
    private static let reykjavik = (lat: 64.1466, lon: -21.9426)

    private func reykjavikDay(_ instant: String) throws -> PlannerDay {
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        return PlannerDay(containing: try Date(instant, strategy: .iso8601), in: zone)
    }

    @Test(arguments: ["2027-06-21T12:00:00Z", "2027-06-22T12:00:00Z"])
    func riseAndSetStayInsideTheLocalDay(instant: String) throws {
        let day = try reykjavikDay(instant)
        let (lat, lon) = Self.reykjavik
        // The solar day from getTimes at local noon ends with a sunset after local midnight.
        let solar = SunCalculator.getSunTimes(date: day.start, lat: lat, lon: lon, timeZone: day.timeZone)
        #expect(try #require(solar.sunset) >= day.end)

        for body in [SkyPath.Body.sun, .moon] {
            for event in PlannerRays.events(body, day: day, lat: lat, lon: lon) {
                #expect(event.time >= day.start && event.time < day.end, "\(event.label) \(event.time)")
                // Each ray meets the sky path on the horizon.
                #expect(abs(SkyPath.position(body, at: event.time, lat: lat, lon: lon).point.altitude) < 0.005)
            }
        }
        // The sunset shortly after midnight belongs to the previous solar day.
        let sun = PlannerRays.events(.sun, day: day, lat: lat, lon: lon)
        #expect(sun.map(\.kind) == [.sunrise, .sunset])
        let sunset = try #require(sun.last?.time)
        #expect(sunset.timeIntervalSince(day.start) < 3600)
        #expect(sunset < solar.sunrise ?? .distantFuture)
    }

    /// Fairbanks, 28 July 2026 has two moonrises: each keeps its own ray and row.
    @Test func bothMoonrisesOfADayAreOnTheMap() throws {
        let zone = try #require(TimeZone(identifier: "America/Anchorage"))
        let day = PlannerDay(containing: try Date("2026-07-28T20:00:00Z", strategy: .iso8601), in: zone)
        let events = PlannerRays.events(.moon, day: day, lat: 64.84, lon: -147.72)
        #expect(events.map(\.kind) == [.moonrise, .moonrise, .moonset])
        #expect(Set(events.map(\.id)).count == 3)
    }

    @Test @MainActor func showingAnEventNeverChangesTheDay() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let (lat, lon) = Self.reykjavik
        let june21 = try Date("2027-06-21T12:00:00Z", strategy: .iso8601)

        // Live on June 21, then pinned to June 21 while the clock is weeks earlier.
        let live = PlanningStore(now: try Date("2027-06-21T10:00:00Z", strategy: .iso8601))
        let pinned = PlanningStore(now: try Date("2027-06-01T10:00:00Z", strategy: .iso8601))
        pinned.select(june21, in: zone)
        for shared in [live, pinned] {
            let original = shared.pinnedDay
            var preview = MapPreview()
            for _ in 0..<3 {
                let plan = preview.plan(shared: shared)
                let day = PlannerDay(containing: plan.date(in: zone), in: zone)
                for event in PlannerRays.events(.sun, day: day, lat: lat, lon: lon) {
                    preview.show(event.time, in: zone)
                    let shown = preview.plan(shared: shared)
                    #expect(preview.time(on: PlannerDay(containing: shown.date(in: zone), in: zone), plan: shown) == event.time)
                }
            }
            #expect(preview.day == nil)
            #expect(shared.pinnedDay == original)
            #expect(AstroDateHelper.isSameDay(shared.date(in: zone), june21, in: zone))
        }
    }

    @Test @MainActor func aTimeChosenOnTheLiveDayKeepsItsDayPastMidnight() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        // 23:30 on March 9 in New York, a time chosen for 23:40, then 20 seconds after midnight.
        let evening = try Date("2027-03-10T04:30:00Z", strategy: .iso8601)
        let chosen = try Date("2027-03-10T04:40:00Z", strategy: .iso8601)
        let afterMidnight = try Date("2027-03-10T05:00:20Z", strategy: .iso8601)
        let shared = PlanningStore(now: evening)

        var preview = MapPreview()
        preview.show(chosen, in: zone)
        // A clock tick inside the day changes nothing.
        preview.keepDay(from: evening, to: evening.addingTimeInterval(30), in: zone, shared: shared)
        #expect(preview.day == nil)

        shared.refresh(at: afterMidnight)
        // While following the clock, the planner moves to the new day with it.
        var following = MapPreview()
        following.keepDay(from: evening, to: afterMidnight, in: zone, shared: shared)
        #expect(following.day == nil)

        preview.keepDay(from: evening, to: afterMidnight, in: zone, shared: shared)
        let plan = preview.plan(shared: shared)
        let day = PlannerDay(containing: plan.date(in: zone), in: zone)
        #expect(!plan.isLive)
        #expect(shared.isLive)
        #expect(AstroDateHelper.isSameDay(day.start, evening, in: zone))
        #expect(preview.time(on: day, plan: plan) == chosen)

        // Now follows the clock again, on the new day.
        preview.resume(shared)
        #expect(preview.day == nil)
        #expect(preview.instant == nil)
    }

    @Test func theDaysOwnSunsetIsKeptWhenTwoFallInsideTheLocalDay() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let (lat, lon) = Self.reykjavik
        // JPL Horizons (airless elevation each minute, crossing −0.833°) has these sunsets in June 2027:
        // 15th 23:59:46, 17th 00:00:54 (none on the 16th), then 29th 00:00:28 and 29th 23:59:18.
        // 29 June: the sunset of 28 June comes seconds after midnight, the day's own just before the next.
        let june29 = try reykjavikDay("2027-06-29T12:00:00Z")
        let own = SunCalculator.getSunTimes(date: june29.start, lat: lat, lon: lon, timeZone: zone)
        let times = PlannerRays.sunRiseSet(day: june29, lat: lat, lon: lon)
        let sunset = try #require(times.set)
        #expect(sunset == own.sunset)
        #expect(abs(sunset.timeIntervalSince(try Date("2027-06-29T23:59:18Z", strategy: .iso8601))) < 10)
        #expect(try #require(times.rise) < sunset)

        // 16 June: the day's own sunset comes after midnight and the one before it fell on 15 June.
        let none = PlannerRays.sunRiseSet(day: try reykjavikDay("2027-06-16T12:00:00Z"), lat: lat, lon: lon)
        #expect(none.rise != nil)
        #expect(none.set == nil)
    }

    @Test @MainActor func eventOnAnotherDayUsesAPrivateDay() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let now = try Date("2027-01-02T18:00:00Z", strategy: .iso8601)
        let shared = PlanningStore(now: now)
        let event = try Date("2027-01-22T09:06:13Z", strategy: .iso8601)

        var preview = MapPreview()
        preview.open(event, in: zone, shared: shared)
        let plan = preview.plan(shared: shared)
        let day = PlannerDay(containing: plan.date(in: zone), in: zone)
        #expect(preview.day != nil)
        #expect(preview.time(on: day, plan: plan) == event)
        for shown in PlannerRays.events(.moon, day: day, lat: 37.74, lon: -25.67) {
            preview.show(shown.time, in: zone)
        }
        preview.applyDayChange(to: shared, in: zone)
        #expect(shared.isLive)
        #expect(AstroDateHelper.isSameDay(preview.plan(shared: shared).date(in: zone), event, in: zone))

        // Only an explicit day change reaches the shared plan; Now returns it to the clock.
        preview.day?.store.move(by: 1, in: zone)
        preview.applyDayChange(to: shared, in: zone)
        #expect(preview.day == nil)
        #expect(shared.pinnedDay?.day == 23)
        preview.resume(shared)
        #expect(shared.isLive && preview.instant == nil)

        // An event on the shared day needs no private day.
        var sameDay = MapPreview()
        sameDay.open(now.addingTimeInterval(3600), in: zone, shared: shared)
        #expect(sameDay.day == nil)
        let today = PlannerDay(containing: shared.date(in: zone), in: zone)
        #expect(sameDay.time(on: today, plan: shared) == now.addingTimeInterval(3600))
    }

    @Test func altitudeReadoutMatchesTheClearance() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let day = PlannerDay(containing: try Date("2026-12-20T17:00:00Z", strategy: .iso8601), in: zone)
        let (lat, lon) = (40.7128, -74.006)
        let profile = HorizonProfile.level(latitude: lat, longitude: lon)
        let sunrise = try #require(PlannerRays.events(.sun, day: day, lat: lat, lon: lon).first { $0.kind == .sunrise })
        for minutes in [0.0, 4] {
            let time = sunrise.time.addingTimeInterval(minutes * 60)
            for body in [SkyPath.Body.sun, .moon] {
                let ray = PlannerRays.position(body, at: time, lat: lat, lon: lon)
                // Over level ground the clearance is the upper limb's altitude, which also places the ray.
                let limb = try #require(ray.altitude)
                #expect(abs(PlannerRays.clearance(body, at: time, profile: profile) - limb) < 1e-6)
                // The readout is the centre: a semi-diameter lower, less the extra refraction lower down.
                let centre = try #require(ray.apparentAltitude)
                #expect(limb - centre > 0.2 && limb - centre < 0.28)
            }
            // At sunrise the readout is refracted, about half a degree above the geometric altitude.
            let sun = PlannerRays.position(.sun, at: time, lat: lat, lon: lon)
            let geometric = SunCalculator.getSunPosition(date: time, lat: lat, lon: lon).altitude
            #expect(try #require(sun.apparentAltitude) - geometric > 0.4)
        }
    }

    @Test func rayLengthKeepsItsScaleAcrossSmallChanges() {
        let side = 400.0
        let centre = 16_384 / (0.42 * side)
        for drift in [0.95, 0.98, 1.0, 1.02, 1.05] {
            #expect(SkyPath.radius(metersPerPoint: centre * drift, shortSide: side) == 16_384)
        }
        #expect(SkyPath.radius(metersPerPoint: centre * 2, shortSide: side) == 32_768)
        for metersPerPoint in [0.8, 7.3, 97.5, 1_234.0] {
            let radius = SkyPath.radius(metersPerPoint: metersPerPoint, shortSide: side)
            #expect(abs(log2(radius / (0.42 * side * metersPerPoint))) <= 0.125 + 1e-9)
        }
        #expect(SkyPath.radius(metersPerPoint: 0, shortSide: side) == 5_000)
        #expect(SkyPath.radius(metersPerPoint: .nan, shortSide: side) == 5_000)
    }

    @Test @MainActor func searchErrorsReadAsPlainText() {
        let throttled = PlaceSearchModel.message(for: MKError(.loadingThrottled))
        #expect(throttled.hasPrefix("Too many searches"))
        let offline = PlaceSearchModel.message(for: URLError(.notConnectedToInternet))
        for message in [throttled, offline] {
            #expect(!message.contains("MKErrorDomain") && !message.contains("error"))
        }
    }
}
