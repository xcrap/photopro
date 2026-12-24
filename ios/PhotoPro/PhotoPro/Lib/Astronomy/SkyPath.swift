import Foundation

/// The Sun's or Moon's path across the sky for the map planner, drawn as the sky dome seen from
/// above: the horizon is a circle around the spot and a point at altitude h sits at
/// radius × cos h.
enum SkyPath {
    typealias Body = TerrainHorizon.Body

    struct Point: Sendable {
        /// Degrees from north, clockwise.
        var azimuth: Double
        /// Degrees above the horizon (0 at rise/set).
        var altitude: Double
    }

    /// The path follows the apparent altitude of the upper limb. That is 0 at the listed rise and
    /// set for either body, so the path meets the horizon exactly at the rise and set rays.
    private static func raw(_ body: Body, _ date: Date, _ lat: Double, _ lon: Double) -> (azimuth: Double, altitude: Double) {
        let apparent = TerrainHorizon.apparentPosition(body, at: date, latitude: lat, longitude: lon)
        return (apparent.azimuth, apparent.upperLimb)
    }

    /// Where the body is at `date`, on the same scale as `runs` (altitude 0 = on the horizon).
    static func position(_ body: Body, at date: Date, lat: Double, lon: Double) -> (point: Point, up: Bool) {
        let pos = raw(body, date, lat, lon)
        return (Point(azimuth: pos.azimuth, altitude: pos.altitude), pos.altitude > 0)
    }

    /// The body's path between `start` and `end`, as runs of points while it is up. Each run
    /// starts/ends exactly on the horizon (interpolated rise/set) unless `start`/`end` cut it.
    static func runs(_ body: Body, from start: Date, to end: Date, lat: Double, lon: Double, stepMinutes: Double = 5) -> [[Point]] {
        var runs: [[Point]] = []
        var current: [Point]?
        var previous: (time: Date, altitude: Double)?
        var time = start
        while time <= end {
            let pos = raw(body, time, lat, lon)
            let up = pos.altitude > 0
            if let prev = previous, up != (prev.altitude > 0) {
                let f = -prev.altitude / (pos.altitude - prev.altitude)
                let crossing = prev.time.addingTimeInterval(f * time.timeIntervalSince(prev.time))
                let onHorizon = Point(azimuth: raw(body, crossing, lat, lon).azimuth, altitude: 0)
                if up {
                    current = [onHorizon]
                } else if var run = current {
                    run.append(onHorizon)
                    runs.append(run)
                    current = nil
                }
            } else if previous == nil && up {
                current = []
            }
            if up { current?.append(Point(azimuth: pos.azimuth, altitude: pos.altitude)) }
            previous = (time, pos.altitude)
            time = time.addingTimeInterval(stepMinutes * 60)
        }
        if let current { runs.append(current) }
        return runs.filter { $0.count > 1 }
    }

    /// Ground distance from the spot for a sky point.
    static func distance(altitude: Double, radius: Double) -> Double {
        // The rise/set offset can put a near-zenith point just past 90°.
        // Keep its marker at the pin rather than reflecting it onto the opposite bearing.
        radius * cos(min(90, max(0, altitude)) * .pi / 180)
    }

    /// Ground radius of the horizon circle: 0.42 × the map's shorter side, rounded to a quarter
    /// octave so that pans and small zooms keep the same geometry.
    static func radius(metersPerPoint: Double, shortSide: Double) -> Double {
        let meters = 0.42 * shortSide * metersPerPoint
        guard meters.isFinite, meters > 0 else { return 5_000 }
        return pow(2, (log2(meters) * 4).rounded() / 4)
    }

    /// Where each rise or set ray carries its time, as a share of its length: 0.6, or nearer or
    /// farther where rays run so close together that the times would cover each other.
    static func labelShares(azimuths: [Double]) -> [Double] {
        // The size of a time in 12-hour format, as a share of the radius.
        let width = 0.9, height = 0.26
        var placed: [(x: Double, y: Double)] = []
        return azimuths.map { azimuth in
            let x = sin(azimuth * .pi / 180), y = cos(azimuth * .pi / 180)
            /// Distance to the nearest time or the pin. From 1 on they stand clear of each other.
            func room(_ share: Double) -> Double {
                let pin = max(abs(share * x) / (width / 2 + 0.1), abs(share * y) / (height / 2 + 0.1))
                return placed.reduce(pin) { min($0, max(abs(share * x - $1.x) / width, abs(share * y - $1.y) / height)) }
            }
            let shares = [0.6, 0.35, 0.85, 0.3, 0.9]
            let share = shares.first { room($0) >= 1 } ?? shares.max { room($0) < room($1) } ?? shares[0]
            placed.append((share * x, share * y))
            return share
        }
    }
}
