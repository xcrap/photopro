import Foundation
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
        #expect(alert.target == AlertTarget(page: .sun, time: golden))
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
        let place = try place { (2...4).contains(AstroDateHelper.calendar(for: zone).component(.hour, from: $0)) ? .clear : .overcast }
        let alert = try #require(plan([place]).first)
        #expect(alert.title.hasPrefix("Night sky scores "))
        #expect(alert.fireDate == ISODate.parse("2026-12-23T01:00:00Z")) // 20:00
        #expect(alert.target.time > alert.fireDate.addingTimeInterval(5 * 3600))
        #expect(alert.id == "goodLight-2026-12-22")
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
        #expect(sunrise.target == AlertTarget(page: .sun, time: golden))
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

    @Test func anOldForecastIsNotTrusted() throws {
        let fresh = try place { isAfternoon($0) ? .colourful : .overcast }
        // The alert is due at about 12:50, when a forecast from 12:00 the day before is over a day old.
        let old = try place({ isAfternoon($0) ? .colourful : .overcast }, fetchedAt: morning.addingTimeInterval(-21 * 3600))
        #expect(plan([fresh]).count == 1)
        #expect(plan([old]).isEmpty)
        #expect(plan([AlertPlace(name: "None", latitude: 0, longitude: 0)]).isEmpty)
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
}

/// Stands in for iOS: remembers what is waiting to be sent.
@MainActor
private final class FakeCenter: AlertCenter {
    var allowed: Bool?
    var answer = true
    private(set) var waiting: [PlannedAlert] = []
    private(set) var schedules = 0

    init(allowed: Bool? = true) { self.allowed = allowed }

    func isAllowed() async -> Bool? { allowed }
    func askPermission() async -> Bool {
        allowed = allowed ?? answer
        return allowed!
    }
    func schedule(_ alerts: [PlannedAlert]) async {
        waiting = alerts
        schedules += 1
    }
}

private actor Loads {
    private(set) var latitudes: [Double] = []
    func add(_ latitude: Double) { latitudes.append(latitude) }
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
            #expect(await loads.latitudes == [40.713, 40.58])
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
    }
}
