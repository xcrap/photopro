//
//  SunUtils.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

// swiftlint:disable identifier_name

class SunUtils {

	/// Kilometres in an astronomical unit.
	static let astronomicalUnit: Double = 149_597_870.7

	/// Apparent geocentric right ascension and declination of the Sun (radians, true equator and
	/// equinox of date) and its distance (km), for `d` days of UT since J2000.0.
	///
	/// Meeus ch. 25 (low accuracy, 0.01°) at TT = UT + ΔT: geometric mean longitude and equation of the
	/// centre, then aberration (−20.4898″ / R) and the nutation of ch. 22. The equation of the
	/// equinoxes (Δψ cos ε) turns mean sidereal time into apparent sidereal time to match.
	class func getSunCoords(d: Double) -> GeocentricCoordinates {
		let rad = Constants.RAD()
		let T = MoonUtils.getCenturies(d: d)

		let L0 = 280.46646 + 36000.76983 * T + 0.0003032 * T * T
		let M = (357.52911 + 35999.05029 * T - 0.0001537 * T * T) * rad
		let e = 0.016708634 - 0.000042037 * T - 0.0000001267 * T * T
		let C = (1.914602 - 0.004817 * T - 0.000014 * T * T) * sin(M)
			+ (0.019993 - 0.000101 * T) * sin(2 * M)
			+ 0.000289 * sin(3 * M)
		// Radius vector in astronomical units (25.5).
		let R = 1.000001018 * (1 - e * e) / (1 + e * cos(M + C * rad))

		let nutation = MoonUtils.getNutation(T: T)
		let epsilon = MoonUtils.getMeanObliquity(T: T) + nutation.obliquity
		let l = (L0 + C - 20.4898 / 3600 / R) * rad + nutation.longitude

		let rightAscension = atan2(sin(l) * cos(epsilon), cos(l))
		let declination = asin(sin(epsilon) * sin(l))
		return GeocentricCoordinates(rightAscension: rightAscension, declination: declination,
									 distance: R * astronomicalUnit,
									 equationOfEquinoxes: nutation.longitude * cos(epsilon))
	}
}

/// The Sun's hour angle and geometric altitude for one place, in days of UT since J2000.0, for the
/// searches behind `getTimes`.
struct SunTrack {
	/// West longitude in radians.
	let lw: Double
	/// Geodetic latitude in radians.
	let phi: Double

	/// Local apparent hour angle in radians, not reduced to one turn.
	func hourAngle(d: Double) -> Double {
		let c = SunUtils.getSunCoords(d: d)
		return MoonUtils.getSiderealTime(d: d, lw: lw, equationOfEquinoxes: c.equationOfEquinoxes) - c.rightAscension
	}

	/// Geometric (airless, geocentric) altitude of the Sun's centre in radians.
	func altitude(d: Double) -> Double {
		let c = SunUtils.getSunCoords(d: d)
		let H = MoonUtils.getSiderealTime(d: d, lw: lw, equationOfEquinoxes: c.equationOfEquinoxes) - c.rightAscension
		return PositionUtils.getAltitude(h: H, phi: phi, dec: c.declination)
	}

	/// The instant near `d` when the hour angle is `target` (0 for the upper transit, π for the lower
	/// one). The hour angle gains a turn per solar day to within 0.03%, so each step leaves a
	/// thousandth of the error: from 20 minutes off it is under a millisecond after three.
	func transit(near d: Double, hourAngle target: Double) -> Double {
		var t = d
		for _ in 0..<4 {
			var H = (hourAngle(d: t) - target).truncatingRemainder(dividingBy: 2 * Constants.PI())
			if H > Constants.PI() { H -= 2 * Constants.PI() }
			if H < -Constants.PI() { H += 2 * Constants.PI() }
			t -= H / (2 * Constants.PI())
		}
		return t
	}

	/// The instant between `a` and `b` when the altitude is `h`, bisected to half a second. The
	/// altitude must be on opposite sides of `h` at `a` and `b`.
	func crossing(altitude h: Double, from a: Double, to b: Double) -> Double {
		var lo = a
		var hi = b
		let risesToB = altitude(d: b) > h
		while (hi - lo) * DAY_SECONDS > 0.5 {
			let mid = (lo + hi) / 2
			if (altitude(d: mid) > h) == risesToB { hi = mid } else { lo = mid }
		}
		return (lo + hi) / 2
	}
}

// swiftlint:enable identifier_name
