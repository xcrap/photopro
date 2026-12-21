import Foundation
import CoreGraphics
import ImageIO

/// Mapzen Terrarium elevation tiles (AWS Open Data), decoded to whole metres.
/// ALGORITHM.md → "Terrain Horizon": `elevation = R·256 + G + B/256 − 32768`, no colour conversion,
/// negative heights clamped to 0 (sea) except in `DryBasins`.
actor TerrainTileStore {
    static let shared = TerrainTileStore()

    static let urlTemplate = "https://elevation-tiles-prod.s3.amazonaws.com/terrarium/{z}/{x}/{y}.png"
    static let tileSize = 256
    private static let maxCachedTiles = 160 // 128 KB each

    private let session: URLSession
    private var cache: [String: [Int16]] = [:]
    private var order: [String] = [] // least recently used first
    private struct Download {
        let task: Task<[Int16]?, Never>
        var readers: Set<UUID> = []
    }
    private var inFlight: [String: Download] = [:]

    /// Elevation tiles never change, so a disk cache lets the skyline work offline later.
    /// Its own directory keeps it apart from URLCache.shared, which the weather requests use.
    private static func diskCache() -> URLCache {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "TerrainTiles", directoryHint: .isDirectory)
        return URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024, directory: directory)
    }

    init(configuration: URLSessionConfiguration = .default, urlCache: URLCache? = nil) {
        configuration.urlCache = urlCache ?? Self.diskCache()
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 12
        configuration.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: configuration)
    }

    /// Decoded 256×256 elevations (row-major, metres), or `nil` if the tile is unavailable.
    func tile(z: Int, x: Int, y: Int) async -> [Int16]? {
        guard !Task.isCancelled else { return nil }
        let key = "\(z)/\(x)/\(y)"
        if let cached = cache[key] {
            touch(key)
            return cached
        }
        if inFlight[key] == nil {
            let session = self.session
            let task = Task { await Self.download(z: z, x: x, y: y, session: session) }
            inFlight[key] = Download(task: task)
        }

        let reader = UUID()
        inFlight[key]?.readers.insert(reader)
        guard let task = inFlight[key]?.task else { return nil }
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            Task { await self.removeReader(reader, for: key) }
        }
        removeReader(reader, for: key)
        guard !Task.isCancelled else { return nil }
        if let result { keep(result, for: key) }
        return result
    }

    /// A tile already on this device, in memory or on disk. Never uses the network.
    func cachedTile(z: Int, x: Int, y: Int) -> [Int16]? {
        let key = "\(z)/\(x)/\(y)"
        if let cached = cache[key] {
            touch(key)
            return cached
        }
        guard !Task.isCancelled, let url = Self.url(z: z, x: x, y: y),
              let data = session.configuration.urlCache?.cachedResponse(for: URLRequest(url: url))?.data,
              let pixels = Self.decode(png: data, z: z, x: x, y: y) else { return nil }
        keep(pixels, for: key)
        return pixels
    }

    private func keep(_ pixels: [Int16], for key: String) {
        guard cache[key] == nil else { return }
        cache[key] = pixels
        touch(key)
        while order.count > Self.maxCachedTiles {
            cache[order.removeFirst()] = nil
        }
    }

    private func removeReader(_ reader: UUID, for key: String) {
        guard inFlight[key]?.readers.remove(reader) != nil, inFlight[key]?.readers.isEmpty == true else { return }
        inFlight.removeValue(forKey: key)?.task.cancel()
    }

    private static func url(z: Int, x: Int, y: Int) -> URL? {
        URL(string: urlTemplate
            .replacingOccurrences(of: "{z}", with: String(z))
            .replacingOccurrences(of: "{x}", with: String(x))
            .replacingOccurrences(of: "{y}", with: String(y)))
    }

    @concurrent
    private static func download(z: Int, x: Int, y: Int, session: URLSession) async -> [Int16]? {
        guard let url = url(z: z, x: x, y: y) else { return nil }

        for attempt in 0...1 {
            guard !Task.isCancelled else { return nil }
            do {
                var request = URLRequest(url: url)
                request.cachePolicy = attempt == 0 ? .returnCacheDataElseLoad : .reloadIgnoringLocalCacheData
                let (data, response) = try await session.data(for: request)
                guard !Task.isCancelled, let http = response as? HTTPURLResponse else { return nil }
                if http.statusCode == 200, let pixels = decode(png: data, z: z, x: x, y: y) { return pixels }
                // Manual retries must not load a cached error or broken PNG.
                session.configuration.urlCache?.removeCachedResponse(for: request)
                if http.statusCode != 200 && http.statusCode != 408 && !(500...599).contains(http.statusCode) {
                    return nil
                }
            } catch let error as URLError where [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code) {
                // Retry a transient transport failure once.
            } catch {
                return nil
            }
            if attempt == 0 { try? await Task.sleep(for: .milliseconds(350)) }
        }
        return nil
    }

    private func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    /// Decode a Terrarium PNG by reading the decoded sample bytes straight from the CGImage's data
    /// provider — no drawing into a context, so no colour matching or gamma is applied.
    /// The tile address tells dry land below sea level from the sea floor.
    nonisolated static func decode(png data: Data, z: Int, x: Int, y: Int) -> [Int16]? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options),
              image.width == tileSize, image.height == tileSize,
              image.bitsPerComponent == 8,
              let colorSpace = image.colorSpace,
              let bytes = image.dataProvider?.data,
              let base = CFDataGetBytePtr(bytes) else { return nil }

        let bytesPerPixel = image.bitsPerPixel / 8
        let bytesPerRow = image.bytesPerRow
        guard CFDataGetLength(bytes) >= bytesPerRow * tileSize else { return nil }

        // Indexed PNGs: map palette indices through the colour table.
        var palette: [UInt8] = []
        if colorSpace.model == .indexed {
            palette = colorSpace.colorTable ?? []
            guard bytesPerPixel == 1, !palette.isEmpty else { return nil }
        } else {
            guard colorSpace.model == .rgb, bytesPerPixel == 3 || bytesPerPixel == 4 else { return nil }
        }

        // Where R, G, B sit within each pixel.
        let alphaInfo = CGImageAlphaInfo(rawValue: image.bitmapInfo.rawValue & CGBitmapInfo.alphaInfoMask.rawValue) ?? .none
        let byteOrder = image.bitmapInfo.intersection(.byteOrderMask)
        let littleEndian32 = byteOrder == .byteOrder32Little
        let alphaFirst = alphaInfo == .first || alphaInfo == .premultipliedFirst || alphaInfo == .noneSkipFirst
        var (r, g, b) = (0, 1, 2)
        if bytesPerPixel == 4 {
            if littleEndian32 {
                // Memory order is reversed: BGRA (alpha last in value) or ABGR… handled by the flags.
                (r, g, b) = alphaFirst ? (2, 1, 0) : (3, 2, 1)
            } else {
                (r, g, b) = alphaFirst ? (1, 2, 3) : (0, 1, 2)
            }
        }

        let basins = DryBasins.pixels(z: z, x: x, y: y)
        var out = [Int16](repeating: 0, count: tileSize * tileSize)
        for row in 0..<tileSize {
            let rowBase = base + row * bytesPerRow
            for col in 0..<tileSize {
                let pixel = rowBase + col * bytesPerPixel
                let red: Double, green: Double, blue: Double
                if palette.isEmpty {
                    red = Double(pixel[r]); green = Double(pixel[g]); blue = Double(pixel[b])
                } else {
                    let index = Int(pixel[0]) * 3
                    guard index + 2 < palette.count else { return nil }
                    red = Double(palette[index]); green = Double(palette[index + 1]); blue = Double(palette[index + 2])
                }
                let h = red * 256 + green + blue / 256 - 32768
                // The sea surface is the floor; bathymetry never blocks the view.
                let isGround = h > 0 || h > DryBasins.lowestMetres
                    && basins.contains { $0.rows.contains(row) && $0.columns.contains(col) }
                out[row * tileSize + col] = isGround ? Int16(clamping: Int(h.rounded())) : 0
            }
        }
        return out
    }
}

/// Decides when a skyline stops waiting for the network and settles for the tiles on this device.
/// The zoom levels share one, so a dead connection is waited for once.
struct TileWait: Sendable {
    /// Longest wait since the start or the last tile that arrived. A slow network that still
    /// delivers tiles keeps going.
    let limit: Duration
    private(set) var isOver = false
    private var lastTile = ContinuousClock.now

    init(limit: Duration = .seconds(30)) {
        self.limit = limit
    }

    var deadline: ContinuousClock.Instant { lastTile + limit }

    mutating func tileArrived() { lastTile = .now }
    mutating func stop() { isOver = true }
}

/// A block of tiles around a point at one zoom level, sampled with bilinear interpolation.
struct ElevationMosaic: Sendable {
    // Sea level is a valid sample. Keep missing pixels distinct so the coarse
    // mosaic can fill gaps before the last resort flat horizon is used.
    static let missing = Int16.min
    static let maxLatitude = 85.05112878
    let zoom: Int
    let x0: Int
    let y0: Int
    let cols: Int
    let rows: Int
    let data: [Int16]
    /// Number of tiles that were fetched and decoded.
    let loadedTiles: Int
    var isPartial: Bool { loadedTiles < cols * rows }

    static func worldX(_ lon: Double, zoom: Int) -> Double {
        (lon + 180) / 360 * Double(256 << zoom)
    }

    static func worldY(_ lat: Double, zoom: Int) -> Double {
        let s = sin(max(-maxLatitude, min(maxLatitude, lat)) * .pi / 180)
        return (0.5 - log((1 + s) / (1 - s)) / (4 * .pi)) * Double(256 << zoom)
    }

    /// Keep a bounded area around the pin even near the poles. The Mercator
    /// projection otherwise needs hundreds of tiles per layer. Distant rays
    /// outside this area fall back to coarse coverage and are marked partial.
    static func load(latitude: Double, longitude: Double, zoom: Int, radius: Double, store: TerrainTileStore,
                     wait: inout TileWait) async -> ElevationMosaic {
        let dLat = radius / Geodesy.earthRadius * 180 / .pi
        let dLon = dLat / max(0.05, cos(latitude * .pi / 180))
        let maxIndex = (1 << zoom) - 1
        let tileRadius = zoom == 12 ? 3 : (zoom == 10 ? 4 : 5)
        let centerX = Int(floor(worldX(longitude, zoom: zoom) / 256))
        let centerY = Int(floor(worldY(latitude, zoom: zoom) / 256))
        let x0 = max(centerX - tileRadius, Int(floor(worldX(longitude - dLon, zoom: zoom) / 256)))
        let x1 = min(centerX + tileRadius, Int(floor(worldX(longitude + dLon, zoom: zoom) / 256)))
        let y0 = max(0, centerY - tileRadius, Int(floor(worldY(latitude + dLat, zoom: zoom) / 256)))
        let y1 = min(maxIndex, centerY + tileRadius, Int(floor(worldY(latitude - dLat, zoom: zoom) / 256)))
        let cols = x1 - x0 + 1
        let rows = y1 - y0 + 1
        let total = rows * cols

        let stride = cols * 256
        var data = [Int16](repeating: missing, count: stride * rows * 256)
        var loaded = Set<Int>()
        // Wrap tile addresses across the date line, keeping local x continuous.
        @Sendable func address(_ index: Int) -> (x: Int, y: Int) { ((x0 + index % cols) & maxIndex, y0 + index / cols) }
        func insert(_ pixels: [Int16], at position: Int) {
            loaded.insert(position)
            let ox = position % cols * 256
            let oy = position / cols * 256
            for row in 0..<256 {
                let dst = (oy + row) * stride + ox
                data.replaceSubrange(dst..<(dst + 256), with: pixels[(row * 256)..<(row * 256 + 256)])
            }
        }

        if !wait.isOver {
            // Consume each tile immediately, without retaining a second full mosaic.
            // A `nil` result is the timer: the deadline moves with every tile that arrives.
            await withTaskGroup(of: (position: Int, pixels: [Int16]?)?.self) { group in
                let limit = min(6, total)
                var next = 0
                var answered = 0
                func request() {
                    let index = next
                    let (x, y) = address(index)
                    next += 1
                    group.addTask { (index, await store.tile(z: zoom, x: x, y: y)) }
                }
                func startTimer() {
                    let deadline = wait.deadline
                    group.addTask {
                        try? await Task.sleep(until: deadline, clock: .continuous)
                        return nil
                    }
                }
                startTimer()
                while next < limit { request() }
                while answered < total, !Task.isCancelled, let result = await group.next() {
                    if let (position, pixels) = result {
                        answered += 1
                        if let pixels {
                            wait.tileArrived()
                            insert(pixels, at: position)
                        }
                    } else if wait.deadline > .now {
                        startTimer()
                        continue
                    } else {
                        wait.stop()
                    }
                    if answered == limit, loaded.isEmpty { wait.stop() }
                    if wait.isOver { break }
                    if next < total { request() }
                }
                group.cancelAll()
            }
        }
        if wait.isOver {
            for index in 0..<total where !loaded.contains(index) {
                let (x, y) = address(index)
                if let pixels = await store.cachedTile(z: zoom, x: x, y: y) { insert(pixels, at: index) }
            }
        }
        return ElevationMosaic(zoom: zoom, x0: x0, y0: y0, cols: cols, rows: rows, data: data,
                               loadedTiles: loaded.count)
    }

    /// Bilinear elevation, or NaN outside the mosaic.
    func sample(latitude: Double, longitude: Double) -> Double {
        guard abs(latitude) <= Self.maxLatitude else { return .nan }
        let x = Self.worldX(longitude, zoom: zoom) - Double(x0 * 256) - 0.5
        let y = Self.worldY(latitude, zoom: zoom) - Double(y0 * 256) - 0.5
        let w = cols * 256
        let h = rows * 256
        guard x >= 0, y >= 0, x < Double(w - 1), y < Double(h - 1) else { return .nan }
        let ix = Int(x), iy = Int(y)
        let fx = x - Double(ix), fy = y - Double(iy)
        let i = iy * w + ix
        let a = data[i], b = data[i + 1], c = data[i + w], d = data[i + w + 1]
        guard a != Self.missing, b != Self.missing, c != Self.missing, d != Self.missing else { return .nan }
        return (Double(a) * (1 - fx) + Double(b) * fx) * (1 - fy)
            + (Double(c) * (1 - fx) + Double(d) * fx) * fy
    }
}
