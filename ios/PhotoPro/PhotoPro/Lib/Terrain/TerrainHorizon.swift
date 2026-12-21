import Foundation
import SunCalc

/// The terrain skyline around a point: the highest apparent angle of the ground in every direction,
/// accounting for Earth's curvature and terrestrial refraction (ALGORITHM.md → "Terrain Horizon").
/// Trees and buildings are not in the elevation data.
struct HorizonProfile: Sendable {
    static let rayCount = 720 // one ray every 0.5°

    let latitude: Double
    let longitude: Double
    /// Ground elevation at the point (m).
    let elevation: Double
    /// Apparent skyline altitude (degrees) for every half degree of azimuth from north.
    let angles: [Float]
    /// Distance (m) to the point that forms the skyline.
    let distances: [Float]
    /// `true` where the skyline is the open sea rather than land.
    let sea: [Bool]
    /// False if the observer's ground elevation is unavailable.
    var hasElevationData = true
    var isPartial = false
    /// Tiles that could not be read; a retry can fill them.
    var missingTiles = 0
    var hasMissingTiles: Bool { missingTiles > 0 }
    let id = UUID()

    static func unavailable(latitude: Double, longitude: Double) -> Self {
        Self(latitude: latitude, longitude: longitude, elevation: 0,
             angles: [0], distances: [0], sea: [false], hasElevationData: false)
    }

    /// Skyline altitude at any azimuth: linear interpolation between the two neighbouring rays.
    func skyline(atAzimuth azimuth: Double) -> Double {
        let steps = angles.count
        let normalized = (azimuth.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let x = normalized / 360 * Double(steps)
        let i = Int(x) % steps
        let j = (i + 1) % steps
        let f = x - floor(x)
        return Double(angles[i]) * (1 - f) + Double(angles[j]) * f
    }

    private func nearestRay(_ azimuth: Double) -> Int {
        let normalized = (azimuth.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return Int((normalized / 360 * Double(angles.count)).rounded()) % angles.count
    }

    func skylineDistance(atAzimuth azimuth: Double) -> Double { Double(distances[nearestRay(azimuth)]) }
    func skylineIsSea(atAzimuth azimuth: Double) -> Bool { sea[nearestRay(azimuth)] }
}

enum TerrainHorizon {
    private static let refraction = 0.13
    private static let eyeHeight = 1.7
    private static let maxDistance = 160_000.0
    private static let levels: [(zoom: Int, radius: Double)] = [(12, 4_500), (10, 32_000), (8, 170_000)]

    /// Load one level at a time so the tile request limit applies to the whole skyline.
    @concurrent
    static func compute(latitude: Double, longitude: Double, store: TerrainTileStore = .shared,
                        wait: TileWait = TileWait()) async -> HorizonProfile {
        guard abs(latitude) <= ElevationMosaic.maxLatitude, abs(longitude) <= 180 else {
            return .unavailable(latitude: latitude, longitude: longitude)
        }
        var mosaics: [ElevationMosaic] = []
        var wait = wait
        for level in levels {
            guard !Task.isCancelled else {
                return .unavailable(latitude: latitude, longitude: longitude)
            }
            mosaics.append(await ElevationMosaic.load(
                latitude: latitude, longitude: longitude, zoom: level.zoom, radius: level.radius, store: store,
                wait: &wait
            ))
        }
        return skyline(latitude: latitude, longitude: longitude, mosaics: mosaics)
    }

    /// The ray march itself (pure; `mosaics` are zoom 12, 10 and 8).
    static func skyline(latitude: Double, longitude: Double, mosaics: [ElevationMosaic]) -> HorizonProfile {
        guard mosaics.count == levels.count, !Task.isCancelled else {
            return .unavailable(latitude: latitude, longitude: longitude)
        }
        let earth = Geodesy.earthRadius
        // A missing sample, the observer's ground included, falls back to the next coarser zoom: 12 → 10 → 8.
        let fine = mosaics[0].sample(latitude: latitude, longitude: longitude)
        var ground = fine
        for coarser in mosaics.dropFirst() where !ground.isFinite {
            ground = coarser.sample(latitude: latitude, longitude: longitude)
        }
        guard ground.isFinite else { return .unavailable(latitude: latitude, longitude: longitude) }
        let missingTiles = mosaics.reduce(0) { $0 + $1.cols * $1.rows - $1.loadedTiles }
        var partial = !fine.isFinite || missingTiles > 0
        let eye = ground + eyeHeight
        let degreesPerRadian = 180 / Double.pi

        // Every ray samples the same distances, so their arcs, curvature drops and zoom levels are shared.
        var steps: [(distance: Double, sinArc: Double, cosArc: Double, drop: Double, level: Int)] = []
        var d = 25.0
        while d <= maxDistance {
            let arc = d / earth
            steps.append((d, sin(arc), cos(arc), (d * d) / (2 * earth) * (1 - refraction),
                          d < 4_000 ? 0 : (d < 30_000 ? 1 : 2)))
            d += max(15, d * 0.008)
        }
        let sinLat = sin(latitude * .pi / 180)
        let cosLat = cos(latitude * .pi / 180)

        var angles = [Float](repeating: 0, count: HorizonProfile.rayCount)
        var distances = [Float](repeating: 0, count: HorizonProfile.rayCount)
        var sea = [Bool](repeating: true, count: HorizonProfile.rayCount)

        for ray in 0..<HorizonProfile.rayCount {
            if Task.isCancelled { return .unavailable(latitude: latitude, longitude: longitude) }
            let azimuth = Double(ray) * 360 / Double(HorizonProfile.rayCount) * .pi / 180
            let north = cos(azimuth)
            let east = sin(azimuth)
            var best = -Double.infinity
            var bestDistance = maxDistance
            var bestSea = true

            for step in steps {
                // Great-circle destination, as in Geodesy.destination, but with the longitude
                // left continuous across the date line because the mosaics extend past ±180°.
                let sinSampleLat = sinLat * step.cosArc + cosLat * step.sinArc * north
                let lat = asin(sinSampleLat) * degreesPerRadian
                let lon = longitude
                    + atan2(east * step.sinArc * cosLat, step.cosArc - sinLat * sinSampleLat) * degreesPerRadian
                var h = mosaics[step.level].sample(latitude: lat, longitude: lon)
                if !h.isFinite {
                    partial = true
                    for coarser in mosaics[(step.level + 1)...] where !h.isFinite {
                        h = coarser.sample(latitude: lat, longitude: lon)
                    }
                }
                let measured = h.isFinite
                if !measured { h = 0 }
                let angle = atan((h - step.drop - eye) / step.distance)
                if angle > best {
                    best = angle
                    bestDistance = step.distance
                    bestSea = measured && h < 1 && !DryBasins.contains(latitude: lat, longitude: lon)
                }
            }

            angles[ray] = Float(best * degreesPerRadian)
            distances[ray] = Float(bestDistance)
            sea[ray] = bestSea
        }

        return HorizonProfile(latitude: latitude, longitude: longitude, elevation: ground,
                              angles: angles, distances: distances, sea: sea,
                              isPartial: partial, missingTiles: missingTiles)
    }

    // MARK: - First and last light

    enum Body: Sendable {
        case sun
        case moon
    }

    /// Where a body appears from a point, in degrees.
    struct Apparent: Sendable {
        /// Azimuth of the centre from north, clockwise.
        var azimuth: Double
        /// Refracted altitude of the centre.
        var altitude: Double
        /// Refracted altitude of the upper limb. It is 0 at the listed rise and set.
        var upperLimb: Double
    }

    /// How far level ground or open sea lies below the horizontal for the 1.7 m eye: 0.039°, the
    /// skyline the ray march finds there. The listed rise and set put the horizon at 0°, so the
    /// skyline is measured from this level-ground horizon (ALGORITHM.md → "First and last light").
    static let levelDip = sqrt(2 * eyeHeight * (1 - refraction) / Geodesy.earthRadius) * 180 / .pi

    struct Light: Sendable {
        /// First hidden → visible change of the local day (sun: first light; moon: clears the terrain).
        var first: Date?
        /// Last visible → hidden change (sun: last light; moon: drops behind the terrain).
        var last: Date?
        /// A day with no crossings can be continuously visible or continuously hidden.
        var visibleAtStart = false
        var visibleAllDay: Bool { visibleAtStart && first == nil && last == nil }
    }

    /// Apparent position of the body. The fork refracts the centre and the upper limb with the
    /// refraction that rise and set assume, 34′ on the apparent horizon.
    static func apparentPosition(_ body: Body, at date: Date, latitude: Double, longitude: Double) -> Apparent {
        let degrees = 180 / Double.pi
        func fromNorth(_ azimuth: Double) -> Double { (azimuth * degrees + 180).truncatingRemainder(dividingBy: 360) }
        switch body {
        case .sun:
            let pos = SunCalc.getSunPosition(timeAndDate: date, latitude: latitude, longitude: longitude)
            return Apparent(azimuth: fromNorth(pos.azimuth), altitude: pos.apparentAltitude * degrees,
                            upperLimb: pos.upperLimbAltitude * degrees)
        case .moon:
            let pos = SunCalc.getMoonPosition(timeAndDate: date, latitude: latitude, longitude: longitude)
            return Apparent(azimuth: fromNorth(pos.azimuth), altitude: pos.altitude * degrees,
                            upperLimb: pos.upperLimbAltitude * degrees)
        }
    }

    /// Signed height of the upper limb above the skyline, in degrees. Over level ground or open sea
    /// it is 0 at the listed rise and set.
    static func clearance(_ body: Body, at date: Date, profile: HorizonProfile) -> Double {
        let p = apparentPosition(body, at: date, latitude: profile.latitude, longitude: profile.longitude)
        return p.upperLimb - (profile.skyline(atAzimuth: p.azimuth) + levelDip)
    }

    /// Visible once the upper limb clears the skyline.
    static func isVisible(_ body: Body, at date: Date, profile: HorizonProfile) -> Bool {
        clearance(body, at: date, profile: profile) > 0
    }

    private static func refine(_ body: Body, profile: HorizonProfile, before: Date, after: Date, rising: Bool) -> Date {
        var lo = before.timeIntervalSince1970
        var hi = after.timeIntervalSince1970
        while hi - lo > 5 {
            let mid = (lo + hi) / 2
            if isVisible(body, at: Date(timeIntervalSince1970: mid), profile: profile) == rising {
                hi = mid
            } else {
                lo = mid
            }
        }
        return Date(timeIntervalSince1970: (lo + hi) / 2)
    }

    /// First and last light over the real skyline for the local day containing `date`:
    /// scan from local midnight every 2 minutes, bisecting each change to within 5 s.
    static func light(_ body: Body, on date: Date, profile: HorizonProfile, timeZone: TimeZone) -> Light {
        let calendar = AstroDateHelper.calendar(for: timeZone)
        guard profile.hasElevationData, let day = calendar.dateInterval(of: .day, for: date) else { return Light() }
        var t = day.start
        var previous = isVisible(body, at: t, profile: profile)
        var light = Light(visibleAtStart: previous)
        let end = day.end.addingTimeInterval(-0.001)
        while t < end {
            if Task.isCancelled { return Light() }
            let next = min(t.addingTimeInterval(120), end)
            let up = isVisible(body, at: next, profile: profile)
            if up != previous {
                let edge = refine(body, profile: profile, before: t, after: next, rising: up)
                if up, light.first == nil { light.first = edge }
                if !up { light.last = edge }
            }
            previous = up
            t = next
        }
        return light
    }
}
