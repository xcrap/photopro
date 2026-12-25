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
    static func getMeteorShowers(
        year: Int, userLatitude: Double, referenceDate: Date = Date(), observer: (longitude: Double, timeZone: TimeZone)? = nil
    ) -> [MeteorShowerEvent] {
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
                objectDeclination: shower.radiant.dec, sun: sunForVisibility(at: peakDate, latitude: userLatitude, observer: observer)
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

    /// Near either twilight limit, the change in the Sun's declination between the peak and the
    /// nearest night can give or take away the only dark minutes. Use the same lower transit as
    /// SunCalc's dusk and dawn. Away from the limits the peak estimate is sufficient.
    private static func sunForVisibility(
        at peak: Date, latitude: Double, observer: (longitude: Double, timeZone: TimeZone)?
    ) -> (rightAscension: Double, declination: Double) {
        let sun = SolarLongitude.getSunEquatorial(peak)
        let low = abs(latitude + sun.declination) - 90
        guard let observer, abs(low + 6) <= 0.5 || abs(low + 12) <= 0.5 else { return sun }
        let morning = nightNearPeak(peak: peak, longitude: observer.longitude).morning
        let times = SunCalc.getTimes(
            date: AstroDateHelper.localNoon(for: morning, in: observer.timeZone), latitude: latitude, longitude: observer.longitude
        )
        guard let nadir = times.nadir else { return sun }
        let altitude = SunCalculator.getSunPosition(date: nadir, lat: latitude, lon: observer.longitude).altitude
        // At lower transit h = |latitude + declination| − 90°. Near the limits the sum
        // has the sign of the observer's latitude.
        let declination = (latitude < 0 ? -1 : 1) * (90 + altitude) - latitude
        return (SolarLongitude.getSunEquatorial(nadir).rightAscension, declination)
    }

    /// How long a list keeps a shower after its peak: the night forecast looks up to 12 hours past it.
    static let listedAfterPeak: TimeInterval = 12 * 3600

    /// The next peak of each shower in `[fromDate, fromDate + months]`, computed for years Y−1, Y, Y+1
    /// (Y = the reference date's year in the location time zone) so New-Year showers are found.
    /// Lists pass `includingRecentPeaks` to keep a shower until `listedAfterPeak` after its peak.
    static func getUpcomingMeteorShowers(
        fromDate: Date, months: Int, userLatitude: Double, longitude: Double? = nil, timeZone: TimeZone, includingRecentPeaks: Bool = false
    ) -> [MeteorShowerEvent] {
        let calendar = AstroDateHelper.calendar(for: timeZone)
        let year = calendar.component(.year, from: fromDate)
        let startDate = includingRecentPeaks ? fromDate.addingTimeInterval(-listedAfterPeak) : fromDate
        let endDate = calendar.date(byAdding: .month, value: months, to: fromDate) ?? fromDate

        // Twelve months can hold a peak and the one a year later.
        var listed: Set<String> = []
        let observer = longitude.map { (longitude: $0, timeZone: timeZone) }
        return ((year - 1)...(year + 1))
            .flatMap { getMeteorShowers(year: $0, userLatitude: userLatitude, referenceDate: fromDate, observer: observer) }
            .filter { $0.peakDate >= startDate && $0.peakDate <= endDate }
            .sorted { $0.peakDate < $1.peakDate }
            .filter { listed.insert($0.name).inserted }
    }

    /// Tonight and Meteors feature the same shower. Earlier peaks without darkness remain in the list.
    static func nextVisibleIndex(in showers: [MeteorShowerEvent]) -> Int? {
        showers.firstIndex { $0.maxRadiantAltitude != nil }
    }

    /// The next meteor shower with a dark sky at its peak. Without `includingRecentPeaks` its peak is
    /// not before `fromDate`.
    static func getNextMeteorShower(
        fromDate: Date, userLatitude: Double, longitude: Double? = nil, timeZone: TimeZone, includingRecentPeaks: Bool = false
    ) -> MeteorShowerEvent? {
        let showers = getUpcomingMeteorShowers(
            fromDate: fromDate, months: 12, userLatitude: userLatitude, longitude: longitude, timeZone: timeZone,
            includingRecentPeaks: includingRecentPeaks
        )
        return nextVisibleIndex(in: showers).map { showers[$0] }
    }

    /// Six hours before and after the mean solar midnight nearest the peak. They fall on consecutive
    /// local dates in every zone.
    static func nightNearPeak(of shower: MeteorShowerEvent, longitude: Double) -> (evening: Date, morning: Date) {
        nightNearPeak(peak: shower.peakDate, longitude: longitude)
    }

    private static func nightNearPeak(peak: Date, longitude: Double) -> (evening: Date, morning: Date) {
        let offset = longitude * 240
        let midnight = ((peak.timeIntervalSince1970 + offset) / 86400).rounded() * 86400 - offset
        return (Date(timeIntervalSince1970: midnight - 6 * 3600), Date(timeIntervalSince1970: midnight + 6 * 3600))
    }

    /// The evening and morning dates of the night nearest the peak, e.g. "Aug 12–13" for a peak at
    /// 04:09 on Aug 13. Just the peak's date when that night does not get dark.
    static func nightLabel(for shower: MeteorShowerEvent, longitude: Double, timeZone: TimeZone) -> String {
        guard shower.maxRadiantAltitude != nil else {
            return Formatting.formatDateShort(shower.peakDate, timeZone: timeZone)
        }
        return Formatting.formatNight(from: nightNearPeak(of: shower, longitude: longitude).evening, timeZone: timeZone)
    }

    /// Get ZHR rating (1-3 stars).
    static func getZhrRating(_ zhr: Int) -> Int {
        if zhr >= 100 { return 3 }
        if zhr >= 40 { return 2 }
        return 1
    }
}
