import Foundation
import Testing
@testable import PhotoPro

struct FormattingTests {
    @Test func aValueThatRoundsToZeroHasNoMinusSign() {
        for degrees in [-0.0, -0.039, -0.0499, 0.0499] {
            #expect(Formatting.formatDegrees(degrees) == "0.0°")
        }
        #expect(Formatting.formatDegrees(-0.05) == "-0.1°")
        #expect(Formatting.formatDegrees(-0.58) == "-0.6°")
        #expect(Formatting.formatDegrees(12.34) == "12.3°")
    }

    @Test(arguments: [
        (359.97, "0° N", "0.0° N"), (359.4, "359° N", "359.4° N"), (0, "0° N", "0.0° N"),
        (-0.01, "0° N", "0.0° N"), (247.3, "247° WSW", "247.3° WSW"), (360, "0° N", "0.0° N")
    ])
    func azimuthWrapsAfterRounding(azimuth: Double, whole: String, tenths: String) {
        #expect(Formatting.formatAzimuth(azimuth) == whole)
        #expect(Formatting.formatAzimuth(azimuth, decimals: 1) == tenths)
    }

    @Test func aFarEventCountsCalendarDays() throws {
        let zone = try #require(TimeZone(identifier: "Arctic/Longyearbyen"))
        let now = try Date("2026-11-21T11:00:00Z", strategy: .iso8601)
        func label(_ instant: String) throws -> String {
            Formatting.formatTimeUntil(try Date(instant, strategy: .iso8601), from: now, timeZone: zone)
        }
        #expect(try label("2026-12-14T13:41:00Z") == "Dec 14, in 23 days")
        #expect(try label("2026-11-22T23:30:00Z") == "Nov 23, in 2 days")
        #expect(try label("2026-11-22T22:30:00Z") == "Tomorrow, in 35h 30m")
        #expect(try label("2026-11-21T16:12:00Z") == "In 5h 12m")
        #expect(try label("2026-11-21T11:00:59Z") == "In less than a minute")
    }

    // MARK: - Home's sky calendar

    private func event(_ date: Date, comet: Bool) -> NextEvent {
        let type: NextEventType = comet
            ? .comet(CometEvent(name: "Encke", designation: "2P", peakDate: date, peakMagnitude: 8, hemisphere: "both",
                                description: "", magnitudeRating: "Faint", isActive: true))
            : .fullMoon(FullMoonEvent(date: date, name: "Full Moon", folkName: "Cold Moon", isSupermoon: true))
        let zone = TimeZone(identifier: "Europe/Lisbon")!
        return NextEvent(date: date, title: "", type: "", icon: "", eventType: type,
                         evening: comet ? nil : FullMoonNight.evening(of: date, in: zone))
    }

    /// The Moon is full at 1:28 on the 24th in Lisbon: the night to go out starts on the 23rd.
    @Test func aFullMoonAfterMidnightBelongsToTheEveningBefore() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let full = event(try Date("2026-12-24T01:28:00Z", strategy: .iso8601), comet: false)
        func label(_ now: String, live: Bool) throws -> String {
            let now = try Date(now, strategy: .iso8601)
            let tonight = NightSky.evening(at: now, latitude: 38.72, longitude: -9.14, timeZone: zone)
            return full.dayLabel(from: now, tonight: tonight, live: live, timeZone: zone)
        }
        #expect(try label("2026-12-23T17:30:00Z", live: true) == "Tonight")
        #expect(try label("2026-12-24T03:00:00Z", live: true) == "Tonight")
        #expect(try label("2026-12-24T17:30:00Z", live: true) == "Last night")
        #expect(try label("2026-12-22T17:30:00Z", live: true) == "Tomorrow night")
        #expect(try label("2026-12-20T17:30:00Z", live: true) == "Wednesday, Dec 23")
        // On a picked day "Tonight" would name the wrong night.
        #expect(try label("2026-12-23T00:00:00Z", live: false) == "Wednesday, Dec 23")
    }

    @Test func aCometPastItsPeakSaysSo() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let comet = event(try Date("2027-01-27T00:00:00Z", strategy: .iso8601), comet: true)
        for live in [true, false] {
            let after = try Date("2027-01-30T12:00:00Z", strategy: .iso8601)
            #expect(comet.dayLabel(from: after, tonight: after, live: live, timeZone: zone) == "Peaked Wednesday, Jan 27")
            let before = try Date("2027-01-20T12:00:00Z", strategy: .iso8601)
            #expect(comet.dayLabel(from: before, tonight: before, live: live, timeZone: zone) == "Wednesday, Jan 27")
        }
    }
}
