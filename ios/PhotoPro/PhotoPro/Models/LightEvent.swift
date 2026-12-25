import SwiftUI

/// A change of light, for the timeline on Home and the widgets.
struct LightEvent: Sendable {
    let time: Date
    let title: String
    let symbol: String
    let accent: Color

    private static func morning(_ times: SunTimes) -> [LightEvent] {
        [
            times.nightEnd.map { LightEvent(time: $0, title: "Night ends", symbol: "moon.stars", accent: Theme.moonAccent) },
            times.blueHourMorningStart.map { LightEvent(time: $0, title: "Blue hour", symbol: "sun.haze", accent: Theme.moonAccent) },
            times.goldenHourMorningStart.map { LightEvent(time: $0, title: "Golden hour", symbol: "sun.horizon", accent: Theme.sunAccent) },
            times.sunrise.map { LightEvent(time: $0, title: "Sunrise", symbol: "sunrise", accent: Theme.sunAccent) }
        ].compactMap { $0 }
    }

    private static func evening(_ times: SunTimes) -> [LightEvent] {
        [
            times.goldenHourStart.map { LightEvent(time: $0, title: "Golden hour", symbol: "sun.horizon", accent: Theme.sunAccent) },
            times.sunset.map { LightEvent(time: $0, title: "Sunset", symbol: "sunset", accent: Theme.sunAccent) },
            times.blueHourEveningStart.map { LightEvent(time: $0, title: "Blue hour", symbol: "sun.haze", accent: Theme.moonAccent) },
            times.nightStart.map { LightEvent(time: $0, title: "Night begins", symbol: "moon.stars", accent: Theme.moonAccent) }
        ].compactMap { $0 }
    }

    /// Every change on the labeled local day, in order.
    private static func all(on sun: LocalSunDay) -> [LightEvent] {
        var seen = Set<Date>()
        return sun.samples.flatMap { morning($0) + evening($0) }
            .filter { sun.contains($0.time) && seen.insert($0.time).inserted }
            .sorted { $0.time < $1.time }
    }

    /// Only show events on the labeled local day. A pinned date includes both
    /// sequences. Live mode advances to the next sequence after the last event.
    static func schedule(_ sun: LocalSunDay, at date: Date, live: Bool) -> [LightEvent] {
        let today = all(on: sun)
        guard live else { return today }
        let remaining = today.filter { $0.time > date }
        if !remaining.isEmpty || today.isEmpty { return Array(remaining.prefix(4)) }
        return Array(all(on: sun.tomorrow).prefix(4))
    }

    /// Every change left today and all of tomorrow's, for a widget that runs past midnight.
    static func upcoming(_ sun: LocalSunDay, after date: Date) -> [LightEvent] {
        (all(on: sun) + all(on: sun.tomorrow)).filter { $0.time > date }
    }
}

/// A morning or evening golden hour with both of its ends (ALGORITHM.md → "Photographer hours").
struct GoldenHour: Codable, Hashable, Sendable {
    let start: Date
    let end: Date
    /// The sunrise or sunset inside it.
    let crossing: Date?
    let isMorning: Bool

    var title: String { isMorning ? "Morning golden hour" : "Golden hour" }

    /// Those of one day that have both ends.
    static func both(on times: SunTimes) -> [GoldenHour] {
        func make(_ start: Date?, _ end: Date?, _ crossing: Date?, isMorning: Bool) -> GoldenHour? {
            guard let start, let end else { return nil }
            return GoldenHour(start: start, end: end, crossing: crossing, isMorning: isMorning)
        }
        return [
            make(times.goldenHourMorningStart, times.goldenHourMorningEnd, times.sunrise, isMorning: true),
            make(times.goldenHourStart, times.goldenHourEnd, times.sunset, isMorning: false)
        ].compactMap { $0 }
    }

    /// The one in progress at `date`, or the next one today or tomorrow. Nil when there is none, as in a
    /// polar summer or winter, or when it never ends.
    static func next(_ sun: LocalSunDay, after date: Date) -> GoldenHour? {
        let days = sun.samples + sun.tomorrow.samples
        return (days.flatMap(both) + days.compactMap { long(on: $0, among: days) })
            .filter { $0.end > date }
            .min { $0.start < $1.start }
    }

    /// Far north or south one window can run all day, or through the night until the next morning.
    private static func long(on times: SunTimes, among days: [SunTimes]) -> GoldenHour? {
        switch times.goldenHourSpan {
        case .allDay:
            guard let start = times.goldenHourMorningStart, let end = times.goldenHourEnd else { return nil }
            return GoldenHour(start: start, end: end, crossing: times.sunset, isMorning: false)
        case .throughTheNight, .morningAndEvening:
            // On the first bright night the Sun still rose through −4° this morning.
            // What matters now is whether it crosses −4° again this evening.
            guard times.goldenHourEnd == nil, let start = times.goldenHourStart,
                  let end = days.compactMap(\.goldenHourMorningEnd).filter({ $0 > start }).min(),
                  end.timeIntervalSince(start) < 86_400 else { return nil }
            return GoldenHour(start: start, end: end, crossing: times.sunset, isMorning: false)
        case .allDayAndNight, .none:
            return nil
        }
    }
}
