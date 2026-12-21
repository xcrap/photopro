import Foundation

/// Dry land far below sea level (ALGORITHM.md → "Skyline"). The tiles hold the sea floor as negative
/// heights too, so only these areas keep theirs. Each box contains its whole basin and no sea: a
/// border through either would add a false cliff.
enum DryBasins {
    struct Box: Sendable {
        let latitudes: ClosedRange<Double>
        let longitudes: ClosedRange<Double>
    }

    /// Below the lowest dry land, the shore of the Dead Sea.
    static let lowestMetres = -500.0

    static let boxes = [
        // Death Valley
        Box(latitudes: 35.75...36.76, longitudes: -117.23 ... -116.49),
        // Salton Trough and Laguna Salada
        Box(latitudes: 32.1...33.8, longitudes: -116.33 ... -115.2),
        // Dead Sea, Jordan Valley and Sea of Galilee
        Box(latitudes: 30.45...33.0, longitudes: 35.14...35.86),
        // Danakil Depression, in two boxes that stay clear of the Red Sea
        Box(latitudes: 12.6...14.2, longitudes: 39.95...41.5),
        Box(latitudes: 14.2...14.82, longitudes: 39.95...40.66),
        // Lake Assal, 1 km from the bay of Ghoubbet
        Box(latitudes: 11.56...11.97, longitudes: 42.24...42.505),
        // Turpan
        Box(latitudes: 42.3...43.1, longitudes: 88.4...90.1),
        // Qattara, Siwa and Faiyum
        Box(latitudes: 28.55...30.65, longitudes: 24.55...31.25),
        // Gran Bajo de San Julián
        Box(latitudes: -49.73 ... -49.37, longitudes: -68.66 ... -68.02)
    ]

    static func contains(latitude: Double, longitude: Double) -> Bool {
        boxes.contains { $0.latitudes.contains(latitude) && $0.longitudes.contains(longitude) }
    }

    /// The pixels of a tile whose centres lie in a basin.
    static func pixels(z: Int, x: Int, y: Int) -> [(rows: Range<Int>, columns: Range<Int>)] {
        func range(_ from: Double, _ to: Double, tile: Int) -> Range<Int> {
            let origin = Double(tile * TerrainTileStore.tileSize) + 0.5
            func index(_ world: Double) -> Int {
                Int(max(0, min(Double(TerrainTileStore.tileSize), (world - origin).rounded(.up))))
            }
            return index(from)..<index(to)
        }
        return boxes.compactMap { box in
            let columns = range(ElevationMosaic.worldX(box.longitudes.lowerBound, zoom: z),
                                ElevationMosaic.worldX(box.longitudes.upperBound, zoom: z), tile: x)
            let rows = range(ElevationMosaic.worldY(box.latitudes.upperBound, zoom: z),
                             ElevationMosaic.worldY(box.latitudes.lowerBound, zoom: z), tile: y)
            return rows.isEmpty || columns.isEmpty ? nil : (rows, columns)
        }
    }
}
