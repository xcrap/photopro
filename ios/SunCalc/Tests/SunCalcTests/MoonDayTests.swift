import Foundation
import SunCalc
import Testing

struct MoonDayTests {
    private func newYorkDay(_ month: Int, _ day: Int) throws -> DateInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12)))
        return try #require(calendar.dateInterval(of: .day, for: noon))
    }

    private func times(_ day: DateInterval) -> MoonTimes {
        SunCalc.getMoonTimes(date: day.start, latitude: 40.7128, longitude: -74.006, until: day.end)
    }

    /// USNO: moonrise 2026-03-09 04:42 UTC, 42 minutes after the 23-hour day of March 8 ends.
    @Test func springForwardExcludesTheNextDaysMoonrise() throws {
        let day = try newYorkDay(3, 8)
        #expect(day.duration == 23 * 3600)
        #expect(times(day).rise == nil)
        let rise = try #require(times(newYorkDay(3, 9)).rise)
        #expect(abs(rise.timeIntervalSince(day.end) - 42 * 60) < 60)
    }

    /// USNO: moonrise 2026-11-02 04:14 UTC, in the 25th hour of November 1 (46 minutes before it ends).
    @Test func fallBackIncludesTheLastHour() throws {
        let day = try newYorkDay(11, 1)
        #expect(day.duration == 25 * 3600)
        let rise = try #require(times(day).rise)
        #expect(abs(day.end.timeIntervalSince(rise) - 46 * 60) < 60)
        #expect(rise > day.start.addingTimeInterval(24 * 3600))
        #expect(rise < day.end)
    }
}
