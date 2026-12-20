//
//  MoonUtils.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

// swiftlint:disable identifier_name

/// The Moon from Meeus, "Astronomical Algorithms" (2nd ed., 1998): chapter 47 for longitude,
/// latitude and distance, chapter 22 for nutation and the obliquity of date, chapter 12 for
/// sidereal time and chapter 40 for topocentric parallax.
class MoonUtils {

	/// ΔT = TT − UT in seconds. The chapter 47 series take Terrestrial Time; 69 s is the
	/// measured value for 2020–2026. The Moon moves about 0.5″ per second, so a 10 s error
	/// (any year from 1990 to 2040) moves it by less than 0.002°.
	static let deltaT: Double = 69

	/// Equatorial radius of the Earth in km (Meeus ch. 40).
	static let earthRadius: Double = 6378.14

	/// Moon radius / Earth equatorial radius: semi-diameter = k × horizontal parallax (Meeus ch. 15).
	static let k: Double = 0.2725

	/// Standard refraction at the horizon, 34′ (USNO, Meeus ch. 15), in radians.
	static let horizonRefraction: Double = 34.0 / 60 * Constants.RAD()

	/// Meeus Table 47.A: (D, M, M′, F, Σl coefficient [1e-6°], Σr coefficient [1e-3 km]).
	static let table47A: [(d: Double, m: Double, mp: Double, f: Double, l: Double, r: Double)] = [
		(0, 0, 1, 0, 6288774, -20905355),
		(2, 0, -1, 0, 1274027, -3699111),
		(2, 0, 0, 0, 658314, -2955968),
		(0, 0, 2, 0, 213618, -569925),
		(0, 1, 0, 0, -185116, 48888),
		(0, 0, 0, 2, -114332, -3149),
		(2, 0, -2, 0, 58793, 246158),
		(2, -1, -1, 0, 57066, -152138),
		(2, 0, 1, 0, 53322, -170733),
		(2, -1, 0, 0, 45758, -204586),
		(0, 1, -1, 0, -40923, -129620),
		(1, 0, 0, 0, -34720, 108743),
		(0, 1, 1, 0, -30383, 104755),
		(2, 0, 0, -2, 15327, 10321),
		(0, 0, 1, 2, -12528, 0),
		(0, 0, 1, -2, 10980, 79661),
		(4, 0, -1, 0, 10675, -34782),
		(0, 0, 3, 0, 10034, -23210),
		(4, 0, -2, 0, 8548, -21636),
		(2, 1, -1, 0, -7888, 24208),
		(2, 1, 0, 0, -6766, 30824),
		(1, 0, -1, 0, -5163, -8379),
		(1, 1, 0, 0, 4987, -16675),
		(2, -1, 1, 0, 4036, -12831),
		(2, 0, 2, 0, 3994, -10445),
		(4, 0, 0, 0, 3861, -11650),
		(2, 0, -3, 0, 3665, 14403),
		(0, 1, -2, 0, -2689, -7003),
		(2, 0, -1, 2, -2602, 0),
		(2, -1, -2, 0, 2390, 10056),
		(1, 0, 1, 0, -2348, 6322),
		(2, -2, 0, 0, 2236, -9884),
		(0, 1, 2, 0, -2120, 5751),
		(0, 2, 0, 0, -2069, 0),
		(2, -2, -1, 0, 2048, -4950),
		(2, 0, 1, -2, -1773, 4130),
		(2, 0, 0, 2, -1595, 0),
		(4, -1, -1, 0, 1215, -3958),
		(0, 0, 2, 2, -1110, 0),
		(3, 0, -1, 0, -892, 3258),
		(2, 1, 1, 0, -810, 2616),
		(4, -1, -2, 0, 759, -1897),
		(0, 2, -1, 0, -713, -2117),
		(2, 2, -1, 0, -700, 2354),
		(2, 1, -2, 0, 691, 0),
		(2, -1, 0, -2, 596, 0),
		(4, 0, 1, 0, 549, -1423),
		(0, 0, 4, 0, 537, -1117),
		(4, -1, 0, 0, 520, -1571),
		(1, 0, -2, 0, -487, -1739),
		(2, 1, 0, -2, -399, 0),
		(0, 0, 2, -2, -381, -4421),
		(1, 1, 1, 0, 351, 0),
		(3, 0, -2, 0, -340, 0),
		(4, 0, -3, 0, 330, 0),
		(2, -1, 2, 0, 327, 0),
		(0, 2, 1, 0, -323, 1165),
		(1, 1, -1, 0, 299, 0),
		(2, 0, 3, 0, 294, 0),
		(2, 0, -1, -2, 0, 8752)
	]

	/// Meeus Table 47.B: (D, M, M′, F, Σb coefficient [1e-6°]).
	static let table47B: [(d: Double, m: Double, mp: Double, f: Double, b: Double)] = [
		(0, 0, 0, 1, 5128122),
		(0, 0, 1, 1, 280602),
		(0, 0, 1, -1, 277693),
		(2, 0, 0, -1, 173237),
		(2, 0, -1, 1, 55413),
		(2, 0, -1, -1, 46271),
		(2, 0, 0, 1, 32573),
		(0, 0, 2, 1, 17198),
		(2, 0, 1, -1, 9266),
		(0, 0, 2, -1, 8822),
		(2, -1, 0, -1, 8216),
		(2, 0, -2, -1, 4324),
		(2, 0, 1, 1, 4200),
		(2, 1, 0, -1, -3359),
		(2, -1, -1, 1, 2463),
		(2, -1, 0, 1, 2211),
		(2, -1, -1, -1, 2065),
		(0, 1, -1, -1, -1870),
		(4, 0, -1, -1, 1828),
		(0, 1, 0, 1, -1794),
		(0, 0, 0, 3, -1749),
		(0, 1, -1, 1, -1565),
		(1, 0, 0, 1, -1491),
		(0, 1, 1, 1, -1475),
		(0, 1, 1, -1, -1410),
		(0, 1, 0, -1, -1344),
		(1, 0, 0, -1, -1335),
		(0, 0, 3, 1, 1107),
		(4, 0, 0, -1, 1021),
		(4, 0, -1, 1, 833),
		(0, 0, 1, -3, 777),
		(4, 0, -2, 1, 671),
		(2, 0, 0, -3, 607),
		(2, 0, 2, -1, 596),
		(2, -1, 1, -1, 491),
		(2, 0, -2, 1, -451),
		(0, 0, 3, -1, 439),
		(2, 0, 2, 1, 422),
		(2, 0, -3, -1, 421),
		(2, 1, -1, 1, -366),
		(2, 1, 0, 1, -351),
		(4, 0, 0, 1, 331),
		(2, -1, 1, 1, 315),
		(2, -2, 0, -1, 302),
		(0, 0, 1, 3, -283),
		(2, 1, 1, -1, -229),
		(1, 1, 0, -1, 223),
		(1, 1, 0, 1, 223),
		(0, 1, -2, -1, -220),
		(2, 1, -1, -1, -220),
		(1, 0, 1, 1, -185),
		(2, -1, -2, -1, 181),
		(0, 1, 2, 1, -177),
		(4, 0, -2, -1, 176),
		(4, -1, -1, -1, 166),
		(1, 0, 1, -1, -164),
		(4, 0, 1, -1, 132),
		(1, 0, -1, -1, -119),
		(4, -1, 0, -1, 115),
		(2, -2, 0, 1, 107)
	]

	/// Julian centuries of Terrestrial Time since J2000.0, for `d` days of UT since J2000.0.
	class func getCenturies(d: Double) -> Double {
		return (d + deltaT / DAY_SECONDS) / 36525
	}

	/// Geometric geocentric ecliptic longitude and latitude in degrees (mean equinox of date, no
	/// nutation) and distance in km, for `T` Julian centuries of TT (Meeus ch. 47, Tables 47.A and 47.B).
	class func getEclipticCoords(T: Double) -> (longitude: Double, latitude: Double, distance: Double) {
		let T2 = T * T
		let T3 = T2 * T
		let T4 = T3 * T
		let rad = Constants.RAD()

		let Lp = 218.3164477 + 481267.88123421 * T - 0.0015786 * T2 + T3 / 538841 - T4 / 65194000
		let D = 297.8501921 + 445267.1114034 * T - 0.0018819 * T2 + T3 / 545868 - T4 / 113065000
		let M = 357.5291092 + 35999.0502909 * T - 0.0001536 * T2 + T3 / 24490000
		let Mp = 134.9633964 + 477198.8675055 * T + 0.0087414 * T2 + T3 / 69699 - T4 / 14712000
		let F = 93.2720950 + 483202.0175233 * T - 0.0036539 * T2 - T3 / 3526000 + T4 / 863310000
		let A1 = 119.75 + 131.849 * T
		let A2 = 53.09 + 479264.290 * T
		let A3 = 313.45 + 481266.484 * T
		let E = 1 - 0.002516 * T - 0.0000074 * T2

		func eccentricity(_ m: Double) -> Double {
			switch abs(m) {
			case 1: return E
			case 2: return E * E
			default: return 1
			}
		}

		var sumL = 3958 * sin(A1 * rad) + 1962 * sin((Lp - F) * rad) + 318 * sin(A2 * rad)
		var sumR = 0.0
		for term in table47A {
			let argument = (term.d * D + term.m * M + term.mp * Mp + term.f * F) * rad
			let e = eccentricity(term.m)
			sumL += term.l * e * sin(argument)
			sumR += term.r * e * cos(argument)
		}

		var sumB = -2235 * sin(Lp * rad) + 382 * sin(A3 * rad) + 175 * sin((A1 - F) * rad)
			+ 175 * sin((A1 + F) * rad) + 127 * sin((Lp - Mp) * rad) - 115 * sin((Lp + Mp) * rad)
		for term in table47B {
			let argument = (term.d * D + term.m * M + term.mp * Mp + term.f * F) * rad
			sumB += term.b * eccentricity(term.m) * sin(argument)
		}

		var longitude = (Lp + sumL / 1_000_000).truncatingRemainder(dividingBy: 360)
		if longitude < 0 {
			longitude += 360
		}
		return (longitude, sumB / 1_000_000, 385000.56 + sumR / 1000)
	}

	/// Nutation in longitude (Δψ) and in obliquity (Δε) in radians, Meeus ch. 22 short series
	/// (accurate to 0.5″ and 0.1″).
	class func getNutation(T: Double) -> (longitude: Double, obliquity: Double) {
		let rad = Constants.RAD()
		let omega = (125.04452 - 1934.136261 * T) * rad
		let L = (280.4665 + 36000.7698 * T) * rad
		let Lp = (218.3165 + 481267.8813 * T) * rad
		let arcsecond = rad / 3600
		let longitude = -17.20 * sin(omega) - 1.32 * sin(2 * L) - 0.23 * sin(2 * Lp) + 0.21 * sin(2 * omega)
		let obliquity = 9.20 * cos(omega) + 0.57 * cos(2 * L) + 0.10 * cos(2 * Lp) - 0.09 * cos(2 * omega)
		return (longitude * arcsecond, obliquity * arcsecond)
	}

	/// Mean obliquity of the ecliptic in radians (Meeus 22.2).
	class func getMeanObliquity(T: Double) -> Double {
		let seconds = 21.448 - 46.8150 * T - 0.00059 * T * T + 0.001813 * T * T * T
		return (23 + 26.0 / 60 + seconds / 3600) * Constants.RAD()
	}

	/// Apparent geocentric right ascension and declination of the Moon (radians, true equator and
	/// equinox of date) and its distance (km), for `d` days of UT since J2000.0. The equation of the
	/// equinoxes (Δψ cos ε) turns mean sidereal time into apparent sidereal time to match.
	class func getMoonCoords(d: Double) -> GeocentricCoordinates {
		let T = getCenturies(d: d)
		let ecliptic = getEclipticCoords(T: T)
		let nutation = getNutation(T: T)
		let epsilon = getMeanObliquity(T: T) + nutation.obliquity
		let l = ecliptic.longitude * Constants.RAD() + nutation.longitude
		let b = ecliptic.latitude * Constants.RAD()

		let rightAscension = atan2(sin(l) * cos(epsilon) - tan(b) * sin(epsilon), cos(l))
		let declination = asin(sin(b) * cos(epsilon) + cos(b) * sin(epsilon) * sin(l))
		return GeocentricCoordinates(rightAscension: rightAscension, declination: declination, distance: ecliptic.distance,
									 equationOfEquinoxes: nutation.longitude * cos(epsilon))
	}

	/// Local apparent sidereal time in radians: Greenwich mean sidereal time (Meeus 12.4, UT) plus the
	/// equation of the equinoxes, minus the west longitude `lw`.
	class func getSiderealTime(d: Double, lw: Double, equationOfEquinoxes: Double) -> Double {
		let T = d / 36525
		let theta = 280.46061837 + 360.98564736629 * d + 0.000387933 * T * T - T * T * T / 38710000
		return Constants.RAD() * theta.truncatingRemainder(dividingBy: 360) + equationOfEquinoxes - lw
	}

	/// ρ sin φ′ and ρ cos φ′ (Earth radii) of an observer at sea level on the reference ellipsoid (Meeus ch. 11).
	class func getObserver(phi: Double) -> (rhoSin: Double, rhoCos: Double) {
		let u = atan(0.99664719 * tan(phi))
		return (0.99664719 * sin(u), cos(u))
	}

	/// Topocentric hour angle and declination (radians) from geocentric ones (Meeus 40.2 and 40.3).
	class func getTopocentric(
		hourAngle H: Double, declination dec: Double, distance: Double, observer: (rhoSin: Double, rhoCos: Double)
	) -> (hourAngle: Double, declination: Double) {
		let sinParallax = earthRadius / distance
		let denominator = cos(dec) - observer.rhoCos * sinParallax * cos(H)
		let deltaAlpha = atan2(-observer.rhoCos * sinParallax * sin(H), denominator)
		let declination = atan2((sin(dec) - observer.rhoSin * sinParallax) * cos(deltaAlpha), denominator)
		return (H - deltaAlpha, declination)
	}
}

/// The Moon's upper limb against the apparent horizon over a time window, for rise and set searches.
///
/// The geocentric position comes from the full series every 4 hours and is interpolated in between
/// with 4-point Lagrange polynomials (error below 1e-5°), so the many samples and bisection steps of
/// a day stay cheap. Each value is then made topocentric exactly like `getMoonPosition`.
struct MoonTrack {
	/// Days between full evaluations.
	private static let step: Double = 4.0 / 24

	private let d0: Double
	private let lw: Double
	private let sinPhi: Double
	private let cosPhi: Double
	private let observer: (rhoSin: Double, rhoCos: Double)
	private let equationOfEquinoxes: Double
	/// Geocentric positions in Earth radii (true equator and equinox of date); node j is at d0 + (j − 1) × step.
	private let nodes: [(x: Double, y: Double, z: Double)]

	/// Covers `seconds` from `start`.
	init(start: Date, seconds: Double, latitude: Double, longitude: Double) {
		let d0 = DateUtils.toDays(date: start)
		let phi = Constants.RAD() * latitude
		self.d0 = d0
		lw = Constants.RAD() * -longitude
		sinPhi = sin(phi)
		cosPhi = cos(phi)
		observer = MoonUtils.getObserver(phi: phi)
		let T = MoonUtils.getCenturies(d: d0)
		let nutation = MoonUtils.getNutation(T: T)
		equationOfEquinoxes = nutation.longitude * cos(MoonUtils.getMeanObliquity(T: T) + nutation.obliquity)

		let count = Int(max(0, seconds) / DAY_SECONDS / MoonTrack.step) + 4
		nodes = (0..<count).map { j in
			let c = MoonUtils.getMoonCoords(d: d0 + Double(j - 1) * MoonTrack.step)
			let r = c.distance / MoonUtils.earthRadius
			return (r * cos(c.declination) * cos(c.rightAscension),
					r * cos(c.declination) * sin(c.rightAscension),
					r * sin(c.declination))
		}
	}

	/// Interpolated geocentric position `days` after the start (0 ≤ days ≤ the covered span).
	func geocentric(days: Double) -> (x: Double, y: Double, z: Double) {
		let s = days / MoonTrack.step
		let k = min(Int(s), nodes.count - 4)
		let p = s - Double(k)
		let w0 = -p * (p - 1) * (p - 2) / 6
		let w1 = (p + 1) * (p - 1) * (p - 2) / 2
		let w2 = -(p + 1) * p * (p - 2) / 2
		let w3 = (p + 1) * p * (p - 1) / 6
		let a = nodes[k], b = nodes[k + 1], c = nodes[k + 2], e = nodes[k + 3]
		return (w0 * a.x + w1 * b.x + w2 * c.x + w3 * e.x,
				w0 * a.y + w1 * b.y + w2 * c.y + w3 * e.y,
				w0 * a.z + w1 * b.z + w2 * c.z + w3 * e.z)
	}

	/// Topocentric geometric altitude of the Moon's centre `seconds` after the start, in radians.
	func altitude(seconds: Double) -> Double {
		let g = geocentric(days: seconds / DAY_SECONDS)
		return altitude(g, seconds: seconds)
	}

	private func altitude(_ g: (x: Double, y: Double, z: Double), seconds: Double) -> Double {
		let theta = MoonUtils.getSiderealTime(d: d0 + seconds / DAY_SECONDS, lw: lw, equationOfEquinoxes: equationOfEquinoxes)
		let cosTheta = cos(theta)
		let sinTheta = sin(theta)
		// Moon as seen from the observer, projected on the local vertical of the ellipsoid.
		let x = g.x - observer.rhoCos * cosTheta
		let y = g.y - observer.rhoCos * sinTheta
		let z = g.z - observer.rhoSin
		let up = cosPhi * (x * cosTheta + y * sinTheta) + sinPhi * z
		return asin(up / sqrt(x * x + y * y + z * z))
	}

	/// Height of the upper limb above the apparent horizon `seconds` after the start, in radians:
	/// topocentric altitude + semi-diameter + 34′ of standard refraction. Positive while the Moon is up.
	func upperLimb(seconds: Double) -> Double {
		let g = geocentric(days: seconds / DAY_SECONDS)
		let semiDiameter = MoonUtils.k * asin(1 / sqrt(g.x * g.x + g.y * g.y + g.z * g.z))
		return altitude(g, seconds: seconds) + semiDiameter + MoonUtils.horizonRefraction
	}
}

// swiftlint:enable identifier_name
