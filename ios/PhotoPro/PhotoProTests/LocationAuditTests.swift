import Foundation
import MapKit
import Synchronization
import Testing
@testable import PhotoPro

@MainActor
struct LocationAuditTests {
    private let delayedPlace = PlaceResult(name: "Lisbon", subtitle: "Portugal", latitude: 38.72,
                                          longitude: -9.14, timeZoneIdentifier: "Europe/Lisbon")

    private func withLocation(_ body: (LocationStore) async throws -> Void) async throws {
        let suite = "LocationAuditTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await body(LocationStore(defaults: defaults, usesGPS: false, reverseGeocode: { _, _ in nil }))
    }

    @Test func nearbyPinsShareWeatherButHaveIndependentSkylines() async throws {
        try await withLocation { location in
            let calls = Mutex(0)
            let horizon = HorizonStore { lat, lon in
                calls.withLock { $0 += 1 }
                // Synthetic ridge south of the second pin.
                let angle: Float = lat < 37.741 ? 25 : -0.039
                return HorizonProfile(latitude: lat, longitude: lon, elevation: 0,
                                      angles: [angle], distances: [80], sea: [false])
            }
            location.useMapPoint(latitude: 37.74051, longitude: -25.6756)
            let weather = location.coordinateKey
            let south = location.terrainKey
            await horizon.load(latitude: location.latitude, longitude: location.longitude)
            let first = try #require(horizon.profile(for: south))
            #expect(first.skyline(atAzimuth: 60) == 25)

            location.useMapPoint(latitude: 37.74149, longitude: -25.6756)
            let north = location.terrainKey
            #expect(location.coordinateKey == weather)
            #expect(north != south)
            #expect(horizon.profile(for: north) == nil)
            await horizon.load(latitude: location.latitude, longitude: location.longitude)
            let second = try #require(horizon.profile(for: north))
            #expect(second.latitude == location.latitude)
            #expect(second.skyline(atAzimuth: 60) < 0)

            let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
            let day = try Date("2027-06-21T12:00:00Z", strategy: .iso8601)
            let lateRise = try #require(TerrainHorizon.light(.sun, on: day, profile: first, timeZone: zone).first)
            let earlyRise = try #require(TerrainHorizon.light(.sun, on: day, profile: second, timeZone: zone).first)
            #expect(lateRise.timeIntervalSince(earlyRise) > 3600)

            // Changing the time and returning to the earlier pin both reuse existing profiles.
            await horizon.load(latitude: north.latitude, longitude: north.longitude, now: day)
            #expect(horizon.profile(for: north)?.id == second.id)
            await horizon.load(latitude: south.latitude, longitude: south.longitude, now: day)
            #expect(horizon.profile(for: south)?.id == first.id)
            #expect(calls.withLock { $0 } == 2)
        }
    }

    @Test func aDelayedSearchCannotReplaceASavedLocationOrDisableGPS() async throws {
        try await withLocation { location in
            let model = PlaceSearchModel()
            let pending = model.beginSelection(in: location, apply: location.useSearchedPlace)
            #expect(model.isSearching)
            location.useSavedLocation(SavedLocation(id: "A", name: "Furnas", latitude: 37.77,
                                                    longitude: -25.31, timeZoneIdentifier: "Atlantic/Azores"))
            pending(.success(delayedPlace))
            #expect(!model.isSearching)
            #expect(location.displayName == "Furnas")
            #expect(location.timeZoneIdentifier == "Atlantic/Azores")

            let other = model.beginSelection(in: location, apply: location.useSearchedPlace)
            location.setGpsEnabled(true)
            other(.success(delayedPlace))
            #expect(location.gpsEnabled)
            #expect(location.displayName == "Furnas")
        }
    }

    @Test func aGpsFixDoesNotDiscardThePlaceTheUserTapped() async throws {
        try await withLocation { location in
            let model = PlaceSearchModel()
            location.gpsStatus = .requesting
            let tapped = model.beginSelection(in: location, apply: location.useSearchedPlace)
            location.handleLocationUpdate(latitude: 46.6242, longitude: 8.0414, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(location.latitude == 46.6242)
            tapped(.success(delayedPlace))
            #expect(location.displayName == "Lisbon")
            #expect(!location.gpsEnabled)

            // Asking for GPS after the tap is the later choice.
            let earlier = model.beginSelection(in: location, apply: location.useSearchedPlace)
            location.setGpsEnabled(true)
            location.handleLocationUpdate(latitude: 46.6242, longitude: 8.0414, accuracy: 10, takenAt: Date(), approximate: false)
            earlier(.success(delayedPlace))
            #expect(location.gpsEnabled)
            #expect(location.latitude == 46.6242)
        }
    }

    @Test func onlyTheActiveSelectionCanApplyItsResult() async throws {
        try await withLocation { location in
            let model = PlaceSearchModel()
            let edited = model.beginSelection(in: location, apply: location.useSearchedPlace)
            model.query = " "
            edited(.success(delayedPlace))
            #expect(location.gpsEnabled)
            #expect(!model.isSearching)

            let dismissed = model.beginSelection(in: location, apply: location.useSearchedPlace)
            model.cancelSelection()
            let current = model.beginSelection(in: location, apply: location.useSearchedPlace)
            dismissed(.failure(URLError(.notConnectedToInternet)))
            #expect(model.feedback == nil)
            #expect(model.isSearching)
            current(.success(delayedPlace))
            #expect(!model.isSearching)
            #expect(location.displayName == "Lisbon")
        }
    }

    @Test func emptySearchGuidanceClearsWhenResultsReturn() {
        let model = PlaceSearchModel()
        model.receive([])
        let message = model.feedback
        #expect(message?.contains("try a nearby town") == true)
        model.fail(MKError(.placemarkNotFound))
        #expect(model.feedback == message)
        model.receive([SampleCompletion()])
        #expect(model.feedback == nil)
        #expect(model.suggestions.map(\.title) == ["Ponta Delgada"])
        model.fail(URLError(.notConnectedToInternet))
        #expect(model.feedback?.contains("connection") == true)
        #expect(model.suggestions.isEmpty)
    }
}

private final class SampleCompletion: MKLocalSearchCompletion {
    override var title: String { "Ponta Delgada" }
    override var subtitle: String { "Portugal" }
}
