import Foundation
import Testing
@testable import PhotoPro

struct TerrainTests {
    /// Each synthetic mosaic surrounds the equator and prime meridian. A nil
    /// height represents an unavailable tile, while zero is measured sea level.
    private func mosaic(zoom: Int, metres: Int16?) -> ElevationMosaic {
        let halfWidth = zoom == 8 ? 2 : 1
        let side = 2 * halfWidth
        let start = (1 << (zoom - 1)) - halfWidth
        return ElevationMosaic(
            zoom: zoom, x0: start, y0: start, cols: side, rows: side,
            data: Array(repeating: metres ?? ElevationMosaic.missing, count: side * side * 256 * 256),
            loadedTiles: metres == nil ? 0 : side * side
        )
    }

    @Test func missingFineTilesFallBackToCoarseElevation() {
        let profile = TerrainHorizon.skyline(latitude: 0, longitude: 0, mosaics: [
            mosaic(zoom: 12, metres: nil), mosaic(zoom: 10, metres: nil), mosaic(zoom: 8, metres: 100)
        ])
        #expect(profile.hasElevationData)
        #expect(profile.isPartial)
        #expect(profile.hasMissingTiles)
        #expect(profile.elevation == 100)
        #expect(profile.angles.count == 720)
        #expect(profile.sea.allSatisfy { !$0 })
        // A flat plateau and the observer share the same ground altitude.
        #expect(abs(profile.skyline(atAzimuth: 0) + 0.039) < 0.001)
    }

    /// Ground that falls 100 m to a flat plain within one step of the zoom 12 grid, running north to south.
    private func cliff() -> [ElevationMosaic] {
        [12, 10, 8].map { zoom in
            let flat = mosaic(zoom: zoom, metres: 100), width = flat.cols * 256
            return ElevationMosaic(
                zoom: zoom, x0: flat.x0, y0: flat.y0, cols: flat.cols, rows: flat.rows,
                data: flat.data.indices.map { $0 % width < width / 2 ? 100 : 0 }, loadedTiles: flat.loadedTiles
            )
        }
    }

    /// The height data of a viewpoint at the edge of a cliff can be that of its face, with the top as a wall.
    @Test func aViewpointOnACliffStandsOnItsEdge() throws {
        let pixel = 360.0 / Double((1 << 12) * 256)
        // Halfway between a sample on top and one at the foot.
        let face = TerrainHorizon.skyline(latitude: 0.01, longitude: 0, mosaics: cliff())
        #expect(face.elevation > 30 && face.elevation < 70)
        #expect(face.skyline(atAzimuth: 270) > 30)
        let view = TerrainHorizon.standingSkyline(latitude: 0.01, longitude: 0, mosaics: cliff())
        #expect(view.standing == .high)
        #expect(view.elevation == 100)
        #expect(view.skyline(atAzimuth: 270) < 0.1)
        // The foot is one tap away, and back.
        let foot = view.seen(from: .low)
        #expect(foot.standing == .low && foot.elevation == 0)
        #expect(foot.skyline(atAzimuth: 270) > 30)
        #expect(foot.seen(from: .high).elevation == 100)
        #expect(foot.seen(from: .high).seen(from: .low).standing == .low)

        // On the plain below, as on a beach, the cliff is a wall.
        let beach = TerrainHorizon.standingSkyline(latitude: 0.01, longitude: 1.2 * pixel, mosaics: cliff())
        #expect(beach.standing == .low)
        #expect(beach.skyline(atAzimuth: 270) > 30)
        // Away from it there is only one level to stand on.
        for offset in [-6.0, 6] {
            let flat = TerrainHorizon.standingSkyline(latitude: 0.01, longitude: offset * pixel, mosaics: cliff())
            #expect(flat.standing == nil && flat.alternatives.isEmpty)
        }
    }

    @MainActor
    @Test func theChosenLevelIsKeptForItsPin() async throws {
        let suite = "TerrainTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let view = TerrainHorizon.standingSkyline(latitude: 0.01, longitude: 0, mosaics: cliff())
        let store = HorizonStore(defaults: defaults) { _, _ in view }
        await store.load(latitude: 0.01, longitude: 0)
        let key = TerrainKey(latitude: 0.01, longitude: 0)
        #expect(store.profile(for: key)?.standing == .high)
        store.stand(.low)
        #expect(store.profile(for: key)?.standing == .low)
        #expect(store.profile(for: key)?.elevation == 0)

        let reopened = HorizonStore(defaults: defaults) { _, _ in view }
        await reopened.load(latitude: 0.01, longitude: 0)
        #expect(reopened.profile(for: key)?.standing == .low)
        reopened.stand(.high)
        #expect(reopened.profile(for: key)?.elevation == 100)
        // Another pin starts at its own level.
        await reopened.load(latitude: 0.02, longitude: 0)
        #expect(reopened.profile(for: TerrainKey(latitude: 0.02, longitude: 0))?.standing == .high)
    }

    /// Open sea from the ray march is the level-ground horizon, so its light is the listed rise and set.
    @Test func openSeaGivesTheListedMoonriseAndMoonset() throws {
        let sea = TerrainHorizon.skyline(latitude: 0, longitude: 0, mosaics: [
            mosaic(zoom: 12, metres: 0), mosaic(zoom: 10, metres: 0), mosaic(zoom: 8, metres: 0)
        ])
        #expect(sea.sea.allSatisfy { $0 })
        for azimuth in stride(from: 0.0, to: 360, by: 45) {
            #expect(abs(sea.skyline(atAzimuth: azimuth) + TerrainHorizon.levelDip) < 0.0005)
        }

        let zone = try #require(TimeZone(identifier: "UTC"))
        let date = try Date("2026-12-24T12:00:00Z", strategy: .iso8601)
        let listed = MoonCalculator.getMoonRiseSet(date: date, lat: 0, lon: 0, timeZone: zone)
        let light = TerrainHorizon.light(.moon, on: date, profile: sea, timeZone: zone)
        #expect(abs(try #require(light.first).timeIntervalSince(try #require(listed.rise))) < 5)
        #expect(abs(try #require(light.last).timeIntervalSince(try #require(listed.set))) < 5)
    }

    @Test func measuredSeaAndMissingGroundAreDistinct() {
        let sea = mosaic(zoom: 12, metres: 0)
        let missing = mosaic(zoom: 12, metres: nil)
        #expect(sea.sample(latitude: 0, longitude: 0) == 0)
        #expect(missing.sample(latitude: 0, longitude: 0).isNaN)
        let profile = TerrainHorizon.skyline(latitude: 0, longitude: 0, mosaics: [
            missing, mosaic(zoom: 10, metres: 50), mosaic(zoom: 8, metres: nil)
        ])
        // The missing zoom-12 ground falls back to zoom 10 before zoom 8.
        #expect(profile.hasElevationData)
        #expect(profile.elevation == 50)
    }

    @Test func polarDayAndPolarNightHaveNoCrossingsButDifferentVisibility() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let flat = HorizonProfile(
            latitude: 69.65, longitude: 18.96, elevation: 0,
            angles: [0], distances: [1000], sea: [true]
        )
        let summer = TerrainHorizon.light(.sun, on: try Date("2026-06-21T12:00:00Z", strategy: .iso8601),
                                          profile: flat, timeZone: zone)
        let winter = TerrainHorizon.light(.sun, on: try Date("2026-12-21T12:00:00Z", strategy: .iso8601),
                                          profile: flat, timeZone: zone)
        #expect(summer.first == nil && summer.last == nil)
        #expect(winter.first == nil && winter.last == nil)
        #expect(summer.visibleAllDay)
        #expect(!winter.visibleAllDay)
    }

    @Test func countdownComparesTomorrowWithUpcomingMeteorShowers() throws {
        let zone = try #require(TimeZone(identifier: "Atlantic/Azores"))
        let now = try Date("2026-08-05T23:45:00Z", strategy: .iso8601)
        let event = try #require(Countdown.getNextEvent(now: now, latitude: 37.741, longitude: -25.67, timeZone: zone))
        #expect(event.type == .moonrise)
        #expect(abs(event.secondsUntil - 27 * 60) < 60)
    }

    @Test func countdownIncludesTheLastHourOfALongDay() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let now = try Date("2026-11-02T03:50:00Z", strategy: .iso8601)
        let event = try #require(Countdown.getNextEvent(now: now, latitude: 40.7128, longitude: -74.006, timeZone: zone))
        #expect(event.type == .moonrise)
        #expect(abs(event.secondsUntil - 24 * 60) < 60)
        #expect(AstroDateHelper.isSameDay(now, event.time, in: zone))
    }
}
