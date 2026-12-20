import Foundation
import SunCalc

private let maxTimeDiffMinutes: Double = 30
private let maxAzimuthDeviationDegrees: Double = 30
private let minMoonIlluminationPercent: Double = 5

enum ProximityFinder {
    /// Circular azimuth difference: `min(|a − b|, 360 − |a − b|)`.
    static func circularDifference(_ a: Double, _ b: Double) -> Double {
        var diff = abs(a - b).truncatingRemainder(dividingBy: 360)
        if diff > 180 { diff = 360 - diff }
        return diff
    }

    private static func azimuthFromNorth(_ radiansFromSouth: Double) -> Double {
        ((radiansFromSouth * 180 / .pi) + 180).truncatingRemainder(dividingBy: 360)
    }

    private struct PairKey: Hashable {
        let moonTime: Date
        let sunTime: Date
    }

    /// Moon/Sun rise-set pairs within 30 min whose moon is beside the Sun (same-event pairs) or
    /// opposite it (cross pairs) within 30°, with the moon at least 5% illuminated
    /// (ALGORITHM.md → "Proximity Finder"). Days are location-local days. Each day's moonrise and
    /// moonset are paired with the sunrise and sunset of the day before, the same day and the day
    /// after, so pairs that straddle local midnight are found. A pair belongs to the local day of
    /// its earlier event, and only pairs that belong to one of the scanned days are returned.
    static func findProximityEvents(startDate: Date, days: Int, lat: Double, lon: Double, timeZone: TimeZone) -> [ProximityEvent] {
        var events: [ProximityEvent] = []
        let calendar = AstroDateHelper.calendar(for: timeZone)
        guard days > 0,
              let first = calendar.dateInterval(of: .day, for: startDate),
              let before = calendar.dateInterval(of: .day, for: first.start.addingTimeInterval(-1)) else { return [] }

        func sunEvents(on day: DateInterval) -> [(time: Date, isSunrise: Bool)] {
            let sunTimes = SunCalc.getTimes(
                date: AstroDateHelper.localNoon(for: day.start, in: timeZone),
                latitude: lat,
                longitude: lon
            )
            return [sunTimes.sunrise.map { ($0, true) }, sunTimes.sunset.map { ($0, false) }].compactMap { $0 }
        }

        let scanEnd = AstroDateHelper.localMidnight(
            for: AstroDateHelper.addDays(days, to: AstroDateHelper.localNoon(for: first.start, in: timeZone), in: timeZone),
            in: timeZone
        )
        var seen = Set<PairKey>()
        var day = first
        var previousSun = sunEvents(on: before)
        var currentSun = sunEvents(on: first)

        // The extra last pass pairs a moonrise or moonset just after the final midnight with the
        // final day's sunset; pairs that belong to that extra day are dropped below.
        for _ in 0...days {
            guard !Task.isCancelled, let next = calendar.dateInterval(of: .day, for: day.end) else { break }
            let nextSun = sunEvents(on: next)
            let moonTimes = SunCalc.getMoonTimes(date: day.start, latitude: lat, longitude: lon, until: day.end)
            let suns = previousSun + currentSun + nextSun
            previousSun = currentSun
            currentSun = nextSun
            day = next

            var pairs: [(moonTime: Date, sunTime: Date, type: ProximityType)] = []
            for sun in suns {
                if let mr = moonTimes.rise { pairs.append((mr, sun.time, sun.isSunrise ? .moonriseSunrise : .moonriseSunset)) }
                if let ms = moonTimes.set { pairs.append((ms, sun.time, sun.isSunrise ? .moonsetSunrise : .moonsetSunset)) }
            }

            for pair in pairs {
                let timeDiffMinutes = abs(pair.moonTime.timeIntervalSince(pair.sunTime)) / 60
                guard timeDiffMinutes <= maxTimeDiffMinutes else { continue }
                let pairDay = calendar.startOfDay(for: min(pair.moonTime, pair.sunTime))
                guard pairDay >= first.start, pairDay < scanEnd,
                      seen.insert(PairKey(moonTime: pair.moonTime, sunTime: pair.sunTime)).inserted else { continue }

                let midpoint = Date(timeIntervalSince1970:
                    (pair.moonTime.timeIntervalSince1970 + pair.sunTime.timeIntervalSince1970) / 2)

                let moonPos = SunCalc.getMoonPosition(timeAndDate: midpoint, latitude: lat, longitude: lon)
                let sunPos = SunCalc.getSunPosition(timeAndDate: midpoint, latitude: lat, longitude: lon)
                let moonAzimuth = azimuthFromNorth(moonPos.azimuth)
                let sunAzimuth = azimuthFromNorth(sunPos.azimuth)

                let targetAzimuth = pair.type.isCrossPair ? sunAzimuth + 180 : sunAzimuth
                let deviation = circularDifference(moonAzimuth, targetAzimuth)
                guard deviation <= maxAzimuthDeviationDegrees else { continue }

                let illumination = SunCalc.getMoonIllumination(timeAndDate: midpoint).fraction * 100
                guard illumination >= minMoonIlluminationPercent else { continue }
                let illuminationPercent = Int(illumination.rounded())

                let direction = Formatting.compassDirection(moonAzimuth)
                let deviationText = "\(Int(deviation.rounded()))\u{00B0}"
                let description = pair.type.isCrossPair
                    ? "Moon opposite the Sun (\(deviationText) off) at \(direction), \(illuminationPercent)% illuminated"
                    : "Moon \(deviationText) from Sun at \(direction), \(illuminationPercent)% illuminated"

                events.append(ProximityEvent(
                    date: pairDay,
                    type: pair.type,
                    timeDiffMinutes: (timeDiffMinutes * 10).rounded() / 10,
                    azimuthDiff: (deviation * 10).rounded() / 10,
                    moonIllumination: Double(illuminationPercent),
                    description: description,
                    moonTime: pair.moonTime,
                    sunTime: pair.sunTime
                ))
            }
        }

        events.sort { ($0.date, $0.sunTime) < ($1.date, $1.sunTime) }
        return events
    }
}
