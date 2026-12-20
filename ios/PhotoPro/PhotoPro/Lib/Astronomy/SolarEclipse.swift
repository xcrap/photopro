import Foundation

/// Local circumstances above a level horizon. The visible interval can be cut
/// short by sunrise or sunset, so the best observable instant may be a boundary.
struct SolarEclipse: Sendable {
    let start: Date
    let peak: Date
    let end: Date
    let type: EclipseType
    let coverage: Double
    let nearPathLimit: Bool
}

/// Eclipse Predictions by Fred Espenak, NASA's GSFC. Coefficients in
/// solar-eclipses.json use hours of terrestrial time relative to the table epoch.
struct BesselianElements: Decodable, Sendable {
    let hour, deltaT, tanF1, tanF2: Double
    let x, y, d, l1, l2, mu: [Double]

    private struct Shadow {
        let distance: Double
        let outer: Double
        let inner: Double
        let aboveHorizon: Bool

        var overlaps: Bool { distance < outer }
        var type: EclipseType {
            guard distance < abs(inner) else { return .partial }
            return inner < 0 ? .total : .annular
        }

        // Intersection of the apparent discs, as a percentage of the solar disc.
        var coverage: Double {
            let sun = (outer + inner) / 2
            let moon = (outer - inner) / 2
            guard distance > abs(inner) else { return 100 * min(1, pow(moon / sun, 2)) }
            let chord = (distance * distance + sun * sun - moon * moon) / (2 * distance)
            func segment(_ radius: Double, _ offset: Double) -> Double {
                let angle = acos(min(1, max(-1, offset / radius)))
                return radius * radius * (angle - sin(angle) * cos(angle))
            }
            let area = segment(sun, chord) + segment(moon, distance - chord)
            return min(100, max(0, 100 * area / (.pi * sun * sun)))
        }
    }

    func circumstances(on date: Date, latitude: Double, longitude: Double) -> SolarEclipse? {
        let epoch = AstroDateHelper.utcCalendar.startOfDay(for: date)
            .addingTimeInterval(hour * 3600 - deltaT)
        let radians = Double.pi / 180
        let phi = latitude * radians
        let axisRatio = 0.99664719
        let reduced = atan2(axisRatio * sin(phi), cos(phi))
        let north = axisRatio * sin(reduced)
        let radial = cos(reduced)
        let horizon = sin(-0.833 * radians)

        func shadow(_ t: Double) -> Shadow {
            func evaluate(_ a: [Double]) -> Double { a.reversed().reduce(0) { $0 * t + $1 } }
            let dec = evaluate(d) * radians
            // East longitude is positive. Correct the terrestrial hour angle for Earth rotation.
            let h = (evaluate(mu) + longitude - deltaT / 239.346) * radians
            let xi = radial * sin(h)
            let eta = north * cos(dec) - radial * cos(h) * sin(dec)
            let zeta = north * sin(dec) + radial * cos(h) * cos(dec)
            let altitudeSine = sin(phi) * sin(dec) + cos(phi) * cos(dec) * cos(h)
            return Shadow(distance: hypot(evaluate(x) - xi, evaluate(y) - eta),
                          outer: evaluate(l1) - zeta * tanF1, inner: evaluate(l2) - zeta * tanF2,
                          aboveHorizon: altitudeSine >= horizon)
        }

        // Solve each daylight interval separately. Even an eclipse shorter than
        // the daylight sampling step is found by minimising the axis distance.
        func boundary(_ first: Double, _ last: Double, test: (Shadow) -> Bool) -> Double {
            var a = first, b = last
            let initial = test(shadow(a))
            if test(shadow(b)) == initial { return a }
            while abs(b - a) * 3600 > 0.1 {
                let mid = (a + b) / 2
                if test(shadow(mid)) == initial { a = mid } else { b = mid }
            }
            return b
        }

        var intervals: [ClosedRange<Double>] = []
        var rise: Double? = shadow(-3).aboveHorizon ? -3 : nil
        for step in -35...36 {
            let t = Double(step) / 12
            if shadow(t).aboveHorizon {
                if rise == nil { rise = boundary(t - 1.0 / 12, t, test: { $0.aboveHorizon }) }
            } else if let start = rise {
                intervals.append(start...boundary(t, t - 1.0 / 12, test: { $0.aboveHorizon }))
                rise = nil
            }
        }
        if let rise { intervals.append(rise...3) }

        var best: SolarEclipse?
        for interval in intervals {
            var low = interval.lowerBound, high = interval.upperBound
            while (high - low) * 3600 > 0.1 {
                let third = (high - low) / 3
                if shadow(low + third).distance < shadow(high - third).distance {
                    high -= third
                } else {
                    low += third
                }
            }
            let peak = (low + high) / 2
            let local = shadow(peak)
            guard local.overlaps else { continue }
            // The six hour table can end during the final partial phase (e.g. Madeira).
            // Allow up to 30 minutes of extrapolation for the outer contacts only.
            let lower = interval.lowerBound == -3 ? -3.5 : interval.lowerBound
            let upper = interval.upperBound == 3 ? 3.5 : interval.upperBound
            let first = boundary(lower, peak, test: { $0.overlaps && $0.aboveHorizon })
            let last = boundary(upper, peak, test: { $0.overlaps && $0.aboveHorizon })
            if let best, best.coverage >= local.coverage { continue }
            best = SolarEclipse(start: epoch.addingTimeInterval(first * 3600),
                                peak: epoch.addingTimeInterval(peak * 3600),
                                end: epoch.addingTimeInterval(last * 3600),
                                type: local.type, coverage: local.coverage,
                                nearPathLimit: abs(local.distance - abs(local.inner)) < 0.001)
        }
        return best
    }
}
