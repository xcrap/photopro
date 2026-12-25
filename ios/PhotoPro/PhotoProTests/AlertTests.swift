import Foundation
import SwiftUI
import Testing
@testable import PhotoPro

/// Hourly weather for a place: overcast, apart from the hours given a clear or a colourful sky.
private func makeForecast(
    latitude: Double, longitude: Double, zone: String, from start: Date, hours: Int = 192,
    fetchedAt: Date, sky: (Date) -> Sky
) throws -> WeatherForecast {
    let times = (0..<hours).map { start.addingTimeInterval(Double($0) * 3600) }
    let skies = times.map(sky)
    let data = try JSONSerialization.data(withJSONObject: [
        "timezone": zone,
        "hourly": [
            "time": times.map(\.timeIntervalSince1970),
            "wind_speed_10m": times.map { _ in 2.0 },
            "cloud_cover": skies.map { $0 == .overcast ? 100 : $0 == .colourful ? 45 : 0 },
            "cloud_cover_low": skies.map { $0 == .overcast ? 100 : 0 },
            "cloud_cover_mid": skies.map { $0 == .overcast ? 100 : 0 },
            "cloud_cover_high": skies.map { $0 == .overcast ? 100 : $0 == .colourful ? 50 : 0 },
            "relative_humidity_2m": times.map { _ in 45 }
        ]
    ])
    var forecast = try WeatherService.decodeForecast(data, latitude: latitude, longitude: longitude)
    forecast.fetchedAt = fetchedAt.timeIntervalSince1970
    return forecast
}

private enum Sky { case overcast, clear, colourful }

private let newYork = (name: "New York", latitude: 40.713, longitude: -74.006, zone: "America/New_York")
/// 09:00 in New York on a winter day: the Sun sets at 16:32.
private let morning = ISODate.parse("2026-12-22T14:00:00Z")!
private let midnight = ISODate.parse("2026-12-22T05:00:00Z")!

private func isAfternoon(_ date: Date) -> Bool {
    (15...18).contains(AstroDateHelper.calendar(for: TimeZone(identifier: newYork.zone)!).component(.hour, from: date))
}

private func place(_ sky: (Date) -> Sky, fetchedAt: Date = morning, savedID: String? = nil, name: String = newYork.name) throws -> AlertPlace {
    AlertPlace(
        savedPlaceID: savedID, name: name, latitude: newYork.latitude, longitude: newYork.longitude, timeZoneIdentifier: newYork.zone,
        forecast: try makeForecast(latitude: newYork.latitude, longitude: newYork.longitude, zone: newYork.zone, from: midnight, fetchedAt: fetchedAt, sky: sky)
    )
}

struct GoodLightAlertTests {
    private func plan(
        _ places: [AlertPlace], minimum: Int = 80, sent: Set<String> = [], catchUp: Bool = false, now: Date = morning
    ) -> [PlannedAlert] {
        AlertPlanner.goodLight(places: places, minimumScore: minimum, sentDays: sent, catchUp: catchUp, format: .twentyFourHour, now: now)
    }

    @Test func aGoodSunsetIsAnnouncedThreeHoursBeforeItsGoldenHour() throws {
        let place = try place { isAfternoon($0) ? .colourful : .overcast }
        let alert = try #require(plan([place]).first)
        let golden = try #require(SunCalculator.getSunTimes(
            date: morning, lat: place.latitude, lon: place.longitude, timeZone: place.timeZone).goldenHourStart)
        #expect(alert.id == "goodLight-2026-12-22")
        #expect(alert.fireDate == golden.addingTimeInterval(-3 * 3600))
        #expect(alert.title.hasPrefix("Sunset scores "))
        #expect(alert.body.hasPrefix("Golden hour starts at \(Formatting.formatTime(golden, format: .twentyFourHour, timeZone: place.timeZone)) in New York."))
        #expect(alert.target == place.target(.sun, at: golden))
    }

    @Test func aDullForecastSendsNothing() throws {
        #expect(plan([try place { _ in .overcast }]).isEmpty)
    }

    @Test func theLowestScoreDecides() throws {
        let place = try place { isAfternoon($0) ? .colourful : .overcast }
        let forecast = try #require(place.forecast)
        let day = WeatherScoring.buildDailyPhotoScores(forecast, now: morning, timeZone: place.timeZone).first
        let score = try #require(day?.windows.map(\.score).max())
        #expect(!plan([place], minimum: score).isEmpty)
        #expect(plan([place], minimum: score + 1).isEmpty)
    }

    @Test func anEveningGetsOneAlertForItsBestPlace() throws {
        let clear = try place({ _ in .clear }, savedID: "a", name: "Clear")
        let dull = try place({ isAfternoon($0) ? .colourful : .overcast }, savedID: "b", name: "Dull")
        for places in [[clear, dull], [dull, clear]] {
            let alerts = plan(places, minimum: 50)
            #expect(Set(alerts.map(\.id)).count == alerts.count)
            let scores = try places.map { place in
                let forecast = try #require(place.forecast)
                let day = WeatherScoring.buildDailyPhotoScores(forecast, now: morning, timeZone: place.timeZone).first
                return (place.savedPlaceID, try #require(day).score)
            }
            let best = try #require(scores.max { $0.1 < $1.1 })
            #expect(alerts.first?.target.savedPlaceID == best.0)
        }
    }

    @Test func aNightIsAnnouncedInTheEveningNotAfterBedtime() throws {
        // Clear only from 02:00 to 04:59, so the best hour is deep in the night.
        let zone = TimeZone(identifier: newYork.zone)!
        func isDeepNight(_ date: Date) -> Bool { (2...4).contains(AstroDateHelper.calendar(for: zone).component(.hour, from: date)) }
        // Near new moon. The same sky two weeks earlier is moonlit, which is no good night.
        let now = morning.addingTimeInterval(14 * 86_400)
        var dark = try place { _ in .overcast }
        dark.forecast = try makeForecast(
            latitude: newYork.latitude, longitude: newYork.longitude, zone: newYork.zone, from: midnight.addingTimeInterval(14 * 86_400),
            fetchedAt: now
        ) { isDeepNight($0) ? .clear : .overcast }
        let alert = try #require(plan([dark], now: now).first)
        #expect(alert.title.hasPrefix("Night sky scores "))
        #expect(alert.body.contains("Best from 02:00"))
        #expect(alert.fireDate == ISODate.parse("2027-01-06T01:00:00Z")) // 20:00
        #expect(alert.target.time > alert.fireDate.addingTimeInterval(5 * 3600))
        #expect(alert.id == "goodLight-2027-01-05")
        #expect(try plan([place { isDeepNight($0) ? .clear : .overcast }]).isEmpty)
    }

    @Test func aGoodSunriseIsAnnouncedTheEveningBefore() throws {
        let zone = TimeZone(identifier: newYork.zone)!
        func hour(_ date: Date) -> Int { AstroDateHelper.calendar(for: zone).component(.hour, from: date) }
        let spot = try place { (6...9).contains(hour($0)) || isAfternoon($0) ? .colourful : .overcast }
        let alerts = plan([spot])
        let sunrise = try #require(alerts.first { $0.id == "goodLight-sunrise-2026-12-23" })
        let golden = try #require(SunCalculator.getSunTimes(
            date: morning.addingTimeInterval(86_400), lat: spot.latitude, lon: spot.longitude, timeZone: zone).goldenHourMorningStart)
        #expect(sunrise.fireDate == ISODate.parse("2026-12-23T01:00:00Z")) // 20:00 on the 22nd
        #expect(sunrise.title.hasPrefix("Tomorrow's sunrise scores "))
        #expect(sunrise.body.hasPrefix("Golden hour starts at \(Formatting.formatTime(golden, format: .twentyFourHour, timeZone: zone)) in New York."))
        #expect(sunrise.target == spot.target(.sun, at: golden))
        // The sunset of the 22nd keeps its own alert, and each is sent once.
        #expect(alerts.contains { $0.id == "goodLight-2026-12-22" })
        #expect(!plan([spot], sent: ["sunrise-2026-12-23"]).contains { $0.id == sunrise.id })
        #expect(plan([spot], sent: ["2026-12-22"]).contains { $0.id == sunrise.id })

        let without = AlertPlanner.goodLight(places: [spot], minimumScore: 80, sunrises: false, format: .twentyFourHour, now: morning)
        #expect(without.map(\.id) == alerts.map(\.id).filter { !$0.contains("sunrise") })

        // A forecast that turns good in the evening is still announced until 21:00, not in the night.
        let half = sunrise.fireDate.addingTimeInterval(1800)
        let fresh = try place({ (6...9).contains(hour($0)) ? .colourful : .overcast }, fetchedAt: half)
        #expect(plan([fresh], catchUp: true, now: half).first?.fireDate == half)
        #expect(!plan([fresh], catchUp: true, now: half.addingTimeInterval(3600)).contains { $0.id == sunrise.id })
    }

    @Test func aSunWithoutAStartOfItsGoldenHourIsAnnouncedByItsOwnTime() throws {
        func alerts(_ latitude: Double, _ longitude: Double, _ zone: String, _ now: String) throws -> [PlannedAlert] {
            let now = ISODate.parse(now)!
            return plan([AlertPlace(name: "Here", latitude: latitude, longitude: longitude, timeZoneIdentifier: zone, forecast: try makeForecast(
                latitude: latitude, longitude: longitude, zone: zone, from: now.addingTimeInterval(-86_400), fetchedAt: now) { _ in .colourful })], now: now)
        }
        // In December the Sun of Reykjavik stays in the golden hour from morning to evening, and in June
        // all night.
        let winter = try alerts(64.147, -21.94, "Atlantic/Reykjavik", "2026-12-24T09:00:00Z")
        let sunset = try #require(winter.first { $0.id == "goodLight-2026-12-24" })
        #expect(sunset.title.hasPrefix("Sunset scores ") && sunset.body.hasPrefix("Sunset is at 15:31 in Here."))
        #expect(winter.contains { $0.id == "goodLight-sunrise-2026-12-25" && $0.body.hasPrefix("Golden hour starts at 10:31 in Here.") })
        let summer = try alerts(64.147, -21.94, "Atlantic/Reykjavik", "2027-06-20T12:00:00Z")
        #expect(summer.contains { $0.id == "goodLight-sunrise-2027-06-21" && $0.body.hasPrefix("Sunrise is at 02:55 in Here.") })
        // The sunrise of 18 May comes at 23:59 on the 17th in Kirkenes: not tomorrow.
        let kirkenes = try alerts(69.73, 30.05, "Europe/Oslo", "2027-05-17T12:00:00Z")
        let early = try #require(kirkenes.first { $0.id == "goodLight-sunrise-2027-05-18" })
        #expect(early.title.hasPrefix("Sunrise scores ") && early.body.hasPrefix("Sunrise is at 23:59 in Here."))
    }

    @Test func anOldForecastIsNotTrusted() throws {
        let fresh = try place { isAfternoon($0) ? .colourful : .overcast }
        // The alert is due at about 12:50, when a forecast from 12:00 the day before is over a day old.
        let old = try place({ isAfternoon($0) ? .colourful : .overcast }, fetchedAt: morning.addingTimeInterval(-21 * 3600))
        #expect(plan([fresh]).count == 1)
        #expect(plan([old]).isEmpty)
        #expect(plan([AlertPlace(name: "None", latitude: 0, longitude: 0)]).isEmpty)
    }

    @Test func aForecastFromTheFutureIsNotTrustedEvenForALaterAlert() throws {
        let later = morning.addingTimeInterval(3600)
        let future = try place({ isAfternoon($0) ? .colourful : .overcast }, fetchedAt: later)
        #expect(plan([future], now: morning).isEmpty)
        #expect(plan([future], now: later).first?.id == "goodLight-2026-12-22")
    }

    @Test func aSentAlertIsNotRepeated() throws {
        let place = try place { isAfternoon($0) ? .colourful : .overcast }
        #expect(!plan([place], sent: ["2026-12-22"]).contains { $0.id == "goodLight-2026-12-22" })
    }

    @Test func aLateForecastIsAnnouncedOnlyFromTheBackgroundAndInTime() throws {
        let place = try place { isAfternoon($0) ? .colourful : .overcast }
        let due = try #require(plan([place]).first).fireDate
        let late = due.addingTimeInterval(3600)
        #expect(!plan([place], now: late).contains { $0.id == "goodLight-2026-12-22" })
        #expect(plan([place], catchUp: true, now: late).first?.fireDate == late)
        // Less than an hour is left: too late to go.
        #expect(!plan([place], catchUp: true, now: due.addingTimeInterval(2.2 * 3600)).contains { $0.id == "goodLight-2026-12-22" })
    }
}

struct RareEventAlertTests {
    private let azores = AlertPlace(name: "Ponta Delgada", latitude: 37.741, longitude: -25.67, timeZoneIdentifier: "Atlantic/Azores")

    private func plan(_ place: AlertPlace, _ now: String) -> [PlannedAlert] {
        AlertPlanner.rareEvents(at: place, format: .twentyFourHour, now: ISODate.parse(now)!)
    }

    @Test func anEclipseIsAnnouncedTheDayBeforeAndAnHourBefore() throws {
        // 2 August 2027: total in the south of Spain, partial in the Azores.
        // The next one there, in January 2028, comes after it.
        let alerts = plan(azores, "2027-07-01T12:00:00Z").filter { $0.title.contains("Solar eclipse") }.prefix(2)
        #expect(alerts.map(\.title) == ["Solar eclipse tomorrow", "Solar eclipse in 1 hour"])
        let first = try #require(alerts.first), last = try #require(alerts.last)
        #expect(Formatting.formatDateTime(first.fireDate, format: .twentyFourHour, timeZone: azores.timeZone) == "Aug 1, 10:00")
        let start = last.fireDate.addingTimeInterval(3600)
        #expect(last.body.contains("It starts at \(Formatting.formatTime(start, format: .twentyFourHour, timeZone: azores.timeZone)) in Ponta Delgada."))
        #expect(last.body.contains("Use a solar filter."))
        #expect(last.target.page == .sun)
        #expect(last.target.time > start)
    }

    @Test func aPenumbralEclipseIsNotAnnounced() {
        // 20 February 2027, visible in the Azores. The partial one of 12 January 2028 is.
        #expect(!plan(azores, "2027-02-01T12:00:00Z").contains { $0.id.hasPrefix("eclipse-2027-02-20") })
        #expect(plan(azores, "2028-01-01T12:00:00Z").contains { $0.title == "Lunar eclipse in 1 hour" })
    }

    @Test func meteorPeaksNeedADarkSkyAndAGoodRate() {
        let alerts = plan(azores, "2026-12-22T12:00:00Z").filter { $0.target.page == .night }
        let names = Set(alerts.map { $0.title.components(separatedBy: " peak ")[0] })
        #expect(names.isSuperset(of: ["Quadrantids", "Perseids", "Geminids"]))
        #expect(!names.contains("Lyrids"))
        // Tromsø has no dark night in August.
        let tromso = AlertPlace(name: "Tromsø", latitude: 69.65, longitude: 18.96, timeZoneIdentifier: "Europe/Oslo")
        #expect(plan(tromso, "2026-12-22T12:00:00Z").allSatisfy { !$0.title.contains("Eta Aquariids") })
    }

    @Test func aSupermoonIsAnnouncedAtItsMoonrise() throws {
        // The full moon of 24 December 2026, 356,700 km away.
        let alerts = plan(azores, "2026-12-20T12:00:00Z").filter { $0.title.contains("Supermoon") }
        let rise = try #require(alerts.first { $0.title == "Supermoon rises in 1 hour" })
        #expect(rise.target.page == .moon)
        #expect(rise.fireDate == rise.target.time.addingTimeInterval(-3600))
        let crossings = MoonCalculator.getMoonCrossings(date: rise.target.time, lat: azores.latitude, lon: azores.longitude, timeZone: azores.timeZone)
        #expect(crossings.rises.contains(rise.target.time))
        #expect(abs(rise.target.time.timeIntervalSince(ISODate.parse("2026-12-24T01:28:00Z")!)) < 13 * 3600)
    }

    /// The day an alert is sent on.
    private func day(_ alert: PlannedAlert, at place: AlertPlace) -> String {
        Formatting.string(from: alert.fireDate, pattern: "yyyy-MM-dd HH:mm", timeZone: place.timeZone)
    }

    @Test func aNightThatGetsDarkAfterMidnightIsAnnouncedTheDayBeforeItsEvening() throws {
        // The Perseids of 12–13 August 2027: in Anchorage it gets dark at 00:34 on the 13th.
        let anchorage = AlertPlace(name: "Anchorage", latitude: 61.218, longitude: -149.9, timeZoneIdentifier: "America/Anchorage")
        let alerts = plan(anchorage, "2027-08-01T12:00:00Z").filter { $0.id.hasPrefix("meteors-Perseids-2027-08-12") }
        #expect(alerts.map(\.title) == ["Perseids peak tomorrow night", "Perseids peak tonight"])
        #expect(alerts.first.map { day($0, at: anchorage) } == "2027-08-11 10:00")
        #expect(alerts.last.map { day($0, at: anchorage) } == "2027-08-12 23:34")
    }

    @Test func aSupermoonRisesOnTheEveningHomeNames() throws {
        // Full at 07:17 on 22 January 2027 in New York: the night of the 21st.
        let newYork = AlertPlace(name: newYork.name, latitude: newYork.latitude, longitude: newYork.longitude, timeZoneIdentifier: newYork.zone)
        let january = plan(newYork, "2027-01-10T12:00:00Z").filter { $0.id.hasPrefix("supermoon-2027-01-22") }
        #expect(january.map(\.title) == ["Supermoon tomorrow night", "Supermoon rises in 1 hour"])
        #expect(january.first.map { day($0, at: newYork) } == "2027-01-20 10:00")
        #expect(january.last.map { day($0, at: newYork).hasPrefix("2027-01-21") } == true)

        // Far north the Moon of that night can rise after midnight.
        let fairbanks = AlertPlace(name: "Fairbanks", latitude: 64.84, longitude: -147.7, timeZoneIdentifier: "America/Anchorage")
        for place in [newYork, fairbanks, azores] {
            for full in FullMoonFinder.findFullMoons(startDate: ISODate.parse("2027-01-10T12:00:00Z")!, months: 36, timeZone: place.timeZone) where full.isSupermoon {
                let evening = FullMoonNight.evening(of: full.date, in: place.timeZone)
                let now = evening.addingTimeInterval(-5 * 86_400)
                let date = Formatting.string(from: full.date, pattern: "yyyy-MM-dd", timeZone: place.timeZone)
                let alerts = AlertPlanner.rareEvents(at: place, format: .twentyFourHour, now: now).filter { $0.id.hasPrefix("supermoon-\(date)") }
                guard let first = alerts.first, let last = alerts.last else { continue }
                #expect(AstroDateHelper.isSameDay(first.fireDate.addingTimeInterval(86_400), evening, in: place.timeZone))
                #expect(last.target.time >= evening && last.target.time < AstroDateHelper.addDays(1, to: evening, in: place.timeZone))
            }
        }
    }

    @Test @MainActor func anEveningFromAForecastKeepsItsLocalDateWhenOpenedElsewhere() throws {
        let evening = try #require(ISODate.parse("2027-08-13T03:59:00Z"))
        let now = try #require(ISODate.parse("2027-08-13T08:45:00Z"))
        let forecast = try makeForecast(latitude: 61.2, longitude: -149.9, zone: "America/Anchorage", from: evening, fetchedAt: evening) { _ in .overcast }
        let place = AlertPlace(name: "Anchorage", latitude: 61.2, longitude: -149.9, forecast: forecast)
        let target = try #require(AlertRouter.target(in: AlertRouter.userInfo(for: place.target(.night, at: evening))))
        #expect(target.place?.timeZoneIdentifier == nil)
        let plan = PlanningStore(now: now)
        plan.showNight(of: target, in: .gmt, now: now)
        #expect(plan.pinnedDay?.day == 12)
    }

    @Test @MainActor func aTappedMeteorAlertShowsItsShowerFirst() throws {
        let alerts = plan(azores, "2027-07-01T12:00:00Z").filter { $0.id.hasPrefix("meteors-Perseids") }
        #expect(alerts.count == 2)
        for alert in alerts {
            // At once, late in that night, and a day later, with another day pinned before.
            for wait: TimeInterval in [60, 10 * 3600, 30 * 3600] {
                let now = alert.fireDate.addingTimeInterval(wait)
                let plan = PlanningStore(now: now)
                plan.select(ISODate.parse("2027-12-20T12:00:00Z")!, in: azores.timeZone)
                plan.showNight(of: alert.target, in: azores.timeZone, now: now)
                let showers = MeteorCalculator.getUpcomingMeteorShowers(
                    fromDate: plan.eventsStart(in: azores.timeZone), months: 12, userLatitude: azores.latitude,
                    timeZone: azores.timeZone, includingRecentPeaks: true
                )
                #expect(showers.first?.name == "Perseids")
            }
        }
    }

    @Test(arguments: [(37.741, -25.67, "Atlantic/Azores"), (69.65, 18.96, "Europe/Oslo"), (-41.29, 174.78, "Pacific/Auckland"), (90, 0, "UTC")])
    func everyAlertIsAheadUniqueAndWithinTheLimit(latitude: Double, longitude: Double, zone: String) {
        let place = AlertPlace(name: "Here", latitude: latitude, longitude: longitude, timeZoneIdentifier: zone)
        for now in ["2026-12-22T12:00:00Z", "2027-03-28T01:30:00Z", "2027-07-18T12:00:00Z"].map({ ISODate.parse($0)! }) {
            let alerts = AlertPlanner.rareEvents(at: place, format: .twelveHour, now: now)
                + AlertPlanner.goldenHours(at: place, format: .twelveHour, now: now)
            #expect(alerts.allSatisfy { $0.fireDate > now })
            #expect(Set(alerts.map(\.id)).count == alerts.count)
            #expect(alerts.count <= 60)
        }
    }

    @Test func goldenHoursAreAnnouncedHalfAnHourBeforeEachEvening() throws {
        let alerts = AlertPlanner.goldenHours(at: azores, format: .twentyFourHour, now: ISODate.parse("2026-12-22T12:00:00Z")!)
        #expect(alerts.count == AlertPlanner.goldenHourDays)
        let first = try #require(alerts.first)
        #expect(first.id == "goldenHour-2026-12-22")
        #expect(first.fireDate == first.target.time.addingTimeInterval(-30 * 60))
        // The Sun never rises in Tromsø then, so its golden hour has no evening start.
        let tromso = AlertPlace(name: "Tromsø", latitude: 69.65, longitude: 18.96, timeZoneIdentifier: "Europe/Oslo")
        #expect(AlertPlanner.goldenHours(at: tromso, format: .twentyFourHour, now: ISODate.parse("2026-12-10T12:00:00Z")!).count < 30)
    }

    @Test func aGoldenHourOfYesterdayThatStartsAfterMidnightKeepsItsAlert() throws {
        let utqiagvik = AlertPlace(name: "Utqiagvik", latitude: 71.29, longitude: -156.79, timeZoneIdentifier: "America/Anchorage")
        var late = 0
        for offset in 0..<90 {
            let evening = AstroDateHelper.addDays(offset, to: ISODate.parse("2027-05-01T20:00:00Z")!, in: utqiagvik.timeZone)
            let midnight = AstroDateHelper.localMidnight(for: AstroDateHelper.addDays(1, to: evening, in: utqiagvik.timeZone), in: utqiagvik.timeZone)
            let before = AlertPlanner.goldenHours(at: utqiagvik, format: .twentyFourHour, now: evening)
            guard let alert = before.first(where: { $0.fireDate > midnight && $0.fireDate < midnight.addingTimeInterval(4 * 3600) }) else { continue }
            late += 1
            #expect(AlertPlanner.goldenHours(at: utqiagvik, format: .twentyFourHour, now: midnight.addingTimeInterval(1)).contains(alert))
        }
        #expect(late > 0)
    }
}

/// Stands in for iOS: remembers what is waiting to be sent.
@MainActor
private final class FakeCenter: AlertCenter {
    var allowed: Bool?
    var answer = true
    var accepts = true
    var cancelBeforeScheduling = false
    private(set) var waiting: [PlannedAlert] = []
    private(set) var schedules = 0
    var afterNextSchedule: (@MainActor () async -> Void)?

    init(allowed: Bool? = true) { self.allowed = allowed }

    func isAllowed() async -> Bool? { allowed }
    func askPermission() async -> Bool {
        allowed = allowed ?? answer
        return allowed!
    }
    func schedule(_ alerts: [PlannedAlert], preserving events: PendingEvents?) async throws -> Set<String> {
        guard !cancelBeforeScheduling else { throw CancellationError() }
        guard accepts else { return [] }
        waiting = alerts + waiting.filter { events?.keeps($0.id, target: $0.target) == true }
        let taken = Set(waiting.map(\.id))
        schedules += 1
        if let afterNextSchedule {
            self.afterNextSchedule = nil
            await afterNextSchedule()
        }
        return taken
    }
}

private actor Loads {
    private(set) var latitudes: [Double] = []
    private(set) var mostAtOnce = 0
    private var running = 0

    func add(_ latitude: Double) { latitudes.append(latitude) }

    func run(for duration: Duration) async throws {
        running += 1
        mostAtOnce = max(mostAtOnce, running)
        defer { running -= 1 }
        try await Task.sleep(for: duration)
    }
}

@MainActor
struct AlertStoreTests {
    private let here = SavedLocation(id: "current", name: "New York", latitude: 40.713, longitude: -74.006, timeZoneIdentifier: newYork.zone)
    private let beach = SavedLocation(id: "beach", name: "Beach", latitude: 40.58, longitude: -73.82, timeZoneIdentifier: newYork.zone)

    private func withDefaults(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
        let suite = "AlertStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await body(defaults)
    }

    private func store(_ defaults: UserDefaults, _ center: FakeCenter, _ loads: Loads = Loads(), fetchedAt: Date = morning, sky: Sky = .colourful) -> AlertStore {
        AlertStore(defaults: defaults, center: center) { latitude, longitude in
            await loads.add(latitude)
            return try makeForecast(latitude: latitude, longitude: longitude, zone: newYork.zone, from: midnight, fetchedAt: fetchedAt) {
                isAfternoon($0) ? sky : .overcast
            }
        }
    }

    private func context(_ current: SavedLocation?, saved: [SavedLocation] = []) -> AlertStore.Context {
        .init(current: current, saved: saved, timeFormat: .twentyFourHour)
    }

    @Test func aNewForecastSupersedesOnlyProvisionalZonesInWidgetsAndAlerts() async throws {
        try await withDefaults { defaults in
            let location = LocationStore(defaults: defaults, usesGPS: false) { _, _ in nil }
            let settings = SettingsStore(defaults: defaults)
            location.setGpsEnabled(false)
            location.setLocation(lat: 38.88, lon: -7.16, name: "Elvas", timeZoneIdentifier: "Europe/Lisbon")
            location.useManualCoordinates(latitude: 38.88, longitude: -6.97)
            let forecast = try makeForecast(latitude: 38.88, longitude: -6.97, zone: "Europe/Madrid", from: midnight, fetchedAt: morning) { _ in .overcast }
            let widget = WidgetPlace(location: location, settings: settings)
            let decoded = try JSONDecoder().decode(WidgetPlace.self, from: JSONEncoder().encode(widget))
            #expect(location.displayName.contains("°"))
            #expect(decoded.name == "Selected location")
            #expect(LightSnapshot(place: decoded, forecast: nil, at: morning).zone.identifier == "Europe/Lisbon")
            #expect(LightSnapshot(place: decoded, forecast: forecast, at: morning).zone.identifier == "Europe/Madrid")
            var legacy = widget
            legacy.name = location.displayName
            let restored = try JSONDecoder().decode(WidgetPlace.self, from: JSONEncoder().encode(legacy))
            #expect(restored.name == decoded.name)

            let center = FakeCenter()
            let alerts = AlertStore(defaults: defaults, center: center) { _, _ in forecast }
            await alerts.setOn(true)
            alerts.update { $0.goldenHour = true; $0.rareEvents = false }
            await alerts.refresh(.init(location: location, settings: settings), inBackground: true, now: morning)
            let resolved = AlertPlace(name: "Selected location", latitude: 38.88, longitude: -6.97, timeZoneIdentifier: "Europe/Madrid")
            let expected = try #require(AlertPlanner.goldenHours(at: resolved, format: settings.timeFormat, now: morning).first)
            #expect(center.waiting.first?.body == expected.body)
            #expect(center.waiting.allSatisfy { !$0.body.contains("°") })
            let target = try #require(center.waiting.first?.target)
            let destination = try #require(target.destination(saved: [], latitude: 40, longitude: -74, followsGPS: true))
            let reopened = LocationStore(defaults: defaults, usesGPS: false) { _, _ in nil }
            reopened.useSavedLocation(destination)
            #expect(reopened.displayName == location.displayName)

            location.setLocation(lat: 38.88, lon: -6.97, name: "Verified", timeZoneIdentifier: "Europe/Lisbon")
            let verified = WidgetPlace(location: location, settings: settings)
            #expect(LightSnapshot(place: verified, forecast: forecast, at: morning).zone.identifier == "Europe/Lisbon")
            await alerts.refresh(.init(location: location, settings: settings), inBackground: true, now: morning)
            let fixed = AlertPlace(name: "Verified", latitude: 38.88, longitude: -6.97, timeZoneIdentifier: "Europe/Lisbon")
            let pinned = try #require(AlertPlanner.goldenHours(at: fixed, format: settings.timeFormat, now: morning).first)
            #expect(center.waiting.first?.body == pinned.body)
        }
    }

    @Test func aLookupFinishingDuringTheDownloadOverridesTheForecast() async throws {
        try await withDefaults { defaults in
            let location = LocationStore(defaults: defaults, usesGPS: false) { _, _ in nil }
            location.setGpsEnabled(false)
            location.setLocation(lat: 38.88, lon: -7.16, name: "Elvas", timeZoneIdentifier: "Europe/Lisbon")
            location.useMapPoint(latitude: 38.88, longitude: -6.97)
            let settings = SettingsStore(defaults: defaults)
            let input = AlertStore.Context(location: location, settings: settings)
            #expect(input.fallbackTimeZoneIdentifier == "Europe/Lisbon")
            let center = FakeCenter()
            let alerts = AlertStore(defaults: defaults, center: center) { latitude, longitude in
                await location.setLocation(lat: latitude, lon: longitude, name: "Badajoz", timeZoneIdentifier: "Europe/Madrid")
                return try makeForecast(latitude: latitude, longitude: longitude, zone: "Europe/Lisbon", from: midnight, fetchedAt: morning) { _ in .overcast }
            }
            await alerts.setOn(true)
            alerts.update { $0.goldenHour = true; $0.rareEvents = false }
            await alerts.refresh(input, inBackground: true, now: morning, resolvingWith: location)
            let pin = AlertPlace(name: "Badajoz", latitude: 38.88, longitude: -6.97, timeZoneIdentifier: "Europe/Madrid")
            let expected = try #require(AlertPlanner.goldenHours(at: pin, format: settings.timeFormat, now: morning).first)
            #expect(center.waiting.first?.body == expected.body)
        }
    }

    @Test(arguments: [true, false], [true, false])
    func anOfflineRefreshKeepsCalendarAlertsOnlyForTheSamePin(watchesBeach: Bool, background: Bool) async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let alerts = store(defaults, center)
            await alerts.setOn(true)
            alerts.update {
                $0.currentPlace = false
                $0.savedPlaceIDs = watchesBeach ? [beach.id] : []
                $0.goodLight = watchesBeach
                $0.rareEvents = false
                $0.goldenHour = true
            }
            await alerts.refresh(context(here), inBackground: true, now: morning)
            let original = center.waiting
            #expect(original.count == AlertPlanner.goldenHourDays)
            var unknown = here
            unknown.timeZoneIdentifier = nil
            await alerts.refresh(context(unknown, saved: [beach]), inBackground: background, now: morning)
            #expect(center.waiting.contains { $0.target.savedPlaceID == beach.id } == watchesBeach)
            #expect(center.waiting.filter { $0.id.hasPrefix("goldenHour") } == original)
            unknown.latitude += 3
            await alerts.refresh(context(unknown, saved: [beach]), inBackground: background, now: morning)
            #expect(!center.waiting.contains { $0.id.hasPrefix("goldenHour") })
        }
    }

    @Test(arguments: [true, false])
    func aColdBackgroundLaunchRefreshesSavedPlacesDuringTheLookup(resolves: Bool) async throws {
        try await withDefaults { defaults in
            let first = LocationStore(defaults: defaults, usesGPS: false) { _, _ in nil }
            first.addSavedLocation(name: beach.name, latitude: beach.latitude, longitude: beach.longitude, timeZoneIdentifier: beach.timeZoneIdentifier)
            first.useMapPoint(latitude: 37.741, longitude: -25.6756)
            let location = LocationStore(defaults: defaults, usesGPS: false) { _, _ in
                resolves ? .init(timeZoneIdentifier: "Atlantic/Azores", placeName: "Ponta Delgada") : nil
            }
            let settings = SettingsStore(defaults: defaults)
            let input = AlertStore.Context(location: location, settings: settings)
            #expect(input.isResolvingTimeZone)
            let saved = try #require(input.saved.first)
            let center = FakeCenter(), loads = Loads()
            let alerts = store(defaults, center, loads)
            await alerts.setOn(true)
            alerts.update {
                $0.currentPlace = false
                $0.savedPlaceIDs = [saved.id]
                $0.rareEvents = false
                $0.goldenHour = true
            }
            await alerts.refresh(input, inBackground: true, now: morning, resolvingWith: location)
            #expect(await loads.latitudes == [beach.latitude])
            #expect(center.waiting.contains { $0.target.savedPlaceID == saved.id })
            let golden = center.waiting.first { $0.id.hasPrefix("goldenHour") }
            if resolves {
                let pin = AlertPlace(name: "Ponta Delgada", latitude: 37.741, longitude: -25.6756, timeZoneIdentifier: "Atlantic/Azores")
                let expected = try #require(AlertPlanner.goldenHours(at: pin, format: settings.timeFormat, now: morning).first)
                #expect(golden?.body == expected.body)
            } else {
                #expect(golden == nil)
            }
        }
    }

    @Test func aSuspendedSceneDoesNotReplaceTheScheduledBackgroundPlan() async throws {
        try await withDefaults { defaults in
            let location = LocationStore(defaults: defaults, usesGPS: false) { _, _ in nil }
            let settings = SettingsStore(defaults: defaults)
            let weather = WeatherStore(latitude: location.latitude, longitude: location.longitude, timeZone: location.timeZone, defaults: defaults)
            let center = FakeCenter()
            let alerts = store(defaults, center)
            await alerts.setOn(true)
            alerts.update { $0.goodLight = false; $0.goldenHour = true; $0.rareEvents = false }
            @MainActor func root(_ phase: ScenePhase) -> some View {
                Color.clear.modifier(AlertSync(widgetData: nil))
                    .environment(location).environment(settings).environment(weather).environment(alerts)
                    .environment(\.scenePhase, phase)
            }
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            let host = UIHostingController(rootView: root(.active))
            window.rootViewController = host
            window.isHidden = false
            defer { window.isHidden = true }
            for _ in 0..<100 where center.schedules == 0 { try await Task.sleep(for: .milliseconds(50)) }
            try #require(!center.waiting.isEmpty)
            // The final edit must be flushed once, even with no saved places and a failed lookup.
            location.useManualCoordinates(latitude: 37.741, longitude: -25.6756)
            host.rootView = root(.background)
            for _ in 0..<100 where !center.waiting.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
            #expect(center.waiting.isEmpty)
            let flushed = center.schedules
            // A later result must not wake the suspended foreground observer to schedule again.
            location.applyForecastTimeZone("Atlantic/Azores", latitude: location.latitude, longitude: location.longitude)
            try await Task.sleep(for: .milliseconds(300))
            #expect(center.schedules == flushed)
            host.rootView = root(.active)
            for _ in 0..<100 where center.waiting.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
            #expect(center.waiting.first?.target.place?.latitude == location.latitude)
        }
    }

    @Test func nothingHappensUntilTheUserTurnsAlertsOn() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter(allowed: nil), loads = Loads()
            let store = store(defaults, center, loads)
            await store.refresh(context(here), inBackground: true, now: morning)
            #expect(center.waiting.isEmpty)
            #expect(await loads.latitudes.isEmpty)

            await store.setOn(true)
            #expect(store.isActive)
            await store.refresh(context(here), inBackground: true, now: morning)
            #expect(center.waiting.contains { $0.id == "goodLight-2026-12-22" })
            #expect(center.waiting.contains { $0.title.contains("Supermoon") })
            #expect(!center.waiting.contains { $0.id.hasPrefix("goldenHour") })
            // It is kept for the next launch.
            #expect(AlertStore(defaults: defaults, center: center).settings.isOn)
        }
    }

    @Test func decliningLeavesTheSwitchOff() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter(allowed: nil)
            center.answer = false
            let store = store(defaults, center)
            await store.setOn(true)
            #expect(!store.settings.isOn)
            #expect(store.isAllowed == false)
        }
    }

    @Test func turningAlertsOffTakesBackTheWaitingOnes() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let store = store(defaults, center)
            await store.setOn(true)
            await store.refresh(context(here), inBackground: true, now: morning)
            #expect(!center.waiting.isEmpty)
            await store.setOn(false)
            await store.refresh(context(here), now: morning)
            #expect(center.waiting.isEmpty)
            // Never sent, so the evening can still have its alert.
            await store.setOn(true)
            await store.refresh(context(here), inBackground: true, now: morning.addingTimeInterval(5 * 3600))
            #expect(center.waiting.contains { $0.id == "goodLight-2026-12-22" })
        }
    }

    @Test func anUnresolvedPlaceKeepsTheWaitingAlerts() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let store = store(defaults, center)
            await store.setOn(true)
            await store.refresh(context(here), inBackground: true, now: morning)
            let waiting = center.waiting
            #expect(!waiting.isEmpty)
            await store.refresh(context(nil), inBackground: true, now: morning)
            #expect(center.waiting == waiting)
        }
    }

    // At least one of these places differs from the simulator's time zone.
    @Test(arguments: [(40.713, -74.006, "America/New_York"), (37.741, -25.67, "Atlantic/Azores")])
    func theFirstBackgroundForecastSetsTheGoldenHourZone(latitude: Double, longitude: Double, zone: String) async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let alerts = AlertStore(defaults: defaults, center: center) { lat, lon in
                try makeForecast(latitude: lat, longitude: lon, zone: zone, from: midnight, fetchedAt: morning) { _ in .overcast }
            }
            await alerts.setOn(true)
            alerts.update { $0.goldenHour = true; $0.rareEvents = false }
            let pin = SavedLocation(id: "current", name: "Pin", latitude: latitude, longitude: longitude)
            await alerts.refresh(context(pin), inBackground: true, now: morning)
            let resolved = AlertPlace(name: pin.name, latitude: latitude, longitude: longitude, timeZoneIdentifier: zone)
            let expected = try #require(AlertPlanner.goldenHours(at: resolved, format: .twentyFourHour, now: morning).first)
            #expect(center.waiting.first?.body == expected.body)
        }
    }

    @Test func onlyChosenPlacesAreLoadedAndEachOnce() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter(), loads = Loads()
            let store = store(defaults, center, loads)
            await store.setOn(true)
            // The same spot as the current place, and one the user did not choose.
            let twin = SavedLocation(id: "twin", name: "Home", latitude: 40.7131, longitude: -74.0061, timeZoneIdentifier: newYork.zone)
            let other = SavedLocation(id: "other", name: "Other", latitude: 41, longitude: -73, timeZoneIdentifier: newYork.zone)
            store.update { $0.savedPlaceIDs = ["beach", "twin"] }
            let context = context(here, saved: [twin, beach, other])
            await store.refresh(context, inBackground: true, now: morning)
            #expect(await loads.latitudes.sorted() == [40.58, 40.713])
            // Three hours have not passed, so nothing is loaded again.
            await store.refresh(context, inBackground: true, now: morning.addingTimeInterval(3600))
            #expect(await loads.latitudes.count == 2)
        }
    }

    @Test func withTheAppOpenTheCurrentPlaceIsLeftToTheForecastScreen() async throws {
        try await withDefaults { defaults in
            let loads = Loads()
            let store = store(defaults, FakeCenter(), loads)
            await store.setOn(true)
            store.update { $0.savedPlaceIDs = ["beach"] }
            await store.refresh(context(here, saved: [beach]), now: morning)
            #expect(await loads.latitudes == [40.58])
        }
    }

    @Test func aSentAlertStaysTheOnlyOneOfItsEvening() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let first = store(defaults, center)
            await first.setOn(true)
            await first.refresh(context(here), inBackground: true, now: morning)
            let due = try #require(center.waiting.first { $0.id == "goodLight-2026-12-22" }).fireDate
            // Another launch, after iOS sent it.
            let second = store(defaults, center)
            await second.refresh(context(here), inBackground: true, now: due.addingTimeInterval(600))
            #expect(!center.waiting.contains { $0.id == "goodLight-2026-12-22" })
        }
    }

    @Test func switchingPresetsReplansTheSameForecastInTheBackground() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter(), loads = Loads()
            let alerts = store(defaults, center, loads)
            await alerts.setOn(true)
            alerts.update { $0.rareEvents = false }
            var input = context(here)
            await alerts.refresh(input, inBackground: true, now: morning)
            #expect(center.waiting.contains { $0.id == "goodLight-2026-12-22" })
            input.rules.sunset.idealHighCloud = 0
            await alerts.refresh(input, inBackground: true, now: morning)
            #expect(!center.waiting.contains { $0.id == "goodLight-2026-12-22" })
            await alerts.refresh(context(here), inBackground: true, now: morning)
            #expect(center.waiting.contains { $0.id == "goodLight-2026-12-22" })
            #expect(await loads.latitudes.count == 1)
        }
    }

    @Test func aWorseForecastTakesTheAlertBack() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            await store(defaults, center).setOn(true)
            await store(defaults, center).refresh(context(here), inBackground: true, now: morning)
            #expect(center.waiting.contains { $0.id == "goodLight-2026-12-22" })
            let later = ISODate.parse("2026-12-22T17:05:00Z")!
            await store(defaults, center, fetchedAt: later, sky: .overcast).refresh(context(here), inBackground: true, now: later)
            #expect(!center.waiting.contains { $0.id == "goodLight-2026-12-22" })
        }
    }

    @Test func aLateDownloadCannotReplaceANewerForecastOrScheduleFromIt() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let cache = ForecastCache(defaults: defaults)
            let newest = try #require(try place { _ in .overcast }.forecast)
            let alerts = store(defaults, center, fetchedAt: morning.addingTimeInterval(-60))
            await alerts.setOn(true)
            alerts.update { $0.rareEvents = false }
            // While the initial plan is being handed to iOS, the foreground saves a newer forecast.
            center.afterNextSchedule = { cache.save(newest, now: morning) }
            await alerts.refresh(context(here), inBackground: true, now: morning)
            #expect(center.schedules == 2)
            #expect(cache.all()[here.key]?.fetchedAt == newest.fetchedAt)
            #expect(center.waiting.isEmpty)
        }
    }

    /// Loads a good sunset for every place, each time after `duration`, as if just made then.
    private func slowStore(
        _ defaults: UserDefaults, _ center: FakeCenter, _ loads: Loads = Loads(), now: Date, takes duration: Duration, limit: Duration = .seconds(20)
    ) -> AlertStore {
        AlertStore(defaults: defaults, center: center, loadingLimit: limit) { latitude, longitude in
            // Count only this download; the store can exist long before a simulated refresh starts.
            let started = Date()
            await loads.add(latitude)
            try await loads.run(for: duration)
            return try makeForecast(
                latitude: latitude, longitude: longitude, zone: newYork.zone, from: midnight,
                fetchedAt: now.addingTimeInterval(Date().timeIntervalSince(started))
            ) { isAfternoon($0) ? .colourful : .overcast }
        }
    }

    @Test func aForecastLoadedAfterTheTimeOfItsAlertIsAnnouncedAtOnce() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            await store(defaults, center).setOn(true)
            // 14:00: the alert was due at about 12:50 and golden hour starts at 15:50.
            let now = morning.addingTimeInterval(5 * 3600)
            await slowStore(defaults, center, now: now, takes: .milliseconds(200)).refresh(context(here), inBackground: true, now: now)
            let alert = try #require(center.waiting.first { $0.id == "goodLight-2026-12-22" })
            #expect(alert.fireDate > now && alert.fireDate < now.addingTimeInterval(30))
        }
    }

    /// On a slow connection the forecasts can take 20 seconds.
    @Test func whatIsSwitchedOffIsTakenBackBeforeTheForecastsLoad() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter(), loads = Loads()
            let store = slowStore(defaults, center, loads, now: morning, takes: .milliseconds(1500))
            await store.setOn(true)
            store.update { $0.goldenHour = true }
            await store.refresh(context(nil), now: morning)
            await store.refresh(context(here), now: morning)
            #expect(center.waiting.contains { $0.id.hasPrefix("goldenHour") })
            store.update { $0.goldenHour = false }
            let refresh = Task { await store.refresh(context(here), inBackground: true, now: morning) }
            for _ in 0..<100 where await loads.latitudes.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            #expect(!center.waiting.contains { $0.id.hasPrefix("goldenHour") })
            #expect(!center.waiting.contains { $0.id.hasPrefix("goodLight") })
            await refresh.value
            #expect(center.waiting.contains { $0.id.hasPrefix("goodLight") })
        }
    }

    @Test func aCancelledPresetChangeCannotInvalidateTheLivePlan() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter(), loads = Loads()
            let store = slowStore(defaults, center, loads, now: morning, takes: .milliseconds(350))
            await store.setOn(true)
            store.update { $0.rareEvents = false }
            let live = Task { await store.refresh(context(here), inBackground: true, now: morning) }
            for _ in 0..<100 {
                if await !loads.latitudes.isEmpty { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(await !loads.latitudes.isEmpty)
            let cancelled = Task {
                var old = context(here)
                old.rules.sunset.idealHighCloud = 0
                await store.refresh(old, now: morning)
            }
            cancelled.cancel()
            await cancelled.value
            await live.value
            #expect(center.waiting.contains { $0.id == "goodLight-2026-12-22" })
        }
    }

    @Test func theNewerOfTwoOverlappingPlansCounts() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let store = slowStore(defaults, center, now: morning, takes: .milliseconds(300))
            await store.setOn(true)
            let older = Task { await store.refresh(context(here), inBackground: true, now: morning) }
            try await Task.sleep(for: .milliseconds(100))
            store.update { $0.goodLight = false }
            await store.refresh(context(beach), now: morning)
            await older.value
            // Once by each before its forecasts, and never by the older one after them.
            #expect(center.schedules == 2)
            #expect(!center.waiting.isEmpty && center.waiting.allSatisfy { $0.target.place?.name == "Beach" })
            #expect(ForecastCache(defaults: defaults).all()[here.key] == nil)
        }
    }

    @Test func anOlderPlanCannotMakeTheSameSunsetAlertFireTwice() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let alerts = store(defaults, center)
            await alerts.setOn(true)
            alerts.update { $0.rareEvents = false }
            // While the initial empty plan is returning, the background refresh schedules a good sunset.
            center.afterNextSchedule = {
                await alerts.refresh(context(here), inBackground: true, now: morning)
            }
            await alerts.refresh(context(here), now: morning)
            let id = "goodLight-2026-12-22"
            let due = try #require(center.waiting.first { $0.id == id }).fireDate
            await store(defaults, center).refresh(context(here), inBackground: true, now: due.addingTimeInterval(600))
            #expect(!center.waiting.contains { $0.id == id })
        }
    }

    @Test func cancellationBeforeReplacementPreservesTheWaitingAlert() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let alerts = store(defaults, center)
            await alerts.setOn(true)
            alerts.update { $0.rareEvents = false }
            await alerts.refresh(context(here), inBackground: true, now: morning)
            let id = "goodLight-2026-12-22"
            let due = try #require(center.waiting.first { $0.id == id }).fireDate
            var other = context(here)
            other.rules.sunset.idealHighCloud = 0
            center.cancelBeforeScheduling = true
            await alerts.refresh(other, now: morning)
            center.cancelBeforeScheduling = false
            await store(defaults, center).refresh(context(here), inBackground: true, now: due.addingTimeInterval(600))
            #expect(!center.waiting.contains { $0.id == id })
        }
    }

    @Test func cancellationAfterAcceptanceStillRecordsTheAlert() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            let alerts = store(defaults, center)
            await alerts.setOn(true)
            alerts.update { $0.rareEvents = false }
            let spot = try place { isAfternoon($0) ? .colourful : .overcast }
            ForecastCache(defaults: defaults).save(try #require(spot.forecast))
            center.afterNextSchedule = { withUnsafeCurrentTask { $0?.cancel() } }
            let refresh = Task { await alerts.refresh(context(here), now: morning) }
            await refresh.value
            let id = "goodLight-2026-12-22"
            let due = try #require(center.waiting.first { $0.id == id }).fireDate
            await store(defaults, center).refresh(context(here), inBackground: true, now: due.addingTimeInterval(600))
            #expect(!center.waiting.contains { $0.id == id })
        }
    }

    @Test func anAlertThatNeverReachedIOSIsNotCountedAsSent() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            await store(defaults, center).setOn(true)
            center.accepts = false
            await store(defaults, center).refresh(context(here), inBackground: true, now: morning)
            center.accepts = true
            await store(defaults, center).refresh(context(here), inBackground: true, now: morning.addingTimeInterval(5 * 3600))
            #expect(center.waiting.contains { $0.id == "goodLight-2026-12-22" })
        }
    }

    @Test func aGoldenHourAlertIsSentOnceAlsoWhenThePlaceMovesOrAForecastLoads() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter(), id = "goldenHour-2026-12-22"
            let first = store(defaults, center)
            await first.setOn(true)
            first.update { $0.goldenHour = true; $0.rareEvents = false; $0.currentPlace = false }
            await first.refresh(context(here), now: morning)
            let due = try #require(center.waiting.first { $0.id == id }).fireDate

            // 20 km to the west golden hour starts a minute later.
            var west = here
            west.longitude -= 0.25
            await store(defaults, center).refresh(context(west), now: due.addingTimeInterval(10))
            #expect(!center.waiting.contains { $0.id == id })
            #expect(center.waiting.contains { $0.id == "goldenHour-2026-12-23" })

            // It comes due while the forecast of a saved place loads.
            await first.refresh(context(here), now: morning)
            let now = due.addingTimeInterval(-0.2)
            let slow = slowStore(defaults, center, now: now, takes: .milliseconds(600))
            slow.update { $0.savedPlaceIDs = ["beach"] }
            await slow.refresh(context(here, saved: [beach]), now: now)
            #expect(!center.waiting.contains { $0.id == id })
        }
    }

    @Test func anAlertWellPastDueIsNotHandedOver() {
        let alert = PlannedAlert(id: "a", fireDate: morning, title: "", body: "", target: AlertTarget(page: .sun, time: morning))
        #expect(alert.delay(at: morning.addingTimeInterval(-90)) == 90)
        #expect(alert.delay(at: morning.addingTimeInterval(5)) == 1)
        #expect(alert.delay(at: morning.addingTimeInterval(600)) == nil)
    }

    @Test func aFewForecastsLoadAtOnceAndAStalledOneDoesNotHoldUpThePlan() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter(), loads = Loads()
            let places = (1...9).map { SavedLocation(id: "\($0)", name: "\($0)", latitude: 40 + Double($0) / 10, longitude: -74, timeZoneIdentifier: newYork.zone) }
            let store = slowStore(defaults, center, loads, now: morning, takes: .milliseconds(50))
            await store.setOn(true)
            store.update { $0.savedPlaceIDs = Set(places.map(\.id)) }
            await store.refresh(context(here, saved: places), inBackground: true, now: morning)
            #expect(await loads.latitudes.count == 10)
            #expect(await loads.mostAtOnce == 4)

            // At 12:30 nothing arrives. The forecasts from before still count.
            let later = morning.addingTimeInterval(3.5 * 3600), stalledLoads = Loads()
            let start = ContinuousClock.now
            let stalled = slowStore(defaults, center, stalledLoads, now: later, takes: .seconds(60), limit: .milliseconds(200))
            await stalled.refresh(context(here, saved: places), inBackground: true, now: later)
            #expect(await stalledLoads.latitudes.count == 4)
            // Both times once with the forecasts at hand and once after loading.
            #expect(center.schedules == 4)
            #expect(ContinuousClock.now - start < .seconds(20))
            #expect(center.waiting.contains { $0.id == "goodLight-2026-12-22" })
        }
    }

    @Test func iOSIsAskedToRunTheAppForWhatIsOn() async throws {
        try await withDefaults { defaults in
            let center = FakeCenter()
            await store(defaults, center).setOn(true)
            // A launch in the background, before iOS said whether alerts are allowed.
            let store = store(defaults, center)
            #expect(store.isAllowed == nil)
            #expect(store.nextRefresh(after: morning) == morning.addingTimeInterval(WeatherForecast.refreshAge))
            store.update { $0.goodLight = false }
            #expect(store.nextRefresh(after: morning) == morning.addingTimeInterval(7 * 86_400))
            store.update { $0.rareEvents = false }
            #expect(store.nextRefresh(after: morning) == nil)
            store.update { $0.goodLight = true }
            center.allowed = false
            await store.checkPermission()
            #expect(store.nextRefresh(after: morning) == nil)
        }
    }

    @Test func unreadableSettingsKeepTheirDefaults() throws {
        let stored = Data(#"{"isOn":true,"minimumScore":400,"savedPlaceIDs":"x","goldenHour":true}"#.utf8)
        let settings = try JSONDecoder().decode(AlertSettings.self, from: stored)
        #expect(settings.isOn && settings.goldenHour && settings.rareEvents && settings.goodLight)
        #expect(settings.minimumScore == 95)
        #expect(settings.savedPlaceIDs.isEmpty)
        #expect(settings.sunrises && !settings.countdown)
    }

    @Test func aTargetSurvivesTheTripThroughANotification() {
        let target = AlertTarget(page: .moon, time: morning, savedPlaceID: "beach")
        #expect(AlertRouter.target(in: AlertRouter.userInfo(for: target)) == target)
        #expect(AlertRouter.target(in: [:]) == nil)
        let router = AlertRouter()
        router.open(target)
        #expect(router.take() == target)
        #expect(router.take() == nil)
        // One planned by an earlier build names no place.
        let old = AlertRouter.target(in: ["target": #"{"page":"night","time":800000000,"savedPlaceID":"beach"}"#])
        #expect(old == AlertTarget(page: .night, time: Date(timeIntervalSinceReferenceDate: 800_000_000), savedPlaceID: "beach"))
    }

    @Test func aTappedAlertLeadsToItsPlaceAlsoWhenThatIsGone() {
        func destination(_ target: AlertTarget, from here: SavedLocation, gps: Bool = false) -> SavedLocation? {
            target.destination(saved: [beach], latitude: here.latitude, longitude: here.longitude, followsGPS: gps)
        }
        func target(_ place: SavedLocation, savedID: String? = nil) -> AlertTarget {
            AlertPlace(savedPlaceID: savedID, name: place.name, latitude: place.latitude, longitude: place.longitude, timeZoneIdentifier: place.timeZoneIdentifier)
                .target(.sun, at: morning)
        }
        let removed = SavedLocation(id: "gone", name: "Lisbon", latitude: 38.72, longitude: -9.14, timeZoneIdentifier: "Europe/Lisbon")
        #expect(destination(target(beach, savedID: "beach"), from: here) == beach)
        // A different pin can share the weather grid but sit on the other side of a cliff.
        var nearbyPin = beach
        nearbyPin.latitude += 0.0003
        #expect(nearbyPin.key == beach.key)
        #expect(destination(target(beach, savedID: "beach"), from: nearbyPin) == beach)
        #expect(destination(target(beach, savedID: "beach"), from: nearbyPin, gps: true) == beach)
        #expect(destination(target(beach), from: nearbyPin, gps: true) == nil)
        #expect(destination(target(removed, savedID: "gone"), from: here) == removed)
        #expect(destination(target(removed), from: here)?.name == "Lisbon")
        #expect(destination(target(here), from: here) == nil)
        // A saved place that moved since counts as it is now, and an old alert without a place stays.
        #expect(destination(AlertTarget(page: .sun, time: morning, savedPlaceID: "beach"), from: here) == beach)
        #expect(destination(AlertTarget(page: .sun, time: morning), from: here) == nil)
        // GPS keeps following a small move, and gives way to a place far away or chosen by hand.
        var near = here
        near.longitude -= 0.1
        #expect(destination(target(here), from: near, gps: true) == nil)
        #expect(destination(target(here), from: near)?.name == "New York")
        #expect(destination(target(removed), from: here, gps: true)?.name == "Lisbon")
    }
}
