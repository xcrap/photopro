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

    @Test @MainActor func aTimeKeepsItsInstantWhenTheZoneBecomesKnown() throws {
        let device = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let here = TerrainKey(latitude: 35.68, longitude: 139.69)
        let provisional = MapPlace(key: here, zone: device), known = MapPlace(key: here, zone: tokyo)
        let shared = PlanningStore(now: try Date("2026-12-24T03:00:00Z", strategy: .iso8601))
        func shown(_ preview: MapPreview) -> Date {
            let plan = preview.plan(shared: shared)
            return preview.time(on: PlannerDay(containing: plan.date(in: tokyo), in: tokyo), plan: plan)
        }

        // Sunset in Tokyo, on the shared day in both zones. The second time is on the next day there.
        let sunset = try Date("2026-12-24T07:32:55Z", strategy: .iso8601)
        for (time, isPrivate) in [(sunset, false), (sunset.addingTimeInterval(12 * 3600), true)] {
            var preview = MapPreview()
            preview.open(time, in: device, shared: shared)
            preview.placeChanged(from: provisional, to: known, shared: shared)
            #expect(shown(preview) == time)
            #expect((preview.day != nil) == isPrivate)
        }

        // Chosen before the pin moved here: 07:32:55 stays 07:32:55.
        var moved = MapPreview()
        moved.show(sunset, in: device)
        moved.placeChanged(from: MapPlace(key: TerrainKey(latitude: 38.72, longitude: -9.14), zone: device), to: provisional, shared: shared)
        moved.placeChanged(from: provisional, to: known, shared: shared)
        #expect(shown(moved) == sunset.addingTimeInterval(-9 * 3600))
        #expect(shared.isLive)
    }

    @Test func theViewOfTheMapKnowsWhichPlacesItShows() {
        func view(_ latitude: Double, _ longitude: Double, degrees: Double) -> MKMapRect {
            let center = MKMapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
            let side = MKMapSize.world.width * degrees / 360
            return MKMapRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        }
        func shows(_ view: MKMapRect, _ latitude: Double, _ longitude: Double) -> Bool {
            view.shows(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        }
        let flagstaff = view(35.2, -111.65, degrees: 0.6)
        #expect(shows(flagstaff, 35.2, -111.65) && shows(flagstaff, 35.4, -111.9))
        #expect(!shows(flagstaff, 38.7804, -9.4989) && !shows(flagstaff, 35.2, -111.2))
        // Fiji, on both sides of 180°, from a centre on either side.
        for longitude in [179.95, -179.95] {
            let fiji = view(-17, longitude, degrees: 0.6)
            #expect(shows(fiji, -17, 179.8) && shows(fiji, -17, -179.8))
            #expect(!shows(fiji, -17, 179.5) && !shows(fiji, -17, 0))
        }
        // Iceland zoomed out, from 48.8° to 75.0°: more degrees to the south than to the north.
        let iceland = view(64.9, -19, degrees: 60)
        #expect(shows(iceland, 50, -19) && !shows(iceland, 77, -19))
    }

    @Test func aTouchOnTheTrackIsATapADragOrNothing() {
        func ends(_ start: CGFloat, thumb: CGFloat, _ path: [(CGFloat, CGFloat)]) -> CGFloat? {
            var touch = TrackTouch(at: CGPoint(x: start, y: 30), thumb: thumb)
            var last: CGFloat?
            for (x, y) in path { last = touch.move(to: CGPoint(x: start + x, y: 30 + y)) ?? last }
            return touch.tap ?? last
        }
        // A tap goes to the finger, on and off the thumb, also when it slips a little.
        #expect(ends(50, thumb: 200, []) == 50)
        #expect(ends(210, thumb: 200, [(1, 2), (2, 6)]) == 210)
        // A drag from elsewhere brings the thumb to the finger. From the thumb it starts where the thumb stands.
        #expect(ends(50, thumb: 200, [(5, 0), (60, 3)]) == 110)
        #expect(ends(210, thumb: 200, [(4, 0)]) == 200)
        #expect(ends(210, thumb: 200, [(-4, 0), (-54, 0)]) == 150)
        // Resting or scrolling leaves the time alone, until the finger does move along the track.
        #expect(ends(50, thumb: 200, [(0, -12), (3, -160)]) == nil)
        #expect(ends(50, thumb: 200, [(0, 12), (40, 14)]) == 90)
    }

    @Test func timesOnTheRaysDoNotCoverEachOther() {
        // Far apart, on nearly parallel rays (Oslo in June, Reykjavik in December), and with two moonrises.
        #expect(SkyPath.labelShares(azimuths: [120, 240]) == [0.6, 0.6])
        #expect(SkyPath.labelShares(azimuths: [90, 270]) == [0.6, 0.6])
        for azimuths in [[25.0, 335], [160, 200], [30, 8, 350], [37, 21, 336]] {
            let shares = SkyPath.labelShares(azimuths: azimuths)
            let spots = zip(azimuths, shares).map { (x: $1 * sin($0 * .pi / 180), y: $1 * cos($0 * .pi / 180)) }
            for i in spots.indices {
                #expect(shares[i] >= 0.3 && shares[i] <= 0.9)
                for j in spots.indices where j > i {
                    #expect(abs(spots[i].x - spots[j].x) >= 0.76 || abs(spots[i].y - spots[j].y) >= 0.18, "\(azimuths) \(shares)")
                }
            }
        }
    }

    @Test @MainActor func theSearchKeyWaitsForTheAnswerButNotPastALaterChoice() throws {
        let defaults = try #require(UserDefaults(suiteName: "MapPlannerTests.search"))
        defer { defaults.removePersistentDomain(forName: "MapPlannerTests.search") }
        let location = LocationStore(defaults: defaults, usesGPS: false, reverseGeocode: { _, _ in nil })
        let furnas = SavedLocation(id: "A", name: "Furnas", latitude: 37.77, longitude: -25.31, timeZoneIdentifier: "Atlantic/Azores")
        let answer = [FirstCompletion()]

        let model = PlaceSearchModel()
        model.submit(in: location) { _ in }
        model.receive(answer)
        #expect(model.isSearching)
        model.cancelSelection()

        // Another place chosen before the answer, or the search left.
        for later in [{ location.useSavedLocation(furnas) }, { model.cancelSelection() }] {
            model.receive([])
            model.submit(in: location) { _ in }
            later()
            model.receive(answer)
            #expect(!model.isSearching)
        }

        // An answer without places ends the wait. Pressing Search again asks again.
        model.fail(URLError(.notConnectedToInternet))
        model.receive(answer)
        #expect(!model.isSearching)
        model.fail(URLError(.notConnectedToInternet))
        model.submit(in: location) { _ in }
        #expect(model.feedback == nil)
        model.receive(answer)
        #expect(model.isSearching)
        model.cancelSelection()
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

private final class FirstCompletion: MKLocalSearchCompletion {
    override var title: String { "Ponta Delgada" }
    override var subtitle: String { "Portugal" }
}
