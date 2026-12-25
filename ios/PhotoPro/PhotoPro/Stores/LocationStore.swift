import Foundation
import CoreLocation
import MapKit
import Observation
import UIKit

private let defaultLatitude = 40.7128
private let defaultLongitude = -74.006
private let defaultZone = "America/New_York"
private let defaultName = "New York, NY"

private let storageKey = "photopro-location"
/// A copy of the last stored data that could not be read in full, kept before it is overwritten.
private let backupKey = "photopro-location-backup"

/// A move shorter than this keeps the previous zone, and for GPS the previous name, until the new
/// location's own are known.
private let provisionalZoneDistance: CLLocationDistance = 20_000
/// A GPS fix older than this is refreshed when the app returns to the foreground.
private let staleFixAge: TimeInterval = 10 * 60
/// A refreshed fix this close to the shown spot is the same place.
private let sameSpotDistance: CLLocationDistance = 150
/// A GPS fix less accurate than this only gives the area, as with Precise Location off.
private let roughAccuracy: CLLocationAccuracy = 500

@MainActor
@Observable
final class LocationStore {
    /// What reverse geocoding found for a coordinate. Either part can be missing (open sea).
    struct ReverseGeocode: Sendable {
        var timeZoneIdentifier: String?
        var placeName: String?
    }

    typealias ReverseGeocoder = @MainActor (_ latitude: Double, _ longitude: Double) async -> ReverseGeocode?

    var latitude: Double = defaultLatitude
    var longitude: Double = defaultLongitude
    var name: String? = defaultName
    var gpsEnabled: Bool = true
    var gpsStatus: GpsStatus = .idle
    /// A place search may finish after a new location choice, even one at the same coordinates.
    /// A GPS fix is not a choice: it never replaces a search result the user has just tapped.
    @ObservationIgnored private(set) var selectionRevision = 0
    /// Counts the GPS fixes that moved the location, so the map can follow them.
    private(set) var gpsMoves = 0
    var savedLocations: [SavedLocation] = []

    /// IANA time zone of the current location; `nil` until known.
    private(set) var timeZoneIdentifier: String? = defaultZone
    /// Where `timeZoneIdentifier` came from. A zone found from the coordinates themselves (reverse
    /// geocoding, a searched place, a saved location) wins over the forecast's. `.unknown` with a
    /// zone is a provisional zone kept from a nearby previous location until the new one is known.
    private(set) var timeZoneSource: TimeZoneSource = .coordinates
    /// Reverse geocoding of the current coordinates has not finished yet.
    private var geocodePending = false
    /// The shown GPS spot came from a fix with Precise Location off, or from a rough one.
    private var approximateFix = false
    /// The shown location is a GPS fix, not the default or a place the user picked.
    private var isGpsLocation = false
    /// Typed coordinates stay unnamed even if reverse geocoding finds a town.
    private var isManual = false
    /// Where the looked-up `name` was found, if it was. After a GPS move nearby it stands in until the
    /// new spot has a name: without a signal, "Sintra" says more in an alert than coordinates.
    private var nameSpot: Spot?

    struct Spot: Codable, Sendable {
        var latitude: Double
        var longitude: Double
        var key: String { LocationKey.make(latitude: latitude, longitude: longitude) }
    }

    enum TimeZoneSource: String, Codable, Sendable {
        case coordinates
        case forecast
        case unknown
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var isRead = false
    @ObservationIgnored private let usesGPS: Bool
    @ObservationIgnored private let reverseGeocode: ReverseGeocoder
    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private var locationDelegate: LocationDelegate?
    @ObservationIgnored private var geocodeTask: Task<Void, Never>?
    /// Whether the reverse-geocoded place name should replace the current name.
    @ObservationIgnored private var nameFromGeocoding = false
    /// When the last GPS fix was taken.
    @ObservationIgnored private var lastFix: Date?
    /// The user asked for the GPS position, so the next fix moves the pin even by a few metres.
    @ObservationIgnored private var wantsExactFix = false

    /// The location's time zone, falling back to the device's (ALGORITHM.md → "Time Zones").
    var timeZone: TimeZone {
        timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    /// No zone is known yet and reverse geocoding is still looking for one. The device's zone only
    /// stands in meanwhile, so the annual scan waits and Home does not warn about device time.
    var isResolvingTimeZone: Bool {
        timeZoneIdentifier == nil && geocodePending
    }

    /// The zone was kept from a nearby spot and nothing has confirmed it for this one.
    var isTimeZoneUnconfirmed: Bool {
        timeZoneIdentifier != nil && timeZoneSource == .unknown && !geocodePending
    }

    /// Terrain still uses the last GPS position while a new reading is pending or unavailable.
    var isApproximate: Bool {
        isGpsLocation && approximateFix
    }

    var displayName: String {
        realName ?? String(format: "%.4f°, %.4f°", latitude, longitude)
    }

    /// Alerts and widgets can appear on the Lock Screen. Keep the coordinate fallback in the app.
    var publicPlaceName: String {
        SavedLocation.publicName(name ?? "", fallback: gpsEnabled && isGpsLocation ? "Current location" : "Selected location")
    }

    private var realName: String? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return name
    }

    /// The shown name, or the coordinates in its place, is about to be replaced.
    var isResolvingName: Bool { geocodePending && nameFromGeocoding && needsPlaceName }

    /// No name was found for this spot yet: there is none, or it is that of a spot nearby. Typed
    /// coordinates stay as they are.
    private var needsPlaceName: Bool {
        guard realName != nil else { return !isManual }
        return nameSpot.map { $0.key != coordinateKey } ?? false
    }

    var statusDescription: String {
        guard gpsEnabled else { return "Selected location" }
        switch gpsStatus {
        case .idle, .requesting: return "Finding GPS location"
        case .granted: return isApproximate ? "Approximate location" : "GPS location"
        case .denied: return "GPS access denied"
        case .error: return "GPS unavailable"
        }
    }

    /// Coordinates rounded to 3 decimals (same key as the weather cache).
    var coordinateKey: String {
        LocationKey.make(latitude: latitude, longitude: longitude)
    }

    var terrainKey: TerrainKey {
        TerrainKey(latitude: latitude, longitude: longitude)
    }

    /// - Parameters:
    ///   - file: see `StoredData`.
    ///   - usesGPS: `false` never asks for location access or a fix (the app hosting unit tests).
    ///   - reverseGeocode: finds the time zone and place name of coordinates (MapKit by default).
    init(
        defaults: UserDefaults = .standard, storedIn file: URL? = nil, usesGPS: Bool = true,
        reverseGeocode: @escaping ReverseGeocoder = LocationStore.mapKitReverseGeocode
    ) {
        self.defaults = defaults
        self.file = file
        self.usesGPS = usesGPS
        self.reverseGeocode = reverseGeocode
        readStored()
        if usesGPS {
            let delegate = LocationDelegate(store: self)
            locationDelegate = delegate
            locationManager.delegate = delegate
            locationManager.desiredAccuracy = kCLLocationAccuracyBest

            // The delegate delivers the initial authorization state. Start just
            // one GPS request, even when access was granted on a previous launch. Access is
            // asked for by `refreshIfStale`: iOS ignores that until the app is on screen.
            if gpsEnabled, locationManager.authorizationStatus != .notDetermined { gpsStatus = .requesting }
        }
    }

    /// MapKit reverse geocoding. A locality reads better than a postcode or street number.
    static let mapKitReverseGeocode: ReverseGeocoder = { latitude, longitude in
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)),
              let item = (try? await request.mapItems)?.first else { return nil }
        return ReverseGeocode(
            timeZoneIdentifier: item.timeZone?.identifier,
            placeName: placeName(in: [
                item.addressRepresentations?.cityWithContext, item.addressRepresentations?.cityName, item.name
            ])
        )
    }

    /// The first that says something. Far from any town MapKit gives an empty city and a name.
    nonisolated static func placeName(in names: [String?]) -> String? {
        names.lazy.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    // MARK: - Location Management

    /// Set the current location to a place the user chose.
    ///
    /// Time zone order (ALGORITHM.md → "Time Zones"): a zone from the coordinates themselves (passed in
    /// for searched/saved places, else reverse geocoding), then the forecast's, then the device's.
    /// Reverse geocoding runs only when the 3-decimal location key changes, never on GPS jitter.
    /// A move of under 20 km keeps the previous zone as a provisional one until then.
    /// - Parameters:
    ///   - timeZoneIdentifier: a zone known for these coordinates (searched place, saved location).
    ///   - resolveName: replace `name` with the reverse-geocoded place name when it arrives.
    func setLocation(lat: Double, lon: Double, name: String? = nil, timeZoneIdentifier: String? = nil, resolveName: Bool = false) {
        selectionRevision += 1
        isGpsLocation = false
        move(lat: lat, lon: lon, name: name, timeZoneIdentifier: timeZoneIdentifier, resolveName: resolveName)
    }

    /// - Parameter nameSpot: where `name` was looked up, when that was elsewhere or earlier.
    private func move(
        lat: Double, lon: Double, name: String?, nameSpot: Spot? = nil, timeZoneIdentifier: String? = nil,
        resolveName: Bool, manual: Bool = false
    ) {
        let newKey = LocationKey.make(latitude: lat, longitude: lon)
        let coordinatesChanged = newKey != coordinateKey
        let previousName = realName, previousSpot = self.nameSpot
        let distance = CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: lat, longitude: lon))

        latitude = lat
        longitude = lon
        self.name = name
        self.nameSpot = nameSpot
        isManual = manual
        if !resolveName { nameFromGeocoding = false }

        if let timeZoneIdentifier, TimeZone(identifier: timeZoneIdentifier) != nil {
            self.timeZoneIdentifier = timeZoneIdentifier
            timeZoneSource = .coordinates
            if coordinatesChanged || resolveName {
                cancelReverseGeocode()
                if resolveName { scheduleReverseGeocode(resolveName: true) }
            }
        } else if coordinatesChanged {
            if let saved = savedLocations.first(where: {
                LocationKey.make(latitude: $0.latitude, longitude: $0.longitude) == newKey && $0.timeZoneIdentifier != nil
            }) {
                self.timeZoneIdentifier = saved.timeZoneIdentifier
                timeZoneSource = .coordinates
                cancelReverseGeocode()
                if resolveName { scheduleReverseGeocode(resolveName: true) }
            } else {
                // After a short move, keep the zone found for the previous coordinates instead of
                // the device's while the new one is looked up. A provisional zone is not kept again.
                if timeZoneSource == .unknown || distance >= provisionalZoneDistance {
                    self.timeZoneIdentifier = nil
                }
                timeZoneSource = .unknown
                scheduleReverseGeocode(resolveName: resolveName)
            }
        } else if resolveName {
            // The same spot, such as a nudged pin: keep its name, or look one up.
            if let previousName {
                self.name = previousName
                self.nameSpot = previousSpot
            }
            if needsPlaceName { scheduleReverseGeocode(resolveName: true) }
        }
        saveToStorage()
    }

    /// Looks the time zone or the name up again after a lookup that found none, as without a signal.
    func retryPlaceLookup() {
        guard !geocodePending, timeZoneSource != .coordinates || needsPlaceName else { return }
        scheduleReverseGeocode(resolveName: needsPlaceName)
    }

    private func cancelReverseGeocode() {
        geocodeTask?.cancel()
        geocodePending = false
    }

    /// Reverse-geocode the current coordinates (debounced, so a dragged pin geocodes once it settles)
    /// for the time zone and, optionally, the place name.
    private func scheduleReverseGeocode(resolveName: Bool) {
        geocodeTask?.cancel()
        nameFromGeocoding = resolveName
        geocodePending = true
        let lat = latitude
        let lon = longitude
        let key = coordinateKey
        let reverseGeocode = reverseGeocode
        geocodeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let result = await reverseGeocode(lat, lon)
            guard let self, !Task.isCancelled, self.coordinateKey == key else { return }
            self.geocodePending = false
            if let zone = result?.timeZoneIdentifier {
                self.applyTimeZone(zone, source: .coordinates, key: key)
            }
            if self.nameFromGeocoding, let placeName = result?.placeName {
                self.name = placeName
                self.nameSpot = Spot(latitude: lat, longitude: lon)
                self.saveToStorage()
            }
        }
    }

    /// Record the time zone reported by the forecast for `latitude`/`longitude`. Used only until a
    /// zone from the coordinates is known, and ignored if that is no longer the current location.
    func applyForecastTimeZone(_ identifier: String, latitude: Double, longitude: Double) {
        guard timeZoneSource != .coordinates else { return }
        applyTimeZone(identifier, source: .forecast, key: LocationKey.make(latitude: latitude, longitude: longitude))
    }

    /// Store a zone for the current location. A zone found from the coordinates is also stored on any
    /// saved location with the same coordinates; the forecast's never is, since a saved zone is trusted.
    private func applyTimeZone(_ identifier: String, source: TimeZoneSource, key: String) {
        guard TimeZone(identifier: identifier) != nil, key == coordinateKey else { return }
        var changed = false
        if timeZoneIdentifier != identifier || timeZoneSource != source {
            timeZoneIdentifier = identifier
            timeZoneSource = source
            changed = true
        }
        for index in savedLocations.indices
        where source == .coordinates
            && LocationKey.make(latitude: savedLocations[index].latitude, longitude: savedLocations[index].longitude) == key
            && savedLocations[index].timeZoneIdentifier != identifier {
            savedLocations[index].timeZoneIdentifier = identifier
            changed = true
        }
        if changed { saveToStorage() }
    }

    func setGpsEnabled(_ enabled: Bool) {
        selectionRevision += 1
        gpsEnabled = enabled
        saveToStorage()
        if enabled {
            requestLocation()
        } else {
            locationManager.stopUpdatingLocation()
            gpsStatus = .idle
        }
    }

    func useSavedLocation(_ saved: SavedLocation) {
        setGpsEnabled(false)
        setLocation(lat: saved.latitude, lon: saved.longitude, name: saved.name, timeZoneIdentifier: saved.timeZoneIdentifier)
    }

    /// Use a place picked from search (its MapKit time zone, if known, is authoritative).
    func useSearchedPlace(_ place: PlaceResult) {
        setGpsEnabled(false)
        setLocation(lat: place.latitude, lon: place.longitude, name: place.name, timeZoneIdentifier: place.timeZoneIdentifier)
    }

    /// Move the location to a point picked on the map; the place name comes from reverse geocoding.
    func useMapPoint(latitude: Double, longitude: Double) {
        setGpsEnabled(false)
        setLocation(lat: latitude, lon: longitude, resolveName: true)
    }

    func useManualCoordinates(latitude: Double, longitude: Double) {
        setGpsEnabled(false)
        isGpsLocation = false
        move(lat: latitude, lon: longitude, name: nil, resolveName: false, manual: true)
    }

    /// The current time zone if it was found from the coordinates (worth saving with a place).
    var coordinateTimeZoneIdentifier: String? {
        timeZoneSource == .coordinates ? timeZoneIdentifier : nil
    }

    func resetToDefault() {
        latitude = defaultLatitude
        longitude = defaultLongitude
        name = defaultName
        nameSpot = nil
        isManual = false
        isGpsLocation = false
        cancelReverseGeocode()
        timeZoneIdentifier = defaultZone
        timeZoneSource = .coordinates
        gpsEnabled = true
        gpsStatus = .idle
        savedLocations = []
        saveToStorage()
        requestLocation()
    }

    // MARK: - Saved Locations

    /// Two pins can share a forecast and time zone while having different skylines.
    func isSaved(latitude: Double, longitude: Double) -> Bool {
        savedLocations.contains { $0.latitude == latitude && $0.longitude == longitude }
    }

    private func isCurrentSpot(_ saved: SavedLocation) -> Bool {
        saved.latitude == latitude && saved.longitude == longitude
    }

    func addSavedLocation(name: String, latitude: Double, longitude: Double, timeZoneIdentifier: String? = nil) {
        let location = SavedLocation(
            id: UUID().uuidString,
            name: name,
            latitude: latitude,
            longitude: longitude,
            timeZoneIdentifier: timeZoneIdentifier
        )
        savedLocations.append(location)
        // The spot on screen takes the name it was just given. A GPS position keeps the name of its place.
        if !gpsEnabled, isCurrentSpot(location) { rename(to: name) }
        saveToStorage()
    }

    func updateSavedLocation(id: String, name: String, latitude: Double, longitude: Double) {
        if let index = savedLocations.firstIndex(where: { $0.id == id }) {
            let old = savedLocations[index]
            let sameZoneKey = old.key == LocationKey.make(latitude: latitude, longitude: longitude)
            savedLocations[index] = SavedLocation(
                id: id,
                name: name,
                latitude: latitude,
                longitude: longitude,
                timeZoneIdentifier: sameZoneKey ? old.timeZoneIdentifier : nil
            )
            // The place in use follows the change. A GPS position only takes the new name.
            if self.name == old.name, isCurrentSpot(old) {
                if !gpsEnabled {
                    setLocation(lat: latitude, lon: longitude, name: name, timeZoneIdentifier: savedLocations[index].timeZoneIdentifier)
                } else if isCurrentSpot(savedLocations[index]) {
                    rename(to: name)
                }
            }
            saveToStorage()
        }
    }

    private func rename(to name: String) {
        self.name = name
        isManual = false
        nameSpot = nil
        nameFromGeocoding = false
    }

    func removeSavedLocation(id: String) {
        savedLocations.removeAll { $0.id == id }
        saveToStorage()
    }

    // MARK: - GPS

    /// The user asked for the GPS position (the switch, Use GPS, Try GPS again).
    func requestLocation() {
        selectionRevision += 1
        wantsExactFix = true
        startGps()
    }

    private func startGps() {
        guard gpsEnabled, usesGPS else { return }
        gpsStatus = .requesting

        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            locationManager.desiredAccuracy = kCLLocationAccuracyBest
            locationManager.requestLocation()
        case .denied, .restricted:
            gpsStatus = .denied
        @unknown default:
            gpsStatus = .error
        }
    }

    /// On return to the foreground, replace a GPS fix older than ten minutes. The request is quiet:
    /// the status and the GPS controls keep showing the last fix until the new one arrives, and a
    /// failure keeps it. This also asks for access: the first time, and after an expired one-time grant.
    func refreshIfStale(now: Date = Date()) {
        guard gpsEnabled, usesGPS else { return }
        switch locationManager.authorizationStatus {
        case .notDetermined:
            startGps()
        case .authorizedWhenInUse, .authorizedAlways:
            if gpsStatus == .idle {
                startGps()
                return
            }
            guard gpsStatus == .granted || gpsStatus == .error, isFixStale(now: now) else { return }
            // A coarser fix is enough and arrives sooner: one near the shown spot changes nothing.
            locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            locationManager.requestLocation()
        default:
            break
        }
    }

    func isFixStale(now: Date) -> Bool {
        guard let lastFix else { return true }
        // A clock correction can put the last reading in the future.
        return !(0..<staleFixAge).contains(now.timeIntervalSince(lastFix))
    }

    // GPS callbacks (from `LocationDelegate`). They never touch the location while GPS is off.

    fileprivate func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        guard gpsEnabled else { return }
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            // iOS also reports the initial authorization on a cold background refresh.
            // Let the first active scene request that fix instead.
            guard UIApplication.shared.applicationState != .background else {
                gpsStatus = .idle
                return
            }
            gpsStatus = .requesting
            locationManager.desiredAccuracy = kCLLocationAccuracyBest
            locationManager.requestLocation()
        case .denied, .restricted:
            gpsStatus = .denied
        case .notDetermined:
            // A one-time grant has expired, so the location is no longer a current GPS fix. Ask
            // again while the app is in use; otherwise `refreshIfStale` asks on the next return.
            if gpsStatus == .granted {
                gpsStatus = .idle
                if UIApplication.shared.applicationState == .active { startGps() }
            }
        default:
            break
        }
    }

    func handleLocationUpdate(
        latitude lat: Double, longitude lon: Double, accuracy: CLLocationAccuracy, takenAt timestamp: Date, approximate: Bool
    ) {
        guard gpsEnabled else { return }
        // Core Location marks coordinates it could not determine with a negative accuracy.
        guard accuracy >= 0 else { return handleLocationError() }
        gpsStatus = .granted
        let isRough = accuracy > roughAccuracy
        let staysOnSameSpot = isGpsLocation && !wantsExactFix
        wantsExactFix = false

        // A fix that lands beside the shown GPS spot is the same place, also on the next launch. Moving
        // to it would look up the name again and reload the weather, the terrain and the annual scan
        // for nothing.
        let distance = CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: lat, longitude: lon))
        if staysOnSameSpot, Self.isSameSpot(distance: distance, accuracy: accuracy) {
            // A rough fix near the shown spot does not make that one worse, nor better.
            if approximate || !isRough, approximateFix != approximate {
                approximateFix = approximate
                saveToStorage()
            }
            // A coarse fix cannot tell a real move from its own error: ask again on the next return.
            if approximate || accuracy <= sameSpotDistance { lastFix = timestamp }
            if needsPlaceName, !geocodePending { scheduleReverseGeocode(resolveName: true) }
            return
        }
        // A rough fix counts until the next return, which asks for a better one.
        lastFix = isRough && !approximate ? nil : timestamp
        approximateFix = approximate || isRough
        isGpsLocation = true
        if distance > 0 { gpsMoves += 1 }

        // Same 3-decimal key: keep the name and time zone (no reverse geocoding on jitter).
        let sameKey = LocationKey.make(latitude: lat, longitude: lon) == coordinateKey
        let keepsName = sameKey || nameSpot.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
                .distance(from: CLLocation(latitude: lat, longitude: lon)) < provisionalZoneDistance
        } ?? false
        move(lat: lat, lon: lon, name: keepsName ? realName : nil, nameSpot: keepsName ? nameSpot : nil,
             resolveName: !sameKey || isManual || needsPlaceName)
    }

    /// Whether a GPS fix `distance` metres from the shown GPS spot leaves the location alone:
    /// within the fix's own accuracy, and never less than 150 m.
    nonisolated static func isSameSpot(distance: CLLocationDistance, accuracy: CLLocationAccuracy) -> Bool {
        distance <= max(accuracy, sameSpotDistance)
    }

    fileprivate func handleLocationError() {
        guard gpsEnabled, gpsStatus == .requesting else { return }
        gpsStatus = .error
    }

    // MARK: - Persistence

    fileprivate struct StoredState: Codable {
        var latitude: Double
        var longitude: Double
        var name: String?
        var gpsEnabled: Bool
        var savedLocations: [SavedLocation]
        var timeZoneIdentifier: String?
        var timeZoneSource: TimeZoneSource?
        /// Missing in data from earlier builds, where a GPS spot cannot be told from a picked one.
        var isGpsLocation: Bool?
        var approximateFix: Bool?
        var isManual: Bool?
        /// Missing in data from earlier builds and for a name that was not looked up.
        var nameSpot: Spot?
        /// Something in the stored data could not be read, so the next save would lose it.
        var isLossy = false

        fileprivate enum CodingKeys: String, CodingKey {
            case latitude, longitude, name, gpsEnabled, savedLocations, timeZoneIdentifier, timeZoneSource,
                 isGpsLocation, approximateFix, isManual, nameSpot
        }
    }

    private func saveToStorage() {
        guard isRead else { return }
        let state = StoredState(
            latitude: latitude,
            longitude: longitude,
            name: name,
            gpsEnabled: gpsEnabled,
            savedLocations: savedLocations,
            timeZoneIdentifier: timeZoneIdentifier,
            timeZoneSource: timeZoneSource,
            isGpsLocation: isGpsLocation,
            approximateFix: isGpsLocation && approximateFix,
            isManual: isManual,
            nameSpot: nameSpot
        )
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: storageKey)
        }
    }

    /// Reads the stored places, unless that is done. Nothing is saved before it succeeds.
    /// - Returns: `false` while they are locked (see `StoredData`).
    @discardableResult
    func readStored() -> Bool {
        guard !isRead else { return true }
        let stored: Any?
        do { stored = try StoredData.value(forKey: storageKey, in: defaults, file: file) } catch { return false }
        isRead = true
        if let data = stored as? Data { load(data) }
        retryPlaceLookup()
        return true
    }

    private func load(_ data: Data) {
        let state = try? JSONDecoder().decode(StoredState.self, from: data)
        if state == nil || state?.isLossy == true {
            // The next save replaces what could not be read: keep a copy of the original first.
            defaults.set(data, forKey: backupKey)
        }
        guard let state else { return }
        latitude = state.latitude
        longitude = state.longitude
        name = state.name
        nameSpot = state.nameSpot
        gpsEnabled = state.gpsEnabled
        savedLocations = state.savedLocations
        isGpsLocation = state.isGpsLocation ?? false
        // An older GPS spot has no accuracy record. A good fix can confirm it.
        approximateFix = isGpsLocation && (state.approximateFix ?? true)
        isManual = state.isManual ?? false
        // Earlier builds used these names as placeholders. Keep an actual saved or looked-up name.
        if state.isManual == nil, nameSpot == nil, name == "Manual" || name == "Dropped pin",
           !savedLocations.contains(where: { isCurrentSpot($0) && $0.name == name }) {
            isManual = name == "Manual"
            name = nil
        }
        if latitude == defaultLatitude, longitude == defaultLongitude, state.timeZoneIdentifier == nil {
            timeZoneIdentifier = defaultZone
            timeZoneSource = .coordinates
        } else {
            timeZoneIdentifier = state.timeZoneIdentifier
            timeZoneSource = state.timeZoneIdentifier == nil ? .unknown : (state.timeZoneSource ?? .forecast)
        }
        // A GPS fix can have come in while the data was locked. It was not for this place.
        cancelReverseGeocode()
        lastFix = nil
        if !gpsEnabled { gpsStatus = .idle }
    }
}

/// Lenient, so that data from an older or newer build never loses every saved place: a missing or
/// unreadable value keeps its default, an unknown time zone source is dropped (the zone is then
/// checked again), and each saved location is read on its own. Extra fields are ignored.
extension LocationStore.StoredState {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var lossy = false
        let latitude = container.lenient(Double.self, forKey: .latitude, lossy: &lossy)
        let longitude = container.lenient(Double.self, forKey: .longitude, lossy: &lossy)
        if let latitude, let longitude {
            self.latitude = latitude
            self.longitude = longitude
            name = container.lenient(String.self, forKey: .name, lossy: &lossy)
            timeZoneIdentifier = container.lenient(String.self, forKey: .timeZoneIdentifier, lossy: &lossy)
            timeZoneSource = container.lenient(LocationStore.TimeZoneSource.self, forKey: .timeZoneSource, lossy: &lossy)
            isGpsLocation = container.lenient(Bool.self, forKey: .isGpsLocation, lossy: &lossy)
            approximateFix = container.lenient(Bool.self, forKey: .approximateFix, lossy: &lossy)
            isManual = container.lenient(Bool.self, forKey: .isManual, lossy: &lossy)
            nameSpot = container.lenient(LocationStore.Spot.self, forKey: .nameSpot, lossy: &lossy)
        } else {
            // Without its coordinates, the current location (not the saved ones) is the default.
            self.latitude = defaultLatitude
            self.longitude = defaultLongitude
            name = defaultName
            lossy = true
        }
        gpsEnabled = container.lenient(Bool.self, forKey: .gpsEnabled, lossy: &lossy) ?? true
        let saved = container.lenient([Lenient<SavedLocation>].self, forKey: .savedLocations, lossy: &lossy) ?? []
        savedLocations = saved.compactMap(\.value)
        if savedLocations.count < saved.count { lossy = true }
        isLossy = lossy
    }
}

/// An array element decoded on its own: `nil` if it cannot be read, leaving the other elements.
private struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? decoder.singleValueContainer().decode(Value.self)
    }
}

private extension KeyedDecodingContainer {
    /// The value, `nil` if it is missing, or `nil` with `lossy` set if it is present but unreadable.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key, lossy: inout Bool) -> T? {
        do {
            return try decodeIfPresent(type, forKey: key)
        } catch {
            lossy = true
            return nil
        }
    }
}

// MARK: - CLLocationManager Delegate

/// Core Location calls back on the thread that created the manager (main). The callbacks extract
/// Sendable values and hop to the main actor; the store decides whether to use them.
@MainActor
private final class LocationDelegate: NSObject, CLLocationManagerDelegate {
    weak var store: LocationStore?

    init(store: LocationStore) {
        self.store = store
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        let accuracy = location.horizontalAccuracy
        let timestamp = location.timestamp
        let approximate = manager.accuracyAuthorization == .reducedAccuracy
        Task { @MainActor [weak self] in
            self?.store?.handleLocationUpdate(
                latitude: lat, longitude: lon, accuracy: accuracy, takenAt: timestamp, approximate: approximate
            )
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.store?.handleLocationError()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.store?.handleAuthorizationChange(status)
        }
    }
}
