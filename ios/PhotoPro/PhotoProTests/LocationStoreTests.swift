import Foundation
import Testing
@testable import PhotoPro

@MainActor
struct LocationStoreTests {
    private let storageKey = "photopro-location"
    private let backupKey = "photopro-location-backup"

    /// A store on its own defaults, without GPS, whose reverse geocoding answers `geocode`.
    private func makeStore(
        _ defaults: UserDefaults, geocode: LocationStore.ReverseGeocode? = nil
    ) -> LocationStore {
        LocationStore(defaults: defaults, usesGPS: false, reverseGeocode: { _, _ in geocode })
    }

    private func withDefaults(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
        let suite = "LocationStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await body(defaults)
    }

    private func store(_ json: String, in defaults: UserDefaults) {
        defaults.set(Data(json.utf8), forKey: storageKey)
    }

    /// Reverse geocoding waits 600 ms before it starts.
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<60 where !condition() {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: - Stored data

    @Test func readsTheDataTheCurrentBuildWrites() async throws {
        try await withDefaults { defaults in
            store("""
                {"latitude":37.741,"longitude":-25.6756,"name":"Ponta Delgada","gpsEnabled":false,
                 "savedLocations":[
                   {"id":"A","name":"Sete Cidades","latitude":37.86,"longitude":-25.79,"timeZoneIdentifier":"Atlantic/Azores"},
                   {"id":"B","name":"Lisbon","latitude":38.72,"longitude":-9.14}],
                 "timeZoneIdentifier":"Atlantic/Azores","timeZoneSource":"coordinates"}
                """, in: defaults)
            let location = makeStore(defaults)
            #expect(location.latitude == 37.741)
            #expect(location.longitude == -25.6756)
            #expect(location.displayName == "Ponta Delgada")
            #expect(!location.gpsEnabled)
            #expect(location.savedLocations.map(\.name) == ["Sete Cidades", "Lisbon"])
            #expect(location.savedLocations.map(\.timeZoneIdentifier) == ["Atlantic/Azores", nil])
            #expect(location.coordinateTimeZoneIdentifier == "Atlantic/Azores")
            #expect(defaults.data(forKey: backupKey) == nil)

            // A save is read back the same way.
            location.addSavedLocation(name: "Furnas", latitude: 37.77, longitude: -25.31)
            let reloaded = makeStore(defaults)
            #expect(reloaded.savedLocations.map(\.name) == ["Sete Cidades", "Lisbon", "Furnas"])
            #expect(reloaded.coordinateTimeZoneIdentifier == "Atlantic/Azores")
        }
    }

    @Test func readsDataWithoutATimeZoneFromOlderBuilds() async throws {
        try await withDefaults { defaults in
            store("""
                {"latitude":38.72,"longitude":-9.14,"name":"Lisbon","gpsEnabled":true,
                 "savedLocations":[{"id":"A","name":"Sintra","latitude":38.8,"longitude":-9.39}]}
                """, in: defaults)
            let location = makeStore(defaults)
            #expect(location.displayName == "Lisbon")
            #expect(location.savedLocations.map(\.name) == ["Sintra"])
            #expect(location.timeZoneIdentifier == nil)
            #expect(location.timeZoneSource == .unknown)
            #expect(location.isResolvingTimeZone)
            #expect(defaults.data(forKey: backupKey) == nil)
        }
    }

    @Test func unknownTimeZoneSourceKeepsEverySavedPlace() async throws {
        try await withDefaults { defaults in
            let json = """
                {"latitude":37.741,"longitude":-25.6756,"name":"Ponta Delgada","gpsEnabled":false,
                 "savedLocations":[{"id":"A","name":"Sete Cidades","latitude":37.86,"longitude":-25.79}],
                 "timeZoneIdentifier":"Atlantic/Azores","timeZoneSource":"satellite"}
                """
            store(json, in: defaults)
            let location = makeStore(defaults)
            #expect(location.savedLocations.map(\.name) == ["Sete Cidades"])
            #expect(location.timeZoneIdentifier == "Atlantic/Azores")
            // Not trusted any more: the zone is looked up again and the forecast may replace it.
            #expect(location.timeZoneSource == .forecast)
            #expect(defaults.data(forKey: backupKey) == Data(json.utf8))
        }
    }

    @Test func extraFieldsAreIgnored() async throws {
        try await withDefaults { defaults in
            store("""
                {"latitude":37.741,"longitude":-25.6756,"name":"Ponta Delgada","gpsEnabled":false,"elevation":12,
                 "savedLocations":[{"id":"A","name":"Sete Cidades","latitude":37.86,"longitude":-25.79,"note":"lakes"}],
                 "timeZoneIdentifier":"Atlantic/Azores","timeZoneSource":"coordinates","version":3}
                """, in: defaults)
            let location = makeStore(defaults)
            #expect(location.displayName == "Ponta Delgada")
            #expect(location.savedLocations.map(\.name) == ["Sete Cidades"])
            #expect(location.coordinateTimeZoneIdentifier == "Atlantic/Azores")
            #expect(defaults.data(forKey: backupKey) == nil)
        }
    }

    @Test func oneCorruptSavedPlaceLeavesTheOthersAndABackup() async throws {
        try await withDefaults { defaults in
            let json = """
                {"latitude":37.741,"longitude":-25.6756,"name":"Ponta Delgada","gpsEnabled":false,
                 "savedLocations":[
                   {"id":"A","name":"Sete Cidades","latitude":37.86,"longitude":-25.79},
                   {"id":"B","name":"Broken","latitude":"north","longitude":-25.5},
                   {"id":"C","name":"Furnas","latitude":37.77,"longitude":-25.31}],
                 "timeZoneIdentifier":"Atlantic/Azores","timeZoneSource":"coordinates"}
                """
            store(json, in: defaults)
            let location = makeStore(defaults)
            #expect(location.savedLocations.map(\.name) == ["Sete Cidades", "Furnas"])
            #expect(location.displayName == "Ponta Delgada")
            #expect(defaults.data(forKey: backupKey) == Data(json.utf8))

            // Saving replaces the stored data, but the backup keeps the original.
            location.removeSavedLocation(id: "A")
            #expect(defaults.data(forKey: storageKey) != Data(json.utf8))
            #expect(defaults.data(forKey: backupKey) == Data(json.utf8))
        }
    }

    @Test func unreadableDataIsBackedUpBeforeItIsReplaced() async throws {
        try await withDefaults { defaults in
            let garbage = Data("not json".utf8)
            defaults.set(garbage, forKey: storageKey)
            let location = makeStore(defaults)
            #expect(location.displayName == "New York, NY")
            #expect(location.savedLocations.isEmpty)
            location.setGpsEnabled(false)
            #expect(defaults.data(forKey: backupKey) == garbage)
        }
    }

    // MARK: - Time zone

    @Test func shortMoveKeepsTheZoneUntilTheNewOneIsFound() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults, geocode: .init(timeZoneIdentifier: "America/Toronto", placeName: "Somewhere"))
            #expect(location.coordinateTimeZoneIdentifier == "America/New_York")

            // About 5.6 km north: the New York zone stays, but only as a provisional one.
            location.useManualCoordinates(latitude: 40.7628, longitude: -74.006)
            #expect(location.timeZoneIdentifier == "America/New_York")
            #expect(location.coordinateTimeZoneIdentifier == nil)
            #expect(!location.isResolvingTimeZone)

            // The zone found from the coordinates replaces it.
            await waitUntil { location.timeZoneSource == .coordinates }
            #expect(location.coordinateTimeZoneIdentifier == "America/Toronto")
        }
    }

    @Test func longMoveWaitsForTheZoneAndTheForecastNeverOverridesIt() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults, geocode: .init(timeZoneIdentifier: "Atlantic/Azores", placeName: nil))
            location.useManualCoordinates(latitude: 37.741, longitude: -25.6756)
            #expect(location.timeZoneIdentifier == nil)
            #expect(location.isResolvingTimeZone)

            await waitUntil { !location.isResolvingTimeZone }
            #expect(location.coordinateTimeZoneIdentifier == "Atlantic/Azores")
            location.applyForecastTimeZone("Europe/Lisbon", latitude: 37.741, longitude: -25.6756)
            #expect(location.coordinateTimeZoneIdentifier == "Atlantic/Azores")
        }
    }

    @Test func aProvisionalZoneThatNothingConfirmsIsFlagged() async throws {
        try await withDefaults { defaults in
            // The geocoder finds no zone, as over open water or offline.
            let location = makeStore(defaults)
            location.useManualCoordinates(latitude: 40.7628, longitude: -74.006)
            #expect(location.timeZoneIdentifier == "America/New_York")
            // No warning while the lookup is still running.
            #expect(!location.isTimeZoneUnconfirmed)
            await waitUntil { location.isTimeZoneUnconfirmed }
            #expect(location.isTimeZoneUnconfirmed)
            #expect(location.timeZoneIdentifier == "America/New_York")

            location.applyForecastTimeZone("America/New_York", latitude: 40.7628, longitude: -74.006)
            #expect(!location.isTimeZoneUnconfirmed)
        }
    }

    @Test func aQuietRefreshBesideTheShownSpotLeavesTheLocationAlone() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            let taken = Date()
            // The first fix replaces the default location, even by a few metres.
            location.gpsStatus = .requesting
            location.handleLocationUpdate(latitude: 40.71246, longitude: -74.006, accuracy: 10, takenAt: taken, approximate: false)
            #expect(location.gpsStatus == .granted)
            #expect(location.latitude == 40.71246)
            #expect(location.gpsMoves == 1)

            // A refresh 9 m away, in another cell of the 3-decimal grid, is the same place.
            let key = location.coordinateKey
            location.handleLocationUpdate(latitude: 40.71254, longitude: -74.006, accuracy: 10, takenAt: taken, approximate: false)
            #expect(location.latitude == 40.71246)
            #expect(location.coordinateKey == key)
            #expect(location.gpsMoves == 1)

            // A refresh 2 km away moves the location, and the map follows it.
            location.handleLocationUpdate(latitude: 40.73, longitude: -74.006, accuracy: 10, takenAt: taken, approximate: false)
            #expect(location.latitude == 40.73)
            #expect(location.gpsMoves == 2)
        }
    }

    /// 40 m can cross into another cell of the 3-decimal grid, which has no forecast yet.
    @Test func aGpsSpotStaysTheSamePlaceOnTheNextLaunch() async throws {
        try await withDefaults { defaults in
            let first = makeStore(defaults, geocode: .init(timeZoneIdentifier: "Europe/Zurich", placeName: "Grindelwald"))
            first.gpsStatus = .requesting
            first.handleLocationUpdate(latitude: 46.6242, longitude: 8.0414, accuracy: 10, takenAt: Date(), approximate: false)
            await waitUntil { first.displayName == "Grindelwald" }

            let next = makeStore(defaults, geocode: .init(timeZoneIdentifier: "Europe/Zurich", placeName: "Somewhere else"))
            next.gpsStatus = .requesting
            next.handleLocationUpdate(latitude: 46.6246, longitude: 8.0414, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(next.gpsStatus == .granted)
            #expect(next.latitude == 46.6242)
            #expect(next.coordinateKey == first.coordinateKey)
            #expect(next.displayName == "Grindelwald")
            #expect(next.coordinateTimeZoneIdentifier == "Europe/Zurich")
            #expect(next.gpsMoves == 0)

            // "Use GPS" asks for the exact spot.
            next.setGpsEnabled(true)
            next.handleLocationUpdate(latitude: 46.6246, longitude: 8.0414, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(next.latitude == 46.6246)
            #expect(next.gpsMoves == 1)
        }
    }

    @Test func aPickedPlaceMovesToTheFirstFixEvenNearby() async throws {
        try await withDefaults { defaults in
            // GPS was turned on again just before the app closed. Data from earlier builds reads the same way.
            for source in ["", #","isGpsLocation":false"#] {
                store("""
                    {"latitude":46.6242,"longitude":8.0414,"name":"Hotel","gpsEnabled":true,"savedLocations":[],
                     "timeZoneIdentifier":"Europe/Zurich","timeZoneSource":"coordinates"\(source)}
                    """, in: defaults)
                let location = makeStore(defaults)
                location.gpsStatus = .requesting
                location.handleLocationUpdate(latitude: 46.6246, longitude: 8.0414, accuracy: 10, takenAt: Date(), approximate: false)
                #expect(location.latitude == 46.6246)
                #expect(location.gpsMoves == 1)
            }

            // A pin dropped on a GPS spot is a picked place too.
            let location = makeStore(defaults)
            location.useMapPoint(latitude: 46.6246, longitude: 8.0415)
            let relaunched = makeStore(defaults)
            relaunched.gpsEnabled = true
            relaunched.handleLocationUpdate(latitude: 46.6247, longitude: 8.0415, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(relaunched.latitude == 46.6247)
        }
    }

    @Test func aCoarseFixBesideTheShownSpotIsAskedForAgain() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            let taken = Date(timeIntervalSince1970: 1_800_000_000)
            let later = taken.addingTimeInterval(3600)
            location.handleLocationUpdate(latitude: 46.6242, longitude: 8.0414, accuracy: 10, takenAt: taken, approximate: false)
            #expect(!location.isFixStale(now: taken.addingTimeInterval(60)))

            // 2.5 km away, but good to 3 km only: it may be a real move, so the fix is not a fresh one.
            location.handleLocationUpdate(latitude: 46.6467, longitude: 8.0414, accuracy: 3_000, takenAt: later, approximate: false)
            #expect(location.latitude == 46.6242)
            #expect(location.isFixStale(now: later))

            // A precise fix there moves the pin, and one beside the spot is fresh.
            location.handleLocationUpdate(latitude: 46.6467, longitude: 8.0414, accuracy: 20, takenAt: later, approximate: false)
            #expect(location.latitude == 46.6467)
            #expect(!location.isFixStale(now: later))

            // With Precise Location off no better fix will come.
            let evening = later.addingTimeInterval(3600)
            location.handleLocationUpdate(latitude: 46.66, longitude: 8.0414, accuracy: 3_000, takenAt: evening, approximate: true)
            #expect(location.latitude == 46.6467)
            #expect(!location.isFixStale(now: evening))
        }
    }

    @Test func aFutureGpsFixIsStaleAfterAClockCorrection() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            let taken = Date(timeIntervalSince1970: 1_800_000_000)
            location.handleLocationUpdate(latitude: 46.6242, longitude: 8.0414, accuracy: 10, takenAt: taken, approximate: false)
            #expect(location.isFixStale(now: taken.addingTimeInterval(-3600)))
            #expect(!location.isFixStale(now: taken))
            #expect(!location.isFixStale(now: taken.addingTimeInterval(599)))
            #expect(location.isFixStale(now: taken.addingTimeInterval(600)))
        }
    }

    @Test func aSavedAlertAtTheLastGpsFixStopsFollowingGps() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            let now = Date()
            location.handleLocationUpdate(latitude: 37.741, longitude: -25.6756, accuracy: 10, takenAt: now, approximate: false)
            location.addSavedLocation(name: "Harbour", latitude: location.latitude, longitude: location.longitude)
            let spot = try #require(location.savedLocations.first)
            let target = AlertTarget(page: .sun, time: now, savedPlaceID: spot.id, place: spot)
            let destination = try #require(target.destination(
                saved: location.savedLocations, latitude: location.latitude, longitude: location.longitude, followsGPS: location.gpsEnabled
            ))
            location.useSavedLocation(destination)
            location.handleLocationUpdate(latitude: 37.77, longitude: -25.31, accuracy: 10, takenAt: now, approximate: false)
            #expect(!location.gpsEnabled)
            #expect(location.latitude == spot.latitude && location.longitude == spot.longitude)
            #expect(location.displayName == "Harbour")
        }
    }

    @Test func aFixWithoutAPositionIsAFailure() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.gpsStatus = .requesting
            location.handleLocationUpdate(latitude: 0, longitude: 0, accuracy: -1, takenAt: Date(), approximate: false)
            #expect(location.latitude == 40.7128)
            #expect(location.gpsStatus == .error)
        }
    }

    @Test func aRefreshedFixBesideTheShownSpotIsTheSamePlace() {
        // Two fixes 9 m apart can land in different cells of the 3-decimal grid.
        #expect(LocationStore.isSameSpot(distance: 9, accuracy: 10))
        #expect(LocationStore.isSameSpot(distance: 150, accuracy: -1))
        #expect(!LocationStore.isSameSpot(distance: 151, accuracy: 65))
        // With Precise Location off, a fix is only good to a few kilometres.
        #expect(LocationStore.isSameSpot(distance: 2_000, accuracy: 3_000))
        #expect(!LocationStore.isSameSpot(distance: 8_000, accuracy: 3_000))
    }

    @Test func forecastReplacesAProvisionalZone() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.useManualCoordinates(latitude: 40.7628, longitude: -74.006)
            #expect(location.timeZoneIdentifier == "America/New_York")
            location.applyForecastTimeZone("America/Chicago", latitude: 40.7628, longitude: -74.006)
            #expect(location.timeZoneIdentifier == "America/Chicago")
            #expect(location.timeZoneSource == .forecast)

            // The forecast's zone can stand in after a short move, but a provisional zone is not
            // kept through a second move.
            location.useManualCoordinates(latitude: 40.8, longitude: -74.006)
            #expect(location.timeZoneIdentifier == "America/Chicago")
            location.useManualCoordinates(latitude: 40.81, longitude: -74.006)
            #expect(location.timeZoneIdentifier == nil)
            #expect(location.isResolvingTimeZone)
            await waitUntil { !location.isResolvingTimeZone }
            #expect(location.timeZoneIdentifier == nil)
        }
    }

    @Test func forecastZoneIsNeverSavedWithAPlace() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.useManualCoordinates(latitude: 37.741, longitude: -25.6756)
            location.addSavedLocation(name: "Ponta Delgada", latitude: 37.741, longitude: -25.6756)
            location.applyForecastTimeZone("Atlantic/Azores", latitude: 37.741, longitude: -25.6756)
            #expect(location.timeZoneIdentifier == "Atlantic/Azores")
            #expect(location.savedLocations.first?.timeZoneIdentifier == nil)

            // Using the saved place later still treats its zone as unknown.
            location.setLocation(lat: 38.72, lon: -9.14, timeZoneIdentifier: "Europe/Lisbon")
            location.useSavedLocation(try #require(location.savedLocations.first))
            #expect(location.coordinateTimeZoneIdentifier == nil)
        }
    }

    @Test func zoneFoundFromTheCoordinatesIsSavedWithThePlace() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults, geocode: .init(timeZoneIdentifier: "Atlantic/Azores", placeName: nil))
            location.addSavedLocation(name: "Ponta Delgada", latitude: 37.741, longitude: -25.6756)
            location.useManualCoordinates(latitude: 37.741, longitude: -25.6756)
            await waitUntil { location.timeZoneSource == .coordinates }
            #expect(location.savedLocations.first?.timeZoneIdentifier == "Atlantic/Azores")
        }
    }

    // MARK: - Place name

    @Test func oldPlaceholdersAreValidSavedNames() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.useManualCoordinates(latitude: 38.78, longitude: -9.5)
            location.addSavedLocation(name: "Manual", latitude: 38.78, longitude: -9.5)
            let spot = try #require(location.savedLocations.first)
            #expect(location.displayName == "Manual")
            #expect(makeStore(defaults).publicPlaceName == "Manual")
            location.updateSavedLocation(id: spot.id, name: "Dropped pin", latitude: 38.78, longitude: -9.5)
            let restored = makeStore(defaults)
            #expect(restored.displayName == "Dropped pin")
            #expect(!restored.isResolvingName)
            restored.useSavedLocation(spot)
            #expect(restored.displayName == "Manual")
        }
    }

    @Test func oldPlaceholdersMigrateWithoutOverwritingSavedNames() async throws {
        try await withDefaults { defaults in
            store("""
                {"latitude":38.78,"longitude":-9.5,"name":"Manual","gpsEnabled":false,"savedLocations":[]}
                """, in: defaults)
            let manual = makeStore(defaults)
            #expect(manual.displayName == "38.7800°, -9.5000°")
            #expect(!manual.isResolvingName)
            store("""
                {"latitude":38.78,"longitude":-9.5,"name":"Dropped pin","gpsEnabled":false,"savedLocations":[]}
                """, in: defaults)
            let pin = makeStore(defaults)
            #expect(pin.isResolvingName)
            store("""
                {"latitude":38.78,"longitude":-9.5,"name":"Dropped pin","gpsEnabled":false,
                 "savedLocations":[{"id":"A","name":"Dropped pin","latitude":38.78,"longitude":-9.5}]}
                """, in: defaults)
            let saved = makeStore(defaults)
            #expect(saved.displayName == "Dropped pin")
            #expect(!saved.isResolvingName)
        }
    }

    @Test func publicPlaceNamesOmitCoordinatesForGpsAndSelectedSpots() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.handleLocationUpdate(latitude: 38.78, longitude: -9.5, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(location.publicPlaceName == "Current location")
            location.useMapPoint(latitude: 37.741, longitude: -25.6756)
            #expect(location.publicPlaceName == "Selected location")
            location.useManualCoordinates(latitude: 38.78, longitude: -9.5)
            #expect(location.publicPlaceName == "Selected location")
            location.addSavedLocation(name: location.displayName, latitude: 38.78, longitude: -9.5)
            #expect(location.displayName == "38.7800°, -9.5000°")
            #expect(makeStore(defaults).publicPlaceName == "Selected location")
            #expect(SavedLocation.publicName("40.7630°, −74.0060°", fallback: "Saved location") == "Saved location")
            #expect(SavedLocation.publicName("Colares, Portugal") == "Colares, Portugal")
            #expect(SavedLocation.publicName("45° North") == "45° North")
        }
    }

    @Test func renamingTheSavedPlaceInUseRenamesTheCurrentOne() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.addSavedLocation(name: "Cabin", latitude: 46.6242, longitude: 8.0414, timeZoneIdentifier: "Europe/Zurich")
            location.addSavedLocation(name: "Beach", latitude: 38.7, longitude: -9.4, timeZoneIdentifier: "Europe/Lisbon")
            let cabin = try #require(location.savedLocations.first), beach = try #require(location.savedLocations.last)
            location.useSavedLocation(cabin)
            location.updateSavedLocation(id: beach.id, name: "Dunes", latitude: beach.latitude, longitude: beach.longitude)
            #expect(location.displayName == "Cabin")
            location.updateSavedLocation(id: cabin.id, name: "Lake cabin", latitude: cabin.latitude, longitude: cabin.longitude)
            #expect(location.displayName == "Lake cabin")
            #expect(makeStore(defaults).displayName == "Lake cabin")

            // The app goes along when its coordinates are corrected.
            location.updateSavedLocation(id: cabin.id, name: "Old cabin", latitude: 46.7, longitude: 8.1)
            #expect(location.displayName == "Old cabin")
            #expect(location.latitude == 46.7 && location.longitude == 8.1)
            #expect(makeStore(defaults).latitude == 46.7)

            // A GPS position stays where the iPhone is.
            location.setGpsEnabled(true)
            location.updateSavedLocation(id: cabin.id, name: "New cabin", latitude: 46.8, longitude: 8.2)
            #expect(location.latitude == 46.7)
        }
    }

    @Test func nearbySavedSpotsKeepTheirOwnPinsAndNames() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            let lat = 37.741012345678, lon = -25.675612345678
            location.addSavedLocation(name: "Cabin", latitude: lat, longitude: lon, timeZoneIdentifier: "Atlantic/Azores")
            let cabin = try #require(location.savedLocations.first)
            location.useSavedLocation(cabin)
            let nearby = lat + 0.0003
            location.useMapPoint(latitude: nearby, longitude: lon)
            #expect(location.coordinateKey == cabin.key && location.displayName == cabin.name)
            #expect(!location.isSaved(latitude: nearby, longitude: lon))

            location.updateSavedLocation(id: cabin.id, name: "Old cabin", latitude: lat, longitude: lon)
            #expect(location.latitude == nearby && location.displayName == cabin.name)
            location.addSavedLocation(name: "Deck", latitude: nearby, longitude: lon)
            #expect(location.displayName == "Deck" && location.isSaved(latitude: nearby, longitude: lon))
            location.addSavedLocation(name: "Gate", latitude: nearby, longitude: lon + 0.00005)
            #expect(location.displayName == "Deck")

            let restored = makeStore(defaults)
            #expect(restored.latitude == nearby && restored.longitude == lon)
            #expect(restored.savedLocations.first?.latitude == lat && restored.savedLocations.first?.longitude == lon)
        }
    }

    @Test func aSpotSavedWhileInUseShowsItsNewName() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.setGpsEnabled(false)
            location.setLocation(lat: 38.78, lon: -9.5, name: "Colares", timeZoneIdentifier: "Europe/Lisbon")
            location.addSavedLocation(name: "Beach", latitude: 38.7, longitude: -9.4)
            #expect(location.displayName == "Colares")
            location.addSavedLocation(name: "Lighthouse", latitude: 38.78, longitude: -9.5)
            #expect(location.displayName == "Lighthouse")
            #expect(makeStore(defaults).displayName == "Lighthouse")
        }
    }

    // MARK: - Names and rough positions

    @Test func theFirstNameThatSaysSomethingCounts() {
        // Far from any town MapKit answers with an empty city.
        #expect(LocationStore.placeName(in: ["", "", "Sossusvlei"]) == "Sossusvlei")
        #expect(LocationStore.placeName(in: [nil, " ", "Sossusvlei"]) == "Sossusvlei")
        #expect(LocationStore.placeName(in: ["Lisbon, Portugal", "Lisbon", "Rua Augusta"]) == "Lisbon, Portugal")
        #expect(LocationStore.placeName(in: ["", nil]) == nil)
    }

    @Test func aGpsMoveWithoutASignalKeepsTheNameOfTheArea() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults, geocode: .init(timeZoneIdentifier: "Europe/Lisbon", placeName: "Sintra"))
            location.handleLocationUpdate(latitude: 38.79, longitude: -9.39, accuracy: 10, takenAt: Date(), approximate: false)
            await waitUntil { location.displayName == "Sintra" }
            #expect(!location.isResolvingName)

            // Offline from here on: the next launch finds no names.
            let offline = makeStore(defaults)
            offline.handleLocationUpdate(latitude: 38.78, longitude: -9.49, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(offline.displayName == "Sintra")
            #expect(offline.isResolvingName)
            await waitUntil { !offline.isResolvingName }
            #expect(offline.displayName == "Sintra")

            // Too far to be called Sintra, or somewhere the user picked.
            let far = makeStore(defaults)
            far.handleLocationUpdate(latitude: 38.45, longitude: -9.1, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(far.displayName == "38.4500°, -9.1000°")
            let picked = makeStore(defaults)
            picked.useMapPoint(latitude: 38.75, longitude: -9.47)
            #expect(picked.displayName.hasPrefix("38.7"))

            // With a signal the spot gets its own name.
            let online = makeStore(defaults, geocode: .init(timeZoneIdentifier: "Europe/Lisbon", placeName: "Colares"))
            online.handleLocationUpdate(latitude: 38.80, longitude: -9.45, accuracy: 10, takenAt: Date(), approximate: false)
            await waitUntil { online.displayName == "Colares" }
            #expect(online.displayName == "Colares")
        }
    }

    @Test func aRoughFixSaysItIsApproximate() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            let now = Date()
            @MainActor func fix(_ latitude: Double, _ accuracy: Double) {
                location.handleLocationUpdate(latitude: latitude, longitude: 8.0414, accuracy: accuracy, takenAt: now, approximate: false)
            }
            fix(46.6242, 2_000)
            #expect(location.isApproximate)
            // The next return asks for a better one.
            #expect(location.isFixStale(now: now))
            fix(46.6250, 1_500)
            #expect(location.isApproximate)
            fix(46.6243, 20)
            #expect(!location.isApproximate)
            #expect(!location.isFixStale(now: now))
            // A rough one beside a good position does not make that worse.
            fix(46.6250, 2_000)
            #expect(!location.isApproximate)
            #expect(location.latitude == 46.6242 || location.latitude == 46.6243)
            fix(46.8, 2_000)
            #expect(location.isApproximate)
        }
    }

    @Test func gpsAccuracySurvivesRelaunchAndChangesAtTheSameSpot() async throws {
        try await withDefaults { defaults in
            @MainActor func fix(_ location: LocationStore, accuracy: Double, reduced: Bool = false) {
                location.handleLocationUpdate(
                    latitude: 46.625, longitude: 8.0414, accuracy: accuracy, takenAt: Date(), approximate: reduced
                )
            }
            makeStore(defaults).handleLocationUpdate(
                latitude: 46.6242, longitude: 8.0414, accuracy: 2_000, takenAt: Date(), approximate: false
            )
            let rough = makeStore(defaults)
            #expect(rough.isApproximate)
            fix(rough, accuracy: 1_500)
            #expect(rough.isApproximate)
            #expect(rough.latitude == 46.6242)
            fix(rough, accuracy: 20)
            #expect(!rough.isApproximate)

            let accurate = makeStore(defaults)
            #expect(!accurate.isApproximate)
            fix(accurate, accuracy: 1_500)
            #expect(!accurate.isApproximate)
            fix(accurate, accuracy: 2_000, reduced: true)
            let reduced = makeStore(defaults)
            fix(reduced, accuracy: 1_500)
            #expect(reduced.isApproximate)
            reduced.useMapPoint(latitude: reduced.latitude, longitude: reduced.longitude)
            #expect(!reduced.isApproximate)
        }
    }

    @Test func switchingFromTypedCoordinatesToGpsAtTheSameSpotLooksUpItsName() async throws {
        try await withDefaults { defaults in
            let place = LocationStore.ReverseGeocode(timeZoneIdentifier: "Europe/Zurich", placeName: "Grindelwald")
            let location = makeStore(defaults, geocode: place)
            location.useManualCoordinates(latitude: 46.6242, longitude: 8.0414)
            location.setGpsEnabled(true)
            location.handleLocationUpdate(latitude: 46.6242, longitude: 8.0414, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(location.publicPlaceName == "Current location")
            await waitUntil { location.displayName == "Grindelwald" }
            #expect(location.displayName == "Grindelwald")
        }
    }

    @Test func nudgedPinKeepsThePlaceName() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.setLocation(lat: 37.7410, lon: -25.6756, name: "Ponta Delgada", timeZoneIdentifier: "Atlantic/Azores")
            // About 33 m: the same 3-decimal key.
            location.useMapPoint(latitude: 37.7413, longitude: -25.6756)
            #expect(location.displayName == "Ponta Delgada")
            #expect(location.latitude == 37.7413)
        }
    }

    @Test func nudgedPinWithoutANameLooksOneUp() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults, geocode: .init(timeZoneIdentifier: "Atlantic/Azores", placeName: "Ponta Delgada"))
            location.useManualCoordinates(latitude: 37.7410, longitude: -25.6756)
            location.applyForecastTimeZone("Atlantic/Azores", latitude: 37.7410, longitude: -25.6756)
            location.useMapPoint(latitude: 37.7413, longitude: -25.6756)
            await waitUntil { location.displayName == "Ponta Delgada" }
            #expect(location.displayName == "Ponta Delgada")
        }
    }

    /// The first lookup failed, as it does without a signal.
    @Test func aGpsSpotWithoutANameIsLookedUpAgain() async throws {
        try await withDefaults { defaults in
            let grindelwald = LocationStore.ReverseGeocode(timeZoneIdentifier: "Europe/Zurich", placeName: "Grindelwald")
            var lookups = 0
            let location = LocationStore(defaults: defaults, usesGPS: false, reverseGeocode: { _, _ in
                lookups += 1
                return lookups == 1 ? nil : grindelwald
            })
            @MainActor func fix() {
                location.handleLocationUpdate(latitude: 46.6242, longitude: 8.0414, accuracy: 10, takenAt: Date(), approximate: false)
            }
            fix()
            await waitUntil { lookups == 1 && !location.isResolvingTimeZone }
            #expect(location.displayName == "46.6242°, 8.0414°")

            // The next launch, with a signal, asks for the name as well as the zone.
            let relaunched = makeStore(defaults, geocode: grindelwald)
            await waitUntil { relaunched.displayName == "Grindelwald" }
            #expect(relaunched.displayName == "Grindelwald")
            #expect(relaunched.coordinateTimeZoneIdentifier == "Europe/Zurich")

            // So does a refreshed fix at the same spot.
            fix()
            await waitUntil { location.displayName == "Grindelwald" }
            #expect(location.displayName == "Grindelwald")
            fix()
            #expect(lookups == 2)
        }
    }

    @Test func aLookupThatFoundNothingIsTriedAgain() async throws {
        try await withDefaults { defaults in
            let grindelwald = LocationStore.ReverseGeocode(timeZoneIdentifier: "Europe/Zurich", placeName: "Grindelwald")
            var lookups = 0
            let location = LocationStore(defaults: defaults, usesGPS: false, reverseGeocode: { _, _ in
                lookups += 1
                return lookups == 1 ? nil : grindelwald
            })
            location.useMapPoint(latitude: 46.6242, longitude: 8.0414)
            // The first lookup is still to come: this adds none.
            location.retryPlaceLookup()
            await waitUntil { lookups == 1 && !location.isResolvingTimeZone }
            location.applyForecastTimeZone("Europe/Berlin", latitude: 46.6242, longitude: 8.0414)
            #expect(location.displayName == "46.6242°, 8.0414°")

            location.retryPlaceLookup()
            await waitUntil { location.displayName == "Grindelwald" }
            #expect(location.displayName == "Grindelwald")
            #expect(location.coordinateTimeZoneIdentifier == "Europe/Zurich")

            // Nothing is missing any more.
            location.retryPlaceLookup()
            // A lookup given up for a place whose zone is known does not stand in the way of its name.
            location.useMapPoint(latitude: 46.7, longitude: 8.0414)
            location.setLocation(lat: 46.8, lon: 8.0414, timeZoneIdentifier: "Europe/Zurich")
            location.retryPlaceLookup()
            await waitUntil { location.displayName == "Grindelwald" }
            #expect(location.displayName == "Grindelwald")
            #expect(lookups == 3)
        }
    }

    @Test func typedCoordinatesKeepShowingAsCoordinates() async throws {
        try await withDefaults { defaults in
            let place = LocationStore.ReverseGeocode(timeZoneIdentifier: "Europe/Zurich", placeName: "Grindelwald")
            makeStore(defaults).useManualCoordinates(latitude: 46.6242, longitude: 8.0414)
            let relaunched = makeStore(defaults, geocode: place)
            await waitUntil { relaunched.timeZoneSource == .coordinates }
            #expect(relaunched.coordinateTimeZoneIdentifier == "Europe/Zurich")
            #expect(relaunched.displayName == "46.6242°, 8.0414°")
        }
    }

    // MARK: - Test host

    @Test func unitTestsRunInAHostThatStaysQuiet() {
        // The app hosting these tests shows nothing, asks for no location and fetches nothing.
        #expect(PhotoProApp.hostsUnitTests)
    }
}
