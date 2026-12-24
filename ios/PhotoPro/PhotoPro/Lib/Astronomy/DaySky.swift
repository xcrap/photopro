import Foundation
import SunCalc

/// The light by the altitude of the Sun's centre (ALGORITHM.md → "Light bands").
enum DayLight: Int, Sendable {
    case night, twilight, blue, golden, day

    /// Where each light after the first begins, in degrees. The golden and blue limits are the photographer hours'.
    static let limits = [-18.0, -6, -4, 6]

    init(altitude: Double) {
        self = DayLight(rawValue: Self.limits.count { $0 <= altitude }) ?? .day
    }
}

/// The Sun and the Moon through a stretch of time, for the drawings of a day or a night.
/// Exact event times come from `SunCalculator` and `MoonCalculator`.
struct DaySky: Sendable {
    struct Key: Equatable, Sendable {
        let start: Date
        let end: Date
        let latitude: Double
        let longitude: Double
    }

    struct Sample: Sendable {
        let time: Date
        /// Altitude of the Sun's centre in degrees, without refraction.
        let sun: Double
        /// Apparent altitude of the Moon's upper limb in degrees, 0 at the listed rise and set.
        let moon: Double
    }

    struct Band: Equatable, Sendable {
        let light: DayLight
        let start: Date
        let end: Date
    }

    private static let step: TimeInterval = 10 * 60

    let start: Date
    let end: Date
    let samples: [Sample]
    /// The changing light from `start` to `end`, without gaps.
    let bands: [Band]
    /// When the Moon is up.
    let moonUp: [DateInterval]

    init(_ key: Key) {
        start = key.start
        end = max(key.end, key.start.addingTimeInterval(1))
        let length = end.timeIntervalSince(start)
        let steps = max(1, Int((length / Self.step).rounded(.up)))
        samples = (0...steps).map { [start] index in
            let time = start.addingTimeInterval(length * Double(index) / Double(steps))
            let moon = SunCalc.getMoonPosition(timeAndDate: time, latitude: key.latitude, longitude: key.longitude)
            return Sample(time: time, sun: SunCalculator.getSunPosition(date: time, lat: key.latitude, lon: key.longitude).altitude,
                          moon: moon.upperLimbAltitude * 180 / .pi)
        }
        bands = Self.bands(samples)
        moonUp = Self.moonUp(samples)
    }

    /// Where a time stands between the start, 0, and the end, 1.
    func share(_ time: Date) -> Double { time.timeIntervalSince(start) / end.timeIntervalSince(start) }

    func contains(_ time: Date) -> Bool { time >= start && time <= end }

    /// How long it is fully dark with the Moon below the horizon.
    var darkWithoutMoon: TimeInterval {
        bands.filter { $0.light == .night }.reduce(0) { total, band in
            let dark = DateInterval(start: band.start, end: band.end)
            let moonlit = moonUp.compactMap { $0.intersection(with: dark)?.duration }.reduce(0, +)
            return total + dark.duration - moonlit
        }
    }

    // MARK: - Crossings, on a straight line between two samples

    private static func crossing(_ a: (Date, Double), _ b: (Date, Double), at altitude: Double) -> Date {
        a.0.addingTimeInterval(b.0.timeIntervalSince(a.0) * (altitude - a.1) / (b.1 - a.1))
    }

    private static func bands(_ samples: [Sample]) -> [Band] {
        guard let first = samples.first, let last = samples.last else { return [] }
        var bands: [Band] = []
        var start = first.time
        for (a, b) in zip(samples, samples.dropFirst()) {
            let from = DayLight(altitude: a.sun).rawValue, to = DayLight(altitude: b.sun).rawValue
            // Two lights can end between samples, such as the blue hour near the equator.
            for index in from < to ? Array(from..<to) : Array((to..<from).reversed()) {
                let time = crossing((a.time, a.sun), (b.time, b.sun), at: DayLight.limits[index])
                bands.append(Band(light: DayLight(rawValue: from < to ? index : index + 1) ?? .day, start: start, end: time))
                start = time
            }
        }
        bands.append(Band(light: DayLight(altitude: last.sun), start: start, end: last.time))
        return bands
    }

    private static func moonUp(_ samples: [Sample]) -> [DateInterval] {
        guard let first = samples.first, let last = samples.last else { return [] }
        var intervals: [DateInterval] = []
        var rise = first.moon > 0 ? first.time : nil
        for (a, b) in zip(samples, samples.dropFirst()) where (a.moon > 0) != (b.moon > 0) {
            let time = crossing((a.time, a.moon), (b.time, b.moon), at: 0)
            if let start = rise {
                intervals.append(DateInterval(start: start, end: max(start, time)))
                rise = nil
            } else {
                rise = time
            }
        }
        if let rise { intervals.append(DateInterval(start: rise, end: last.time)) }
        return intervals
    }
}
