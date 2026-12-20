import Foundation
import SunCalc

/// Moon ephemeris from Meeus, "Astronomical Algorithms", chapter 47: the displayed distance,
/// supermoons and full/new moon instants. The series lives in the SunCalc fork, which uses it for
/// the Moon's position and rise/set too. See ALGORITHM.md → "Moon Ephemeris" and the appendix.
enum MoonEphemeris {
    /// Full moons closer than this are supermoons (ALGORITHM.md → "Special Moon Events").
    static let supermoonDistanceKm: Double = 362_000

    /// Aberration correction applied to the Sun's true longitude (degrees).
    private static let sunAberrationDeg = 0.00569

    struct Series: Sendable {
        /// Geocentric ecliptic longitude of the Moon, degrees 0–360.
        var longitude: Double
        /// Geocentric Earth–Moon distance, km.
        var distanceKm: Double
    }

    static func normalizeDegrees(_ value: Double) -> Double {
        let r = value.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// Meeus ch. 47 longitude and distance from the SunCalc fork, which holds the series (Tables 47.A and
    /// 47.B) and evaluates it at TT = UT + ΔT.
    static func series(at date: Date) -> Series {
        let moon = SunCalc.getMoonEclipticPosition(timeAndDate: date)
        return Series(longitude: moon.longitude, distanceKm: moon.distance)
    }

    /// Geocentric ecliptic longitude of the Moon in degrees (0–360).
    static func eclipticLongitude(at date: Date) -> Double {
        series(at: date).longitude
    }

    /// Geocentric Earth–Moon distance in km.
    static func distanceKm(at date: Date) -> Double {
        series(at: date).distanceKm
    }

    /// Moon − Sun ecliptic longitude in degrees (0 = new moon, 180 = full moon).
    static func elongation(at date: Date) -> Double {
        let sunLongitude = SolarLongitude.getSolarLongitude(date) - sunAberrationDeg
        return normalizeDegrees(eclipticLongitude(at: date) - sunLongitude)
    }

    // MARK: - Full / New Moon Detection

    enum PhaseTarget: Sendable {
        case new
        case full
    }

    private static func isBeforeTarget(_ elongation: Double, _ target: PhaseTarget) -> Bool {
        switch target {
        case .full: return elongation < 180
        case .new: return elongation > 180
        }
    }

    private static func hasCrossedTarget(previous: Double, current: Double, _ target: PhaseTarget) -> Bool {
        switch target {
        case .full: return previous < 180 && current >= 180
        case .new: return previous > 300 && current < 60
        }
    }

    /// Every new or full moon instant in `[start, end)`.
    /// Samples the elongation once per day, then bisects the crossing day to under 1 second.
    static func findPhaseInstants(start: Date, end: Date, target: PhaseTarget) -> [Date] {
        var results: [Date] = []
        let startT = start.timeIntervalSince1970
        let endT = end.timeIntervalSince1970
        var t = startT
        var previous = elongation(at: start)

        while t < endT {
            let next = t + 86400
            let current = elongation(at: Date(timeIntervalSince1970: next))

            if hasCrossedTarget(previous: previous, current: current, target) {
                var lo = t
                var hi = next
                while hi - lo > 1 {
                    let mid = (lo + hi) / 2
                    if isBeforeTarget(elongation(at: Date(timeIntervalSince1970: mid)), target) {
                        lo = mid
                    } else {
                        hi = mid
                    }
                }
                let instant = ((lo + hi) / 2).rounded()
                if instant >= startT && instant < endT {
                    results.append(Date(timeIntervalSince1970: instant))
                }
            }

            previous = current
            t = next
        }

        return results
    }
}
