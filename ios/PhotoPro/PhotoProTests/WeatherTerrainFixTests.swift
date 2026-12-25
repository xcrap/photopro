import CoreLocation
import Foundation
import Synchronization
import Testing
@testable import PhotoPro

// MARK: - Terrain ray march

struct TerrainRayMarchTests {
    /// Measured ground around a point: 3 × 3 tiles at zoom 12, 5 × 5 at zoom 10 and 7 × 7 at zoom 8.
    /// `nil` metres is a mosaic whose tiles all failed. `peak` raises a 9 × 3 pixel block to 3,000 m.
    /// Longitudes stay continuous past ±180°, as the loader keeps them.
    private func mosaic(zoom: Int, around latitude: Double, _ longitude: Double, metres: Int16? = 0,
                        peak: (latitude: Double, longitude: Double)? = nil) -> ElevationMosaic {
        let radius = zoom == 12 ? 1 : (zoom == 10 ? 2 : 3)
        let side = 2 * radius + 1
        let x0 = Int(floor(ElevationMosaic.worldX(longitude, zoom: zoom) / 256)) - radius
        let y0 = Int(floor(ElevationMosaic.worldY(latitude, zoom: zoom) / 256)) - radius
        let stride = side * 256
        var data = [Int16](repeating: metres ?? ElevationMosaic.missing, count: stride * stride)
        if let peak {
            let px = Int(floor(ElevationMosaic.worldX(peak.longitude, zoom: zoom))) - x0 * 256
            let py = Int(floor(ElevationMosaic.worldY(peak.latitude, zoom: zoom))) - y0 * 256
            for row in (py - 1)...(py + 1) {
                for col in (px - 4)...(px + 4) { data[row * stride + col] = 3_000 }
            }
        }
        return ElevationMosaic(zoom: zoom, x0: x0, y0: y0, cols: side, rows: side, data: data,
                               loadedTiles: metres == nil ? 0 : side * side)
    }

    /// A point along a great circle, with its longitude unwrapped next to the observer's.
    private func destination(_ latitude: Double, _ longitude: Double, bearing: Double, meters: Double) -> (latitude: Double, longitude: Double) {
        let point = Geodesy.destination(from: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                                        bearing: bearing, meters: meters)
        var lon = point.longitude
        if lon - longitude > 180 { lon -= 360 }
        if lon - longitude < -180 { lon += 360 }
        return (point.latitude, lon)
    }

    private func skyline(_ latitude: Double, _ longitude: Double, peak: (latitude: Double, longitude: Double)) -> HorizonProfile {
        TerrainHorizon.skyline(latitude: latitude, longitude: longitude, mosaics: [
            mosaic(zoom: 12, around: latitude, longitude),
            mosaic(zoom: 10, around: latitude, longitude),
            mosaic(zoom: 8, around: latitude, longitude, peak: peak)
        ])
    }

    @Test func aDistantPeakDueEastIsFoundOnTheEastRayAtHighLatitude() {
        // At 60°N a flat latitude/longitude ray would pass 3 km north of this peak and find it near 91°.
        let peak = destination(60, 10, bearing: 90, meters: 150_000)
        let profile = skyline(60, 10, peak: peak)
        let highest = profile.angles.indices.max { profile.angles[$0] < profile.angles[$1] }
        #expect(!profile.isPartial)
        #expect(highest == 180)
        #expect(profile.angles[180] > 0.5)
        #expect(abs(profile.skylineDistance(atAzimuth: 90) - 150_000) < 1_500)
        #expect(!profile.skylineIsSea(atAzimuth: 90))
        #expect(profile.skylineIsSea(atAzimuth: 91))
    }

    @Test func raysCrossTheDateLineInBothDirections() {
        for (longitude, bearing) in [(179.99, 90.0), (-179.99, 270.0)] {
            let peak = destination(-16.5, longitude, bearing: bearing, meters: 100_000)
            #expect(abs(peak.longitude) > 180)
            let profile = skyline(-16.5, longitude, peak: peak)
            #expect(!profile.isPartial)
            #expect(profile.angles[Int(bearing * 2)] > 0.5)
            // The block is 9 pixels of about 590 m along the ray; its near edge forms the skyline.
            #expect(abs(profile.skylineDistance(atAzimuth: bearing) - 100_000) < 2_700)
        }
    }

    @Test func missingSamplesTryZoomTenBeforeZoomEight() {
        // Zoom 12 failed, zoom 10 holds a 50 m plateau and zoom 8 is the sea.
        let profile = TerrainHorizon.skyline(latitude: 60, longitude: 10, mosaics: [
            mosaic(zoom: 12, around: 60, 10, metres: nil),
            mosaic(zoom: 10, around: 60, 10, metres: 50),
            mosaic(zoom: 8, around: 60, 10, metres: 0)
        ])
        #expect(profile.elevation == 50)
        #expect(profile.isPartial)
        #expect(profile.missingTiles == 9)
        // Near samples come from the plateau at the observer's own ground, not the sea far below it.
        #expect(abs(profile.skyline(atAzimuth: 45) + 0.039) < 0.001)

        let nothing = TerrainHorizon.skyline(latitude: 60, longitude: 10, mosaics: [
            mosaic(zoom: 12, around: 60, 10, metres: nil),
            mosaic(zoom: 10, around: 60, 10, metres: nil),
            mosaic(zoom: 8, around: 60, 10, metres: nil)
        ])
        #expect(!nothing.hasElevationData)
    }
}

// MARK: - Horizon store

/// Hands out skylines in order and counts the computations.
private final class SkylineSource: Sendable {
    private let state: Mutex<(profiles: [HorizonProfile], calls: Int)>

    init(_ profiles: [HorizonProfile]) {
        state = Mutex((profiles, 0))
    }

    var calls: Int { state.withLock { $0.calls } }

    func next() -> HorizonProfile {
        state.withLock { state in
            state.calls += 1
            return state.profiles.isEmpty ? .unavailable(latitude: 0, longitude: 0) : state.profiles.removeFirst()
        }
    }
}

@MainActor
struct HorizonStoreTests {
    private let latitude = 46.5
    private let longitude = 7.9
    private var key: TerrainKey { TerrainKey(latitude: latitude, longitude: longitude) }
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func profile(missingTiles: Int, angle: Float = 0) -> HorizonProfile {
        HorizonProfile(latitude: latitude, longitude: longitude, elevation: 500,
                       angles: [angle], distances: [1_000], sea: [false],
                       isPartial: missingTiles > 0, missingTiles: missingTiles)
    }

    private func finishRetry(_ store: HorizonStore) async throws {
        for _ in 0..<400 where store.isRetrying {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!store.isRetrying)
    }

    @Test func aPartialSkylineStaysOnScreenAndIsRetriedOnlyAfterAPause() async throws {
        let partial = profile(missingTiles: 3)
        let complete = profile(missingTiles: 0, angle: 2)
        let source = SkylineSource([partial, complete])
        let store = HorizonStore { _, _ in source.next() }

        await store.load(latitude: latitude, longitude: longitude, now: start)
        #expect(store.profile(for: key)?.id == partial.id)

        // Revisiting the tab within the pause reuses the degraded skyline without downloading.
        await store.load(latitude: latitude, longitude: longitude, now: start.addingTimeInterval(60))
        #expect(store.profile(for: key)?.id == partial.id)
        #expect(!store.isRetrying)
        #expect(source.calls == 1)

        // After the pause the partial skyline stays loaded while the retry runs.
        await store.load(latitude: latitude, longitude: longitude,
                         now: start.addingTimeInterval(HorizonStore.retryInterval + 1))
        #expect(store.isRetrying)
        #expect(store.profile(for: key)?.id == partial.id)
        try await finishRetry(store)
        #expect(store.profile(for: key)?.id == complete.id)
        #expect(source.calls == 2)

        // A complete skyline is never downloaded again.
        await store.load(latitude: latitude, longitude: longitude, retry: true,
                         now: start.addingTimeInterval(4 * HorizonStore.retryInterval))
        #expect(!store.isRetrying)
        #expect(store.profile(for: key)?.id == complete.id)
        #expect(source.calls == 2)
    }

    @Test func retryKeepsThePartialSkylineUntilMoreTilesArrive() async throws {
        let partial = profile(missingTiles: 3)
        let unavailable = HorizonProfile.unavailable(latitude: latitude, longitude: longitude)
        let same = profile(missingTiles: 3)
        let better = profile(missingTiles: 1, angle: 1)
        let source = SkylineSource([partial, unavailable, same, better])
        let store = HorizonStore { _, _ in source.next() }
        await store.load(latitude: latitude, longitude: longitude, now: start)

        // Offline and equally incomplete retries keep the skyline, and its id, on screen.
        for _ in 0..<2 {
            await store.load(latitude: latitude, longitude: longitude, retry: true, now: start.addingTimeInterval(10))
            try await finishRetry(store)
            #expect(store.profile(for: key)?.id == partial.id)
        }
        await store.load(latitude: latitude, longitude: longitude, retry: true, now: start.addingTimeInterval(20))
        try await finishRetry(store)
        #expect(store.profile(for: key)?.id == better.id)
        #expect(store.profile(for: key)?.hasMissingTiles == true)
        #expect(source.calls == 4)
    }
}

// MARK: - Weather requests

/// Replays canned replies to the weather session and records each request.
final class WeatherStubProtocol: URLProtocol {
    enum Reply: Sendable {
        case http(Int, headers: [String: String] = [:], body: Data = Data())
        case failure(URLError.Code)
    }

    private static let state = Mutex<(replies: [Reply], requests: [URL])>(([], []))

    static func session(_ replies: [Reply]) -> URLSession {
        state.withLock { $0 = (replies, []) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WeatherStubProtocol.self]
        return URLSession(configuration: configuration)
    }

    static var requests: [URL] { state.withLock { $0.requests } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let reply = Self.state.withLock { state -> Reply in
            state.requests.append(url)
            // An unexpected extra request gets a failure that is never retried.
            return state.replies.isEmpty ? .failure(.resourceUnavailable) : state.replies.removeFirst()
        }
        switch reply {
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .http(let status, let headers, let body):
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                                 headerFields: headers) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

/// One Open-Meteo hour, as the API returns it.
private func forecastBody() throws -> Data {
    try JSONSerialization.data(withJSONObject: [
        "timezone": "Atlantic/Azores",
        "hourly": [
            "time": [1_800_000_000], "wind_speed_10m": [5], "cloud_cover": [10], "cloud_cover_low": [0],
            "cloud_cover_mid": [0], "cloud_cover_high": [50], "relative_humidity_2m": [60],
            "precipitation": [0.4], "wind_gusts_10m": [NSNull()]
        ]
    ])
}

/// The stub's replies are shared, so these run one at a time.
@Suite(.serialized)
struct WeatherServiceRequestTests {
    private func failure(_ replies: [WeatherStubProtocol.Reply]) async -> WeatherServiceError? {
        do {
            _ = try await WeatherService.fetchForecast(latitude: 37.741, longitude: -25.67,
                                                       session: WeatherStubProtocol.session(replies))
            return nil
        } catch {
            return error as? WeatherServiceError
        }
    }

    @Test func sendsRoundedCoordinatesAndKeepsTheRequestedOnes() async throws {
        #expect(WeatherService.session.configuration.timeoutIntervalForRequest == 15)
        let session = WeatherStubProtocol.session([.http(200, body: try forecastBody())])
        let forecast = try await WeatherService.fetchForecast(latitude: 37.741_49, longitude: -25.670_51, session: session)
        let url = try #require(WeatherStubProtocol.requests.first)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        // About 1 km: Open-Meteo never gets the exact spot.
        #expect(items.first { $0.name == "latitude" }?.value == "37.74")
        #expect(items.first { $0.name == "longitude" }?.value == "-25.67")
        #expect(items.first { $0.name == "forecast_days" }?.value == "8")
        let fields = items.first { $0.name == "hourly" }?.value?.split(separator: ",") ?? []
        #expect(fields.contains("precipitation") && fields.contains("wind_gusts_10m"))
        // A null gust does not drop the hour.
        #expect(forecast.points.first?.precipitation == 0.4)
        #expect(forecast.points.first?.windGusts == nil)
        #expect(forecast.latitude == 37.741_49)
        #expect(forecast.cacheKey == LocationKey.make(latitude: 37.741_49, longitude: -25.670_51))
        #expect(WeatherStubProtocol.requests.count == 1)
    }

    @Test func offlineAndClientErrorsFailWithoutRetrying() async {
        let offline = await failure([.failure(.notConnectedToInternet)])
        let isNetworkError = if case .networkError(_)? = offline { true } else { false }
        #expect(isNetworkError)
        #expect(WeatherStubProtocol.requests.count == 1)

        let missing = await failure([.http(404)])
        #expect(missing?.errorDescription == "Weather request failed (404)")
        #expect(WeatherStubProtocol.requests.count == 1)
    }

    @Test func timeoutsAndServerErrorsAreRetried() async throws {
        let session = WeatherStubProtocol.session([
            .failure(.timedOut), .http(503), .http(200, body: try forecastBody())
        ])
        let forecast = try await WeatherService.fetchForecast(latitude: 37.741, longitude: -25.67, session: session)
        #expect(forecast.hourly.count == 1)
        #expect(WeatherStubProtocol.requests.count == 3)
    }

    @Test func aRateLimitWaitsForAShortRetryAfter() async throws {
        let session = WeatherStubProtocol.session([
            .http(429, headers: ["Retry-After": "1"]), .http(200, body: try forecastBody())
        ])
        let elapsed = try await ContinuousClock().measure {
            _ = try await WeatherService.fetchForecast(latitude: 37.741, longitude: -25.67, session: session)
        }
        #expect(elapsed >= .seconds(1))
        #expect(WeatherStubProtocol.requests.count == 2)
    }

    @Test func aRateLimitWithoutAShortRetryAfterFailsAtOnce() async {
        let replies: [WeatherStubProtocol.Reply] = [
            .http(429), .http(429, headers: ["Retry-After": "120"]), .http(503, headers: ["Retry-After": "3600"])
        ]
        for reply in replies {
            let error = await failure([reply, reply, reply])
            #expect(error?.errorDescription?.hasPrefix("Weather request failed") == true)
            #expect(WeatherStubProtocol.requests.count == 1)
        }
    }

    @Test func anUnreadableBodyIsReportedAsNoForecast() async {
        let error = await failure([.http(200, body: Data("<html>Bad gateway</html>".utf8))])
        #expect(error?.errorDescription == "Weather forecast is unavailable")
        #expect(WeatherStubProtocol.requests.count == 1)
    }

    @Test func retryAfterIsSecondsOrAnHTTPDate() throws {
        let url = try #require(URL(string: "https://api.open-meteo.com/v1/forecast"))
        func wait(_ value: String) -> Double? {
            let response = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": value])
            return response.flatMap {
                WeatherService.retryAfterSeconds($0, now: Date(timeIntervalSince1970: 1_445_412_475))
            }
        }
        #expect(wait("7") == 7)
        #expect(wait("Wed, 21 Oct 2015 07:28:00 GMT") == 5)
        #expect(wait("-3") == nil)
        #expect(wait("soon") == nil)
    }
}

// MARK: - Weather store and Home

@MainActor
struct WeatherWarningTests {
    @Test func aFailedRefreshOfAFreshForecastClearsAtTheNextCheck() async throws {
        let suite = "WeatherTerrainFixTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fresh = try WeatherService.decodeForecast(try forecastBody(), latitude: 37.741, longitude: -25.67)
        await WeatherStore(defaults: defaults) { _, _ in fresh }.fetchForecast(latitude: 37.741, longitude: -25.67)

        let offline = WeatherStore(defaults: defaults) { _, _ in throw URLError(.notConnectedToInternet) }
        await offline.fetchForecast(latitude: 37.741, longitude: -25.67, force: true)
        #expect(offline.forecast != nil)
        #expect(offline.error == "Live weather unavailable. Showing cached forecast.")
        #expect(offline.nextCheck(after: Date()) <= 30 * 60)

        // The next automatic check finds the cache fresh, so nothing is fetched and the warning goes.
        await offline.fetchForecast(latitude: 37.741, longitude: -25.67)
        #expect(offline.error == nil)
        #expect(!offline.isLoading)
    }

    /// Runs `check` on a cache that holds a forecast for each latitude at 25.67° W.
    private func withSavedForecasts(
        _ latitudes: [Double], hoursAhead: Double = 48, _ check: @MainActor (UserDefaults) async throws -> Void
    ) async throws {
        let suite = "WeatherTerrainFixTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for latitude in latitudes {
            var saved = try WeatherService.decodeForecast(try forecastBody(), latitude: latitude, longitude: -25.67)
            saved.hourly.time = [Date().timeIntervalSince1970 + hoursAhead * 3600]
            // A zone that must not reach the neighbour.
            saved.timezone = "Asia/Tokyo"
            await WeatherStore(defaults: defaults) { [saved] _, _ in saved }.fetchForecast(latitude: latitude, longitude: -25.67)
        }
        try await check(defaults)
    }

    @Test func offlineANearbySavedForecastStandsInAndSaysSo() async throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        // 3.3 km and 0.6 km from 37.750.
        try await withSavedForecasts([37.72, 37.745]) { defaults in
            let store = WeatherStore(latitude: 37.75, longitude: -25.67, timeZone: zone, defaults: defaults) { _, _ in
                throw URLError(.notConnectedToInternet)
            }
            #expect(store.forecast?.latitude == 37.745)
            #expect(store.isStale)
            #expect(store.forecastWarning(format: .twentyFourHour, timeZone: zone)?.hasSuffix("for a spot less than 1 km away") == true)
            await store.fetchForecast(latitude: 37.75, longitude: -25.67, timeZone: zone)
            #expect(store.forecast?.latitude == 37.745)
            #expect(store.forecastWarning(format: .twentyFourHour, timeZone: zone)?.hasPrefix("Live weather unavailable. Saved forecast from ") == true)
            #expect(store.nextCheck(after: Date()) <= 30 * 60)
            store.prepare(latitude: 37.69, longitude: -25.67, timeZone: zone)
            #expect(store.forecastWarning(format: .twentyFourHour, timeZone: zone)?.hasSuffix("for a spot 3 km away") == true)
            // 13 km away nothing is close enough.
            store.prepare(latitude: 37.6, longitude: -25.67, timeZone: zone)
            #expect(store.forecast == nil)
        }
        // A forecast with no hours left is no help.
        try await withSavedForecasts([37.745], hoursAhead: -2) { defaults in
            #expect(WeatherStore(latitude: 37.75, longitude: -25.67, defaults: defaults).forecast == nil)
        }
    }

    @Test func aBorrowedForecastIsReplacedAsSoonAsTheLiveOneArrives() async throws {
        let live = try WeatherService.decodeForecast(try forecastBody(), latitude: 37.75, longitude: -25.67)
        try await withSavedForecasts([37.745]) { defaults in
            let store = WeatherStore(latitude: 37.75, longitude: -25.67, defaults: defaults) { _, _ in live }
            #expect(store.borrowedFrom != nil)
            // An automatic check fetches even though the borrowed forecast was saved a moment ago.
            await store.fetchForecast(latitude: 37.75, longitude: -25.67)
            #expect(store.borrowedFrom == nil)
            #expect(store.forecast?.latitude == 37.75)
            #expect(!store.isStale)
            // The neighbour's own forecast is still its own.
            store.prepare(latitude: 37.745, longitude: -25.67, timeZone: nil)
            #expect(store.borrowedFrom == nil)
            #expect(store.forecast?.latitude == 37.745)
        }
    }

    @Test func aForecastLoadedInTheBackgroundReplacesTheOneOnScreen() async throws {
        try await withSavedForecasts([37.75, 37.745]) { defaults in
            let cache = ForecastCache(defaults: defaults)
            var old = try #require(cache.all().values.first { $0.latitude == 37.75 })
            old.fetchedAt -= 4 * 3600
            cache.save(old)
            let store = WeatherStore(latitude: 37.75, longitude: -25.67, defaults: defaults) { _, _ in
                throw URLError(.notConnectedToInternet)
            }
            await store.fetchForecast(latitude: 37.75, longitude: -25.67)
            #expect(store.isStale)
            #expect(store.error != nil)

            // The alerts load a new one while the app is closed.
            var new = old
            new.fetchedAt = Date().timeIntervalSince1970
            cache.save(new)
            await store.fetchForecast(latitude: 37.75, longitude: -25.67)
            #expect(store.forecast?.fetchedAt == new.fetchedAt)
            #expect(!store.isStale)
            #expect(store.error == nil)

            // A widget finishes its own request while this forecast is still fresh.
            var newer = new
            newer.fetchedAt += 60
            let now = Date(timeIntervalSince1970: newer.fetchedAt)
            cache.save(newer, now: now)
            store.prepare(latitude: 37.75, longitude: -25.67, timeZone: nil, now: now)
            #expect(store.forecast?.fetchedAt == newer.fetchedAt)
            #expect(!store.isStale)

            // The place's own forecast also takes over from a borrowed one that is newer.
            store.prepare(latitude: 37.747, longitude: -25.67, timeZone: nil)
            #expect(store.borrowedFrom != nil)
            old.latitude = 37.747
            cache.save(old)
            store.prepare(latitude: 37.747, longitude: -25.67, timeZone: nil)
            #expect(store.borrowedFrom == nil)
            #expect(store.forecast?.fetchedAt == old.fetchedAt)
        }
    }

    @Test func aClockCorrectionLetsTheAppAdoptTheWidgetsValidForecast() async throws {
        try await withSavedForecasts([]) { defaults in
            let now = try Date("2026-12-22T14:00:00Z", strategy: .iso8601)
            let tomorrow = now.addingTimeInterval(86_400)
            var current = try WeatherService.decodeForecast(try forecastBody(), latitude: 37.75, longitude: -25.67)
            current.fetchedAt = now.timeIntervalSince1970
            current.hourly.time = [tomorrow.timeIntervalSince1970]
            var future = current
            future.fetchedAt = tomorrow.timeIntervalSince1970
            let cache = ForecastCache(defaults: defaults)
            let store = WeatherStore(defaults: defaults)
            cache.save(future, now: tomorrow)
            store.prepare(latitude: 37.75, longitude: -25.67, timeZone: nil, now: tomorrow)
            #expect(store.forecast?.fetchedAt == future.fetchedAt)
            let nearby = WeatherStore(defaults: defaults)
            nearby.prepare(latitude: 37.747, longitude: -25.67, timeZone: nil, now: now)
            #expect(nearby.forecast == nil)

            cache.adopt(current, now: now)
            cache.adopt(future, now: now)
            #expect(cache.all()[current.cacheKey]?.fetchedAt == current.fetchedAt)
            store.prepare(latitude: 37.75, longitude: -25.67, timeZone: nil, now: now)
            #expect(store.forecast?.fetchedAt == current.fetchedAt)
            #expect(!store.isStale)
        }
    }

    @Test func forecastsOfTheLastDayNeverPushEachOtherOut() async throws {
        let now = Date()
        func forecast(_ index: Int, hoursOld: Double) throws -> WeatherForecast {
            var forecast = try WeatherService.decodeForecast(try forecastBody(), latitude: Double(index), longitude: 0)
            forecast.fetchedAt = now.timeIntervalSince1970 - hoursOld * 3600
            return forecast
        }
        try await withSavedForecasts([]) { defaults in
            let cache = ForecastCache(defaults: defaults)
            for index in 0..<30 { cache.save(try forecast(index, hoursOld: index < 15 ? 30 : 2), now: now) }
            // 15 of the last day, and the older ones up to 20.
            #expect(cache.all().count == 20)
            for index in 30..<45 { cache.save(try forecast(index, hoursOld: 1), now: now) }
            #expect(Set(cache.all().values.map { Int($0.latitude) }) == Set(15..<45))
        }
    }

    /// The Sun sets in New York at 16:32 on this day, and civil dusk is at 17:03.
    @Test(arguments: [
        ("America/New_York", 40.713, -74.006), ("Asia/Kolkata", 28.614, 77.209), ("America/St_Johns", 47.561, -52.713)
    ])
    func theScoresHoldUntilTheNextCheck(zoneID: String, latitude: Double, longitude: Double) async throws {
        let zone = try #require(TimeZone(identifier: zoneID))
        let noon = AstroDateHelper.localNoon(for: try Date("2026-12-23T15:00:00Z", strategy: .iso8601), in: zone)
        let first = WeatherForecast.hourStart(of: noon.addingTimeInterval(-12 * 3600))
        let hours = (0..<72).map { first.addingTimeInterval(Double($0) * 3600).timeIntervalSince1970 }
        let clouds = hours.indices.map { $0 * 7 % 100 }
        let forecast = WeatherForecast(
            latitude: latitude, longitude: longitude, timezone: zoneID,
            hourly: .init(time: hours, windSpeed10m: hours.map { _ in 5 }, cloudCover: clouds, cloudCoverLow: clouds.map { $0 / 2 },
                          cloudCoverMid: hours.map { _ in 0 }, cloudCoverHigh: clouds, relativeHumidity2m: hours.map { _ in 60 }),
            fetchedAt: noon.timeIntervalSince1970
        )
        func windows(_ days: [DailyPhotoScore]) -> [String] {
            days.flatMap { day in day.windows.map { "\(day.date) \($0.profile) \($0.bestTime) \($0.score)" } }
        }
        try await withSavedForecasts([]) { defaults in
            ForecastCache(defaults: defaults).save(forecast, now: noon)
            let store = WeatherStore(defaults: defaults) { _, _ in throw URLError(.notConnectedToInternet) }
            var now = noon
            while now < noon.addingTimeInterval(24 * 3600) {
                store.prepare(latitude: latitude, longitude: longitude, timeZone: zone, now: now)
                now += store.nextCheck(after: now)
                #expect(windows(store.dailyScores) == windows(WeatherScoring.buildDailyPhotoScores(forecast, now: now - 1, timeZone: zone)))
            }
            // The sunset is gone at dusk, not at the next hour.
            let dusk = try #require(SunCalculator.getSunTimes(date: noon, lat: latitude, lon: longitude, timeZone: zone).dusk)
            let reopened = WeatherStore(latitude: latitude, longitude: longitude, timeZone: zone, defaults: defaults)
            @MainActor func hasSunset(at date: Date) -> Bool {
                reopened.prepare(latitude: latitude, longitude: longitude, timeZone: zone, now: date)
                return reopened.dailyScores.first?.windows.contains { $0.profile == .sunset } == true
            }
            #expect(hasSunset(at: dusk - 60))
            #expect(abs(reopened.nextCheck(after: dusk - 60) - 60) < 1)
            #expect(!hasSunset(at: dusk))
        }
    }

    @Test func aReturningConnectionIsCheckedOnceAndNotTooSoon() async throws {
        var connection = ConnectionReturn()
        #expect([true, true, false, false, true, true, false, true].map { connection.isBack(online: $0) }
            == [false, false, false, false, true, false, false, true])
        var launchedOffline = ConnectionReturn()
        #expect([false, true].map { launchedOffline.isBack(online: $0) } == [false, true])

        let suite = "WeatherTerrainFixTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let requests = Mutex(0)
        let store = WeatherStore(defaults: defaults) { _, _ in
            requests.withLock { $0 += 1 }
            try await Task.sleep(for: .milliseconds(50))
            throw URLError(.notConnectedToInternet)
        }
        #expect(store.reconnectDelay(after: Date()) == 2)
        // The regular check and the returning connection share one request.
        async let regular: Void = store.fetchForecast(latitude: 37.741, longitude: -25.67)
        async let returned: Void = store.fetchForecast(latitude: 37.741, longitude: -25.67)
        _ = await (regular, returned)
        #expect(requests.withLock { $0 } == 1)
        let now = Date()
        #expect((28...30).contains(store.reconnectDelay(after: now)))
        #expect(store.reconnectDelay(after: now.addingTimeInterval(20)) <= 10)
        #expect(store.reconnectDelay(after: now.addingTimeInterval(60)) == 2)
    }

    @Test func homeSaysTheDateHasNoForecastBeforeAFailedRefresh() {
        let failed = "Live weather unavailable. Showing cached forecast."
        let saved = ShootingForecast.emptyMessage(hasForecast: true, error: failed)
        #expect(saved.text == "No forecast for this date. Check Week for available hours.")
        #expect(saved.detail == failed)
        let none = ShootingForecast.emptyMessage(hasForecast: false, error: "The Internet connection appears to be offline.")
        #expect(none.text == "The Internet connection appears to be offline.")
        #expect(none.detail == nil)
        #expect(ShootingForecast.emptyMessage(hasForecast: true, error: nil).detail == nil)
        // After a week without a connection every hour of the forecast has passed.
        let over = ShootingForecast.emptyMessage(hasForecast: true, hasScores: false, hasEnded: true, error: failed)
        #expect(over.text == "The saved forecast has run out. Connect to the internet for a new one." && over.detail == nil)
    }
}
