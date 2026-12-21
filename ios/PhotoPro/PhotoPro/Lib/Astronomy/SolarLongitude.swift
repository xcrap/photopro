import Foundation

enum SolarLongitude {
    /// Calculate Julian Date from a Swift Date
    static func getJulianDate(_ date: Date) -> Double {
        date.timeIntervalSince1970 / 86400.0 + 2440587.5
    }

    /// General precession in longitude, degrees per Julian century.
    static let precessionPerCentury = 1.3969713

    /// Calculate solar longitude for a given date, referred to the mean equinox of date.
    /// Returns degrees (0-360).
    static func getSolarLongitude(_ date: Date) -> Double {
        let JD = getJulianDate(date)
        let T = (JD - 2451545.0) / 36525.0

        let L0 = 280.46646 + 36000.76983 * T + 0.0003032 * T * T

        let M = 357.52911 + 35999.05029 * T - 0.0001537 * T * T
        let Mrad = M * .pi / 180.0

        let C = (1.914602 - 0.004817 * T - 0.000014 * T * T) * sin(Mrad)
            + (0.019993 - 0.000101 * T) * sin(2 * Mrad)
            + 0.00029 * sin(3 * Mrad)

        var longitude = L0 + C
        longitude = longitude.truncatingRemainder(dividingBy: 360)
        if longitude < 0 { longitude += 360 }

        return longitude
    }

    /// Solar longitude referred to the equinox of J2000.0, the frame of IMO meteor-shower data:
    /// `λ_J2000 = λ_date − 1.3969713° × T`.
    static func getSolarLongitudeJ2000(_ date: Date) -> Double {
        let T = (getJulianDate(date) - 2451545.0) / 36525.0
        var longitude = (getSolarLongitude(date) - precessionPerCentury * T).truncatingRemainder(dividingBy: 360)
        if longitude < 0 { longitude += 360 }
        return longitude
    }

    /// The Sun's right ascension and declination in degrees, to about 0.01°.
    static func getSunEquatorial(_ date: Date) -> (rightAscension: Double, declination: Double) {
        let longitude = getSolarLongitude(date) * .pi / 180
        let obliquity = 23.4393 * Double.pi / 180
        return (atan2(cos(obliquity) * sin(longitude), cos(longitude)) * 180 / .pi,
                asin(sin(obliquity) * sin(longitude)) * 180 / .pi)
    }

    /// Find the date when the Sun reaches a target solar longitude **referred to J2000.0**
    /// (IMO convention) in a given year. Bisects to within a second.
    static func findDateForSolarLongitude(_ targetLongitude: Double, year: Int) -> Date {
        let daysFromEquinox = (targetLongitude / 360.0) * 365.25
        // Gregorian/UTC on purpose: the device calendar may be Buddhist or Japanese.
        let marchEquinox = AstroDateHelper.utcCalendar.date(from: DateComponents(year: year, month: 3, day: 20))
            ?? Date(timeIntervalSince1970: (Double(year - 1970) * 365.25 + 78) * 86400)
        let estimatedDate = marchEquinox.addingTimeInterval(daysFromEquinox * 86400)

        func offset(at date: Date) -> Double {
            var diff = getSolarLongitudeJ2000(date) - targetLongitude
            if diff > 180 { diff -= 360 }
            if diff < -180 { diff += 360 }
            return diff
        }

        // The uniform-motion estimate runs up to about 5 days early in autumn, before the precession shift.
        var low = estimatedDate.addingTimeInterval(-10 * 86400)
        var high = estimatedDate.addingTimeInterval(10 * 86400)

        while high.timeIntervalSince(low) > 1 {
            let mid = Date(timeIntervalSince1970: (low.timeIntervalSince1970 + high.timeIntervalSince1970) / 2)
            if offset(at: mid) < 0 {
                low = mid
            } else {
                high = mid
            }
        }

        let mid = Date(timeIntervalSince1970: (low.timeIntervalSince1970 + high.timeIntervalSince1970) / 2)
        // The Sun moves about 0.04° per hour: a larger residual means the target was outside the window.
        return abs(offset(at: mid)) < 0.01 ? mid : estimatedDate
    }
}
