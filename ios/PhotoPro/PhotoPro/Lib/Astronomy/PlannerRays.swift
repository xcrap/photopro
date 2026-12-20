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
        if timeZone == originalZone, time >= start, time < end { return time }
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
    /// SunCalc's altitude, which places the ray on the sky path.
    var altitude: Double?
    /// Refracted altitude for the readout, the same as first and last light use.
    var apparentAltitude: Double?

    var id: String { kind.rawValue }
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
            let moon = MoonCalculator.getMoonRiseSet(date: day.start, lat: lat, lon: lon, timeZone: day.timeZone)
            if let rise = moon.rise {
                events.append(PlannerEvent(kind: .moonrise, label: "Moonrise", time: rise, azimuth: moonPosition(at: rise, lat: lat, lon: lon).azimuth))
            }
            if let set = moon.set {
                events.append(PlannerEvent(kind: .moonset, label: "Moonset", time: set, azimuth: moonPosition(at: set, lat: lat, lon: lon).azimuth))
            }
        }
        return events
    }

    /// `getTimes` returns a solar day, whose sunset can fall after local midnight. Keep the day's
    /// own sunrise and sunset when they fall inside the local day, as the Sun tab shows them.
    /// Otherwise take the one inside it from the solar day before or after.
    static func sunRiseSet(day: PlannerDay, lat: Double, lon: Double) -> (rise: Date?, set: Date?) {
        let noon = AstroDateHelper.localNoon(for: day.start, in: day.timeZone)
        let solarDays = [0, -1, 1].map { offset in
            SunCalculator.getSunTimes(date: AstroDateHelper.addDays(offset, to: noon, in: day.timeZone),
                                      lat: lat, lon: lon, timeZone: day.timeZone)
        }
        func pick(_ times: [Date?]) -> Date? {
            times.compactMap { $0 }.first { $0 >= day.start && $0 < day.end }
        }
        return (pick(solarDays.map(\.sunrise)), pick(solarDays.map(\.sunset)))
    }

    static func position(_ body: SkyPath.Body, at time: Date, lat: Double, lon: Double) -> PlannerEvent {
        let sky = SkyPath.position(body, at: time, lat: lat, lon: lon)
        let kind: PlannerEvent.Kind = switch body {
        case .sun: sky.up ? .sunNow : .sunBelow
        case .moon: sky.up ? .moonNow : .moonBelow
        }
        let target: TerrainHorizon.Body = body == .sun ? .sun : .moon
        let apparent = TerrainHorizon.apparentPosition(target, at: time, latitude: lat, longitude: lon)
        return PlannerEvent(kind: kind, label: body == .sun ? "Sun" : "Moon", time: time,
                            azimuth: sky.point.azimuth, altitude: sky.point.altitude + SkyPath.horizon(body),
                            apparentAltitude: apparent.altitude)
    }

    /// Signed clearance of the upper limb, using the same apparent altitude as first and last light.
    static func clearance(_ body: SkyPath.Body, at time: Date, profile: HorizonProfile) -> Double {
        let target: TerrainHorizon.Body = body == .sun ? .sun : .moon
        let position = TerrainHorizon.apparentPosition(target, at: time, latitude: profile.latitude, longitude: profile.longitude)
        return position.altitude + target.semiDiameter - profile.skyline(atAzimuth: position.azimuth)
    }
}
