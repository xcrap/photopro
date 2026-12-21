import Foundation

/// A civil day can contain a sunset from the previous solar day, two sunsets, or none.
/// Always keep complete solar days alongside the local crossings so that a photography
/// window spanning midnight still has its original start and end.
struct LocalSunDay: Sendable {
    let day: PlannerDay
    let solar: SunTimes
    let samples: [SunTimes]
    private let latitude: Double
    private let longitude: Double

    init(day: PlannerDay, lat: Double, lon: Double) {
        self.day = day
        latitude = lat
        longitude = lon
        func times(_ instant: Date) -> SunTimes {
            SunCalculator.getSunTimes(date: instant, lat: lat, lon: lon, timeZone: day.timeZone)
        }
        solar = times(day.start)
        // Prefer the selected day's own crossing when a single marker is needed on the map.
        samples = [solar, times(day.start.addingTimeInterval(-1)), times(day.end)]
    }

    var tomorrow: LocalSunDay {
        LocalSunDay(day: PlannerDay(containing: day.end, in: day.timeZone), lat: latitude, lon: longitude)
    }

    func contains(_ time: Date) -> Bool { day.contains(time) }

    func occurrences(_ key: KeyPath<SunTimes, Date?>) -> [Date] {
        Set(samples.compactMap { $0[keyPath: key] }.filter(contains)).sorted()
    }

    var mapRiseSet: (rise: Date?, set: Date?) {
        (samples.compactMap(\.sunrise).first(where: contains), samples.compactMap(\.sunset).first(where: contains))
    }

    struct Crossing: Hashable, Sendable {
        let time: Date
        let rising: Bool
    }

    /// Keep adjacent crossings for live progress before the first or after the last event.
    private var crossings: [Crossing] {
        let rises = samples.compactMap(\.sunrise).map { Crossing(time: $0, rising: true) }
        let sets = samples.compactMap(\.sunset).map { Crossing(time: $0, rising: false) }
        return Set(rises + sets).sorted { $0.time < $1.time }
    }

    var polarState: PolarState {
        crossings.contains { contains($0.time) } ? .none : solar.polarState
    }

    /// Why the Sun crosses neither altitude, from its altitude at solar noon: "The Sun stays above
    /// −18° all night". Nil when noon is between the two.
    func outside(_ lower: Double, _ upper: Double) -> String? {
        guard let noon = solar.noonAltitude else { return nil }
        if noon > upper { return "The Sun stays above \(Self.label(upper)) all night" }
        if noon < lower { return "The Sun stays below \(Self.label(lower)) all day" }
        return nil
    }

    /// Why an event has no time on this local day, for its row; nil when it has one. `altitude` is the
    /// Sun's at the event, or nil for sunrise and sunset.
    func absence(_ key: KeyPath<SunTimes, Date?>, altitude: Double? = nil, name: String) -> String? {
        guard occurrences(key).isEmpty else { return nil }
        let missing = "No \(name) this day"
        guard let altitude else { return polarState.message ?? missing }
        // The solar day's own event can fall just past local midnight: then the Sun does cross the altitude.
        guard solar[keyPath: key] == nil else { return missing }
        return outside(altitude, altitude) ?? missing
    }

    static func label(_ altitude: Double) -> String {
        "\(altitude < 0 ? "−" : "")\(Int(abs(altitude)))°"
    }

    func nextChange(after instant: Date) -> (previous: Date?, next: Crossing)? {
        let events = crossings
        guard let next = events.first(where: { $0.time > instant }) else { return nil }
        return (events.last { $0.time <= instant }?.time, next)
    }

    /// Sum all lit portions of the actual local day, including split and DST days.
    var daylight: TimeInterval? {
        let events = crossings.filter { contains($0.time) }
        guard let first = events.first else { return nil }
        var litSince: Date? = first.rising ? nil : day.start
        var total: TimeInterval = 0
        for event in events {
            if event.rising {
                litSince = event.time
            } else if let start = litSince {
                total += event.time.timeIntervalSince(start)
                litSince = nil
            }
        }
        if let litSince { total += day.end.timeIntervalSince(litSince) }
        return total
    }
}
