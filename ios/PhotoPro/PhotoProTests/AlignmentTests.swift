import Foundation
import Testing
@testable import PhotoPro

struct AlignmentTests {
    /// Moonrise and moonset may move by minutes with the Moon model; Sun times may not.
    private let moonTolerance: TimeInterval = 20 * 60
    /// Sunsets are from JPL Horizons: the Sun's airless elevation at each minute from the site at sea
    /// level, crossing −0.833° by linear interpolation. The model is within 3 seconds of them.
    private let sunTolerance: TimeInterval = 20
    private let fairbanks = (lat: 64.84, lon: -147.72)

    /// Fairbanks, 17 July 2027: sunset at 23:52 AKDT and the full moon rises just after midnight.
    private let fairbanksSunset = ISO8601DateFormatter().date(from: "2027-07-18T07:52:21Z")

    private func fairbanksPair(in events: [ProximityEvent]) -> [ProximityEvent] {
        events.filter {
            $0.type == .moonriseSunset && $0.sunTime.timeIntervalSince(fairbanksSunset ?? .distantPast).magnitude < sunTolerance
        }
    }

    @Test func pairsAMoonriseWithTheSunsetOfThePreviousSolarDay() throws {
        // Nuuk, 19 July 2027: the sunset at 00:15 belongs to the solar day of 18 July.
        let zone = try #require(TimeZone(identifier: "America/Nuuk"))
        let day = try Date("2027-07-19T14:00:00Z", strategy: .iso8601)
        let sunset = try Date("2027-07-19T01:15:32Z", strategy: .iso8601)
        let moonrise = try Date("2027-07-19T01:21:15Z", strategy: .iso8601)
        let events = ProximityFinder.findProximityEvents(startDate: day, days: 1, lat: 64.18, lon: -51.69, timeZone: zone)
        let event = try #require(events.first { $0.type == .moonriseSunset })
        #expect(abs(event.sunTime.timeIntervalSince(sunset)) < sunTolerance)
        #expect(abs(event.moonTime.timeIntervalSince(moonrise)) <= moonTolerance)
        #expect(event.date == AstroDateHelper.localMidnight(for: day, in: zone))
        #expect(event.moonIllumination >= 90)
    }

    @Test func aPairAcrossMidnightBelongsOnlyToTheDayOfItsEarlierEvent() throws {
        let zone = try #require(TimeZone(identifier: "America/Anchorage"))
        let first = try Date("2027-07-17T20:00:00Z", strategy: .iso8601)
        let second = AstroDateHelper.addDays(1, to: first, in: zone)
        let moonrise = try Date("2027-07-18T08:08:33Z", strategy: .iso8601)
        let both = ProximityFinder.findProximityEvents(startDate: first, days: 2, lat: fairbanks.lat, lon: fairbanks.lon, timeZone: zone)
        let earlier = ProximityFinder.findProximityEvents(startDate: first, days: 1, lat: fairbanks.lat, lon: fairbanks.lon, timeZone: zone)
        let later = ProximityFinder.findProximityEvents(startDate: second, days: 1, lat: fairbanks.lat, lon: fairbanks.lon, timeZone: zone)

        let event = try #require(fairbanksPair(in: both).first)
        #expect(fairbanksPair(in: both).count == 1)
        #expect(abs(event.moonTime.timeIntervalSince(moonrise)) <= moonTolerance)
        #expect(event.date == AstroDateHelper.localMidnight(for: first, in: zone))
        #expect(Set(both.map(\.id)).count == both.count)
        #expect(both.allSatisfy { $0.date == AstroDateHelper.localMidnight(for: min($0.moonTime, $0.sunTime), in: zone) })
        // Scanned one day at a time, the pair is listed once, on the earlier day.
        #expect(fairbanksPair(in: earlier).count == 1)
        #expect(fairbanksPair(in: later).isEmpty)
        #expect((earlier + later).map(\.id) == both.map(\.id))
    }

    /// Fairbanks, 28 July 2026: the Moon rises at 00:38 and again at 23:41, half an hour after a
    /// sunset it stands opposite to. The second moonrise counts like the first.
    @Test func theSecondMoonriseOfADayCounts() throws {
        let zone = try #require(TimeZone(identifier: "America/Anchorage"))
        let day = try Date("2026-07-28T20:00:00Z", strategy: .iso8601)
        let moonrise = try Date("2026-07-29T07:41:36Z", strategy: .iso8601)
        let events = ProximityFinder.findProximityEvents(startDate: day, days: 1, lat: fairbanks.lat, lon: fairbanks.lon, timeZone: zone)
        let event = try #require(events.first { $0.type == .moonriseSunset })
        #expect(abs(event.moonTime.timeIntervalSince(moonrise)) < 60)
        #expect(event.moonIllumination > 95 && event.azimuthDiff < 5)

        let now = try Date("2026-07-29T07:16:00Z", strategy: .iso8601)
        let next = try #require(Countdown.getNextEvent(now: now, latitude: fairbanks.lat, longitude: fairbanks.lon, timeZone: zone))
        #expect(next.type == .moonrise)
        #expect(abs(next.time.timeIntervalSince(moonrise)) < 60)
    }

    @MainActor
    @Test func liveModeKeepsAnAlignmentUntilFifteenMinutesAfterItEnds() async throws {
        let zone = try #require(TimeZone(identifier: "America/Anchorage"))
        // After midnight the live query is for 18 July, while the pair belongs to 17 July.
        let query = OpportunityQuery(day: try Date("2027-07-18T20:00:00Z", strategy: .iso8601), coordinateKey: "fairbanks", zone: zone)
        let store = OpportunityStore()
        await store.load(query, latitude: fairbanks.lat, longitude: fairbanks.lon)
        let all = try #require(store.upcoming(for: query, from: query.start.addingTimeInterval(-86_400), live: true))
        let event = try #require(fairbanksPair(in: all).first)
        let start = min(event.moonTime, event.sunTime)
        let end = max(event.moonTime, event.sunTime)
        func listed(from time: Date, live: Bool) -> Bool {
            store.upcoming(for: query, from: time, live: live)?.contains { $0.id == event.id } == true
        }
        #expect(listed(from: start.addingTimeInterval(60), live: true))
        #expect(listed(from: query.start.addingTimeInterval(60), live: true))
        #expect(listed(from: end.addingTimeInterval(14 * 60), live: true))
        #expect(!listed(from: end.addingTimeInterval(16 * 60), live: true))
        // A pinned day lists the alignments that begin on it.
        #expect(!listed(from: query.start, live: false))
    }

    @MainActor
    @Test func aNewDayShowsTheLastScanUntilItsOwnScanFinishes() async throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let key = "ponta-delgada"
        let noon = try Date("2027-01-21T13:00:00Z", strategy: .iso8601)
        let today = OpportunityQuery(day: noon, coordinateKey: key, zone: zone)
        let tomorrow = OpportunityQuery(day: AstroDateHelper.addDays(1, to: noon, in: zone), coordinateKey: key, zone: zone)
        // The 30-second clock tick keeps the query, so it never starts another scan.
        #expect(OpportunityQuery(day: noon.addingTimeInterval(30), coordinateKey: key, zone: zone) == today)
        #expect(tomorrow != today)

        let store = OpportunityStore()
        #expect(store.upcoming(for: today, from: today.start, live: false) == nil)
        await store.load(today, latitude: 37.741, longitude: -25.67)
        let current = try #require(store.upcoming(for: today, from: today.start, live: false))
        let standIn = try #require(store.upcoming(for: tomorrow, from: tomorrow.start, live: false))
        #expect(!standIn.isEmpty)
        #expect(standIn.map(\.id) == current.filter { min($0.sunTime, $0.moonTime) >= tomorrow.start }.map(\.id))

        // Another place, another time zone or an earlier day has no stand-in.
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(store.upcoming(for: OpportunityQuery(day: tomorrow.start, coordinateKey: "elsewhere", zone: zone),
                               from: tomorrow.start, live: false) == nil)
        #expect(store.upcoming(for: OpportunityQuery(day: tomorrow.start, coordinateKey: key, zone: utc),
                               from: tomorrow.start, live: false) == nil)
        let yesterday = OpportunityQuery(day: AstroDateHelper.addDays(-1, to: noon, in: zone), coordinateKey: key, zone: zone)
        #expect(store.upcoming(for: yesterday, from: yesterday.start, live: false) == nil)

        // A day far ahead waits for its own scan: this one covers little of the year after it.
        let nextWeek = OpportunityQuery(
            day: AstroDateHelper.addDays(OpportunityStore.standInDays, to: noon, in: zone), coordinateKey: key, zone: zone)
        #expect(store.upcoming(for: nextWeek, from: nextWeek.start, live: false) != nil)
        let later = OpportunityQuery(
            day: AstroDateHelper.addDays(OpportunityStore.standInDays + 1, to: noon, in: zone), coordinateKey: key, zone: zone)
        #expect(store.upcoming(for: later, from: later.start, live: false) == nil)

        await store.load(tomorrow, latitude: 37.741, longitude: -25.67)
        let own = try #require(store.upcoming(for: tomorrow, from: tomorrow.start, live: false))
        #expect(own.prefix(standIn.count).map(\.id) == standIn.map(\.id))
    }
}

struct LightWindowTests {
    private let reykjavik = (lat: 64.1466, lon: -21.9426)

    /// Reference instants are from JPL Horizons: the Sun's airless elevation at each minute from
    /// Reykjavik at sea level, crossing the altitude by linear interpolation.
    private func near(_ date: Date?, _ iso: String) -> Bool {
        guard let date, let expected = ISO8601DateFormatter().date(from: iso) else { return false }
        return abs(date.timeIntervalSince(expected)) < 20
    }

    @Test func countdownIncludesYesterdaysSunsetAfterMidnight() throws {
        // Reykjavik, 22 June 2026 at 00:01: the sunset of 21 June is at 00:03:57 (USNO: 00:04).
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let now = try Date("2026-06-22T00:01:00Z", strategy: .iso8601)
        let event = try #require(Countdown.getNextEvent(now: now, latitude: reykjavik.lat, longitude: reykjavik.lon, timeZone: zone))
        #expect(event.type == .sunset)
        #expect(abs(event.secondsUntil - (2 * 60 + 57)) < 20)
    }

    @Test func goldenHourLastsAllDayWhenTheSunStaysBelowSixDegrees() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let sun = SunCalculator.getSunTimes(date: try Date("2026-12-21T12:00:00Z", strategy: .iso8601),
                                            lat: reykjavik.lat, lon: reykjavik.lon, timeZone: zone)
        #expect(sun.goldenHourSpan == .allDay)
        #expect(near(sun.goldenHourMorningStart, "2026-12-21T10:30:09Z"))
        #expect(near(sun.goldenHourEnd, "2026-12-21T16:21:35Z"))
        // The +6° crossings do not happen and are never replaced by other times.
        #expect(sun.goldenHourMorningEnd == nil && sun.goldenHourStart == nil)
        #expect(sun.blueHourSpan == .morningAndEvening)
    }

    @Test func goldenAndBlueHoursRunThroughWhiteNights() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let solstice = SunCalculator.getSunTimes(date: try Date("2026-06-21T12:00:00Z", strategy: .iso8601),
                                                 lat: reykjavik.lat, lon: reykjavik.lon, timeZone: zone)
        #expect(solstice.goldenHourSpan == .throughTheNight)
        #expect(near(solstice.goldenHourStart, "2026-06-21T22:06:50Z"))
        #expect(near(solstice.goldenHourMorningEnd, "2026-06-21T04:52:21Z"))
        #expect(solstice.goldenHourEnd == nil && solstice.goldenHourMorningStart == nil)
        #expect(solstice.blueHourSpan == .none)
        #expect(solstice.blueHourMorningStart == nil && solstice.blueHourEveningEnd == nil)

        let may = SunCalculator.getSunTimes(date: try Date("2026-05-20T12:00:00Z", strategy: .iso8601),
                                            lat: reykjavik.lat, lon: reykjavik.lon, timeZone: zone)
        #expect(may.goldenHourSpan == .morningAndEvening)
        #expect(may.blueHourSpan == .throughTheNight)
        #expect(near(may.blueHourEveningStart, "2026-05-20T23:56:23Z"))
        #expect(may.blueHourEveningEnd == nil && may.blueHourMorningStart == nil)
    }

    @Test func polarSpansAndOrdinaryDays() throws {
        let svalbard = try #require(TimeZone(identifier: "Arctic/Longyearbyen"))
        let january = SunCalculator.getSunTimes(date: try Date("2026-01-30T11:00:00Z", strategy: .iso8601),
                                                lat: 78.22, lon: 15.65, timeZone: svalbard)
        #expect(january.blueHourSpan == .allDay)
        #expect(january.goldenHourSpan == .none)
        #expect(january.polarState == .alwaysDown)

        let utc = try #require(TimeZone(identifier: "UTC"))
        let pole = SunCalculator.getSunTimes(date: try Date("2026-03-12T12:00:00Z", strategy: .iso8601), lat: 89.5, lon: 0, timeZone: utc)
        #expect(pole.goldenHourSpan == .allDayAndNight)
        #expect(pole.blueHourSpan == .none)

        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        let ordinary = SunCalculator.getSunTimes(date: try Date("2026-12-21T17:00:00Z", strategy: .iso8601),
                                                 lat: 40.7128, lon: -74.006, timeZone: newYork)
        #expect(ordinary.goldenHourSpan == .morningAndEvening)
        #expect(ordinary.blueHourSpan == .morningAndEvening)
    }

    /// The day after the March 2026 equinox the Sun's centre is already below the horizon at the
    /// South Pole, but by less than 0.833°: its upper limb still shows all day.
    @Test func polarDayFollowsTheAltitudeOfSunriseAndSunset() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let date = try Date("2026-03-21T12:00:00Z", strategy: .iso8601)
        let sun = SunCalculator.getSunTimes(date: date, lat: -90, lon: 0, timeZone: utc)
        let noon = try #require(sun.noonAltitude)
        #expect(noon < 0 && noon > -0.833)
        #expect(sun.polarState == .alwaysUp)
    }

    /// Tromsø, spring 2026: on the one solar day after which the Sun no longer sinks to −4°, it rises
    /// through −4° and does not come back, so the evening golden hour is open.
    @Test func aSpellOfBrightNightsBeginsWithAnOpenWindow() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Oslo"))
        var single = 0
        var day = try Date("2026-04-01T10:00:00Z", strategy: .iso8601)
        for _ in 0..<60 {
            let sun = SunCalculator.getSunTimes(date: day, lat: 69.6492, lon: 18.9553, timeZone: zone)
            if (sun.goldenHourMorningStart == nil) != (sun.goldenHourEnd == nil) {
                single += 1
                // −4° rises and never sets: the evening golden hour runs through the night.
                #expect(sun.goldenHourSpan == .morningAndEvening)
                #expect(sun.goldenHourMorningStart != nil && sun.goldenHourStart != nil && sun.goldenHourEnd == nil)
            }
            day = AstroDateHelper.addDays(1, to: day, in: zone)
        }
        #expect(single == 1)
    }
}
