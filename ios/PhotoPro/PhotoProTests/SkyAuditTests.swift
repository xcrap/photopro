import Foundation
import Testing
@testable import PhotoPro

struct SkyAuditTests {
    private let iceland = (lat: 64.1466, lon: -21.9426)
    private let azores = (lat: 37.741, lon: -25.67)

    @MainActor
    @Test func sunsetJustAfterMidnightIsSharedByLiveAndPinnedViews() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let now = try Date("2027-06-22T00:01:00Z", strategy: .iso8601)
        let day = PlannerDay(containing: now, in: zone)
        let (lat, lon) = iceland
        let sun = LocalSunDay(day: day, lat: lat, lon: lon)
        let sunset = try #require(PlannerRays.sunRiseSet(day: day, lat: lat, lon: lon).set)
        #expect(abs(sunset.timeIntervalSince(now) - 179) < 5)
        let countdown = Countdown.getNextEvent(now: now, latitude: lat, longitude: lon, timeZone: zone)
        #expect(countdown?.time == sunset)
        let change = try #require(sun.nextChange(after: now))
        #expect(!change.next.rising && change.next.time == sunset)
        #expect(try #require(change.previous) < day.start)
        let rise = try #require(sun.nextChange(after: sunset))
        #expect(rise.next.rising && rise.previous == sunset)
        for live in [true, false] {
            let timeline = LightEvent.schedule(sun, at: now, live: live)
            #expect(timeline.first?.title == "Sunset")
            #expect(timeline.first?.time == sunset)
            #expect(timeline.map(\.time) == timeline.map(\.time).sorted())
            #expect(timeline.allSatisfy { sun.contains($0.time) })
        }
        let length = sunset.timeIntervalSince(day.start) + day.end.timeIntervalSince(rise.next.time)
        #expect(sun.daylight == length)
        #expect(sun.nextChange(after: rise.next.time)?.next.time == sun.solar.sunset)
    }

    @MainActor
    @Test(arguments: [("16", 0), ("21", 1), ("29", 2)])
    func localSunsetCountAndTerrainDelay(_ date: String, _ count: Int) throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let noon = try Date("2027-06-\(date)T12:00:00Z", strategy: .iso8601)
        let day = PlannerDay(containing: noon, in: zone)
        let (lat, lon) = iceland
        let sun = LocalSunDay(day: day, lat: lat, lon: lon)
        let timeline = LightEvent.schedule(sun, at: noon, live: false)
        let sunsets = timeline.filter { $0.title == "Sunset" }.map(\.time)
        #expect(sunsets.count == count)
        #expect(sunsets == sun.occurrences(\.sunset))
        #expect(Set(timeline.map(\.time)).count == timeline.count)

        let level = HorizonProfile.level(latitude: lat, longitude: lon)
        let summary = TerrainLightSummary(profile: level, day: noon, timeZone: zone)
        #expect(summary.sunset == sunsets.last)
        #expect(summary.riseDelayMinutes == 0)
        #expect(summary.setLeadMinutes == (count == 0 ? nil : 0))
    }

    @MainActor
    /// Tromsø, the first and last days of the midnight sun and of the polar night: daylight, the polar
    /// state and the listed times all agree with the Sun's own altitude, sampled every minute.
    @Test(arguments: ["2026-05-17", "2026-05-18", "2026-05-19", "2026-07-25", "2026-07-26", "2026-07-27",
                      "2026-11-25", "2026-11-26", "2026-11-27", "2026-11-28", "2026-01-14", "2026-01-15", "2026-01-16"])
    func daylightAgreesWhereASpellBeginsAndEnds(date: String) throws {
        let (lat, lon) = (69.6492, 18.9553)
        let zone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let day = PlannerDay(containing: try Date(date + "T10:00:00Z", strategy: .iso8601), in: zone)
        let sun = LocalSunDay(day: day, lat: lat, lon: lon)
        var minutes = 0
        var time = day.start.addingTimeInterval(30)
        while time < day.end {
            if TerrainHorizon.apparentPosition(.sun, at: time, latitude: lat, longitude: lon).upperLimb > 0 { minutes += 1 }
            time += 60
        }
        let listed = sun.occurrences(\.sunrise) + sun.occurrences(\.sunset)
        #expect((sun.polarState == .none) == !listed.isEmpty)
        switch sun.polarState {
        case .none:
            let daylight = try #require(sun.daylight)
            #expect(abs(daylight / 60 - Double(minutes)) < 3)
        case .alwaysUp: #expect(minutes == 1440)
        case .alwaysDown: #expect(minutes == 0)
        }
    }

    /// 18 May 2026 at Tromsø: a sunset at 00:29, a sunrise at 00:51, and then the midnight sun.
    @Test func theFirstDayOfTheMidnightSunIsLightAfterItsSunrise() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let day = PlannerDay(containing: try Date("2026-05-18T10:00:00Z", strategy: .iso8601), in: zone)
        let sun = LocalSunDay(day: day, lat: 69.6492, lon: 18.9553)
        let sunset = try #require(sun.occurrences(\.sunset).first), sunrise = try #require(sun.occurrences(\.sunrise).first)
        #expect(sunset < sunrise)
        #expect(sunrise.timeIntervalSince(day.start) < 3600)
        let daylight = try #require(sun.daylight)
        #expect(abs(daylight / 60 - 1418) < 2) // 23 h 38 min
        // Why the rest is missing. The +6° crossings happen and have no reason.
        #expect(sun.absence(\.sunset, name: "sunset") == nil)
        #expect(sun.absence(\.dusk, altitude: -6, name: "dusk") == "The Sun stays above −6° all night")
        #expect(sun.absence(\.goldenHourStart, altitude: 6, name: "golden hour") == nil)

        // The Sun sets at 00:37 on the 26th: on the 25th it does not set, on either screen.
        let last = PlannerDay(containing: try Date("2026-07-25T10:00:00Z", strategy: .iso8601), in: zone)
        let solar = SunCalculator.getSunTimes(date: last.start, lat: 69.6492, lon: 18.9553, timeZone: zone)
        #expect(solar.sunset != nil && solar.polarState == .alwaysUp)
        #expect(LocalSunDay(day: last, lat: 69.6492, lon: 18.9553).absence(\.sunset, name: "sunset") == "Sun stays up all day")
    }

    @Test @MainActor func exactMapMarkersStayVisibleAndFollowTheSignOutsideSolverTolerance() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let date = try Date("2027-06-21T12:00:00Z", strategy: .iso8601)
        let (lat, lon) = azores
        let day = PlannerDay(containing: date, in: zone)
        let ridge = HorizonProfile.ridge(latitude: lat, longitude: lon, angle: 3)
        for body in [SkyPath.Body.sun, .moon] {
            let events = PlannerRays.events(body, day: day, lat: lat, lon: lon)
            #expect(events.count == 2)
            for event in events {
                func ray(_ delta: TimeInterval) -> PlannerEvent {
                    PlannerRays.position(body, at: event.time.addingTimeInterval(delta), lat: lat, lon: lon)
                }
                let rising = event.kind == .sunrise || event.kind == .moonrise
                #expect(ray(-2).isDashed == rising)
                #expect(ray(0).onHorizon && !ray(0).isDashed)
                #expect(ray(2).isDashed != rising)
                let clearance = PlannerRays.clearance(body, at: event.time, profile: ridge)
                #expect(clearance < -3)
                #expect(MapTimeControl.skylineStatus(clearance).contains("below"))
            }
        }
        for value in [-0.049, 0, 0.049] {
            #expect(MapTimeControl.skylineStatus(value) == "At the skyline")
        }
        #expect(MapTimeControl.skylineStatus(0.051).contains("above"))
    }

    @Test func alignmentGradesAndScoresUseUnroundedValues() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let date = try Date("2027-04-20T12:00:00Z", strategy: .iso8601)
        let pairs = ProximityFinder.findProximityEvents(startDate: date, days: 1, lat: 38.72, lon: -9.14, timeZone: zone)
        var pair = try #require(pairs.first { $0.type == .moonriseSunset })
        #expect(abs(pair.azimuthDiff - 5.0291) < 0.001)
        #expect(pair.quality == .good)
        for (angle, minutes, expected) in [(5.0, 10.0, ProximityQuality.excellent), (5.001, 10, .good),
                                            (5, 10.001, .good), (10, 20, .good),
                                            (10.001, 20, .fair), (10, 20.001, .fair)] {
            pair.azimuthDiff = angle
            pair.timeDiffMinutes = minutes
            #expect(pair.quality == expected)
        }

        let local = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let july = try Date("2027-07-18T12:00:00Z", strategy: .iso8601)
        let matches = ProximityFinder.findProximityEvents(startDate: july, days: 1, lat: azores.lat, lon: azores.lon, timeZone: local)
        let event = try #require(matches.first { $0.type == .moonsetSunrise })
        #expect(event.astronomyScore == 69)
        #expect(event.timeDiffMinutes == abs(event.sunTime.timeIntervalSince(event.moonTime)) / 60)
    }

    @Test func moonAgeRollsOverAtTheCalculatedNewMoonAcrossCacheChanges() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let noon = try Date("2027-05-06T12:00:00Z", strategy: .iso8601)
        let start = AstroDateHelper.localMidnight(for: noon, in: zone)
        let instants = MoonEphemeris.findPhaseInstants(start: start, end: noon, target: .new)
        let newMoon = try #require(instants.first)
        let moon = MoonCalculator.getMoonData(date: noon, lat: azores.lat, lon: azores.lon, timeZone: zone)
        let age = try #require(moon.age)
        #expect(abs(age * 1440 - 61) < 2)
        #expect(try #require(MoonEphemeris.ageInDays(at: newMoon.addingTimeInterval(-1))) > 29)
        #expect(MoonEphemeris.ageInDays(at: newMoon) == 0)
        #expect(MoonEphemeris.ageInDays(at: newMoon.addingTimeInterval(1)) == 1.0 / 86400)
        let anotherMonth = try #require(MoonEphemeris.ageInDays(at: noon.addingTimeInterval(97 * 86400)))
        #expect(anotherMonth > 0 && anotherMonth < 30)
        #expect(MoonEphemeris.ageInDays(at: noon) == age)
    }
}
