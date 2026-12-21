import Foundation

enum VisibilityRating: String {
    case excellent
    case good
    case poor
    case notVisible = "not-visible"

    var label: String {
        switch self {
        case .excellent: return "Radiant reaches at least 45° in the dark"
        case .good: return "Radiant reaches at least 25° in the dark"
        case .poor: return "Radiant stays low while it is dark"
        case .notVisible: return "Not visible from your location"
        }
    }
}

/// How dark the night gets: the Sun goes below −12°, or only below −6°.
enum NightDarkness {
    case dark
    case twilight
}

enum Visibility {
    /// Calculate maximum altitude an object can reach from a given latitude.
    static func getMaxAltitude(userLatitude: Double, objectDeclination: Double) -> Double {
        90 - abs(userLatitude - objectDeclination)
    }

    /// The highest altitude an object reaches in the darkest part of the night around `date`, or nil
    /// when the Sun never gets below −6°. The Sun moves only about 1° a day through the stars, so
    /// one position stands for the night and the longitude does not matter.
    static func getMaxAltitudeInDarkness(
        userLatitude: Double, objectRightAscension: Double, objectDeclination: Double, date: Date
    ) -> (altitude: Double, darkness: NightDarkness)? {
        let rad = Double.pi / 180
        let sun = SolarLongitude.getSunEquatorial(date)
        let latitude = userLatitude * rad
        // The Sun's hour angle when the object is highest.
        let transit = objectRightAscension - sun.rightAscension

        for (limit, darkness) in [(-12.0, NightDarkness.dark), (-6.0, .twilight)] {
            let cosine = (sin(limit * rad) - sin(latitude) * sin(sun.declination * rad))
                / (cos(latitude) * cos(sun.declination * rad))
            guard cosine > -1 else { continue } // the Sun stays above the limit
            // Dark while the Sun's hour angle is at least `dusk` away from noon.
            let dusk = acos(min(cosine, 1)) / rad
            // The object's distance from its highest point: 0 when it gets there in the dark.
            let hourAngle = max(0, dusk - abs(remainder(transit, 360)))
            let sine = sin(latitude) * sin(objectDeclination * rad)
                + cos(latitude) * cos(objectDeclination * rad) * cos(hourAngle * rad)
            return (asin(min(1, max(-1, sine))) / rad, darkness)
        }
        return nil
    }

    /// The Sun's altitude at solar midnight around `date`.
    static func getLowestSunAltitude(userLatitude: Double, date: Date) -> Double {
        abs(userLatitude + SolarLongitude.getSunEquatorial(date).declination) - 90
    }

    /// Get visibility rating based on maximum altitude.
    static func getVisibilityRating(_ maxAltitude: Double) -> VisibilityRating {
        if maxAltitude >= 45 { return .excellent }
        if maxAltitude >= 25 { return .good }
        if maxAltitude >= 10 { return .poor }
        return .notVisible
    }

    /// Check if a comet is visible from a given latitude.
    static func isCometVisible(hemisphere: String?, minLatitude: Double?, declinationMin: Double?, declinationMax: Double?, userLatitude: Double) -> Bool {
        if hemisphere == "northern" && userLatitude < 0 { return false }
        if hemisphere == "southern" && userLatitude > 0 { return false }

        if let minLat = minLatitude {
            if hemisphere == "northern" && userLatitude < minLat { return false }
            if hemisphere == "southern" && userLatitude > -minLat { return false }
        }

        if let dMin = declinationMin, let dMax = declinationMax {
            let avgDec = (dMin + dMax) / 2
            let maxAlt = getMaxAltitude(userLatitude: userLatitude, objectDeclination: avgDec)
            if maxAlt < 10 { return false }
        }

        return true
    }
}
