import Foundation
import SunCalc

/// A slider minute is elapsed time from the location's first instant of the day.
/// This skips missing wall times and gives both occurrences of a repeated hour their own positions.
struct PlannerDay: Equatable, Sendable {
    let timeZone: TimeZone
    let start: Date
    let end: Date

    init(containing date: Date, in timeZone: TimeZone) {
        self.timeZone = timeZone
        let calendar = AstroDateHelper.calendar(for: timeZone)
        if let interval = calendar.dateInterval(of: .day, for: date) {
            start = interval.start
            end = interval.end
        } else {
            start = calendar.startOfDay(for: date)
            end = calendar.startOfDay(for: AstroDateHelper.addDays(1, to: date, in: timeZone))
        }
    }

    func contains(_ time: Date) -> Bool { time >= start && time < end }

    var lastMinute: Double { max(0, ceil(end.timeIntervalSince(start) / 60) - 1) }

    func minute(at time: Date) -> Double {
        min(lastMinute, max(0, floor(time.timeIntervalSince(start) / 60)))
    }

    func time(at minute: Double) -> Date {
        start.addingTimeInterval(min(lastMinute, max(0, minute.rounded())) * 60)
    }

    /// Retain the exact instant for the selected event. On another day or at another
    /// location, keep its local clock time where possible instead of its UTC offset.
    func matching(_ time: Date, from originalZone: TimeZone) -> Date {
        if timeZone == originalZone, contains(time) { return time }
        let source = AstroDateHelper.calendar(for: originalZone)
        let clock = source.dateComponents([.hour, .minute, .second], from: time)
        let calendar = AstroDateHelper.calendar(for: timeZone)
        guard let match = calendar.nextDate(after: start.addingTimeInterval(-1), matching: clock,
                                           matchingPolicy: .nextTime, repeatedTimePolicy: .first),
              match < end else { return self.time(at: lastMinute) }
        return max(start, match)
    }
}

/// One direction from the map pin. Rise and set are fixed for the day.
/// The moving ray represents the selected instant, which can also be live.
struct PlannerEvent: Identifiable, Sendable {
    enum Kind: String, Sendable {
        case sunrise, sunset, moonrise, moonset, sunNow, sunBelow, moonNow, moonBelow
    }

    let kind: Kind
    let label: String
    let time: Date
    /// Degrees from north, clockwise.
    let azimuth: Double
    /// Apparent altitude of the upper limb, 0 at rise and set, which places the ray on the sky path.
    var altitude: Double?
    /// Apparent altitude of the centre, for the readout.
    var apparentAltitude: Double?
    var onHorizon = false

    /// Two moonrises or moonsets can fall in one day at high latitudes.
    var id: String { "\(kind.rawValue)-\(time.timeIntervalSince1970)" }
    var isDashed: Bool { kind == .sunBelow || kind == .moonBelow }
}

enum PlannerRays {
    static func sunAzimuth(at date: Date, lat: Double, lon: Double) -> Double {
        SunCalculator.getSunPosition(date: date, lat: lat, lon: lon).azimuth
    }

    static func moonPosition(at date: Date, lat: Double, lon: Double) -> (azimuth: Double, altitude: Double) {
        let pos = SunCalc.getMoonPosition(timeAndDate: date, latitude: lat, longitude: lon)
        let azimuth = (pos.azimuth * 180 / .pi + 180).truncatingRemainder(dividingBy: 360)
        return (azimuth, pos.altitude * 180 / .pi)
    }

    /// Rise and set inside the local day [start, end), like the sky path and the slider.
    static func events(_ body: SkyPath.Body, day: PlannerDay, lat: Double, lon: Double) -> [PlannerEvent] {
        var events: [PlannerEvent] = []
        switch body {
        case .sun:
            let sun = sunRiseSet(day: day, lat: lat, lon: lon)
            if let rise = sun.rise {
                events.append(PlannerEvent(kind: .sunrise, label: "Sunrise", time: rise, azimuth: sunAzimuth(at: rise, lat: lat, lon: lon)))
            }
            if let set = sun.set {
                events.append(PlannerEvent(kind: .sunset, label: "Sunset", time: set, azimuth: sunAzimuth(at: set, lat: lat, lon: lon)))
            }
        case .moon:
            let moon = MoonCalculator.getMoonCrossings(date: day.start, lat: lat, lon: lon, timeZone: day.timeZone)
            for rise in moon.rises {
                events.append(PlannerEvent(kind: .moonrise, label: "Moonrise", time: rise, azimuth: moonPosition(at: rise, lat: lat, lon: lon).azimuth))
            }
            for set in moon.sets {
                events.append(PlannerEvent(kind: .moonset, label: "Moonset", time: set, azimuth: moonPosition(at: set, lat: lat, lon: lon).azimuth))
            }
        }
        return events
    }

    /// One marker per kind, preferring the local noon's own solar day when two overlap.
    static func sunRiseSet(day: PlannerDay, lat: Double, lon: Double) -> (rise: Date?, set: Date?) {
        LocalSunDay(day: day, lat: lat, lon: lon).mapRiseSet
    }

    /// The solvers bisect to half a second. Only sample again close to the horizon.
    /// Checking time rather than a fixed angle matters when the disc grazes the Arctic horizon.
    private static func onHorizon(_ body: SkyPath.Body, at time: Date, lat: Double, lon: Double, limb: Double) -> Bool {
        guard abs(limb) < 0.003 else { return false }
        func above(_ offset: TimeInterval) -> Bool {
            TerrainHorizon.apparentPosition(body, at: time.addingTimeInterval(offset),
                                            latitude: lat, longitude: lon).upperLimb > 0
        }
        return limb == 0 || above(-0.5) != above(0.5)
    }

    static func position(_ body: SkyPath.Body, at time: Date, lat: Double, lon: Double) -> PlannerEvent {
        let apparent = TerrainHorizon.apparentPosition(body, at: time, latitude: lat, longitude: lon)
        let atHorizon = onHorizon(body, at: time, lat: lat, lon: lon, limb: apparent.upperLimb)
        let up = atHorizon || apparent.upperLimb > 0
        let kind: PlannerEvent.Kind = switch body {
        case .sun: up ? .sunNow : .sunBelow
        case .moon: up ? .moonNow : .moonBelow
        }
        return PlannerEvent(kind: kind, label: body == .sun ? "Sun" : "Moon", time: time,
                            azimuth: apparent.azimuth, altitude: apparent.upperLimb,
                            apparentAltitude: apparent.altitude, onHorizon: atHorizon)
    }

    /// Signed clearance of the upper limb, the same test as first and last light.
    static func clearance(_ body: SkyPath.Body, at time: Date, profile: HorizonProfile) -> Double {
        TerrainHorizon.clearance(body, at: time, profile: profile)
    }
}
