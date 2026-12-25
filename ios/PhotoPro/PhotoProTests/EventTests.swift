import Foundation
import Testing
@testable import PhotoPro

struct EventTests {
    private let newYork = TimeZone(identifier: "America/New_York")!
    private let newYorkLatitude = 40.7128
    private let newYorkLongitude = -74.006

    private func date(_ string: String) throws -> Date {
        try Date(string, strategy: .iso8601)
    }

    // MARK: - Meteor showers

    /// IMO solar longitudes are J2000.0 values. Published IMO peaks: Perseids 2024 Aug 12 13h UT
    /// (λ 140.0°), Geminids 2024 Dec 14 01h UT (λ 262.2°).
    @Test(arguments: [
        (140.0, 2024, "2024-08-12T13:00:00Z"),
        (262.2, 2024, "2024-12-14T01:00:00Z"),
    ])
    func showerPeaksMatchPublishedIMOTimes(longitude: Double, year: Int, published: String) throws {
        let peak = SolarLongitude.findDateForSolarLongitude(longitude, year: year)
        #expect(abs(peak.timeIntervalSince(try date(published))) <= 3600)
        // Converged to seconds: the Sun moves about 0.0007° per minute.
        #expect(abs(SolarLongitude.getSolarLongitudeJ2000(peak) - longitude) < 0.0002)
    }

    @Test func quadrantidsAreFoundAcrossNewYear() throws {
        // IMO 2025: Jan 3, 15h UT (λ 283.15°).
        let shower2025 = try #require(MeteorCalculator.getNextMeteorShower(
            fromDate: try date("2024-12-28T00:00:00Z"), userLatitude: newYorkLatitude, timeZone: newYork
        ))
        #expect(shower2025.name == "Quadrantids")
        #expect(abs(shower2025.peakDate.timeIntervalSince(try date("2025-01-03T15:00:00Z"))) <= 3600)

        // The coming peak is in the night of Jan 3–4 in New York, not in daylight on Jan 3.
        let shower2027 = try #require(MeteorCalculator.getNextMeteorShower(
            fromDate: try date("2026-12-24T00:00:00Z"), userLatitude: newYorkLatitude, timeZone: newYork
        ))
        #expect(shower2027.name == "Quadrantids")
        #expect(abs(shower2027.peakDate.timeIntervalSince(try date("2027-01-04T03:25:00Z"))) <= 3600)
        let sun = SunCalculator.getSunPosition(date: shower2027.peakDate, lat: newYorkLatitude, lon: newYorkLongitude)
        #expect(sun.altitude < -18)
    }

    @Test func everyBundledShowerLongitudeIsInsideTheSearchWindow() {
        // Outside the window the search falls back to an estimate that can be days out.
        let longitudes = MeteorCalculator.bundledSolarLongitudes
        #expect(!longitudes.isEmpty && longitudes.count == MeteorCalculator.bundledShowerCount * 3)
        for year in 2024...2045 {
            for longitude in longitudes {
                let found = SolarLongitude.findDateForSolarLongitude(longitude, year: year)
                var residual = SolarLongitude.getSolarLongitudeJ2000(found) - longitude
                if residual > 180 { residual -= 360 }
                if residual < -180 { residual += 360 }
                #expect(abs(residual) < 0.01, "λ \(longitude)° in \(year) is off by \(residual)°")
            }
        }
    }

    @Test func orionidsStartOnTheirOwnLongitudeIn2027() throws {
        // λ 189° is 5.06 days after the uniform-motion estimate, outside the old ±5-day window.
        let found = SolarLongitude.findDateForSolarLongitude(189, year: 2027)
        #expect(abs(found.timeIntervalSince(try date("2027-10-02T19:33:00Z"))) < 1800)
    }

    @Test func solarLongitudeOfDateIsUnchangedForTheMoon() throws {
        // Meeus, Example 25.a: the Sun's true longitude at 1992 October 13.0 TD is 199.90988°.
        #expect(abs(SolarLongitude.getSolarLongitude(try date("1992-10-13T00:00:00Z")) - 199.90988) < 0.002)
        let instant = try date("2027-01-01T00:00:00Z")
        let difference = SolarLongitude.getSolarLongitude(instant) - SolarLongitude.getSolarLongitudeJ2000(instant)
        #expect(abs(difference - 0.377) < 0.001)
    }

    @Test func listsKeepAShowerForTwelveHoursAfterItsPeakButTheNextShowerSkipsIt() throws {
        let showers = MeteorCalculator.getMeteorShowers(year: 2026, userLatitude: newYorkLatitude, referenceDate: try date("2026-12-01T00:00:00Z"))
        let geminids = try #require(showers.first { $0.name == "Geminids" })

        let afterPeak = geminids.peakDate.addingTimeInterval(6 * 3600)
        let listed = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: afterPeak, months: 12, userLatitude: newYorkLatitude, timeZone: newYork, includingRecentPeaks: true
        )
        #expect(listed.first?.name == "Geminids")
        let next = MeteorCalculator.getNextMeteorShower(fromDate: afterPeak, userLatitude: newYorkLatitude, timeZone: newYork)
        #expect(next?.name == "Ursids")

        let later = geminids.peakDate.addingTimeInterval(MeteorCalculator.listedAfterPeak + 60)
        let laterList = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: later, months: 12, userLatitude: newYorkLatitude, timeZone: newYork, includingRecentPeaks: true
        )
        #expect(laterList.first?.name == "Ursids")
    }

    private func shower(_ name: String, latitude: Double, year: Int = 2027) throws -> MeteorShowerEvent? {
        MeteorCalculator.getMeteorShowers(year: year, userLatitude: latitude, referenceDate: try date("2027-01-01T00:00:00Z"))
            .first { $0.name == name }
    }

    /// Expected altitudes come from sampling the night around the peak with the Sun below −12°.
    @Test(arguments: [
        ("Eta Aquariids", 38.72, 25.5), // culminates at 50° in daylight
        ("Eta Aquariids", 51.5, 11.2),
        ("Eta Aquariids", -33.87, 48.2),
        ("Leonids", -33.87, 23.3),
        ("Geminids", -33.87, 23.1), // culminates in the dark
    ])
    func radiantIsRatedAtItsHighestInTheDark(name: String, latitude: Double, altitude: Double) throws {
        let event = try #require(try shower(name, latitude: latitude))
        #expect(abs(try #require(event.maxRadiantAltitude) - altitude) < 1)
    }

    @Test func aRadiantThatIsUpOnlyInDaylightIsNotListed() throws {
        // Leonids in Ushuaia: 13° in daylight, never up while it is dark.
        #expect(try shower("Leonids", latitude: -54.8) == nil)
    }

    @Test func aShowerWithoutDarknessStaysListedButIsNotOffered() throws {
        let zone = try #require(TimeZone(identifier: "Arctic/Longyearbyen"))
        let now = try date("2027-07-20T10:00:00Z") // midnight sun, no Sun or Moon event for days
        let listed = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: now, months: 12, userLatitude: 78.22, longitude: 15.65, timeZone: zone, includingRecentPeaks: true
        )
        let perseids = try #require(listed.first)
        #expect(perseids.name == "Perseids")
        #expect(perseids.maxRadiantAltitude == nil)
        let tonight = try #require(MeteorCalculator.getNextMeteorShower(
            fromDate: now, userLatitude: 78.22, longitude: 15.65, timeZone: zone, includingRecentPeaks: true
        ))
        let featured = try #require(MeteorCalculator.nextVisibleIndex(in: listed))
        #expect(tonight.name == "Orionids")
        #expect(listed[featured].id == tonight.id)
        #expect(listed.prefix(featured).map(\.name) == ["Perseids"])
        #expect(Countdown.getNextEvent(now: now, latitude: 78.22, longitude: 15.65, timeZone: zone)?.type != .meteorShower)

        // Reykjavik only gets nautical twilight, which is enough for bright Perseids.
        let iceland = try #require(TimeZone(identifier: "Atlantic/Reykjavik"))
        let morning = try date("2027-08-13T07:30:00Z")
        #expect(try shower("Perseids", latitude: 64.15)?.visibilityRating.hasPrefix("Twilight") == true)
        #expect(Countdown.getNextEvent(now: morning, latitude: 64.15, longitude: -21.94, timeZone: iceland)?.label == "Perseids")
    }

    @Test func aBrightLocalNightHasNoMeteorAlertOrCountdown() throws {
        let now = try date("2027-07-20T10:00:00Z")
        let place = AlertPlace(name: "Pin", latitude: 69.22, longitude: 19.29, timeZoneIdentifier: "Europe/Oslo")
        // The peak-based estimate alone predicts darkness, but the actual night never reaches −6°.
        let estimate = try #require(try shower("Perseids", latitude: place.latitude))
        #expect(estimate.maxRadiantAltitude != nil)
        let showers = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: now, months: 12, userLatitude: place.latitude, longitude: place.longitude, timeZone: place.timeZone
        )
        let local = try #require(showers.first { $0.name == "Perseids" })
        #expect(local.maxRadiantAltitude == nil)
        let countdown = Countdown.getNextEvent(now: local.peakDate.addingTimeInterval(-15), latitude: place.latitude,
                                               longitude: place.longitude, timeZone: place.timeZone)
        #expect(countdown?.type != .meteorShower)
        let alerts = AlertPlanner.rareEvents(at: place, format: .twentyFourHour, now: now)
        #expect(!alerts.contains { $0.id.hasPrefix("meteors-Perseids-") })
    }

    @Test func aShortLocalTwilightRestoresTheShowerAndItsAlerts() throws {
        let now = try date("2028-07-20T10:00:00Z")
        let place = AlertPlace(name: "Pin", latitude: 69.35, longitude: 19.29, timeZoneIdentifier: "Europe/Oslo")
        // At peak the estimate is too bright. The nearest local night reaches civil dusk after midnight.
        let estimate = try #require(try shower("Perseids", latitude: place.latitude, year: 2028))
        #expect(estimate.maxRadiantAltitude == nil)
        let local = try #require(MeteorCalculator.getNextMeteorShower(
            fromDate: now, userLatitude: place.latitude, longitude: place.longitude, timeZone: place.timeZone
        ))
        #expect(local.name == "Perseids")
        #expect(local.visibilityRating.hasPrefix("Twilight"))
        let night = MeteorCalculator.nightNearPeak(of: local, longitude: place.longitude)
        let dusk = try #require(SunCalculator.getSunTimes(
            date: night.evening, lat: place.latitude, lon: place.longitude, timeZone: place.timeZone
        ).dusk)
        let dawn = try #require(SunCalculator.getSunTimes(
            date: night.morning, lat: place.latitude, lon: place.longitude, timeZone: place.timeZone
        ).dawn)
        #expect(AstroDateHelper.isSameDay(dusk, night.morning, in: place.timeZone))
        #expect(abs(dawn.timeIntervalSince(dusk) / 60 - 39) < 1)
        let countdown = Countdown.getNextEvent(now: local.peakDate.addingTimeInterval(-15), latitude: place.latitude,
                                               longitude: place.longitude, timeZone: place.timeZone)
        #expect(countdown?.label == "Perseids")
        let alerts = AlertPlanner.rareEvents(at: place, format: .twentyFourHour, now: now)
        let alert = try #require(alerts.first { $0.id == "meteors-Perseids-2028-08-12-hour" })
        #expect(alert.fireDate == dusk.addingTimeInterval(-3600))
    }

    @Test(arguments: [(2027, 63.22, true), (2028, 63.35, false)])
    func theTwilightRatingFollowsLocalNauticalDusk(year: Int, latitude: Double, twilight: Bool) throws {
        let now = try date("\(year)-07-20T10:00:00Z")
        let zone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let showers = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: now, months: 1, userLatitude: latitude, longitude: 19.29, timeZone: zone
        )
        let local = try #require(showers.first { $0.name == "Perseids" })
        let night = MeteorCalculator.nightNearPeak(of: local, longitude: 19.29)
        let sun = SunCalculator.getSunTimes(date: night.evening, lat: latitude, lon: 19.29, timeZone: zone)
        #expect((sun.nauticalDusk == nil) == twilight)
        #expect(local.visibilityRating.hasPrefix("Twilight") == twilight)
    }

    @Test func twilightMeteorAlertsUseTheRealCivilDusk() throws {
        let now = try date("2027-07-20T10:00:00Z")
        let place = AlertPlace(name: "Reykjavik", latitude: 64.15, longitude: -21.94, timeZoneIdentifier: "Atlantic/Reykjavik")
        let alerts = AlertPlanner.rareEvents(at: place, format: .twentyFourHour, now: now)
        let alert = try #require(alerts.first { $0.id == "meteors-Perseids-2027-08-12-hour" })
        let sun = SunCalculator.getSunTimes(date: alert.target.time, lat: place.latitude, lon: place.longitude, timeZone: place.timeZone)
        #expect(sun.nauticalDusk == nil)
        #expect(sun.dusk == alert.fireDate.addingTimeInterval(3600))
        #expect(alert.body.hasPrefix("It gets dark at 23:02"))
    }

    @Test func aMeteorShowerInContinuousDarknessAnnouncesItsPeakInsteadOfDusk() throws {
        let now = try date("2027-01-01T12:00:00Z")
        let place = AlertPlace(name: "Alert", latitude: 82.5, longitude: -62.33, timeZoneIdentifier: "America/Iqaluit")
        let shower = try #require(MeteorCalculator.getNextMeteorShower(
            fromDate: now, userLatitude: place.latitude, longitude: place.longitude, timeZone: place.timeZone
        ))
        #expect(shower.name == "Quadrantids")
        let alerts = AlertPlanner.rareEvents(at: place, format: .twentyFourHour, now: now)
            .filter { $0.id.hasPrefix("meteors-Quadrantids-") }
        #expect(alerts.map(\.title) == ["Quadrantids peak tomorrow", "Quadrantids peak in 1 hour"])
        #expect(alerts.allSatisfy { $0.body.hasPrefix("The shower peaks at ") && $0.target.page == .night })
        #expect(alerts.first?.fireDate == (try date("2027-01-02T15:00:00Z")))
        #expect(alerts.last?.fireDate == shower.peakDate.addingTimeInterval(-3600))
    }

    @Test func showersAreDatedByTheNightNearestTheirPeak() throws {
        func label(_ name: String, _ latitude: Double, _ longitude: Double, _ zone: String) throws -> String {
            MeteorCalculator.nightLabel(for: try #require(try shower(name, latitude: latitude)), longitude: longitude,
                                        timeZone: try #require(TimeZone(identifier: zone)))
        }
        // The peak is at 04:09 on Aug 13 in New York and at 17:09 in Tokyo.
        #expect(try label("Perseids", newYorkLatitude, newYorkLongitude, "America/New_York") == "Aug 12–13")
        #expect(try label("Perseids", 35.68, 139.7, "Asia/Tokyo") == "Aug 13–14")
        // Solar midnight is near 03:00 on the clock in Kashgar.
        #expect(try label("Southern Delta Aquariids", 39.47, 75.99, "Asia/Shanghai") == "Jul 31 – Aug 1")
        #expect(try label("Perseids", 69.65, 18.96, "Europe/Oslo") == "Aug 13")
    }

    // MARK: - Eclipses

    private func eclipse(_ instant: String, _ category: EclipseCategory) throws -> EclipseEvent {
        let all = category == .solar ? EclipseCalculator.loadSolarEclipses() : EclipseCalculator.loadLunarEclipses()
        let target = try date(instant)
        return try #require(all.first { $0.date == target })
    }

    @Test func aLunarEclipseStaysListedUntilItEnds() throws {
        // Berlin: greatest eclipse at 17:52 CET; the eclipse lasts 5h 36m.
        let lunar = try eclipse("2028-12-31T16:52:00Z", .lunar)
        func listed(at now: Date) -> Bool {
            !EclipseCalculator.upcoming([lunar], yearsRange: 1, now: now, lat: 52.52, lon: 13.405, visibleOnly: false).isEmpty
        }
        #expect(listed(at: lunar.date.addingTimeInterval(60)))
        #expect(listed(at: lunar.date.addingTimeInterval(2 * 3600 + 47 * 60)))
        #expect(!listed(at: lunar.date.addingTimeInterval(2 * 3600 + 49 * 60)))
    }

    private func lunar(_ instant: String, _ latitude: Double, _ longitude: Double) throws -> LunarEclipse? {
        try eclipse(instant, .lunar).lunarCircumstances(latitude: latitude, longitude: longitude)
    }

    @Test func aPartialEclipseThatEndsBeforeMoonriseIsNotVisibleHere() throws {
        // Lisbon, 6 Jul 2028: the partial phase ends at 20:31, the Moon rises at 21:06.
        let event = try eclipse("2028-07-06T18:20:00Z", .lunar)
        func listed(visibleOnly: Bool) -> [EclipseCalculator.Observation] {
            EclipseCalculator.upcoming([event], yearsRange: 1, now: event.date.addingTimeInterval(-86_400),
                                       lat: 38.72, lon: -9.14, visibleOnly: visibleOnly)
        }
        #expect(listed(visibleOnly: true).isEmpty)
        let worldwide = try #require(listed(visibleOnly: false).first)
        #expect(worldwide.lunar == nil && worldwide.visibility == 0)
        #expect(worldwide.instant == event.date)
        #expect(try lunar("2028-07-06T18:20:00Z", -33.9, 18.4)?.visibility == 100)
    }

    @Test func theBestMomentIsMoonriseWhenGreatestEclipseComesFirst() throws {
        // Lisbon, 31 Dec 2028: greatest eclipse at 16:52, moonrise during the last minutes of totality.
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let event = try eclipse("2028-12-31T16:52:00Z", .lunar)
        let card = try #require(EclipseCalculator.upcoming(
            [event], yearsRange: 1, now: event.date, lat: 38.72, lon: -9.14, visibleOnly: true
        ).first)
        let local = try #require(card.lunar)
        let moonrise = try #require(MoonCalculator.getMoonRiseSet(date: event.date, lat: 38.72, lon: -9.14, timeZone: zone).rise)
        #expect(local.type == .total)
        #expect(card.instant == local.peak && local.peak == local.start)
        #expect(abs(local.peak.timeIntervalSince(moonrise)) < 30)
        #expect(abs(local.end.timeIntervalSince(try date("2028-12-31T18:36:24Z"))) < 60)
        #expect(abs(local.visibility - 36) < 1)
    }

    @Test func aTotalEclipseIsPartialWhereTotalityIsBelowTheHorizon() throws {
        // Ponta Delgada sees the last three minutes of the partial phase, Denver and Tokyo about 50.
        #expect(try lunar("2028-12-31T16:52:00Z", 37.74, -25.67)?.type == .partial)
        #expect(try lunar("2029-12-20T22:42:00Z", 39.74, -105)?.type == .partial)
        let tokyo = try #require(try lunar("2029-12-20T22:42:00Z", 35.68, 139.7))
        #expect(tokyo.type == .partial)
        #expect(tokyo.peak == tokyo.end) // moonset
        #expect(try lunar("2029-12-20T22:42:00Z", 38.72, -9.14)?.type == .total)
    }

    @Test func lunarPhasesMatchTheirTypeAndNestInsideTheEclipse() throws {
        for event in EclipseCalculator.loadLunarEclipses() {
            #expect((event.partialPhase != nil) == (event.type != .penumbral))
            #expect((event.totalPhase != nil) == (event.type == .total))
            let half = EclipseCalculator.listedUntil(event).timeIntervalSince(event.date)
            if let partial = event.partialPhase {
                #expect(partial.duration / 2 < half)
                if let total = event.totalPhase { #expect(total.duration < partial.duration) }
            }
        }
        // NASA: total phase 71.3 minutes, partial phase 208.8 minutes.
        let event = try eclipse("2028-12-31T16:52:00Z", .lunar)
        #expect(abs(try #require(event.totalPhase).start.timeIntervalSince(try date("2028-12-31T16:16:21Z"))) < 2)
        #expect(abs(try #require(event.partialPhase).start.timeIntervalSince(try date("2028-12-31T15:07:36Z"))) < 2)
    }

    @Test func anUnknownEclipseTypeIsRejected() {
        let json = #"{"date": "2028-12-31T16:52:00Z", "type": "selenelion", "category": "lunar", "partialMinutes": 208.8}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(EclipseEvent.self, from: Data(json.utf8)) }
    }

    @Test func aSolarEclipseStaysListedForThreeHoursAfterGreatestEclipse() throws {
        // Totality lasts 6m 23s on the centre line, but local maxima are hours apart.
        let solar = try eclipse("2027-08-02T10:07:00Z", .solar)
        func listed(at now: Date) -> Bool {
            !EclipseCalculator.upcoming([solar], yearsRange: 1, now: now, lat: 52.52, lon: 13.405, visibleOnly: false).isEmpty
        }
        #expect(listed(at: solar.date.addingTimeInterval(2 * 3600)))
        #expect(!listed(at: solar.date.addingTimeInterval(3 * 3600 + 60)))
    }

    @Test func centralSolarEclipsesArePartialOutsideTheirPath() throws {
        let annular = try eclipse("2028-01-26T15:08:00Z", .solar)
        let elements = try #require(annular.elements)
        #expect(elements.circumstances(on: annular.date, latitude: 37.389, longitude: -5.984)?.type == .annular)
        #expect(elements.circumstances(on: annular.date, latitude: 40.417, longitude: -3.704)?.type == .partial)

        let total = try eclipse("2027-08-02T10:07:00Z", .solar)
        let august = try #require(total.elements)
        #expect(august.circumstances(on: total.date, latitude: 36.14, longitude: -5.35)?.type == .total)
        let berlin = try #require(august.circumstances(on: total.date, latitude: 52.52, longitude: 13.405))
        #expect(berlin.type == .partial)
        #expect(abs(berlin.coverage - 34) < 1)
        #expect(august.circumstances(on: total.date, latitude: newYorkLatitude, longitude: newYorkLongitude) == nil)
    }

    // Local reference times from timeanddate.com/eclipse/in/portugal for each city.
    @Test func lisbonAndFunchalStraddleTheAnnularPath() throws {
        let event = try eclipse("2028-01-26T15:08:00Z", .solar)
        let elements = try #require(event.elements)
        let lisbon = try #require(elements.circumstances(on: event.date, latitude: 38.722, longitude: -9.139))
        let funchal = try #require(elements.circumstances(on: event.date, latitude: 32.65, longitude: -16.91))
        #expect(lisbon.type == .partial)
        #expect(funchal.type == .annular)
        #expect(abs(lisbon.peak.timeIntervalSince(try date("2028-01-26T16:54:00Z"))) < 60)
        #expect(abs(lisbon.end.timeIntervalSince(try date("2028-01-26T17:50:00Z"))) < 90)
        #expect(abs(funchal.peak.timeIntervalSince(try date("2028-01-26T16:50:00Z"))) < 60)
        #expect(abs(funchal.end.timeIntervalSince(try date("2028-01-26T18:08:00Z"))) < 90)
    }

    @Test func localListUsesVisiblePeakAndKeepsTheLastSecondsInMadeira() throws {
        let event = try eclipse("2028-01-26T15:08:00Z", .solar)
        func listed(_ now: Date) -> [EclipseCalculator.Observation] {
            EclipseCalculator.upcoming([event], yearsRange: 1, now: now, lat: 32.65, lon: -16.91, visibleOnly: true)
        }
        let card = try #require(listed(event.date.addingTimeInterval(3 * 3600 + 1)).first)
        let local = try #require(card.local)
        #expect(card.instant == local.peak)
        #expect(card.instant != event.date)
        #expect(listed(local.end.addingTimeInterval(1)).isEmpty)
    }

    @Test func pontaDelgadaHasFinishedBeforeGlobalMaximum() throws {
        let event = try eclipse("2027-08-02T10:07:00Z", .solar)
        let local = try #require(event.elements?.circumstances(on: event.date, latitude: 37.741, longitude: -25.675))
        #expect(local.type == .partial)
        #expect(abs(local.start.timeIntervalSince(try date("2027-08-02T07:36:00Z"))) < 60)
        #expect(abs(local.peak.timeIntervalSince(try date("2027-08-02T08:33:00Z"))) < 60)
        #expect(abs(local.end.timeIntervalSince(try date("2027-08-02T09:35:00Z"))) < 60)
        #expect(local.end < event.date)
        #expect(abs(local.coverage - 87) < 1)
        let prior = try eclipse("2026-08-12T17:46:00Z", .solar)
        let previous = try #require(prior.elements?.circumstances(on: prior.date, latitude: 37.741, longitude: -25.675))
        #expect(previous.coverage.rounded() == 77)
    }

    @Test func solarCatalogueContainsCompletePolynomialsAndValidLocalIntervals() throws {
        for event in EclipseCalculator.loadSolarEclipses() {
            let e = try #require(event.elements)
            let sizes = [e.x, e.y, e.d, e.l1, e.l2, e.mu].map(\.count)
            #expect(sizes == [4, 4, 3, 3, 3, 2])
            var seen = false
            for lat in stride(from: -80.0, through: 80.0, by: 20) {
                for lon in stride(from: -180.0, to: 180.0, by: 30) {
                    guard let local = e.circumstances(on: event.date, latitude: lat, longitude: lon) else { continue }
                    seen = true
                    #expect(local.start <= local.peak && local.peak <= local.end)
                    #expect(local.coverage > 0 && local.coverage <= 100)
                    // A hybrid eclipse is total or annular at any one place.
                    #expect(local.type == .partial || local.type == event.type || event.type == .hybrid)
                    #expect(local.type != .hybrid)
                }
            }
            #expect(seen)
        }
    }

    @Test func shallowPenumbralEclipsesAreFlaggedAsInvisible() throws {
        #expect(EclipseCalculator.isTooFaintToSee(try eclipse("2027-07-18T16:03:00Z", .lunar)))
        #expect(!EclipseCalculator.isTooFaintToSee(try eclipse("2027-02-20T23:13:00Z", .lunar)))
        #expect(!EclipseCalculator.isTooFaintToSee(try eclipse("2028-12-31T16:52:00Z", .lunar)))
    }

    @Test func emptyStatesNameTheLastCoveredDate() throws {
        let lastSolar = try #require(EclipseCalculator.lastCoveredDate(for: .solar))
        #expect(lastSolar == (try date("2031-11-14T21:06:00Z")))
        let now = try date("2026-12-20T12:00:00Z")
        #expect(EclipseCalculator.dataEnd(for: .solar, yearsRange: 5, now: now) == lastSolar)
        #expect(EclipseCalculator.dataEnd(for: .solar, yearsRange: 2, now: now) == nil)
        #expect(CometCalculator.lastCoveredDate == (try date("2029-01-20T00:00:00Z")))
    }

    @Test func cometCalendarExtendsBeyondEnckeAndExpiresAtWindowEnd() throws {
        let start = try date("2027-02-02T00:00:00Z")
        let remaining = CometCalculator.getComets(userLatitude: 37.74, now: start)
        #expect(remaining.map(\.designation) == ["45P", "255P", "104P", "96P", "22P", "19P", "C2026C1-north"])
        for event in remaining {
            let atPeak = CometCalculator.getComets(userLatitude: 37.74, now: event.peakDate)
            #expect(atPeak.contains { $0.id == event.id && $0.isActive })
        }
        let end = try #require(CometCalculator.lastCoveredDate)
        #expect(CometCalculator.getComets(userLatitude: 37.74, now: end.addingTimeInterval(1)).isEmpty)
    }

    @Test func eachHemisphereGetsItsOwnCometWindow() throws {
        func comets(_ latitude: Double, _ now: String) throws -> [CometEvent] {
            CometCalculator.getComets(userLatitude: latitude, now: try date(now))
        }
        // Encke: evenings in January from Lisbon, mornings after perihelion from Sydney.
        #expect(try comets(38.72, "2027-01-20T00:00:00Z").first?.designation == "2P")
        #expect(try comets(38.72, "2027-02-20T00:00:00Z").first?.designation == "45P")
        let sydney = try comets(-33.87, "2026-12-21T00:00:00Z")
        #expect(sydney.first?.designation == "2P-south")
        #expect(sydney.contains { $0.designation == "C2026C1" })
        #expect(!sydney.contains { ["2P", "255P", "96P", "C2026C1-north"].contains($0.designation) })
        // On the equator both windows are listed, so the ids must differ.
        let equator = try comets(0, "2026-12-21T00:00:00Z")
        #expect(equator.filter { $0.name == "Comet Encke (2P)" }.count == 2)
        #expect(Set(equator.map(\.id)).count == equator.count)
    }

    @Test func cometsAreHiddenWhereTheirPeakNightStaysBright() throws {
        // 96P peaks on 1 June 2028: no darkness in Reykjavik, a dark night in London.
        let now = try date("2028-06-01T00:00:00Z")
        #expect(CometCalculator.getComets(userLatitude: 51.5, now: now).first?.designation == "96P")
        #expect(!CometCalculator.getComets(userLatitude: 64.15, now: now).contains { $0.designation == "96P" })
    }

    @Test func magnitudeLabelsMatchWhatEachInstrumentShows() {
        #expect(CometCalculator.getMagnitudeRating(5) == "Naked eye in a dark sky")
        #expect(CometCalculator.getMagnitudeRating(6) == "Visible with binoculars")
        #expect(CometCalculator.getMagnitudeRating(9.8) == "Requires telescope")
    }

    // MARK: - Bundled data

    private func rawCount(_ resource: String) throws -> Int {
        let url = try #require(Bundle.main.url(forResource: resource, withExtension: "json"))
        let array = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [Any])
        return array.count
    }

    @Test func everyBundledElementDecodes() throws {
        #expect(EclipseCalculator.loadSolarEclipses().count == (try rawCount("solar-eclipses")))
        #expect(EclipseCalculator.loadLunarEclipses().count == (try rawCount("lunar-eclipses")))
        #expect(MeteorCalculator.bundledShowerCount == (try rawCount("meteor-showers")))
        #expect(CometCalculator.bundledCometCount == (try rawCount("comets")))
        #expect(EclipseCalculator.loadSolarEclipses().count == 18)
        #expect(EclipseCalculator.loadLunarEclipses().count == 19)
        #expect(MeteorCalculator.bundledShowerCount == 9)
        #expect(CometCalculator.bundledCometCount == 10)
    }

    // MARK: - Weather

    private func hour(at time: Date, cloud: Int = 0, high: Int = 0, wind: Double = 0) -> HourlyWeather {
        HourlyWeather(time: time, windSpeed: wind, cloudCover: cloud, cloudCoverLow: 0,
                      cloudCoverMid: 0, cloudCoverHigh: high, humidity: 60)
    }

    @Test func clearSkyProfileRewardsNoCloudAndIgnoresTheMoon() throws {
        // At a full moon the night profile would lose its moon points.
        let fullMoon = try #require(FullMoonFinder.findFullMoons(
            startDate: try date("2027-01-01T00:00:00Z"), months: 1, timeZone: newYork
        ).first).date
        let clear = WeatherScoring.scoreWeatherConditions(profile: .clearSky, weather: hour(at: fullMoon))
        #expect(clear.score == 100)
        #expect(clear.rating == "Excellent")
        #expect(clear.moonScore == 0)
        #expect(!clear.breakdown.contains { $0.label == "Moon darkness" })

        let cirrus = hour(at: fullMoon, cloud: 55, high: 55)
        let scored = WeatherScoring.scoreWeatherConditions(profile: .clearSky, weather: cirrus)
        #expect(scored.score == 62)
        #expect(scored.summary == "Clouds may hide the view")
        // The sunset profile gives the same sky top marks.
        #expect(WeatherScoring.scoreWeatherConditions(profile: .sunset, weather: cirrus).score == 100)
    }

    @Test func aDaytimeCometPeakUsesTheNearestDarkForecastHour() throws {
        let comet = try #require(CometCalculator.getComets(userLatitude: newYorkLatitude, now: try date("2027-01-20T00:00:00Z")).first)
        #expect(comet.peakDate == (try date("2027-01-27T18:00:00Z"))) // 13:00 in New York
        let evening = comet.peakDate.addingTimeInterval(5 * 3600)
        let data = try JSONSerialization.data(withJSONObject: [
            "timezone": "America/New_York",
            "hourly": [
                "time": [comet.peakDate, evening].map(\.timeIntervalSince1970),
                "wind_speed_10m": [0, 3],
                "cloud_cover": [0, 0],
                "cloud_cover_low": [0, 0],
                "cloud_cover_mid": [0, 0],
                "cloud_cover_high": [0, 0],
                "relative_humidity_2m": [60, 60],
            ],
        ])
        let forecast = try WeatherService.decodeForecast(data, latitude: newYorkLatitude, longitude: newYorkLongitude)
        let now = try date("2027-01-27T12:00:00Z")
        #expect(WeatherScoring.nightNearPeak(forecast: forecast, comet: comet, now: now, zone: newYork)?.time == evening)
        let afterDark = evening.addingTimeInterval(3600)
        #expect(WeatherScoring.nightNearPeak(forecast: forecast, comet: comet, now: afterDark, zone: newYork) == nil)
    }
}
