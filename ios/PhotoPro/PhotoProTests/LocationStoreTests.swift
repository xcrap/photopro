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
            location.setLocation(lat: 40.7628, lon: -74.006, name: "Manual")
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
            location.setLocation(lat: 37.741, lon: -25.6756, name: "Manual")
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
            location.setLocation(lat: 40.7628, lon: -74.006, name: "Manual")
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
            // The first fix after launch always moves the location, even by a few metres.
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
            location.setLocation(lat: 40.7628, lon: -74.006, name: "Manual")
            #expect(location.timeZoneIdentifier == "America/New_York")
            location.applyForecastTimeZone("America/Chicago", latitude: 40.7628, longitude: -74.006)
            #expect(location.timeZoneIdentifier == "America/Chicago")
            #expect(location.timeZoneSource == .forecast)

            // The forecast's zone can stand in after a short move, but a provisional zone is not
            // kept through a second move.
            location.setLocation(lat: 40.8, lon: -74.006, name: "Manual")
            #expect(location.timeZoneIdentifier == "America/Chicago")
            location.setLocation(lat: 40.81, lon: -74.006, name: "Manual")
            #expect(location.timeZoneIdentifier == nil)
            #expect(location.isResolvingTimeZone)
            await waitUntil { !location.isResolvingTimeZone }
            #expect(location.timeZoneIdentifier == nil)
        }
    }

    @Test func forecastZoneIsNeverSavedWithAPlace() async throws {
        try await withDefaults { defaults in
            let location = makeStore(defaults)
            location.setLocation(lat: 37.741, lon: -25.6756, name: "Manual")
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
            location.setLocation(lat: 37.741, lon: -25.6756, name: "Manual")
            await waitUntil { location.timeZoneSource == .coordinates }
            #expect(location.savedLocations.first?.timeZoneIdentifier == "Atlantic/Azores")
        }
    }

    // MARK: - Place name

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
            location.setLocation(lat: 37.7410, lon: -25.6756, name: "Manual", timeZoneIdentifier: "Atlantic/Azores")
            location.useMapPoint(latitude: 37.7413, longitude: -25.6756)
            await waitUntil { location.displayName == "Ponta Delgada" }
            #expect(location.displayName == "Ponta Delgada")
        }
    }

    // MARK: - Test host

    @Test func unitTestsRunInAHostThatStaysQuiet() {
        // The app hosting these tests shows nothing, asks for no location and fetches nothing.
        #expect(PhotoProApp.hostsUnitTests)
    }
}
