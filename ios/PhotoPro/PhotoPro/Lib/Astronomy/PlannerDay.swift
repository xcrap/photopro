import Foundation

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
