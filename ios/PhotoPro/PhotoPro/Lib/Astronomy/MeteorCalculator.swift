import Foundation
import SunCalc

enum MeteorCalculator {
    // MARK: - JSON Data Loading

    private struct MeteorShowerJSON: Decodable, Sendable {
        var id: String
        var name: String
        var peakSolarLongitude: Double
        var activeStartSolarLongitude: Double
        var activeEndSolarLongitude: Double
        var radiant: Radiant
        var velocity: Double
        var zhr: Int
        var rating: String?
        var parentBody: String
        var description: String

        struct Radiant: Decodable, Sendable {
            var ra: Double
            var dec: Double
        }
    }

    /// Loaded once, lazily and thread-safely (static `let`). Failures are reported by `BundledData`.
    private static let meteorShowers: [MeteorShowerJSON] = BundledData.loadArray("meteor-showers", of: MeteorShowerJSON.self)

    /// Number of showers loaded from the bundle.
    static var bundledShowerCount: Int { meteorShowers.count }

    /// Every peak, start and end solar longitude in the bundled data.
    static var bundledSolarLongitudes: [Double] {
        meteorShowers.flatMap { [$0.peakSolarLongitude, $0.activeStartSolarLongitude, $0.activeEndSolarLongitude] }
    }

    // MARK: - Public API

    /// Meteor showers with dates computed for `year` (activity can extend into `year + 1`).
    /// `isActive` is relative to `referenceDate`, not the wall clock.
    static func getMeteorShowers(year: Int, userLatitude: Double, referenceDate: Date = Date()) -> [MeteorShowerEvent] {
        meteorShowers.compactMap { shower in
            let peakDate = SolarLongitude.findDateForSolarLongitude(shower.peakSolarLongitude, year: year)
            let activeStart = SolarLongitude.findDateForSolarLongitude(shower.activeStartSolarLongitude, year: year)
            var activeEnd = SolarLongitude.findDateForSolarLongitude(shower.activeEndSolarLongitude, year: year)

            if activeEnd < activeStart {
                activeEnd = SolarLongitude.findDateForSolarLongitude(shower.activeEndSolarLongitude, year: year + 1)
            }

            let culmination = Visibility.getMaxAltitude(userLatitude: userLatitude, objectDeclination: shower.radiant.dec)
            guard Visibility.getVisibilityRating(culmination) != .notVisible else { return nil }

            let night = Visibility.getMaxAltitudeInDarkness(
                userLatitude: userLatitude, objectRightAscension: shower.radiant.ra * 15,
                objectDeclination: shower.radiant.dec, date: peakDate
            )
            let visibility: String
            if let night {
                let rating = Visibility.getVisibilityRating(night.altitude)
                guard rating != .notVisible else { return nil }
                visibility = night.darkness == .dark ? rating.label : "Twilight all night, only bright meteors show"
            } else {
                // Stays listed so that the Night tab can say why there is nothing to see.
                visibility = "It does not get dark here at the peak"
            }

            let isActive = referenceDate >= activeStart && referenceDate <= activeEnd

            // Moon illumination at peak
            let moonIll = SunCalc.getMoonIllumination(timeAndDate: peakDate)

            return MeteorShowerEvent(
                name: shower.name,
                peakDate: peakDate,
                startDate: activeStart,
                endDate: activeEnd,
                zhr: shower.zhr,
                velocity: shower.velocity,
                parentBody: shower.parentBody,
                description: shower.description,
                moonIllumination: moonIll.fraction * 100,
                maxRadiantAltitude: night?.altitude,
                visibilityRating: visibility,
                isActive: isActive
            )
        }
        .sorted { $0.peakDate < $1.peakDate }
    }

    /// How long a list keeps a shower after its peak: the night forecast looks up to 12 hours past it.
    static let listedAfterPeak: TimeInterval = 12 * 3600

    /// Showers peaking in `[fromDate, fromDate + months × 30 days]`, computed for years Y−1, Y, Y+1
    /// (Y = the reference date's year in the location time zone) so New-Year showers are found.
    /// Lists pass `includingRecentPeaks` to keep a shower until `listedAfterPeak` after its peak.
    static func getUpcomingMeteorShowers(
        fromDate: Date, months: Int, userLatitude: Double, timeZone: TimeZone, includingRecentPeaks: Bool = false
    ) -> [MeteorShowerEvent] {
        let year = AstroDateHelper.calendar(for: timeZone).component(.year, from: fromDate)
        let startDate = includingRecentPeaks ? fromDate.addingTimeInterval(-listedAfterPeak) : fromDate
        let endDate = fromDate.addingTimeInterval(Double(months) * 30 * 86400)

        return ((year - 1)...(year + 1))
            .flatMap { getMeteorShowers(year: $0, userLatitude: userLatitude, referenceDate: fromDate) }
            .filter { $0.peakDate >= startDate && $0.peakDate <= endDate }
            .sorted { $0.peakDate < $1.peakDate }
    }

    /// The next meteor shower with a dark sky at its peak. Without `includingRecentPeaks` its peak is
    /// not before `fromDate`.
    static func getNextMeteorShower(
        fromDate: Date, userLatitude: Double, timeZone: TimeZone, includingRecentPeaks: Bool = false
    ) -> MeteorShowerEvent? {
        getUpcomingMeteorShowers(
            fromDate: fromDate, months: 12, userLatitude: userLatitude, timeZone: timeZone,
            includingRecentPeaks: includingRecentPeaks
        ).first { $0.maxRadiantAltitude != nil }
    }

    /// Six hours before and after the mean solar midnight nearest the peak. They fall on consecutive
    /// local dates in every zone.
    static func nightNearPeak(of shower: MeteorShowerEvent, longitude: Double) -> (evening: Date, morning: Date) {
        let offset = longitude * 240
        let midnight = ((shower.peakDate.timeIntervalSince1970 + offset) / 86400).rounded() * 86400 - offset
        return (Date(timeIntervalSince1970: midnight - 6 * 3600), Date(timeIntervalSince1970: midnight + 6 * 3600))
    }

    /// The evening and morning dates of the night nearest the peak, e.g. "Aug 12–13" for a peak at
    /// 04:09 on Aug 13. Just the peak's date when that night does not get dark.
    static func nightLabel(for shower: MeteorShowerEvent, longitude: Double, timeZone: TimeZone) -> String {
        guard shower.maxRadiantAltitude != nil else {
            return Formatting.formatDateShort(shower.peakDate, timeZone: timeZone)
        }
        let (evening, morning) = nightNearPeak(of: shower, longitude: longitude)
        let first = Formatting.formatDateShort(evening, timeZone: timeZone)
        let last = Formatting.formatDateShort(morning, timeZone: timeZone)
        // "Aug 12–13", but "Jul 31 – Aug 1".
        guard first.prefix(3) == last.prefix(3) else { return "\(first) – \(last)" }
        return "\(first)–\(Formatting.string(from: morning, pattern: "d", timeZone: timeZone))"
    }

    /// Get ZHR rating (1-3 stars).
    static func getZhrRating(_ zhr: Int) -> Int {
        if zhr >= 100 { return 3 }
        if zhr >= 40 { return 2 }
        return 1
    }
}
