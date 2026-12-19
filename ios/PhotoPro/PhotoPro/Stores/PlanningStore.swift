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

    func today() {
        pinnedDay = nil
    }

    func select(_ date: Date, in zone: TimeZone) {
        let calendar = AstroDateHelper.calendar(for: zone)
        pinnedDay = calendar.dateComponents([.year, .month, .day], from: date)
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
        let next = AstroDateHelper.addDays(days, to: noon, in: zone)
        if AstroDateHelper.isSameDay(now, next, in: zone) {
            today()
        } else {
            select(next, in: zone)
        }
    }
}
