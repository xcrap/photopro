import Foundation
import Synchronization
import Testing
@testable import PhotoPro

// MARK: - Fixtures

/// A PNG written by hand: ImageIO's own encoder would pick the colour type.
private enum PNG {
    enum Format: UInt8, CaseIterable {
        case rgb = 2, indexed = 3, rgba = 6
    }

    /// The Terrarium colour of a height, to 1/256 m.
    static func color(_ metres: Double) -> [UInt8] {
        let value = Int(((metres + 32768) * 256).rounded())
        return [UInt8(value >> 16), UInt8(value >> 8 & 255), UInt8(value & 255)]
    }

    static func tile(_ format: Format = .rgb, side: Int = 256, metres: (_ row: Int, _ column: Int) -> Double) throws -> Data {
        var palette: [[UInt8]] = []
        var rows = Data()
        for row in 0..<side {
            rows.append(0) // no filter
            for column in 0..<side {
                let color = color(metres(row, column))
                switch format {
                case .rgb: rows.append(contentsOf: color)
                case .rgba: rows.append(contentsOf: color + [255])
                case .indexed:
                    if !palette.contains(color) { palette.append(color) }
                    rows.append(UInt8(try #require(palette.firstIndex(of: color))))
                }
            }
        }
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        png.append(chunk("IHDR", bigEndian(UInt32(side)) + bigEndian(UInt32(side)) + [8, format.rawValue, 0, 0, 0]))
        if format == .indexed { png.append(chunk("PLTE", Data(palette.joined()))) }
        let deflated = try (rows as NSData).compressed(using: .zlib) as Data
        png.append(chunk("IDAT", Data([0x78, 0x01]) + deflated + bigEndian(adler32(rows))))
        png.append(chunk("IEND", Data()))
        return png
    }

    private static func bigEndian(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static func chunk(_ type: String, _ body: Data) -> Data {
        let content = Data(type.utf8) + body
        return bigEndian(UInt32(body.count)) + content + bigEndian(crc32(content))
    }

    private static func crc32(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { crc, byte in
            (0..<8).reduce(crc ^ UInt32(byte)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
        }
    }

    private static func adler32(_ data: Data) -> UInt32 {
        let sums = data.reduce((a: UInt32(1), b: UInt32(0))) { sums, byte in
            let a = (sums.a + UInt32(byte)) % 65521
            return (a, (sums.b + a) % 65521)
        }
        return sums.b << 16 | sums.a
    }
}

private struct TileAddress {
    let z: Int
    let x: Int
    let y: Int

    init(z: Int, latitude: Double, longitude: Double) {
        self.z = z
        x = Int(floor(ElevationMosaic.worldX(longitude, zoom: z) / 256))
        y = Int(floor(ElevationMosaic.worldY(latitude, zoom: z) / 256))
    }

    func decode(_ png: Data) -> [Int16]? {
        TerrainTileStore.decode(png: png, z: z, x: x, y: y)
    }
}

private let midAtlantic = TileAddress(z: 12, latitude: 30, longitude: -40)
private let badwater = (latitude: 36.2297, longitude: -116.7672)

// MARK: - Decoding

struct TerrainTileDecodingTests {
    @Test(arguments: PNG.Format.allCases)
    fileprivate func everyPixelFormatGivesTheSameHeights(format: PNG.Format) throws {
        let png = try PNG.tile(format) { row, column in
            switch (row, column) {
            case (0, 0): 8848.86
            case (10, 200): 1.25
            case (200, 10): 412.5
            case (255, 255): -3446.9
            default: 0
            }
        }
        let heights = try #require(midAtlantic.decode(png))
        #expect(heights.count == 256 * 256)
        #expect(heights[0] == 8849)
        #expect(heights[10 * 256 + 200] == 1)
        #expect(heights[200 * 256 + 10] == 413)
        // The sea floor is the sea surface.
        #expect(heights[255 * 256 + 255] == 0)
        #expect(heights.count { $0 != 0 } == 3)
    }

    @Test func damagedDataAndOtherSizesAreRejected() throws {
        #expect(midAtlantic.decode(Data("<html>Not a tile</html>".utf8)) == nil)
        #expect(midAtlantic.decode(Data()) == nil)
        #expect(midAtlantic.decode(try PNG.tile(side: 128) { _, _ in 10 }) == nil)
    }

    @Test func onlyDryBasinsKeepHeightsBelowSeaLevel() throws {
        let below = try PNG.tile { _, _ in -80 }
        let deathValley = TileAddress(z: 12, latitude: badwater.latitude, longitude: badwater.longitude)
        #expect(try #require(deathValley.decode(below)).allSatisfy { $0 == -80 })
        #expect(try #require(midAtlantic.decode(below)).allSatisfy { $0 == 0 })
        // The Netherlands stays at 0: no box could separate a polder from the North Sea.
        let kinderdijk = TileAddress(z: 12, latitude: 51.8835, longitude: 4.64)
        #expect(try #require(kinderdijk.decode(try PNG.tile { _, _ in -2 })).allSatisfy { $0 == 0 })
        // No land is this deep.
        #expect(try #require(deathValley.decode(try PNG.tile { _, _ in -3000 })).allSatisfy { $0 == 0 })
    }

    /// The pixel test in the decoder and the coordinate test in the ray march use the same border.
    @Test func aTileAcrossABasinBorderKeepsOnlyThePixelsInside() throws {
        let tile = TileAddress(z: 8, latitude: badwater.latitude, longitude: badwater.longitude)
        let heights = try #require(tile.decode(try PNG.tile { _, _ in -80 }))
        #expect(heights.contains(0) && heights.contains(-80))
        let world = Double(256 << 8)
        for row in 0..<256 {
            let y = (Double(tile.y * 256 + row) + 0.5) / world
            let latitude = atan(sinh(.pi * (1 - 2 * y))) * 180 / .pi
            for column in stride(from: 0, to: 256, by: 5) {
                let longitude = (Double(tile.x * 256 + column) + 0.5) / world * 360 - 180
                let inside = DryBasins.contains(latitude: latitude, longitude: longitude)
                #expect((heights[row * 256 + column] == -80) == inside)
            }
        }
    }

    @Test func theBasinListLeavesOutTheSeaAndItsShores() {
        for (name, latitude, longitude) in [
            ("Badwater", 36.2297, -116.7672), ("Mesquite Flat", 36.606, -117.115), ("Salton Sea", 33.33, -115.95),
            ("Ein Bokek", 31.2, 35.364), ("Sea of Galilee", 32.8, 35.59), ("Dallol", 14.242, 40.3),
            ("Lake Assal", 11.65, 42.4), ("Turpan", 42.65, 89.27), ("Qattara", 29.5, 27.2), ("Siwa", 29.2, 25.52),
            ("Laguna del Carbón", -49.577, -68.349)
        ] {
            #expect(DryBasins.contains(latitude: latitude, longitude: longitude), "\(name)")
        }
        for (name, latitude, longitude) in [
            ("Haifa", 32.82, 34.99), ("Tel Aviv", 32.08, 34.77), ("Aqaba", 29.53, 35.0), ("San Diego", 32.7, -117.2),
            ("Upper Gulf of California", 31.7, -114.7), ("Zula Bay", 15.25, 39.7), ("Ghoubbet", 11.52, 42.55),
            ("Alexandria", 31.2, 29.9), ("Suez", 29.95, 32.55), ("Puerto San Julián", -49.31, -67.72),
            ("Amsterdam", 52.37, 4.9), ("New Orleans", 29.95, -90.07), ("Venice", 45.44, 12.33), ("Baku", 40.37, 49.89)
        ] {
            #expect(!DryBasins.contains(latitude: latitude, longitude: longitude), "\(name)")
        }
    }

    // MARK: Ray march

    private func mosaic(zoom: Int, metres: Int16) -> ElevationMosaic {
        let radius = zoom == 8 ? 3 : 2
        let side = 2 * radius + 1
        let centre = TileAddress(z: zoom, latitude: badwater.latitude, longitude: badwater.longitude)
        return ElevationMosaic(zoom: zoom, x0: centre.x - radius, y0: centre.y - radius, cols: side, rows: side,
                               data: Array(repeating: metres, count: side * side * 256 * 256), loadedTiles: side * side)
    }

    @Test func anObserverOnABasinFloorLooksUpFromIt() {
        let floor = TerrainHorizon.skyline(latitude: badwater.latitude, longitude: badwater.longitude, mosaics: [
            mosaic(zoom: 12, metres: -80), mosaic(zoom: 10, metres: -80), mosaic(zoom: 8, metres: -80)
        ])
        #expect(floor.elevation == -80)
        #expect(floor.sea.allSatisfy { !$0 })
        #expect(abs(floor.skyline(atAzimuth: 90) + TerrainHorizon.levelDip) < 0.001)

        // A 300 m plateau starts 4 km away. Measured from sea level it would stand at 4.2°.
        let walls = TerrainHorizon.skyline(latitude: badwater.latitude, longitude: badwater.longitude, mosaics: [
            mosaic(zoom: 12, metres: -80), mosaic(zoom: 10, metres: 300), mosaic(zoom: 8, metres: 300)
        ])
        #expect(abs(walls.skyline(atAzimuth: 90) - 5.4) < 0.1)
    }
}

// MARK: - Loading

/// Answers tile requests from a closure and records them.
private final class TileStubProtocol: URLProtocol {
    enum Reply {
        case http(Int, Data)
        case failure(URLError.Code)
        case silence
    }

    typealias Handler = @Sendable (_ zoom: Int, _ requestNumber: Int) -> Reply

    private static let state = Mutex<(handler: Handler?, count: Int)>((nil, 0))
    static var requests: Int { state.withLock { $0.count } }

    /// A store without a disk cache, whose network is `handler`.
    static func store(urlCache: URLCache = URLCache(memoryCapacity: 0, diskCapacity: 0),
                      handler: @escaping Handler) -> TerrainTileStore {
        state.withLock { $0 = (handler, 0) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TileStubProtocol.self]
        return TerrainTileStore(configuration: configuration, urlCache: urlCache)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let zoom = url.pathComponents.dropFirst(2).first.flatMap({ Int($0) }) else { return }
        let reply = Self.state.withLock { state in
            state.count += 1
            return state.handler?(zoom, state.count) ?? .failure(.resourceUnavailable)
        }
        switch reply {
        case .silence:
            break
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .http(let status, let body):
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

/// The stub's replies are shared, so these run one at a time.
@Suite(.serialized)
struct TerrainTileLoadingTests {
    private let latitude = 46.5
    private let longitude = 7.9

    @Test func aMissingTileIsNotRequestedAgain() async {
        let store = TileStubProtocol.store { _, _ in .http(404, Data()) }
        #expect(await store.tile(z: 12, x: 1, y: 1) == nil)
        #expect(TileStubProtocol.requests == 1)
    }

    @Test func aDamagedOrFailedTileIsRequestedOnceMore() async throws {
        let good = try PNG.tile { _, _ in 700 }
        for first in [(200, Data("broken".utf8)), (200, Data(good.prefix(60))), (503, Data())] {
            let store = TileStubProtocol.store { _, number in number == 1 ? .http(first.0, first.1) : .http(200, good) }
            #expect(await store.tile(z: 12, x: 1, y: 1)?.first == 700)
            #expect(TileStubProtocol.requests == 2)
            // The good tile is kept in memory.
            #expect(await store.tile(z: 12, x: 1, y: 1)?.first == 700)
            #expect(TileStubProtocol.requests == 2)
        }
        let broken = TileStubProtocol.store { _, _ in .http(200, Data("broken".utf8)) }
        #expect(await broken.tile(z: 12, x: 1, y: 1) == nil)
        #expect(TileStubProtocol.requests == 2)
    }

    /// A skyline reads about 30 tiles; without this each of them would wait for the dead connection.
    @Test func aConnectionThatFailsTheFirstBatchIsNotTriedAgain() async {
        let store = TileStubProtocol.store { _, _ in .failure(.notConnectedToInternet) }
        let profile = await TerrainHorizon.compute(latitude: latitude, longitude: longitude, store: store)
        #expect(!profile.hasElevationData)
        #expect(TileStubProtocol.requests <= 6)
    }

    @Test func tilesOnTheDeviceStillGiveASkylineWithoutAConnection() async throws {
        let png = try PNG.tile { _, _ in 500 }
        let disk = URLCache(memoryCapacity: 20 * 1024 * 1024, diskCapacity: 0)
        let centre = TileAddress(z: 8, latitude: latitude, longitude: longitude)
        for x in (centre.x - 5)...(centre.x + 5) {
            for y in (centre.y - 5)...(centre.y + 5) {
                let url = try #require(URL(string: "https://elevation-tiles-prod.s3.amazonaws.com/terrarium/8/\(x)/\(y).png"))
                let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                disk.storeCachedResponse(CachedURLResponse(response: response, data: png), for: URLRequest(url: url))
            }
        }
        let store = TileStubProtocol.store(urlCache: disk) { _, _ in .failure(.notConnectedToInternet) }
        let profile = await TerrainHorizon.compute(latitude: latitude, longitude: longitude, store: store)
        #expect(profile.hasElevationData)
        #expect(profile.elevation == 500)
        // Zoom 12 and 10 are missing and can be requested again.
        #expect(profile.isPartial && profile.hasMissingTiles)
        #expect(TileStubProtocol.requests <= 6)
    }

    @Test func aConnectionThatStopsAnsweringIsGivenUpAfterTheLimit() async throws {
        let png = try PNG.tile { _, _ in 500 }
        let store = TileStubProtocol.store { zoom, _ in zoom == 12 ? .http(200, png) : .silence }
        let elapsed = await ContinuousClock().measure {
            let profile = await TerrainHorizon.compute(latitude: latitude, longitude: longitude, store: store,
                                                       wait: TileWait(limit: .seconds(1)))
            #expect(profile.elevation == 500)
            #expect(profile.hasMissingTiles)
        }
        #expect(elapsed >= .seconds(1) && elapsed < .seconds(8))
    }

    /// The limit is for silence. Tiles that keep arriving are waited for, however long they take together.
    @Test func aSlowConnectionThatDeliversIsNotCutShort() async throws {
        let png = try PNG.tile { _, _ in 500 }
        let store = TileStubProtocol.store { _, _ in
            Thread.sleep(forTimeInterval: 0.1)
            return .http(200, png)
        }
        let elapsed = await ContinuousClock().measure {
            let profile = await TerrainHorizon.compute(latitude: latitude, longitude: longitude, store: store,
                                                       wait: TileWait(limit: .seconds(2)))
            #expect(!profile.hasMissingTiles)
        }
        #expect(elapsed > .seconds(2))
    }
}
