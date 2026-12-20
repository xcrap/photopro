//
//  PositionUtils.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

// swiftlint:disable identifier_name

class PositionUtils {

	class func getRightAscension(l: Double, b: Double) -> Double {
		return atan2(sin(l) * cos(Constants.E()) - tan(b) * sin(Constants.E()), cos(l))
	}

	class func getDeclination(l: Double, b: Double) -> Double {
		return asin(sin(b) * cos(Constants.E()) + cos(b) * sin(Constants.E()) * sin(l))
	}

	class func getAzimuth(h: Double, phi: Double, dec: Double) -> Double {
		return atan2(sin(h), cos(h) * sin(phi) - tan(dec) * cos(phi))
	}

	class func getAltitude(h: Double, phi: Double, dec: Double) -> Double {
		 return asin(sin(phi) * sin(dec) + cos(phi) * cos(dec) * cos(h))
	}

	class func getSiderealTime(d: Double, lw: Double) -> Double {
		return Constants.RAD() * (280.16 + 360.9856235 * d) - lw
	}

    /// Standard refraction at the apparent horizon, 34′ (USNO, Meeus ch. 15), in radians. Sunrise,
    /// sunset, moonrise and moonset assume it.
    static let horizonRefraction: Double = 34.0 / 60 * Constants.RAD()

    /// The refraction formula has its maximum at this true altitude, −1.897°, in radians.
    static let refractionFloor: Double = sqrt(0.00312536) - 0.08901179

    /// Numerator that makes the formula give `horizonRefraction` at a true altitude of −34′: 1.007′
    /// in radians, where JS suncalc has 1.02′.
    static let refractionScale: Double = horizonRefraction
        * tan(-horizonRefraction + 0.00312536 / (0.08901179 - horizonRefraction))

    /// Atmospheric refraction in radians for a true (airless) altitude `h` in radians: the apparent
    /// altitude is `h + getAstroRefraction(h)`.
    ///
    /// Formula 16.4 of Meeus with the constants of JS suncalc 1.9 `astroRefraction`,
    /// 1.02 / tan(h + 10.26 / (h + 5.10)) with h in degrees and the result in arc minutes, scaled by
    /// 0.9873 so that a point on the apparent horizon (true altitude −34′) is refracted by exactly
    /// 34′, as rise and set assume. JS suncalc clamps h at 0, which leaves only 29′ below the
    /// horizon. Here h is clamped at −1.897°, where the formula peaks at 0.735°, so the apparent
    /// altitude keeps rising with the true altitude.
    class func getAstroRefraction(h: Double) -> Double {
        let hCalc: Double = max(h, refractionFloor)
        return refractionScale / tan(hCalc + 0.00312536 / (hCalc + 0.08901179))
    }
}

// swiftlint:enable identifier_name
