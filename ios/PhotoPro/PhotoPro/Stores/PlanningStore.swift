import Foundation
import Observation

/// Shared by the five tabs and their maps. A pinned calendar day must survive
/// midnight and a change of time zone, even across the international date line.
@MainActor
@Observable
final class PlanningStore {
    private(set) var now: Date
    private(set) var pinnedDay: DateComponents?

    init(now: Date = Date()) {
        self.now = now
    }

    var isLive: Bool { pinnedDay == nil }

    func refresh(at instant: Date = Date()) {
        now = instant
    }

    /// Seconds until the next clock update: 30, or less so that one lands just after local
    /// midnight. A `now` left on yesterday would show yesterday as today and judge a picked
    /// date against the wrong day.
    nonisolated static func nextTick(after instant: Date, in zone: TimeZone) -> TimeInterval {
        let midnight = AstroDateHelper.calendar(for: zone).dateInterval(of: .day, for: instant)?.end
        let untilMidnight = midnight.map { $0.timeIntervalSince(instant) + 0.05 } ?? 30
        return max(0.05, min(30, untilMidnight))
    }

    func today() {
        pinnedDay = nil
    }

    /// Pin the local day of `date`, even today. Map event previews rely on this to keep their own day.
    func select(_ date: Date, in zone: TimeZone) {
        let calendar = AstroDateHelper.calendar(for: zone)
        pinnedDay = calendar.dateComponents([.year, .month, .day], from: date)
    }

    /// A day the user picked: today returns to live mode, any other day is pinned.
    func choose(_ date: Date, in zone: TimeZone) {
        if AstroDateHelper.isSameDay(now, date, in: zone) {
            today()
        } else {
            select(date, in: zone)
        }
    }

    /// The current instant for Today, local noon for an explicitly selected date.
    func date(in zone: TimeZone) -> Date {
        guard var day = pinnedDay else { return now }
        day.hour = 12
        return AstroDateHelper.calendar(for: zone).date(from: day) ?? now
    }

    /// Include early morning events when looking ahead, but skip events already over in live mode.
    func eventsStart(in zone: TimeZone) -> Date {
        isLive ? now : AstroDateHelper.localMidnight(for: date(in: zone), in: zone)
    }

    func move(by days: Int, in zone: TimeZone) {
        let noon = AstroDateHelper.localNoon(for: date(in: zone), in: zone)
        choose(AstroDateHelper.addDays(days, to: noon, in: zone), in: zone)
    }
}
